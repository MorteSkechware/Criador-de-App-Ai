import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as pth;
import 'package:pointycastle/export.dart';

import 'build_doctor.dart';
import 'package_analyzer.dart';

// =============================================================================
// Oficina de APK: abrir um APK, ver o manifesto legível, o DEX e as assinaturas,
// editar/trocar/apagar arquivos e montar um APK novo (que o lado Android
// realinha e assina com a chave do Criador). Nada do APK é executado.
// =============================================================================

// ---------------------------------------------------------------------------
// Manifesto / XML compilado (AXML) -> texto
// ---------------------------------------------------------------------------

/// Converte o XML binário do Android (AndroidManifest.xml e res/*.xml de um APK) em texto legível.
class AxmlText {
  static bool isBinary(Uint8List d) => d.length >= 8 && d[0] == 0x03 && d[1] == 0x00 && d[2] == 0x08 && d[3] == 0x00;

  /// Nomes de atributos do android quando o APK tirou o nome do string pool (ofuscado).
  static const _attrNames = <int, String>{
    0x01010000: 'theme', 0x01010001: 'label', 0x01010002: 'icon', 0x01010003: 'name',
    0x01010006: 'permission', 0x01010007: 'readPermission', 0x01010008: 'writePermission',
    0x01010009: 'protectionLevel', 0x0101000b: 'sharedUserId', 0x0101000c: 'hasCode',
    0x0101000e: 'enabled', 0x0101000f: 'debuggable', 0x01010010: 'exported', 0x01010011: 'process',
    0x01010012: 'taskAffinity', 0x01010018: 'authorities', 0x0101001a: 'initOrder',
    0x0101001b: 'grantUriPermissions', 0x0101001c: 'priority', 0x0101001d: 'launchMode',
    0x0101001e: 'screenOrientation', 0x0101001f: 'configChanges', 0x01010020: 'description',
    0x01010024: 'value', 0x01010025: 'resource', 0x01010026: 'mimeType', 0x01010027: 'scheme',
    0x01010028: 'host', 0x01010029: 'port', 0x0101002a: 'path', 0x0101002b: 'pathPrefix',
    0x0101002c: 'pathPattern', 0x0101020c: 'minSdkVersion', 0x0101021b: 'versionCode',
    0x0101021c: 'versionName', 0x01010270: 'targetSdkVersion', 0x01010280: 'allowBackup',
    0x010103af: 'supportsRtl',
  };

  static const _dimUnits = ['px', 'dp', 'sp', 'pt', 'in', 'mm'];
  static const _radix = [1 / (1 << 8), 1 / (1 << 15), 1 / (1 << 23), 1 / (1 << 31)];

  static String _num(double v) {
    final s = v.toStringAsFixed(3);
    return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
  }

  static String _complex(int data) {
    final mantissa = (data & 0xFFFFFF00).toSigned(32);
    return _num(mantissa * _radix[(data >> 4) & 3]);
  }

  static String _esc(String s) =>
      s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

  /// Valor de um atributo, como o aapt mostraria.
  static String formatValue(int type, int data, String? raw) {
    switch (type) {
      case 0x00:
        return '';
      case 0x01:
        return data == 0 ? '@null' : '@0x${data.toRadixString(16).padLeft(8, '0').toUpperCase()}';
      case 0x02:
        return '?0x${data.toRadixString(16).padLeft(8, '0').toUpperCase()}';
      case 0x03:
        return raw ?? '';
      case 0x04:
        final b = ByteData(4)..setUint32(0, data);
        return _num(b.getFloat32(0));
      case 0x05:
        return '${_complex(data)}${(data & 0xF) < _dimUnits.length ? _dimUnits[data & 0xF] : ''}';
      case 0x06:
        return '${_num(double.parse(_complex(data)) * 100)}${(data & 0xF) == 1 ? '%p' : '%'}';
      case 0x10:
        return '${data.toSigned(32)}';
      case 0x11:
        return '0x${data.toRadixString(16).padLeft(8, '0')}';
      case 0x12:
        return data == 0 ? 'false' : 'true';
      case 0x1c:
      case 0x1d:
        return '#${data.toRadixString(16).padLeft(8, '0').toUpperCase()}';
      case 0x1e:
      case 0x1f:
        return '#${(data & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
      default:
        return raw ?? '0x${data.toRadixString(16)}';
    }
  }

  static List<String> _pool(ByteData bd, Uint8List d, int off) {
    final count = bd.getUint32(off + 8, Endian.little);
    final flags = bd.getUint32(off + 16, Endian.little);
    final strStart = bd.getUint32(off + 20, Endian.little);
    final headerSize = bd.getUint16(off + 2, Endian.little);
    final isUtf8 = flags & 0x100 != 0;
    final out = <String>[];
    for (var i = 0; i < count && i < 200000; i++) {
      try {
        var p = off + strStart + bd.getUint32(off + headerSize + i * 4, Endian.little);
        if (isUtf8) {
          p += (d[p] & 0x80) != 0 ? 2 : 1;
          var n = d[p];
          if ((n & 0x80) != 0) {
            n = ((n & 0x7F) << 8) | d[p + 1];
            p += 2;
          } else {
            p += 1;
          }
          out.add(utf8.decode(Uint8List.sublistView(d, p, p + n), allowMalformed: true));
        } else {
          var n = bd.getUint16(p, Endian.little);
          if ((n & 0x8000) != 0) {
            n = ((n & 0x7FFF) << 16) | bd.getUint16(p + 2, Endian.little);
            p += 4;
          } else {
            p += 2;
          }
          out.add(String.fromCharCodes([for (var k = 0; k < n; k++) bd.getUint16(p + k * 2, Endian.little)]));
        }
      } catch (_) {
        out.add('');
      }
    }
    return out;
  }

