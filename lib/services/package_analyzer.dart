import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as pth;
import 'package:pointycastle/export.dart';

import '../models/app_project.dart';

/// Que tipo de pacote foi aberto.
enum PackageKind {
  apk('APK / app'),
  android('Projeto Android'),
  sketchware('Backup do Sketchware (.swb)'),
  web('Pacote web'),
  zip('Arquivo ZIP');

  const PackageKind(this.label);
  final String label;
}

/// Grupo de cada arquivo do pacote (para filtrar a lista).
enum PackCategory {
  all('Todos'),
  api('APIs'),
  ui('Visual / cores'),
  code('Código'),
  config('Config'),
  signing('Assinatura'),
  resource('Recursos'),
  binary('Binário');

  const PackCategory(this.label);
  final String label;
}

/// Um arquivo de dentro do pacote.
class PackEntry {
  PackEntry({required this.path, required this.size, required this.category, required this.score});

  final String path;
  final int size;
  final PackCategory category;

  /// Nota de 10 a 100: quanto maior, mais útil como material para um app.
  final int score;

  String get name => pth.basename(path);
  String get ext => pth.extension(path).toLowerCase().replaceFirst('.', '');
  String get folder => path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';
  bool get isImage => PackageAnalyzer.imageExts.contains(ext);
  bool get isText => PackageAnalyzer.textExts.contains(ext);

  /// O que este arquivo vira no projeto do Criador (null = não dá para levar).
  String? get bringAs => PackageAnalyzer.bringKind(this);
}

/// Certificado encontrado em META-INF (o "dono" da assinatura do APK).
class PackCertificate {
  PackCertificate({required this.file, required this.sha256, required this.sha1, this.owner = '', this.validFrom = '', this.validTo = ''});
  final String file;
  final String sha256;
  final String sha1;
  final String owner;
  final String validFrom;
  final String validTo;
}

/// Resultado da análise: só leitura, nada do pacote é executado.
class PackageAnalysis {
  PackageAnalysis({
    required this.name,
    required this.kind,
    required this.entries,
    required this.urls,
    required this.colors,
    required this.permissions,
    required this.packageId,
    required this.certificates,
    required this.score,
    required this.truncated,
  });

  final String name;
  final PackageKind kind;
  final List<PackEntry> entries;
  final List<String> urls;

  /// Cores achadas nos textos (0xAARRGGBB), da mais usada para a menos usada.
  final List<int> colors;
  final List<String> permissions;
  final String? packageId;
  final List<PackCertificate> certificates;

  /// Nota geral do pacote (25 a 99).
  final int score;

  /// true quando o pacote tinha arquivos demais e só uma parte foi lida.
  final bool truncated;

  List<String> get folders => {for (final e in entries) e.folder}.toList()..sort();

  int count(PackCategory c) => c == PackCategory.all ? entries.length : entries.where((e) => e.category == c).length;

  /// Os melhores materiais para levar (imagens boas, fontes, recursos XML, sons, Java).
  /// No APK os XML de res/ estão compilados (binários), então não entram.
  List<PackEntry> best({int minScore = 80}) => entries
      .where((e) => e.bringAs != null && e.score >= minScore && !(kind == PackageKind.apk && e.bringAs == 'xml'))
      .toList();
}

/// Resultado do teste de uma API (GET real).
class ApiProbe {
  ApiProbe({required this.url, required this.ok, this.status, this.ms = 0, this.type = '', this.preview = '', this.error = ''});
  final String url;
  final bool ok;
  final int? status;
  final int ms;
  final String type;
  final String preview;
  final String error;
}

/// Lê um ZIP/APK/.swb e separa o que serve de material para um app:
/// arquivos por grupo e nota, links de API, cores, permissões, pacote e certificado.
/// Análise só estática: nenhum .dex/.jar/.so é executado.
class PackageAnalyzer {
  static const maxBytes = 120 * 1024 * 1024;
  static const maxEntries = 3000;
  static const _maxScan = 64 * 1024;
  static const maxPreview = 128 * 1024;

