import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as pth;
import 'package:pointycastle/export.dart';

import 'package_analyzer.dart';

// "Dividir e juntar": corta um APK, ZIP, .swb ou backup grande em partes de até N MB
// (para mandar no WhatsApp, Telegram, Drive ou anexar na IA) e junta as partes de volta.
// Ideia vinda do DEX Splitter; reescrita aqui com o archive e o PackageAnalyzer do Criador.

/// Como dividir.
enum SplitMode {
  /// Pedaços de bytes .001, .002… (qualquer arquivo; junta de volta byte a byte).
  raw('Pedaços .001, .002…'),

  /// ZIPs menores que abrem sozinhos (só para ZIP/APK/.swb); dá para escolher os grupos.
  zip('ZIPs menores que abrem sozinhos');

  const SplitMode(this.label);
  final String label;
}

/// Uma parte gerada (ou lida para juntar).
class SplitPart {
  SplitPart({required this.name, required this.size, required this.sha256, this.entries = 0, this.file, this.bytes});
  final String name;
  final int size;
  final String sha256;

  /// Quantos arquivos dentro (só no modo ZIP).
  final int entries;
  final File? file;
  final Uint8List? bytes;
}

/// Resultado de dividir.
class SplitResult {
  SplitResult({required this.parts, required this.manifest, this.bigFilesSplit = 0, this.skipped = 0});
  final List<SplitPart> parts;

  /// Texto do "manifest_partes.txt" (partes, tamanhos e SHA-256).
  final String manifest;

  /// Arquivos maiores que o limite que viraram nome.part001, nome.part002… dentro dos ZIPs.
  final int bigFilesSplit;

  /// Arquivos de dentro do ZIP que foram ignorados por terem caminho perigoso (../, /, C:).
  final int skipped;
}

/// Resultado de juntar.
class JoinResult {
  JoinResult({required this.name, required this.size, required this.sha256, required this.order, this.warnings = const [], this.file, this.bytes});
  final String name;
  final int size;
  final String sha256;

  /// Nomes das partes na ordem em que foram juntadas.
  final List<String> order;
  final List<String> warnings;
  final File? file;
  final Uint8List? bytes;
}

class PackageSplitter {
  static const mb = 1024 * 1024;
  static const presetsMb = [8, 16, 25, 30, 50, 100];
  static const defaultMb = 30;

  /// Folga por parte ZIP para o diretório central e os cabeçalhos.
  static const _zipOverhead = 64 * 1024;
  static const _buf = 256 * 1024;

  /// Nível de compressão dos ZIPs (o mesmo na conta do tamanho e na hora de gravar).
  static const _level = 6;

  // ----------------------------------------------------------------- caminhos

  /// Caminho de dentro do ZIP limpo e seguro, ou null se for perigoso (Zip Slip):
  /// "..", caminho absoluto, letra de disco do Windows, barra invertida para fora ou caractere nulo.
  static String? safeZipPath(String raw) {
    if (raw.trim().isEmpty || raw.contains('\u0000')) return null;
    final s = raw.replaceAll('\\', '/');
    if (s.startsWith('/')) return null;
    if (RegExp(r'^[A-Za-z]:').hasMatch(s)) return null;
    final out = <String>[];
    for (final seg in s.split('/')) {
      if (seg.isEmpty || seg == '.') continue;
      if (seg == '..') return null;
      out.add(seg);
    }
    if (out.isEmpty) return null;
    final j = out.join('/');
    return s.endsWith('/') ? '$j/' : j;
  }

  /// Nome base sem extensão e sem caracteres estranhos (para nomear as partes).
  static String baseName(String fileName) {
    final n = pth.basenameWithoutExtension(fileName).replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    return n.isEmpty ? 'arquivo' : n;
  }

  /// Quantas partes vão sair.
  static int estimateParts(int totalBytes, int partBytes) => totalBytes <= 0 || partBytes <= 0 ? 0 : (totalBytes + partBytes - 1) ~/ partBytes;

  // -------------------------------------------------------------------- hash

  static String sha256(Uint8List b) {
    final d = SHA256Digest()..update(b, 0, b.length);
    return _hex(_done(d));
  }