  /// Texto do XML. Lança [FormatException] se não for um XML compilado.
  static String decode(Uint8List d) {
    if (!isBinary(d)) throw const FormatException('Não é um XML compilado do Android.');
    final bd = ByteData.sublistView(d);
    var strings = const <String>[];
    var resIds = const <int>[];
    final ns = <String, String>{}; // uri -> prefixo
    final pendingNs = <String>[];
    final sb = StringBuffer('<?xml version="1.0" encoding="utf-8"?>\n');
    var depth = 0;
    var open = false; // última tag aberta ainda sem filhos
    String str(int i) => i >= 0 && i < strings.length ? strings[i] : '';

    var off = bd.getUint16(2, Endian.little);
    while (off + 8 <= d.length) {
      final type = bd.getUint16(off, Endian.little);
      final size = bd.getUint32(off + 4, Endian.little);
      if (size < 8 || off + size > d.length) break;
      switch (type) {
        case 0x0001:
          strings = _pool(bd, d, off);
        case 0x0180:
          final h = bd.getUint16(off + 2, Endian.little);
          resIds = [for (var o = off + h; o + 4 <= off + size; o += 4) bd.getUint32(o, Endian.little)];
        case 0x0100:
          final prefix = str(bd.getUint32(off + 16, Endian.little));
          final uri = str(bd.getUint32(off + 20, Endian.little));
          ns[uri] = prefix;
          pendingNs.add('xmlns:$prefix="${_esc(uri)}"');
        case 0x0102:
          if (open) sb.write('>\n');
          final nsIdx = bd.getUint32(off + 16, Endian.little).toSigned(32);
          final name = str(bd.getUint32(off + 20, Endian.little));
          final attrStart = bd.getUint16(off + 24, Endian.little);
          final attrSize = bd.getUint16(off + 26, Endian.little);
          final attrCount = bd.getUint16(off + 28, Endian.little);
          final pre = nsIdx >= 0 ? ns[str(nsIdx)] : null;
          final pad = '    ' * depth;
          sb.write('$pad<${pre == null || pre.isEmpty ? '' : '$pre:'}$name');
          final attrs = <String>[...pendingNs];
          pendingNs.clear();
          for (var a = 0; a < attrCount; a++) {
            final o = off + 16 + attrStart + a * (attrSize == 0 ? 20 : attrSize);
            if (o + 20 > off + size) break;
            final aNs = bd.getUint32(o, Endian.little).toSigned(32);
            final aNameIdx = bd.getUint32(o + 4, Endian.little);
            final rawIdx = bd.getUint32(o + 8, Endian.little).toSigned(32);
            final vType = d[o + 15];
            final vData = bd.getUint32(o + 16, Endian.little);
            var aName = str(aNameIdx);
            if (aName.isEmpty && aNameIdx < resIds.length) {
              aName = _attrNames[resIds[aNameIdx]] ?? 'attr_0x${resIds[aNameIdx].toRadixString(16)}';
            }
            final aPre = aNs >= 0 ? ns[str(aNs)] : null;
            final v = formatValue(vType, vData, rawIdx >= 0 ? str(rawIdx) : null);
            attrs.add('${aPre == null || aPre.isEmpty ? '' : '$aPre:'}$aName="${_esc(v)}"');
          }
          if (attrs.isNotEmpty) sb.write('\n$pad    ${attrs.join('\n$pad    ')}');
          depth++;
          open = true;
        case 0x0103:
          depth = depth > 0 ? depth - 1 : 0;
          final nsIdx = bd.getUint32(off + 16, Endian.little).toSigned(32);
          final name = str(bd.getUint32(off + 20, Endian.little));
          final pre = nsIdx >= 0 ? ns[str(nsIdx)] : null;
          if (open) {
            sb.write(' />\n');
          } else {
            sb.write('${'    ' * depth}</${pre == null || pre.isEmpty ? '' : '$pre:'}$name>\n');
          }
          open = false;
        case 0x0104:
          if (open) sb.write('>\n');
          open = false;
          sb.write('${'    ' * depth}${_esc(str(bd.getUint32(off + 16, Endian.little)))}\n');
      }
      off += size;
    }
    return sb.toString();
  }
}

// ---------------------------------------------------------------------------
// DEX
// ---------------------------------------------------------------------------

/// Resumo de um classes.dex: versão, contagens, checagem e as classes por pacote.
class DexSummary {
  DexSummary({
    required this.file,
    required this.version,
    required this.size,
    required this.checksumOk,
    required this.strings,
    required this.types,
    required this.methods,
    required this.fields,
    required this.classNames,
  });

  final String file;
  final String version;
  final int size;
  final bool checksumOk;
  final int strings;
  final int types;
  final int methods;
  final int fields;