  static const textExts = {
    'kt', 'java', 'xml', 'json', 'gradle', 'kts', 'properties', 'toml', 'md', 'txt', 'html', 'htm', 'css', 'js', //
    'ts', 'svg', 'yaml', 'yml', 'pro', 'mf', 'sf', 'cfg', 'ini', 'csv', 'py', 'dart',
  };
  static const imageExts = {'png', 'jpg', 'jpeg', 'webp', 'gif'};
  static const _codeExts = {'kt', 'java', 'js', 'ts', 'html', 'htm', 'css', 'py', 'dart'};
  static const _configExts = {'gradle', 'kts', 'properties', 'toml', 'yaml', 'yml', 'pro', 'cfg', 'ini'};
  static const _signExts = {'rsa', 'dsa', 'ec', 'sf', 'mf', 'pem', 'cer', 'crt', 'jks', 'keystore'};
  static const _binExts = {'dex', 'so', 'jar', 'aar', 'class', 'arsc', 'bin', 'oat'};

  static final _url = RegExp(r'''https?://[A-Za-z0-9._\-]+(?::\d+)?(?:/[A-Za-z0-9._\-/{}?=&%+~:@]*)?''');
  static final _hex = RegExp(r'#(?:[0-9A-Fa-f]{8}|[0-9A-Fa-f]{6})\b');
  static final _perm = RegExp(r'android\.permission\.[A-Z0-9_]+');
  static final _pkgText = RegExp(r'''(?:package|applicationId|namespace)\s*[:=]?\s*["']([a-zA-Z][a-zA-Z0-9_]*(?:\.[a-zA-Z0-9_]+)+)["']''');
  static final _pkgName = RegExp(r'^[a-z][a-z0-9_]*(?:\.[a-zA-Z0-9_]+){1,}$');

  /// Hosts que só aparecem em cabeçalhos de XML/licenças, não são APIs do app.
  static const _noiseHosts = {
    'schemas.android.com', 'www.w3.org', 'www.apache.org', 'apache.org', 'xmlpull.org', 'ns.adobe.com', //
    'purl.org', 'www.gnu.org', 'gnu.org', 'opensource.org', 'creativecommons.org', 'json-schema.org',
  };

  static PackageAnalysis analyze(Uint8List bytes, String name) {
    if (bytes.length > maxBytes) {
      throw const FormatException('Pacote grande demais (máximo 120 MB).');
    }
    final Archive z;
    try {
      z = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const FormatException('Não é um ZIP/APK válido.');
    }
    final entries = <PackEntry>[];
    final urls = <String>{};
    final colorCount = <int, int>{};
    final perms = <String>{};
    final pkgs = <String>[];
    final certs = <PackCertificate>[];
    var truncated = false;
    final names = <String>{};

    for (final f in z.files) {
      final path = f.name.replaceAll('\\', '/');
      if (!f.isFile || !safePath(path) || path.split('/').contains('__MACOSX')) continue;
      if (entries.length >= maxEntries) {
        truncated = true;
        break;
      }
      names.add(path.toLowerCase());
      final e = PackEntry(path: path, size: f.size, category: classify(path), score: 0);
      final scored = PackEntry(path: path, size: f.size, category: e.category, score: score(e));
      entries.add(scored);

      final lower = path.toLowerCase();
      if (lower.endsWith('androidmanifest.xml') || (e.isText && f.size <= _maxScan) || _isCert(e.ext)) {
        final data = _bytes(f);
        if (data == null) continue;
        if (_isCert(e.ext)) {
          certs.addAll(certificates(path, data));
          continue;
        }
        final binary = data.isNotEmpty && data[0] == 0x03 && data.length > 1 && data[1] == 0x00;
        if (binary) {
          // AndroidManifest.xml compilado (APK): os textos ficam num "string pool" UTF-16/UTF-8
          final strs = axmlStrings(data);
          perms.addAll(strs.where((s) => _perm.hasMatch(s)));
          final p = guessPackage(strs);
          if (p != null) pkgs.insert(0, p);
          continue;
        }
        final text = utf8.decode(data, allowMalformed: true);
        for (final m in _url.allMatches(text)) {
          final u = m.group(0)!.replaceFirst(RegExp(r'[.,;:)]+$'), '');
          final host = Uri.tryParse(u)?.host ?? '';
          if (host.isEmpty || _noiseHosts.contains(host) || !host.contains('.')) continue;
          urls.add(u);
        }
        for (final m in _hex.allMatches(text)) {
          final c = parseColor(m.group(0)!);
          if (c != null) colorCount[c] = (colorCount[c] ?? 0) + 1;
        }
        perms.addAll(_perm.allMatches(text).map((m) => m.group(0)!));
        for (final m in _pkgText.allMatches(text)) {
          pkgs.add(m.group(1)!);
        }
      }
    }
    if (entries.isEmpty) throw const FormatException('O ZIP não tem arquivos.');
    entries.sort((a, b) => b.score != a.score ? b.score.compareTo(a.score) : a.path.compareTo(b.path));
    final colors = colorCount.keys.toList()..sort((a, b) => colorCount[b]!.compareTo(colorCount[a]!));
    final sortedUrls = urls.toList()..sort();
    return PackageAnalysis(
      name: name,
      kind: kindOf(name, names),
      entries: entries,
      urls: sortedUrls.take(200).toList(),
      colors: colors.take(48).toList(),
      permissions: perms.toList()..sort(),
      packageId: pkgs.firstOrNull,
      certificates: certs,
      score: overall(entries, urls.length, colorCount.length, certs.length),
      truncated: truncated,
    );
  }