  static Uint8List _done(Digest d) {
    final out = Uint8List(d.digestSize);
    d.doFinal(out, 0);
    return out;
  }

  static String _hex(Uint8List b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

  // ------------------------------------------------------- dividir em pedaços

  /// Divide bytes em pedaços nome.ext.001, .002… de até [partBytes].
  static SplitResult splitRawBytes(Uint8List data, String fileName, int partBytes) {
    if (partBytes <= 0) throw ArgumentError('Tamanho da parte inválido.');
    final parts = <SplitPart>[];
    for (var i = 0, n = 1; i < data.length || (data.isEmpty && n == 1); i += partBytes, n++) {
      final chunk = Uint8List.fromList(data.sublist(i, (i + partBytes).clamp(0, data.length)));
      parts.add(SplitPart(name: rawPartName(fileName, n), size: chunk.length, sha256: sha256(chunk), bytes: chunk));
      if (data.isEmpty) break;
    }
    return SplitResult(parts: parts, manifest: manifest(fileName, SplitMode.raw, partBytes, parts, fullSha256: sha256(data)));
  }

  /// O mesmo que [splitRawBytes], lendo e gravando aos poucos (para APKs grandes sem encher a memória).
  static Future<SplitResult> splitRawFile(File src, Directory outDir, int partBytes, {void Function(int done, int total)? onProgress}) async {
    if (partBytes <= 0) throw ArgumentError('Tamanho da parte inválido.');
    await outDir.create(recursive: true);
    final name = pth.basename(src.path);
    final total = await src.length();
    final full = SHA256Digest();
    final parts = <SplitPart>[];
    final raf = await src.open();
    try {
      var done = 0, n = 1;
      do {
        final out = File(pth.join(outDir.path, rawPartName(name, n)));
        final sink = out.openWrite();
        final d = SHA256Digest();
        var written = 0;
        while (written < partBytes && done < total) {
          final want = (partBytes - written).clamp(0, _buf);
          final chunk = await raf.read(want);
          if (chunk.isEmpty) break;
          d.update(chunk, 0, chunk.length);
          full.update(chunk, 0, chunk.length);
          sink.add(chunk);
          written += chunk.length;
          done += chunk.length;
          onProgress?.call(done, total);
        }
        await sink.close();
        parts.add(SplitPart(name: pth.basename(out.path), size: written, sha256: _hex(_done(d)), file: out));
        n++;
      } while (done < total);
    } finally {
      await raf.close();
    }
    final text = manifest(name, SplitMode.raw, partBytes, parts, fullSha256: _hex(_done(full)));
    return SplitResult(parts: parts, manifest: text);
  }

  static String rawPartName(String fileName, int n) => '${pth.basename(fileName)}.${n.toString().padLeft(3, '0')}';

  // ------------------------------------------------------- dividir em ZIPs

  /// Divide um ZIP/APK/.swb em ZIPs menores (cada um abre sozinho), cada um com até [partBytes].
  /// [only] limita aos grupos do "Analisar pacote" (null = tudo). Arquivo maior que a parte
  /// vira nome.part001, nome.part002… e [joinZipParts] remonta.
  static SplitResult splitZip(Uint8List zip, String fileName, int partBytes, {Set<PackCategory>? only}) {
    final budget = partBytes - _zipOverhead;
    if (budget < 64 * 1024) throw ArgumentError('Parte pequena demais para ZIP (mínimo 1 MB).');
    final Archive arc;
    try {
      arc = ZipDecoder().decodeBytes(zip);
    } catch (_) {
      throw const FormatException('Este arquivo não é um ZIP, APK ou .swb. Use "Pedaços .001".');
    }
    final base = baseName(fileName);
    var skipped = 0, big = 0;
    // cada item com o custo real (tamanho comprimido + cabeçalhos), para encher bem cada parte
    final items = <({String path, Uint8List data, int cost})>[];
    for (final f in arc.files) {
      if (!f.isFile) continue;
      final path = safeZipPath(f.name);
      if (path == null) {
        skipped++;
        continue;
      }
      if (only != null && !only.contains(PackageAnalyzer.classify(path))) continue;
      final data = f.readBytes();
      if (data == null) continue;
      final cost = zipCost(path, data);
      if (cost <= budget) {
        items.add((path: path, data: data, cost: cost));
        continue;
      }
      // maior que a parte: corta em pedaços que, comprimidos, cabem numa parte
      big++;
      var len = (budget * 0.9 * data.length / cost).floor().clamp(1, budget * 1000);
      while (true) {
        final pieces = <({String path, Uint8List data, int cost})>[];
        var ok = true;
        for (var i = 0, n = 1; i < data.length; i += len, n++) {
          final piece = Uint8List.sublistView(data, i, (i + len).clamp(0, data.length));
          final name = '$path.part${n.toString().padLeft(3, '0')}';
          final c = zipCost(name, piece);
          if (c > budget) {
            ok = false;
            break;
          }
          pieces.add((path: name, data: piece, cost: c));
        }
        if (ok) {
          items.addAll(pieces);
          break;
        }
        len = len ~/ 2;
      }
    }
    // "primeiro que couber", do maior para o menor: menos partes e nenhuma passa do limite
    items.sort((a, b) => b.cost.compareTo(a.cost));
    final bins = <({List<({String path, Uint8List data, int cost})> files, List<int> used})>[];
    for (final it in items) {
      final b = bins.where((b) => b.used[0] + it.cost <= budget).firstOrNull;
      if (b != null) {
        b.files.add(it);
        b.used[0] += it.cost;
      } else {
        bins.add((files: [it], used: [it.cost]));
      }
    }
    final parts = <SplitPart>[];
    // monta cada parte; se mesmo assim passar do limite (compressão diferente), divide ao meio
    final queue = [for (final b in bins) b.files];
    while (queue.isNotEmpty) {
      final files = queue.removeAt(0)..sort((x, y) => x.path.compareTo(y.path));
      final arcOut = Archive();
      for (final it in files) {
        arcOut.addFile(ArchiveFile.bytes(it.path, it.data));
      }
      final bytes = Uint8List.fromList(ZipEncoder().encode(arcOut, level: _level));
      if (bytes.length > partBytes && files.length > 1) {
        final half = files.length ~/ 2;
        queue.insertAll(0, [files.sublist(0, half), files.sublist(half)]);
        continue;
      }
      final name = '${base}_parte_${(parts.length + 1).toString().padLeft(2, '0')}.zip';
      parts.add(SplitPart(name: name, size: bytes.length, sha256: sha256(bytes), entries: files.length, bytes: bytes));
    }
    if (parts.isEmpty) throw const FormatException('Este pacote não tem arquivos dos grupos escolhidos.');
    final text = manifest(fileName, SplitMode.zip, partBytes, parts, fullSha256: sha256(zip), only: only, bigFilesSplit: big);
    return SplitResult(parts: parts, manifest: text, bigFilesSplit: big, skipped: skipped);
  }

  /// Quanto um arquivo ocupa dentro do ZIP (comprimido como o ZipEncoder faz, com folga para os cabeçalhos).
  static int zipCost(String path, Uint8List data) {
    final name = utf8.encode(path).length;
    final packed = data.isEmpty ? 0 : const ZLibEncoder().encodeBytes(data, level: _level).length - 6;
    final stored = packed < data.length ? packed : data.length;
    return stored + stored ~/ 200 + 2 * name + 128;
  }

  // ------------------------------------------------------------------ juntar

  /// Ordena nomes de partes pelo último número (parte_2 antes de parte_10; .009 antes de .010).
  static List<String> naturalOrder(Iterable<String> names) {
    final re = RegExp(r'(\d+)(?!.*\d)');
    final l = names.toList();
    l.sort((a, b) {
      final na = re.firstMatch(a), nb = re.firstMatch(b);
      if (na != null && nb != null) {
        final pa = a.substring(0, na.start).toLowerCase(), pb = b.substring(0, nb.start).toLowerCase();
        if (pa == pb) return int.parse(na.group(1)!).compareTo(int.parse(nb.group(1)!));
      }
      return a.toLowerCase().compareTo(b.toLowerCase());
    });
    return l;
  }

  /// Nome do arquivo final a partir da primeira parte (app.apk.001 → app.apk; x_parte_01.zip → x.zip).
  static String joinedName(String firstPart) {
    final raw = RegExp(r'^(.+)\.\d{3,}$').firstMatch(firstPart);
    if (raw != null) return raw.group(1)!;
    final z = RegExp(r'^(.+)_parte_\d+\.zip$', caseSensitive: false).firstMatch(firstPart);
    if (z != null) return '${z.group(1)}.zip';
    return 'juntado_$firstPart';
  }

  /// Diz se as partes parecem ZIPs feitos pelo modo ZIP (todas começam com PK).
  static bool looksLikeZipParts(List<Uint8List> heads) =>
      heads.isNotEmpty && heads.every((h) => h.length >= 4 && h[0] == 0x50 && h[1] == 0x4B && h[2] == 0x03 && h[3] == 0x04);

  /// Avisos sobre a numeração (parte faltando ou repetida).
  static List<String> checkNumbers(List<String> ordered) {
    final re = RegExp(r'(\d+)(?!.*\d)');
    final nums = ordered.map((n) => int.tryParse(re.firstMatch(n)?.group(1) ?? '')).toList();
    if (nums.any((n) => n == null)) return const [];
    final w = <String>[];
    final seen = <int>{};
    for (final n in nums) {
      if (!seen.add(n!)) w.add('A parte $n aparece duas vezes.');
    }
    final first = nums.first!;
    if (first != 1 && first != 0) w.add('Começa na parte $first: faltam as anteriores.');
    for (var i = 1; i < nums.length; i++) {
      if (nums[i]! - nums[i - 1]! > 1) w.add('Falta a parte ${nums[i - 1]! + 1}.');
    }
    return w;
  }

  /// Junta pedaços .001, .002… (em memória).
  static JoinResult joinRawBytes(Map<String, Uint8List> parts) {
    if (parts.isEmpty) throw ArgumentError('Nenhuma parte.');
    final order = naturalOrder(parts.keys);
    final b = BytesBuilder(copy: false);
    for (final n in order) {
      b.add(parts[n]!);
    }
    final out = b.takeBytes();
    return JoinResult(name: joinedName(order.first), size: out.length, sha256: sha256(out), order: order, warnings: checkNumbers(order), bytes: out);
  }

  /// Junta pedaços .001, .002… lendo e gravando aos poucos.
  static Future<JoinResult> joinRawFiles(List<File> parts, Directory outDir, {void Function(int done, int total)? onProgress}) async {
    if (parts.isEmpty) throw ArgumentError('Nenhuma parte.');
    final byName = {for (final f in parts) pth.basename(f.path): f};
    final order = naturalOrder(byName.keys);
    await outDir.create(recursive: true);
    final out = File(pth.join(outDir.path, joinedName(order.first)));
    final sink = out.openWrite();
    final d = SHA256Digest();
    var total = 0, done = 0;
    for (final f in byName.values) {
      total += await f.length();
    }
    try {
      for (final n in order) {
        await for (final chunk in byName[n]!.openRead()) {
          final c = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
          d.update(c, 0, c.length);
          sink.add(c);
          done += c.length;
          onProgress?.call(done, total);
        }
      }
    } finally {
      await sink.close();
    }
    return JoinResult(name: pth.basename(out.path), size: done, sha256: _hex(_done(d)), order: order, warnings: checkNumbers(order), file: out);
  }

  /// Junta ZIPs feitos pelo modo ZIP num ZIP só, remontando os arquivos .part001, .part002….
  static JoinResult joinZipParts(Map<String, Uint8List> parts) {
    if (parts.isEmpty) throw ArgumentError('Nenhuma parte.');
    final order = naturalOrder(parts.keys);
    final files = <String, Uint8List>{};
    final pieces = <String, Map<int, Uint8List>>{};
    final warnings = <String>[...checkNumbers(order)];
    final pieceRe = RegExp(r'^(.+)\.part(\d{3,})$');
    for (final n in order) {
      final Archive arc;
      try {
        arc = ZipDecoder().decodeBytes(parts[n]!);
      } catch (_) {
        throw FormatException('"$n" não é um ZIP. Use "Pedaços .001" para juntar.');
      }
      for (final f in arc.files) {
        if (!f.isFile) continue;
        final path = safeZipPath(f.name);
        final data = f.readBytes();
        if (path == null || data == null) continue;
        final m = pieceRe.firstMatch(path);
        if (m != null) {
          (pieces[m.group(1)!] ??= {})[int.parse(m.group(2)!)] = data;
        } else {
          files[path] = data;
        }
      }
    }
    pieces.forEach((path, map) {
      final ks = map.keys.toList()..sort();
      for (var i = 0; i < ks.length; i++) {
        if (ks[i] != i + 1) {
          warnings.add('$path: falta o pedaço ${i + 1}.');
          break;
        }
      }
      final b = BytesBuilder(copy: false);
      for (final k in ks) {
        b.add(map[k]!);
      }
      files[path] = b.takeBytes();
    });
    final arc = Archive();
    for (final e in files.entries) {
      arc.addFile(ArchiveFile.bytes(e.key, e.value));
    }
    final out = Uint8List.fromList(ZipEncoder().encode(arc, level: _level));
    return JoinResult(name: joinedName(order.first), size: out.length, sha256: sha256(out), order: order, warnings: warnings, bytes: out);
  }

  // ---------------------------------------------------------------- relatório

  static String manifest(
    String source,
    SplitMode mode,
    int partBytes,
    List<SplitPart> parts, {
    String? fullSha256,
    Set<PackCategory>? only,
    int bigFilesSplit = 0,
    DateTime? when,
  }) {
    final t = when ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final s = StringBuffer()
      ..writeln('=== PARTES - CRIADOR DE APPS IA ===')
      ..writeln('Arquivo: ${pth.basename(source)}')
      ..writeln('Data: ${two(t.day)}/${two(t.month)}/${t.year} ${two(t.hour)}:${two(t.minute)}')
      ..writeln('Modo: ${mode.label}')
      ..writeln('Limite por parte: ${sizeLabel(partBytes)}');
    if (only != null) s.writeln('Grupos: ${only.map((c) => c.label).join(', ')}');
    if (fullSha256 != null) s.writeln('SHA-256 do arquivo inteiro: $fullSha256');
    if (bigFilesSplit > 0) s.writeln('Arquivos grandes cortados em .partNNN: $bigFilesSplit');
    s
      ..writeln('Total de partes: ${parts.length}')
      ..writeln()
      ..writeln('PARTES:');
    for (var i = 0; i < parts.length; i++) {
      final p = parts[i];
      s.writeln('${two(i + 1)}. ${p.name} | ${sizeLabel(p.size)} (${p.size} bytes)${p.entries > 0 ? ' | ${p.entries} arquivos' : ''}');
      s.writeln('    SHA-256: ${p.sha256}');
    }
    s
      ..writeln()
      ..writeln(mode == SplitMode.raw
          ? 'Para juntar: Criador > menu ☰ > Dividir e juntar arquivos > Juntar (escolha todas as partes).'
          : 'Cada parte abre sozinha. Para voltar a um ZIP só: Dividir e juntar arquivos > Juntar.');
    return s.toString().trimRight();
  }

  static String sizeLabel(int b) => b < 1024
      ? '$b B'
      : b < mb
          ? '${(b / 1024).toStringAsFixed(1)} KB'
          : b < 1024 * mb
              ? '${(b / mb).toStringAsFixed(1)} MB'
              : '${(b / mb / 1024).toStringAsFixed(2)} GB';

  /// Prévia em hexadecimal (offset, bytes e texto), para arquivos binários.
  static String hexDump(Uint8List data, {int maxBytes = 512, int perLine = 8}) {
    final n = data.length < maxBytes ? data.length : maxBytes;
    final s = StringBuffer();
    for (var o = 0; o < n; o += perLine) {
      final end = (o + perLine).clamp(0, n);
      s.write(o.toRadixString(16).toUpperCase().padLeft(4, '0'));
      s.write('  ');
      for (var i = o; i < o + perLine; i++) {
        s.write(i < end ? '${data[i].toRadixString(16).toUpperCase().padLeft(2, '0')} ' : '   ');
      }
      s.write(' ');
      for (var i = o; i < end; i++) {
        final c = data[i];
        s.write(c >= 32 && c <= 126 ? String.fromCharCode(c) : '.');
      }
      s.writeln();
    }
    if (data.length > n) s.write('… (${sizeLabel(data.length)} no total)');
    return s.toString().trimRight();
  }
}