  /// Nomes das classes (com.app.MainActivity), em ordem.
  final List<String> classNames;

  int get classes => classNames.length;

  /// Pacotes com mais classes (para ver as bibliotecas usadas).
  List<MapEntry<String, int>> topPackages({int depth = 2, int max = 15}) {
    final m = <String, int>{};
    for (final c in classNames) {
      final parts = c.split('.');
      if (parts.length < 2) continue;
      final k = parts.take(parts.length - 1 < depth ? parts.length - 1 : depth).join('.');
      m[k] = (m[k] ?? 0) + 1;
    }
    final l = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return l.take(max).toList();
  }
}

class DexReader {
  static const maxClasses = 60000;

  static bool isDex(Uint8List d) => d.length >= 0x70 && d[0] == 0x64 && d[1] == 0x65 && d[2] == 0x78 && d[3] == 0x0A;

  static int adler32(Uint8List d, int start) {
    var a = 1, b = 0;
    var i = start;
    while (i < d.length) {
      final end = (i + 3800 < d.length) ? i + 3800 : d.length;
      for (; i < end; i++) {
        a += d[i];
        b += a;
      }
      a %= 65521;
      b %= 65521;
    }
    return (b << 16) | a;
  }

  static String _mutf8(Uint8List d, int p) {
    // pula o tamanho em uleb128
    while (p < d.length && (d[p] & 0x80) != 0) {
      p++;
    }
    p++;
    var e = p;
    while (e < d.length && d[e] != 0) {
      e++;
    }
    return utf8.decode(Uint8List.sublistView(d, p, e), allowMalformed: true);
  }

  static String descriptorToName(String s) {
    if (s.startsWith('L') && s.endsWith(';')) return s.substring(1, s.length - 1).replaceAll('/', '.');
    return s;
  }

  static DexSummary read(String file, Uint8List d) {
    if (!isDex(d)) throw const FormatException('Não é um arquivo DEX.');
    final bd = ByteData.sublistView(d);
    int u32(int o) => bd.getUint32(o, Endian.little);
    final version = String.fromCharCodes(d.sublist(4, 7));
    final stringIdsSize = u32(56), stringIdsOff = u32(60);
    final typeIdsSize = u32(64), typeIdsOff = u32(68);
    final classDefsSize = u32(96), classDefsOff = u32(100);
    final names = <String>[];
    for (var i = 0; i < classDefsSize && i < maxClasses; i++) {
      try {
        final classIdx = u32(classDefsOff + i * 32);
        if (classIdx >= typeIdsSize) continue;
        final strIdx = u32(typeIdsOff + classIdx * 4);
        if (strIdx >= stringIdsSize) continue;
        names.add(descriptorToName(_mutf8(d, u32(stringIdsOff + strIdx * 4))));
      } catch (_) {
        break;
      }
    }
    return DexSummary(
      file: file,
      version: version,
      size: d.length,
      checksumOk: adler32(d, 12) == u32(8),
      strings: stringIdsSize,
      types: typeIdsSize,
      fields: u32(80),
      methods: u32(88),
      classNames: names,
    );
  }

  /// Com o que o app foi feito, pelos pacotes das classes.
  static List<String> madeWith(Iterable<String> classNames) {
    final out = <String>{};
    for (final c in classNames) {
      if (c.startsWith('io.flutter.')) out.add('Flutter');
      if (c.startsWith('androidx.compose.')) out.add('Jetpack Compose');
      if (c.startsWith('kotlin.')) out.add('Kotlin');
      if (c.startsWith('com.facebook.react.')) out.add('React Native');
      if (c.startsWith('com.unity3d.')) out.add('Unity');
      if (c.startsWith('com.google.firebase.')) out.add('Firebase');
      if (c.startsWith('okhttp3.')) out.add('OkHttp');
      if (c.startsWith('com.bumptech.glide.')) out.add('Glide');
      if (c.endsWith('.SketchApplication') || c.endsWith('.SketchwareUtil')) out.add('Sketchware');
      if (c.startsWith('com.criadorappsia.') || c.endsWith('.FirebaseLite')) out.add('Criador de Apps IA');
    }
    return out.toList()..sort();
  }
}

// ---------------------------------------------------------------------------
// Assinaturas (v1 JAR e bloco v2/v3)
// ---------------------------------------------------------------------------

class SignatureReport {
  SignatureReport({
    required this.hasV1,
    required this.v2,
    required this.v3,
    required this.v31,
    required this.checked,
    required this.broken,
    required this.notListed,
    required this.blockIds,
  });

  final bool hasV1;
  final bool v2;
  final bool v3;
  final bool v31;

  /// Arquivos conferidos pelo MANIFEST.MF (resumo bate).
  final int checked;

  /// Arquivos cujo resumo não bate com o MANIFEST.MF (foram mexidos depois da assinatura).
  final List<String> broken;

  /// Arquivos fora de META-INF que não aparecem no MANIFEST.MF.
  final List<String> notListed;

  /// Ids achados no APK Signing Block (hex).
  final List<String> blockIds;

  bool get signed => hasV1 || v2 || v3;
  bool get intact => broken.isEmpty && notListed.isEmpty;