  static Uint8List? _bytes(ArchiveFile f) {
    try {
      return f.content;
    } catch (_) {
      return null;
    }
  }

  static bool _isCert(String ext) => const {'rsa', 'dsa', 'ec', 'cer', 'crt', 'pem'}.contains(ext);

  /// Recusa caminhos que tentam sair da pasta (zip slip).
  /// Caminho seguro (sem Zip Slip): nada de segmento "..", caminho absoluto, letra de disco ou caractere nulo.
  /// Nomes como "a..b.png" continuam valendo.
  static bool safePath(String p) {
    if (p.isEmpty || p.contains('\u0000')) return false;
    final s = p.replaceAll('\\', '/');
    if (s.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(s)) return false;
    return !s.split('/').contains('..');
  }

  static PackageKind kindOf(String fileName, Set<String> names) {
    final n = fileName.toLowerCase();
    if (n.endsWith('.swb') || names.contains('data/project') || names.any((x) => x.startsWith('data/files/'))) {
      return PackageKind.sketchware;
    }
    if (n.endsWith('.apk') || names.contains('classes.dex') || names.contains('resources.arsc')) return PackageKind.apk;
    if (names.any((x) => x.endsWith('build.gradle') || x.endsWith('build.gradle.kts') || x.contains('src/main/'))) {
      return PackageKind.android;
    }
    if (names.any((x) => x.endsWith('index.html'))) return PackageKind.web;
    return PackageKind.zip;
  }

  static PackCategory classify(String path) {
    final lower = path.toLowerCase();
    final ext = pth.extension(lower).replaceFirst('.', '');
    if (lower.startsWith('meta-inf/') || _signExts.contains(ext)) return PackCategory.signing;
    if (lower.endsWith('androidmanifest.xml')) return PackCategory.config;
    if (_binExts.contains(ext)) return PackCategory.binary;
    if (RegExp(r'(api|retrofit|service|network|endpoint)').hasMatch(pth.basename(lower)) && (textExts.contains(ext))) {
      return PackCategory.api;
    }
    if (imageExts.contains(ext) || RegExp(r'(color|theme|style|drawable)').hasMatch(lower)) return PackCategory.ui;
    if (_configExts.contains(ext)) return PackCategory.config;
    if (_codeExts.contains(ext)) return PackCategory.code;
    return PackCategory.resource;
  }