  String get schemes => [if (hasV1) 'v1', if (v2) 'v2', if (v3) 'v3', if (v31) 'v3.1'].join(' + ');
}

class SignatureCheck {
  static bool isSignatureFile(String path) {
    final u = path.toUpperCase();
    if (!u.startsWith('META-INF/') || u.substring(9).contains('/')) return false;
    return u == 'META-INF/MANIFEST.MF' || RegExp(r'\.(SF|RSA|DSA|EC)$').hasMatch(u) || u.startsWith('META-INF/SIG-');
  }

  /// Seções do MANIFEST.MF: nome do arquivo -> (algoritmo, resumo base64).
  static Map<String, (String, String)> parseManifest(String mf) {
    final out = <String, (String, String)>{};
    final lines = <String>[];
    for (final l in mf.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n')) {
      if (l.startsWith(' ') && lines.isNotEmpty) {
        lines[lines.length - 1] += l.substring(1);
      } else {
        lines.add(l);
      }
    }
    String? name;
    for (final l in lines) {
      if (l.trim().isEmpty) {
        name = null;
        continue;
      }
      final i = l.indexOf(':');
      if (i < 0) continue;
      final k = l.substring(0, i).trim();
      final v = l.substring(i + 1).trim();
      if (k == 'Name') {
        name = v;
      } else if (name != null && k.endsWith('-Digest')) {
        final alg = k.substring(0, k.length - 7).toUpperCase();
        final prev = out[name];
        // prefere SHA-256 quando há os dois
        if (prev == null || alg == 'SHA-256') out[name] = (alg, v);
      }
    }
    return out;
  }

  static Digest? _digest(String alg) => switch (alg) {
        'SHA-256' => SHA256Digest(),
        'SHA1' || 'SHA-1' => SHA1Digest(),
        'SHA-384' => SHA384Digest(),
        'SHA-512' => SHA512Digest(),
        _ => null,
      };

  /// Bytes do APK Signing Block (antes do diretório central do ZIP), ou null.
  static Uint8List? signingBlock(Uint8List apk) {
    final bd = ByteData.sublistView(apk);
    // fim do diretório central (EOCD): até 64 KB de comentário no fim
    var eocd = -1;
    for (var i = apk.length - 22; i >= 0 && i >= apk.length - 22 - 65535; i--) {
      if (bd.getUint32(i, Endian.little) == 0x06054b50) {
        eocd = i;
        break;
      }
    }
    if (eocd < 0) return null;
    final cd = bd.getUint32(eocd + 16, Endian.little);
    if (cd < 32 || cd > apk.length) return null;
    if (String.fromCharCodes(apk.sublist(cd - 16, cd)) != 'APK Sig Block 42') return null;
    final size = bd.getUint64(cd - 24, Endian.little);
    final start = cd - size - 8;
    if (start < 0 || size < 24) return null;
    return Uint8List.sublistView(apk, start, cd);
  }

  /// Ids dos blocos no APK Signing Block.
  static List<int> signingBlockIds(Uint8List apk) {
    final ids = <int>[];
    final blk = signingBlock(apk);
    if (blk == null) return ids;
    final bd = ByteData.sublistView(blk);
    final end = blk.length - 24;
    var p = 8;
    while (p + 12 <= end) {
      final len = bd.getUint64(p, Endian.little);
      if (len < 4 || p + 8 + len > end) break;
      ids.add(bd.getUint32(p + 8, Endian.little));
      p += 8 + len;
    }
    return ids;
  }

  static SignatureReport check(Uint8List apk, Map<String, Uint8List Function()> files) {
    final names = files.keys.toList();
    final mfName = names.where((n) => n.toUpperCase() == 'META-INF/MANIFEST.MF').firstOrNull;
    final hasSig = names.any((n) => isSignatureFile(n) && RegExp(r'\.(RSA|DSA|EC)$').hasMatch(n.toUpperCase()));
    var checked = 0;
    final broken = <String>[];
    final notListed = <String>[];
    if (mfName != null && hasSig) {
      final mf = parseManifest(utf8.decode(files[mfName]!(), allowMalformed: true));
      for (final n in names) {
        if (n.endsWith('/') || isSignatureFile(n)) continue;
        final want = mf[n];
        if (want == null) {
          if (notListed.length < 200) notListed.add(n);
          continue;
        }
        final dg = _digest(want.$1);
        if (dg == null) continue;
        final got = base64Encode(dg.process(files[n]!()));
        if (got == want.$2) {
          checked++;
        } else if (broken.length < 200) {
          broken.add(n);
        }
      }
    }
    final ids = signingBlockIds(apk);
    return SignatureReport(
      hasV1: mfName != null && hasSig,
      v2: ids.contains(0x7109871a),
      v3: ids.contains(0xf05368c0),
      v31: ids.contains(0x1b93ad61),
      checked: checked,
      broken: broken,
      notListed: notListed,
      blockIds: [for (final i in ids) '0x${i.toRadixString(16).padLeft(8, '0')}'],
    );
  }
}

// ---------------------------------------------------------------------------
// Edição do APK
// ---------------------------------------------------------------------------

/// O que aconteceu com um arquivo na edição.
enum EditKind { changed, added, deleted }