  static int score(PackEntry e) {
    final lower = e.path.toLowerCase();
    var s = switch (e.category) {
      PackCategory.api => 90,
      PackCategory.ui => 84,
      PackCategory.code => 82,
      PackCategory.config => 78,
      PackCategory.signing => 76,
      PackCategory.resource => 62,
      PackCategory.binary => 28,
      PackCategory.all => 50,
    };
    if (lower.endsWith('androidmanifest.xml')) s = 96;
    if (lower.contains('color') || lower.contains('theme')) s = s < 92 ? 92 : s;
    if (lower.contains('apiservice') || lower.contains('apiclient')) s = s < 95 ? 95 : s;
    if (e.isImage && e.size >= 1024 && e.size <= 2 * 1024 * 1024) s = s < 86 ? 86 : s;
    if (const {'ttf', 'otf'}.contains(e.ext)) s = s < 85 ? 85 : s;
    if (e.isText && e.size >= 120 && e.size <= 40000) s += 3;
    // ícones do próprio Android/AndroidX dentro de APKs (abc_, mtrl_, notification_…) servem pouco
    if (RegExp(r'(^|/)(abc_|mtrl_|m3_|design_|notification_|btn_checkbox_|common_google)').hasMatch(lower)) s -= 30;
    return s.clamp(10, 100);
  }

  static int overall(List<PackEntry> entries, int apis, int colors, int certs) {
    if (entries.isEmpty) return 0;
    final avg = entries.fold<int>(0, (a, e) => a + e.score) ~/ entries.length;
    final bonus = (apis > 6 ? 6 : apis) * 2 + (colors > 6 ? 6 : colors) + (certs > 0 ? 6 : 0);
    return (avg + bonus).clamp(25, 99);
  }

  /// "#RRGGBB" ou "#AARRGGBB" -> 0xAARRGGBB.
  static int? parseColor(String hex) {
    final h = hex.replaceFirst('#', '');
    final v = int.tryParse(h, radix: 16);
    if (v == null) return null;
    if (h.length == 6) return 0xFF000000 | v;
    if (h.length == 8) return v;
    return null;
  }

  static String colorHex(int c) => '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  /// Textos do string pool de um XML binário do Android (AXML).
  static List<String> axmlStrings(Uint8List d) {
    final out = <String>[];
    if (d.length < 36) return out;
    final bd = ByteData.sublistView(d);
    // cabeçalho do arquivo (8 bytes) e logo depois o chunk do string pool (tipo 0x0001)
    var off = 8;
    if (bd.getUint16(off, Endian.little) != 0x0001) return out;
    final count = bd.getUint32(off + 8, Endian.little);
    final flags = bd.getUint32(off + 16, Endian.little);
    final strStart = bd.getUint32(off + 20, Endian.little);
    final utf8Pool = flags & 0x100 != 0;
    final offsets = off + 28;
    final base = off + strStart;
    for (var i = 0; i < count && i < 5000; i++) {
      final o = offsets + i * 4;
      if (o + 4 > d.length) break;
      var p = base + bd.getUint32(o, Endian.little);
      try {
        if (utf8Pool) {
          p += (d[p] & 0x80) != 0 ? 2 : 1; // tamanho em caracteres
          var n = d[p];
          if ((n & 0x80) != 0) {
            n = ((n & 0x7F) << 8) | d[p + 1];
            p += 2;
          } else {
            p += 1;
          }
          out.add(utf8.decode(d.sublist(p, p + n), allowMalformed: true));
        } else {
          var n = bd.getUint16(p, Endian.little);
          if ((n & 0x8000) != 0) {
            n = ((n & 0x7FFF) << 16) | bd.getUint16(p + 2, Endian.little);
            p += 4;
          } else {
            p += 2;
          }
          final units = <int>[for (var k = 0; k < n; k++) bd.getUint16(p + k * 2, Endian.little)];
          out.add(String.fromCharCodes(units));
        }
      } catch (_) {
        break;
      }
    }
    return out;
  }