class _Undo {
  _Undo(this.path, this.hadChange, this.previous, this.label);
  final String path;
  final bool hadChange;
  final Uint8List? previous; // null + hadChange = estava apagado
  final String label;
}

/// Sessão de edição: guarda o APK original e só as mudanças (trocar, criar, apagar), com desfazer.
class ApkEditSession {
  ApkEditSession(this.name, this.original) {
    final z = ZipDecoder().decodeBytes(original);
    for (final f in z.files) {
      if (!f.isFile) continue;
      final n = f.name.replaceAll('\\', '/');
      if (!PackageAnalyzer.safePath(n)) continue;
      _files[n] = f;
    }
  }

  static const maxBytes = 200 * 1024 * 1024;

  final String name;
  final Uint8List original;
  final _files = <String, ArchiveFile>{};
  final _changes = <String, Uint8List?>{}; // null = apagado
  final _undo = <_Undo>[];
  final _cache = <String, Uint8List>{};

  /// Arquivos que ficam no APK novo, em ordem.
  List<String> get paths {
    final s = <String>{..._files.keys, ..._changes.keys}..removeWhere((p) => _changes.containsKey(p) && _changes[p] == null);
    return s.toList()..sort();
  }

  int get changeCount => _changes.length;
  bool get canUndo => _undo.isNotEmpty;
  String? get lastUndoLabel => _undo.isEmpty ? null : _undo.last.label;

  bool exists(String path) => _changes.containsKey(path) ? _changes[path] != null : _files.containsKey(path);
  bool isOriginal(String path) => _files.containsKey(path);

  EditKind? kindOf(String path) {
    if (!_changes.containsKey(path)) return null;
    if (_changes[path] == null) return EditKind.deleted;
    return _files.containsKey(path) ? EditKind.changed : EditKind.added;
  }

  Map<String, EditKind> get changes => {for (final p in _changes.keys) p: kindOf(p)!};

  /// Bytes atuais de um arquivo (com as mudanças).
  Uint8List? read(String path) {
    if (_changes.containsKey(path)) return _changes[path];
    final c = _cache[path];
    if (c != null) return c;
    final f = _files[path];
    if (f == null) return null;
    final b = Uint8List.fromList(f.content as List<int>);
    if (b.length <= 2 * 1024 * 1024) _cache[path] = b;
    return b;
  }

  /// Bytes originais (antes das mudanças).
  Uint8List? readOriginal(String path) {
    final f = _files[path];
    return f == null ? null : Uint8List.fromList(f.content as List<int>);
  }

  int sizeOf(String path) => _changes.containsKey(path) ? (_changes[path]?.length ?? 0) : (_files[path]?.size ?? 0);

  /// Texto do arquivo quando é texto (ou XML compilado traduzido, só para ler).
  String? readText(String path) {
    final b = read(path);
    if (b == null) return null;
    if (AxmlText.isBinary(b)) {
      try {
        return AxmlText.decode(b);
      } catch (_) {
        return null;
      }
    }
    if (!isEditableText(path, b)) return null;
    return utf8.decode(b, allowMalformed: true);
  }

  static const _textExts = {
    'txt', 'json', 'xml', 'html', 'htm', 'css', 'js', 'properties', 'md', 'csv', 'yml', 'yaml', 'ini', 'cfg',
    'java', 'kt', 'smali', 'pro', 'version', 'svg', 'mf', 'sf', 'conf', 'toml', 'gradle',
  };

  /// Pode editar como texto? (XML compilado não: o Android só lê a versão binária.)
  static bool isEditableText(String path, Uint8List data) {
    if (AxmlText.isBinary(data)) return false;
    final ext = pth.extension(path).toLowerCase().replaceFirst('.', '');
    if (!_textExts.contains(ext) && ext.isNotEmpty) return false;
    final head = data.length > 4000 ? Uint8List.sublistView(data, 0, 4000) : data;
    return head.where((b) => b == 0).isEmpty;
  }

  void _record(String path, String label) {
    _undo.add(_Undo(path, _changes.containsKey(path), _changes[path], label));
    if (_undo.length > 200) _undo.removeAt(0);
  }

  static String? cleanPath(String raw) {
    final c = raw.replaceAll('\\', '/').trim().replaceFirst(RegExp(r'^/+'), '');
    final parts = c.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty || parts.any((s) => s == '.' || s == '..' || s.contains(':') || s.contains('\u0000'))) return null;
    return parts.join('/');
  }

  /// Troca (ou cria) um arquivo.
  void put(String path, Uint8List data, {String? label}) {
    final p = cleanPath(path);
    if (p == null) throw FormatException('Caminho inválido: $path');
    if (SignatureCheck.isSignatureFile(p)) throw const FormatException('A assinatura é refeita sozinha ao gerar o APK.');
    _record(p, label ?? (exists(p) ? 'trocar $p' : 'criar $p'));
    final orig = _files[p];
    if (orig != null && _sameAsOriginal(p, data)) {
      _changes.remove(p);
    } else {
      _changes[p] = data;
    }
    _cache.remove(p);
  }

  void putText(String path, String text, {String? label}) => put(path, Uint8List.fromList(utf8.encode(text)), label: label);

  bool _sameAsOriginal(String p, Uint8List data) {
    final o = readOriginal(p);
    if (o == null || o.length != data.length) return false;
    for (var i = 0; i < o.length; i++) {
      if (o[i] != data[i]) return false;
    }
    return true;
  }

  void delete(String path, {String? label}) {
    if (!exists(path)) return;
    _record(path, label ?? 'apagar $path');
    if (_files.containsKey(path)) {
      _changes[path] = null;
    } else {
      _changes.remove(path);
    }
    _cache.remove(path);
  }

  /// Volta o arquivo ao original.
  void revert(String path) {
    if (!_changes.containsKey(path)) return;
    _record(path, 'voltar $path');
    _changes.remove(path);
    _cache.remove(path);
  }

  /// Desfaz a última mudança. Devolve o nome dela.
  String? undo() {
    if (_undo.isEmpty) return null;
    final u = _undo.removeLast();
    if (u.hadChange) {
      _changes[u.path] = u.previous;
    } else {
      _changes.remove(u.path);
    }
    _cache.remove(u.path);
    return u.label;
  }

  /// Arquivos que o Android quer sem compressão.
  static bool keepStored(String path) {
    final l = path.toLowerCase();
    return l == 'resources.arsc' || l.endsWith('.so') || RegExp(r'\.(png|jpg|jpeg|gif|webp|mp3|ogg|wav|mp4)$').hasMatch(l);
  }

  /// APK novo sem assinatura (sem os arquivos de assinatura antigos).
  /// O lado Android realinha (zipalign) e assina com a chave do Criador.
  Uint8List buildUnsigned() {
    final out = Archive();
    for (final p in paths) {
      if (SignatureCheck.isSignatureFile(p)) continue;
      final data = read(p)!;
      final orig = _files[p];
      final stored = orig != null && !_changes.containsKey(p)
          ? orig.compression == CompressionType.none
          : keepStored(p);
      final f = stored ? ArchiveFile.noCompress(p, data.length, data) : ArchiveFile.bytes(p, data);
      out.addFile(f);
    }
    final bytes = ZipEncoder().encodeBytes(out);
    return Uint8List.fromList(bytes);
  }

  /// Só as mudanças (caminho -> bytes novos, ou null = apagado), para montar o APK fora da tela.
  Map<String, Uint8List?> get rawChanges => Map.of(_changes);

  /// Monta o APK sem assinatura a partir do original + mudanças (para rodar num Isolate).
  static Uint8List buildFrom(Uint8List original, Map<String, Uint8List?> changes) {
    final s = ApkEditSession('', original);
    s._changes.addAll(changes);
    return s.buildUnsigned();
  }

  /// Texto curto para a IA: estrutura, manifesto e o arquivo aberto.
  String aiContext({String? openPath, int maxFiles = 150}) {
    final sb = StringBuffer('APK: $name (${paths.length} arquivos)\n\n[Arquivos]\n');
    final ps = paths;
    for (final p in ps.take(maxFiles)) {
      final b = read(p);
      final tag = b != null && isEditableText(p, b) ? 'texto' : (b != null && AxmlText.isBinary(b) ? 'xml compilado' : 'binário');
      sb.writeln('- $p (${sizeOf(p)} bytes, $tag)');
    }
    if (ps.length > maxFiles) sb.writeln('... (+${ps.length - maxFiles} arquivos)');
    final man = readText('AndroidManifest.xml');
    if (man != null) {
      sb
        ..writeln('\n[AndroidManifest.xml, só leitura]')
        ..writeln(man.length > 6000 ? '${man.substring(0, 6000)}\n...' : man);
    }
    if (openPath != null) {
      final t = readText(openPath);
      if (t != null) {
        sb
          ..writeln('\n[Arquivo aberto: $openPath]')
          ..writeln(t.length > 12000 ? '${t.substring(0, 12000)}\n...' : t);
      }
    }
    return sb.toString();
  }
}

// ---------------------------------------------------------------------------
// Plano da IA em passos (aprovar um a um, com antes/depois)
// ---------------------------------------------------------------------------

enum PatchStepAction {
  overwrite('Trocar o texto'),
  create('Criar arquivo'),
  replaceText('Trocar trecho'),
  delete('Apagar arquivo');

  const PatchStepAction(this.label);
  final String label;

  static PatchStepAction? from(String? v) => switch ((v ?? '').toLowerCase().replaceAll(RegExp(r'[\s_-]'), '')) {
        'overwrite' || 'sobrescrever' || 'edit' => PatchStepAction.overwrite,
        'create' || 'criar' || 'add' => PatchStepAction.create,
        'replacetext' || 'replace' || 'trocartrecho' => PatchStepAction.replaceText,
        'delete' || 'apagar' || 'remove' => PatchStepAction.delete,
        _ => null,
      };
}

enum PatchStepStatus { pending, applied, skipped, failed }

class PatchStep {
  PatchStep({required this.action, required this.path, this.content = '', this.find = '', this.reason = ''});

  final PatchStepAction action;
  final String path;
  final String content; // texto novo (overwrite/create) ou o trecho novo (replaceText)
  final String find; // trecho a trocar (replaceText)
  final String reason;
  PatchStepStatus status = PatchStepStatus.pending;
  String error = '';