  /// Nome do pacote no meio dos textos do manifesto: o que serve de começo para mais outros nomes
  /// (ex.: com.app.x é o começo de com.app.x.fileprovider).
  static String? guessPackage(List<String> strs) {
    final c = strs
        .where((s) => _pkgName.hasMatch(s) && !RegExp(r'^(android|androidx|com\.google|kotlin|kotlinx)\.').hasMatch(s))
        .where((s) => !s.contains('permission') && !RegExp(r'\.[A-Z][A-Za-z0-9_]*$').hasMatch(s))
        .toSet()
        .toList();
    if (c.isEmpty) return null;
    int prefixes(String s) => c.where((x) => x != s && x.startsWith('$s.')).length;
    c.sort((a, b) {
      final d = prefixes(b).compareTo(prefixes(a));
      return d != 0 ? d : a.length.compareTo(b.length);
    });
    return c.first;
  }

  // ---------------- certificado (PKCS#7 / X.509 em DER) ----------------

  /// Certificados X.509 de um arquivo de assinatura (CERT.RSA, .pem, .cer…).
  static List<PackCertificate> certificates(String file, Uint8List data) {
    var der = data;
    final txt = utf8.decode(data.take(64).toList(), allowMalformed: true);
    if (txt.contains('-----BEGIN')) {
      final s = utf8.decode(data, allowMalformed: true);
      final m = RegExp(r'-----BEGIN [A-Z0-9 ]+-----([\s\S]*?)-----END').firstMatch(s);
      if (m == null) return const [];
      try {
        der = base64Decode(m.group(1)!.replaceAll(RegExp(r'\s'), ''));
      } catch (_) {
        return const [];
      }
    }
    final out = <PackCertificate>[];
    for (final cert in _findX509(der)) {
      out.add(PackCertificate(
        file: file,
        sha256: _digest(SHA256Digest(), cert),
        sha1: _digest(SHA1Digest(), cert),
        owner: _owner(cert),
        validFrom: _times(cert).elementAtOrNull(0) ?? '',
        validTo: _times(cert).elementAtOrNull(1) ?? '',
      ));
      if (out.length >= 4) break;
    }
    return out;
  }

  /// (tamanho do conteúdo, tamanho do cabeçalho) de um item DER em [o].
  static (int, int)? _len(Uint8List d, int o) {
    if (o + 2 > d.length) return null;
    final b = d[o + 1];
    if (b < 0x80) return (b, 2);
    final n = b & 0x7F;
    if (n == 0 || n > 3 || o + 2 + n > d.length) return null;
    var l = 0;
    for (var i = 0; i < n; i++) {
      l = (l << 8) | d[o + 2 + i];
    }
    return (l, 2 + n);
  }

  /// Procura SEQUENCE { SEQUENCE { [0] { INTEGER versão } ... } } = um certificado X.509 v3.
  static List<Uint8List> _findX509(Uint8List d) {
    final out = <Uint8List>[];
    var i = 0;
    while (i < d.length - 12) {
      if (d[i] == 0x30) {
        final outer = _len(d, i);
        if (outer != null) {
          final inner = i + outer.$2;
          if (inner < d.length && d[inner] == 0x30) {
            final tbs = _len(d, inner);
            if (tbs != null) {
              final v = inner + tbs.$2;
              if (v + 4 < d.length && d[v] == 0xA0 && d[v + 2] == 0x02 && d[v + 3] == 0x01) {
                final end = i + outer.$2 + outer.$1;
                if (end <= d.length) {
                  out.add(Uint8List.sublistView(d, i, end));
                  i = end;
                  continue;
                }
              }
            }
          }
        }
      }
      i++;
    }
    return out;
  }

  static String _digest(Digest dg, Uint8List b) =>
      dg.process(b).map((x) => x.toRadixString(16).padLeft(2, '0').toUpperCase()).join(':');

  /// "CN, O" do dono (o último CN/O do certificado é o do "subject").
  static String _owner(Uint8List c) {
    String? last(int oid) {
      String? v;
      for (var i = 0; i < c.length - 7; i++) {
        if (c[i] == 0x06 && c[i + 1] == 0x03 && c[i + 2] == 0x55 && c[i + 3] == 0x04 && c[i + 4] == oid) {
          final t = i + 5;
          final l = _len(c, t);
          if (l == null || t + l.$2 + l.$1 > c.length) continue;
          v = utf8.decode(c.sublist(t + l.$2, t + l.$2 + l.$1), allowMalformed: true);
        }
      }
      return v;
    }

    return [last(0x03), last(0x0A)].whereType<String>().where((s) => s.trim().isNotEmpty).join(', ');
  }