  /// Texto antes e depois deste passo no estado atual (para mostrar a diferença).
  (String, String)? preview(ApkEditSession s) {
    final before = s.exists(path) ? (s.readText(path) ?? '') : '';
    switch (action) {
      case PatchStepAction.overwrite:
      case PatchStepAction.create:
        return (before, content);
      case PatchStepAction.replaceText:
        if (find.isEmpty || !before.contains(find)) return null;
        return (before, before.replaceFirst(find, content));
      case PatchStepAction.delete:
        return (before, '');
    }
  }

  /// Checagem do texto novo (XML/JSON/chaves do código) antes de aplicar.
  /// Só recusa erro que o arquivo não tinha antes (não trava arquivo que já veio quebrado).
  String? checkText(String text, {String? before}) {
    final errs = SourceCheck.checkFile(path, text).where((i) => i.isError).toList();
    if (errs.isEmpty) return null;
    if (before != null && SourceCheck.checkFile(path, before).any((i) => i.isError)) return null;
    final e = errs.first;
    return 'A checagem recusou: ${e.title}${e.line > 0 ? ' (linha ${e.line})' : ''}${e.detail.isEmpty ? '' : ': ${e.detail}'}';
  }

  /// Aplica na sessão. Devolve o erro (ou null quando deu certo).
  String? apply(ApkEditSession s) {
    final label = 'IA: ${action.label.toLowerCase()} $path';
    final b = s.read(path);
    switch (action) {
      case PatchStepAction.delete:
        if (b == null) return 'O arquivo não existe.';
        s.delete(path, label: label);
      case PatchStepAction.create:
      case PatchStepAction.overwrite:
        if (b != null && !ApkEditSession.isEditableText(path, b)) {
          return AxmlText.isBinary(b)
              ? 'XML compilado não pode ser trocado por texto (o Android não leria).'
              : 'Só arquivos de texto podem ser trocados pela IA.';
        }
        if (action == PatchStepAction.overwrite && b == null) return 'O arquivo não existe (use criar).';
        final bad = checkText(content);
        if (bad != null) return bad;
        s.putText(path, content, label: label);
      case PatchStepAction.replaceText:
        if (b == null) return 'O arquivo não existe.';
        if (!ApkEditSession.isEditableText(path, b)) return 'Só arquivos de texto podem ser editados.';
        final t = utf8.decode(b, allowMalformed: true);
        if (find.isEmpty || !t.contains(find)) return 'O trecho a trocar não foi achado no arquivo.';
        final after = t.replaceFirst(find, content);
        final bad = checkText(after, before: t);
        if (bad != null) return bad;
        s.putText(path, after, label: label);
    }
    return null;
  }
}

class PatchPlan {
  PatchPlan({required this.summary, required this.steps, this.dropped = 0});

  final String summary;
  final List<PatchStep> steps;

  /// Passos da IA que vieram com caminho ou ação inválidos.
  final int dropped;

  static PatchPlan fromJson(Map<String, dynamic> j) {
    final steps = <PatchStep>[];
    var dropped = 0;
    for (final raw in (j['steps'] as List? ?? const []).whereType<Map>()) {
      final action = PatchStepAction.from('${raw['action'] ?? ''}');
      final path = ApkEditSession.cleanPath('${raw['path'] ?? ''}');
      if (action == null || path == null || SignatureCheck.isSignatureFile(path)) {
        dropped++;
        continue;
      }
      steps.add(PatchStep(
        action: action,
        path: path,
        content: '${raw['content'] ?? ''}',
        find: '${raw['find'] ?? ''}',
        reason: '${raw['reason'] ?? ''}',
      ));
      if (steps.length >= 40) break;
    }
    return PatchPlan(summary: '${j['summary'] ?? ''}'.trim(), steps: steps, dropped: dropped);
  }
}

// ---------------------------------------------------------------------------
// Diferença de linhas (antes/depois)
// ---------------------------------------------------------------------------

class DiffLine {
  const DiffLine(this.kind, this.text);

  /// ' ' igual, '-' saiu, '+' entrou, '…' linhas iguais escondidas.
  final String kind;
  final String text;
}

class LineDiff {
  /// Diferença linha a linha (LCS). Para textos grandes, compara só o meio que mudou.
  static List<DiffLine> diff(String before, String after, {int context = 3, int maxLines = 1500}) {
    var a = before.isEmpty ? <String>[] : before.split('\n');
    var b = after.isEmpty ? <String>[] : after.split('\n');
    var pre = 0;
    while (pre < a.length && pre < b.length && a[pre] == b[pre]) {
      pre++;
    }
    var suf = 0;
    while (suf < a.length - pre && suf < b.length - pre && a[a.length - 1 - suf] == b[b.length - 1 - suf]) {
      suf++;
    }
    final ma = a.sublist(pre, a.length - suf);
    final mb = b.sublist(pre, b.length - suf);
    final mid = <DiffLine>[];
    if (ma.length * mb.length > maxLines * maxLines) {
      mid
        ..addAll(ma.map((l) => DiffLine('-', l)))
        ..addAll(mb.map((l) => DiffLine('+', l)));
    } else {
      final n = ma.length, m = mb.length;
      final t = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
      for (var i = n - 1; i >= 0; i--) {
        for (var j = m - 1; j >= 0; j--) {
          t[i][j] = ma[i] == mb[j] ? t[i + 1][j + 1] + 1 : (t[i + 1][j] >= t[i][j + 1] ? t[i + 1][j] : t[i][j + 1]);
        }
      }
      var i = 0, j = 0;
      while (i < n || j < m) {
        if (i < n && j < m && ma[i] == mb[j]) {
          mid.add(DiffLine(' ', ma[i]));
          i++;
          j++;
        } else if (j < m && (i >= n || t[i][j + 1] >= t[i + 1][j])) {
          mid.add(DiffLine('+', mb[j]));
          j++;
        } else {
          mid.add(DiffLine('-', ma[i]));
          i++;
        }
      }
    }
    final all = [
      ...a.take(pre).map((l) => DiffLine(' ', l)),
      ...mid,
      ...a.sublist(a.length - suf).map((l) => DiffLine(' ', l)),
    ];
    // esconde trechos iguais longe das mudanças
    final keep = List<bool>.filled(all.length, false);
    for (var k = 0; k < all.length; k++) {
      if (all[k].kind != ' ') {
        for (var x = k - context; x <= k + context; x++) {
          if (x >= 0 && x < all.length) keep[x] = true;
        }
      }
    }
    final out = <DiffLine>[];
    var hidden = 0;
    for (var k = 0; k < all.length; k++) {
      if (keep[k]) {
        if (hidden > 0) out.add(DiffLine('…', '$hidden linha(s) iguais'));
        hidden = 0;
        out.add(all[k]);
      } else {
        hidden++;
      }
    }
    if (hidden > 0 && out.isNotEmpty) out.add(DiffLine('…', '$hidden linha(s) iguais'));
    return out;
  }

  static (int, int) counts(List<DiffLine> d) =>
      (d.where((l) => l.kind == '+').length, d.where((l) => l.kind == '-').length);
}

// ---------------------------------------------------------------------------
// Visão geral do APK aberto
// ---------------------------------------------------------------------------

class ApkOverview {
  ApkOverview({
    required this.manifest,
    required this.dex,
    required this.signature,
    required this.certificates,
    required this.madeWith,
    required this.nativeAbis,
  });

  final String? manifest;
  final List<DexSummary> dex;
  final SignatureReport signature;
  final List<PackCertificate> certificates;
  final List<String> madeWith;
  final List<String> nativeAbis;

  int get totalClasses => dex.fold(0, (a, d) => a + d.classes);
  int get totalMethods => dex.fold(0, (a, d) => a + d.methods);

  String? attr(String name) => manifest == null ? null : RegExp('$name="([^"]*)"').firstMatch(manifest!)?.group(1);
  String? get packageId => attr('package');
  String? get versionName => attr('android:versionName');
  String? get versionCode => attr('android:versionCode');
  String? get minSdk => attr('android:minSdkVersion');
  String? get targetSdk => attr('android:targetSdkVersion');

  /// Lê tudo do APK (roda fora da tela, num Isolate).
  static ApkOverview read(Uint8List apk) {
    final z = ZipDecoder().decodeBytes(apk);
    final files = <String, ArchiveFile>{
      for (final f in z.files)
        if (f.isFile) f.name.replaceAll('\\', '/'): f,
    };
    Uint8List bytes(ArchiveFile f) => Uint8List.fromList(f.content as List<int>);
    String? manifest;
    final m = files['AndroidManifest.xml'];
    if (m != null) {
      final b = bytes(m);
      try {
        manifest = AxmlText.isBinary(b) ? AxmlText.decode(b) : utf8.decode(b, allowMalformed: true);
      } catch (_) {}
    }
    final dexNames = files.keys.where((n) => RegExp(r'^classes\d*\.dex$').hasMatch(n)).toList()
      ..sort((a, b) => a.length != b.length ? a.length.compareTo(b.length) : a.compareTo(b));
    final dex = <DexSummary>[];
    for (final n in dexNames) {
      try {
        dex.add(DexReader.read(n, bytes(files[n]!)));
      } catch (_) {}
    }
    final certs = <PackCertificate>[];
    for (final e in files.entries) {
      if (SignatureCheck.isSignatureFile(e.key) && RegExp(r'\.(RSA|DSA|EC)$').hasMatch(e.key.toUpperCase())) {
        certs.addAll(PackageAnalyzer.certificates(e.key, bytes(e.value)));
      }
    }
    final sig = SignatureCheck.check(apk, {for (final e in files.entries) e.key: () => bytes(e.value)});
    if (certs.isEmpty) {
      // só v2/v3: o certificado fica dentro do APK Signing Block
      final blk = SignatureCheck.signingBlock(apk);
      if (blk != null) certs.addAll(PackageAnalyzer.certificates('APK Signing Block', blk));
    }
    final abis = {
      for (final n in files.keys)
        if (RegExp(r'^lib/[^/]+/[^/]+\.so$').hasMatch(n)) n.split('/')[1],
    }.toList()
      ..sort();
    return ApkOverview(
      manifest: manifest,
      dex: dex,
      signature: sig,
      certificates: certs,
      madeWith: DexReader.madeWith(dex.expand((d) => d.classNames)),
      nativeAbis: abis,
    );
  }
}