  /// Datas de validade (UTCTime/GeneralizedTime), no formato dd/mm/aaaa.
  static List<String> _times(Uint8List c) {
    final out = <String>[];
    for (var i = 0; i < c.length - 15 && out.length < 2; i++) {
      final tag = c[i];
      final n = c[i + 1];
      if ((tag == 0x17 && n == 13) || (tag == 0x18 && n == 15)) {
        final s = String.fromCharCodes(c.sublist(i + 2, i + 2 + n));
        if (!RegExp(r'^\d{12,14}Z$').hasMatch(s)) continue;
        final y = tag == 0x17 ? (int.parse(s.substring(0, 2)) >= 50 ? '19' : '20') + s.substring(0, 2) : s.substring(0, 4);
        final r = tag == 0x17 ? s.substring(2) : s.substring(4);
        out.add('${r.substring(2, 4)}/${r.substring(0, 2)}/$y');
        i += n + 1;
      }
    }
    return out;
  }

  // ---------------- levar para o projeto ----------------

  static String resName(String file) =>
      pth.basenameWithoutExtension(file).toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_').replaceAll(RegExp(r'_+'), '_').replaceAll(RegExp(r'^_|_$'), '');

  /// image | font | sound | xml | java | asset, ou null quando não dá para levar.
  static String? bringKind(PackEntry e) {
    final lower = e.path.toLowerCase();
    if (e.category == PackCategory.signing || e.category == PackCategory.binary) return null;
    if (const {'png', 'jpg', 'jpeg', 'webp'}.contains(e.ext) && !lower.contains('/mipmap')) {
      return e.size <= 3 * 1024 * 1024 ? 'image' : null;
    }
    if (const {'ttf', 'otf'}.contains(e.ext)) return 'font';
    if (const {'mp3', 'ogg', 'wav'}.contains(e.ext)) return e.size <= 8 * 1024 * 1024 ? 'sound' : null;
    if (e.ext == 'xml' && RegExp(r'(?:^|/)res/[a-z]+(?:-[a-z0-9]+)*/[^/]+\.xml$').hasMatch(lower)) return 'xml';
    if (e.ext == 'java' && AppProject.validJavaFile.hasMatch(e.name)) return 'java';
    if (lower.contains('assets/') && e.size <= 3 * 1024 * 1024 && e.ext != 'dex') return 'asset';
    return null;
  }

  /// Bytes de um arquivo do pacote (para prévia e para levar).
  static Uint8List? read(Uint8List zip, String path) {
    try {
      final z = ZipDecoder().decodeBytes(zip);
      final f = z.files.where((x) => x.name.replaceAll('\\', '/') == path).firstOrNull;
      return f == null ? null : _bytes(f);
    } catch (_) {
      return null;
    }
  }

  /// Texto para a prévia (só arquivos de texto, até 128 KB). null = binário.
  static String? previewText(Uint8List data) {
    if (data.isNotEmpty && data[0] == 0x03 && data.length > 1 && data[1] == 0x00) {
      final s = axmlStrings(data);
      return s.isEmpty ? null : '(XML compilado do APK, só os textos)\n\n${s.join('\n')}';
    }
    final cut = data.length > maxPreview ? Uint8List.sublistView(data, 0, maxPreview) : data;
    if (cut.take(4000).where((b) => b == 0).length > 2) return null;
    return utf8.decode(cut, allowMalformed: true);
  }

  /// Leva os arquivos escolhidos para o projeto (imagens, fontes, sons, recursos XML, Java, assets).
  /// Não troca nada que já existe com o mesmo nome. Devolve o que entrou.
  static List<String> bring(AppProject p, Uint8List zip, Iterable<PackEntry> chosen) {
    final out = <String>[];
    final Archive z;
    try {
      z = ZipDecoder().decodeBytes(zip);
    } catch (_) {
      return out;
    }
    final byPath = {for (final f in z.files) f.name.replaceAll('\\', '/'): f};
    for (final e in chosen) {
      final kind = e.bringAs;
      final f = byPath[e.path];
      if (kind == null || f == null) continue;
      final data = _bytes(f);
      if (data == null || data.isEmpty) continue;
      final name = resName(e.name);
      switch (kind) {
        case 'image':
          if (!AppProject.validImage.hasMatch(name) || p.images.containsKey(name)) continue;
          p.images[name] = base64Encode(data);
          out.add('imagem $name');
        case 'font':
          if (!AppProject.validFont.hasMatch(name) || p.fonts.containsKey(name)) continue;
          p.fonts[name] = base64Encode(data);
          out.add('fonte $name');
        case 'sound':
          if (!AppProject.validImage.hasMatch(name) || p.sounds.containsKey(name)) continue;
          p.sounds[name] = base64Encode(data);
          out.add('som $name');
        case 'xml':
          if (data[0] != 0x3C && !(data.length > 3 && utf8.decode(data.take(64).toList(), allowMalformed: true).trimLeft().startsWith('<'))) {
            continue; // XML compilado do APK não volta a ser texto
          }
          final m = RegExp(r'res/([a-z]+(?:-[a-z0-9]+)*)/[^/]+\.xml$').firstMatch(e.path.toLowerCase());
          final key = '${m?.group(1)}/$name.xml';
          if (!AppProject.validResFile.hasMatch(key) || p.resFiles.containsKey(key)) continue;
          p.resFiles[key] = utf8.decode(data, allowMalformed: true);
          out.add('recurso $key');
        case 'java':
          if (p.javaFiles.containsKey(e.name)) continue;
          p.javaFiles[e.name] = utf8.decode(data, allowMalformed: true);
          out.add('Java ${e.name}');
        case 'asset':
          final i = e.path.toLowerCase().indexOf('assets/');
          final key = e.path.substring(i + 7);
          if (!AppProject.validAsset.hasMatch(key) || p.assets.containsKey(key)) continue;
          p.assets[key] = base64Encode(data);
          out.add('asset $key');
      }
    }
    return out;
  }

  /// Permissões do pacote que o projeto ainda não tem (e que são válidas).
  static List<String> bringPermissions(AppProject p, Iterable<String> perms) {
    final out = <String>[];
    for (final x in perms) {
      if (AppProject.validPermission.hasMatch(x) && !p.permissions.contains(x)) {
        p.permissions.add(x);
        out.add(x);
      }
    }
    return out;
  }

  // ---------------- testar API ----------------

  /// Faz um GET de verdade e mede o tempo. Só http/https.
  static Future<ApiProbe> probe(String url, {http.Client? client, Duration timeout = const Duration(seconds: 15)}) async {
    final u = Uri.tryParse(url.trim());
    if (u == null || !(u.scheme == 'https' || u.scheme == 'http') || u.host.isEmpty) {
      return ApiProbe(url: url, ok: false, error: 'Use um link http:// ou https:// válido.');
    }
    final c = client ?? http.Client();
    final sw = Stopwatch()..start();
    try {
      final r = await c.get(u, headers: {'User-Agent': 'CriadorDeAppsIA', 'Accept': 'application/json, */*'}).timeout(timeout);
      sw.stop();
      final body = r.body;
      return ApiProbe(
        url: url,
        ok: r.statusCode >= 200 && r.statusCode < 400,
        status: r.statusCode,
        ms: sw.elapsedMilliseconds,
        type: (r.headers['content-type'] ?? '').split(';').first,
        preview: body.length > 600 ? '${body.substring(0, 600)}…' : body,
      );
    } catch (e) {
      sw.stop();
      return ApiProbe(url: url, ok: false, ms: sw.elapsedMilliseconds, error: 'Sem resposta: ${e.runtimeType}');
    } finally {
      if (client == null) c.close();
    }
  }
}
