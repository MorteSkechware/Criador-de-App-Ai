import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as pth;

import '../models/app_project.dart';
import 'prompt_sanitizer.dart';
import 'sketchware_import.dart';

/// Um arquivo do aparelho que pode servir de material para a IA (imagem, fonte, XML, Java)
/// ou um item de dentro de um backup .swb.
class LocalMaterial {
  LocalMaterial({required this.path, required this.name, required this.kind, required this.size, this.inSwb});

  /// Caminho do arquivo no aparelho (ou do .swb, quando [inSwb] não é nulo).
  final String path;

  /// Nome sem extensão, em minúsculas (como vira recurso: ic_verified).
  final String name;

  /// image | font | xml | java
  final String kind;
  final int size;

  /// Caminho dentro do .swb (ex.: resources/images/ic_verified.png).
  final String? inSwb;

  /// Como a IA cita este material (curto e único).
  String get ref => inSwb == null ? path : '$path!$inSwb';
}

/// Busca materiais em Download, Documentos e nas pastas do Sketchware, para a IA usar nas correções
/// quando o projeto não tem o que precisa (ex.: imagem ic_verified, uma classe Java, um drawable).
/// Nada de chaves/credenciais; o criador revisa antes de aplicar.
class LocalMaterials {
  LocalMaterials._();

  static const _st = '/storage/emulated/0';
  static List<String> defaultDirs() => [
        '$_st/Download',
        '$_st/Documents',
        '$_st/Pictures',
        for (final r in SketchwareImport.roots()) ...['$r/resources', '$r/backups', '$r/backup', '$r/export', '$r/data'],
      ];

  static const _exts = {
    '.png': 'image', '.jpg': 'image', '.jpeg': 'image', '.webp': 'image',
    '.ttf': 'font', '.otf': 'font',
    '.xml': 'xml', '.java': 'java',
  };
  static const _maxFile = 3 * 1024 * 1024;
  static const _maxSwb = 40 * 1024 * 1024;

  /// Nomes de arquivo que nunca entram (chaves, credenciais, configs de conta).
  static bool secret(String path) {
    final l = path.toLowerCase();
    return const ['.jks', '.keystore', '.p12', '.pfx', '.pk8', '.pem', '.env', 'google-services', 'credential', 'secret', 'token', 'senha', 'password']
        .any(l.contains);
  }

  /// Procura nas pastas (até 4 níveis, com limite de tempo).
  static Future<List<LocalMaterial>> scan({List<String>? dirs, Duration limit = const Duration(seconds: 12), int max = 3000}) async {
    final out = <LocalMaterial>[];
    final watch = Stopwatch()..start();
    bool stop() => watch.elapsed > limit || out.length >= max;
    Future<void> walk(Directory d, int depth) async {
      if (stop()) return;
      final subs = <Directory>[];
      try {
        await for (final f in d.list(followLinks: false).handleError((_) {})) {
          if (stop()) return;
          final base = pth.basename(f.path);
          if (f is Directory) {
            if (depth < 4 && !base.startsWith('.') && base != 'Android' && base != 'keys' && base != 'build' && base != 'bin') subs.add(f);
            continue;
          }
          if (f is! File || secret(f.path)) continue;
          final ext = pth.extension(base).toLowerCase();
          final size = await f.length();
          if (ext == '.swb') {
            if (size < _maxSwb) out.addAll(await _swb(f));
            continue;
          }
          final kind = _exts[ext];
          if (kind == null || size > _maxFile || size < 8) continue;
          out.add(LocalMaterial(path: f.path, name: _resName(base), kind: kind, size: size));
        }
      } catch (_) {}
      for (final s in subs) {
        await walk(s, depth + 1);
      }
    }

    for (final p in dirs ?? defaultDirs()) {
      try {
        final d = Directory(p);
        if (await d.exists()) await walk(d, 0);
      } catch (_) {}
    }
    return out;
  }

  /// Itens úteis de um backup .swb: imagens, fontes e recursos XML (o resto do projeto fica de fora).
  static Future<List<LocalMaterial>> _swb(File f) async {
    try {
      final z = ZipDecoder().decodeBytes(await f.readAsBytes());
      return [
        for (final e in z.files)
          if (e.isFile && !secret(e.name) && e.size < _maxFile && e.size > 8)
            if (_swbKind(e.name) case final k?) LocalMaterial(path: f.path, name: _resName(pth.basename(e.name)), kind: k, size: e.size, inSwb: e.name),
      ];
    } catch (_) {
      return const [];
    }
  }

  static String? _swbKind(String n) {
    final ext = pth.extension(n).toLowerCase();
    if (n.startsWith('resources/images/')) return _exts[ext] == 'image' ? 'image' : null;
    if (n.startsWith('resources/fonts/')) return _exts[ext] == 'font' ? 'font' : null;
    if (n.startsWith('data/files/resource/')) return _exts[ext];
    if (n.startsWith('data/files/java/') && ext == '.java') return 'java';
    return null;
  }

  static String _resName(String file) =>
      pth.basenameWithoutExtension(file).toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_').replaceAll(RegExp(r'_+'), '_');

  /// O que a correção procura: recursos e classes que faltam (pelo log do build e pelos problemas) e palavras do pedido.
  static Set<String> wanted(String request, String? buildLog, List<String> problems) {
    final t = '${buildLog ?? ''}\n${problems.join('\n')}';
    final out = <String>{};
    for (final m in RegExp(r'(?:resource|recurso)\s+(?:[a-z]+:)?(?:drawable|mipmap|color|font|layout|anim|xml|menu|raw)/([A-Za-z0-9_]+)').allMatches(t)) {
      out.add(m.group(1)!.toLowerCase());
    }
    for (final m in RegExp(r'@(?:drawable|mipmap|font|color|layout|anim|xml|menu)/([A-Za-z0-9_]+)').allMatches(t)) {
      out.add(m.group(1)!.toLowerCase());
    }
    for (final m in RegExp(r'(?:cannot be resolved to a type|cannot find symbol)[^\n]*?\b([A-Z][A-Za-z0-9_]{2,})').allMatches(t)) {
      out.add(m.group(1)!.toLowerCase());
    }
    for (final m in RegExp(r'\b([A-Z][A-Za-z0-9_]{2,}) cannot be resolved').allMatches(t)) {
      out.add(m.group(1)!.toLowerCase());
    }
    for (final m in RegExp(r'[A-Za-z0-9_]{3,}').allMatches(request)) {
      final w = m.group(0)!.toLowerCase();
      if (w.contains('_') || RegExp(r'[a-z][A-Z]').hasMatch(m.group(0)!)) out.add(w);
    }
    return out;
  }

  /// Os materiais que combinam com o que falta, melhores primeiro (no máximo [max]).
  static List<LocalMaterial> relevant(List<LocalMaterial> all, Set<String> wanted, {int max = 20}) {
    if (wanted.isEmpty) return const [];
    int score(LocalMaterial m) {
      if (wanted.contains(m.name)) return 3;
      if (wanted.any((w) => w.length >= 4 && (m.name.contains(w) || w.contains(m.name) && m.name.length >= 4))) return 1;
      return 0;
    }

    final hits = all.where((m) => score(m) > 0).toList()
      ..sort((a, b) {
        final s = score(b) - score(a);
        if (s != 0) return s;
        return (a.inSwb == null ? 0 : 1) - (b.inSwb == null ? 0 : 1); // arquivo solto antes de item de .swb
      });
    final seen = <String>{};
    return [
      for (final m in hits)
        if (seen.add('${m.kind}:${m.name}:${m.size}')) m,
    ].take(max).toList();
  }

  /// Bytes do material (lê o arquivo ou o item de dentro do .swb).
  static Future<Uint8List?> read(LocalMaterial m) async {
    try {
      final f = File(m.path);
      if (m.inSwb == null) return await f.readAsBytes();
      final z = ZipDecoder().decodeBytes(await f.readAsBytes());
      final e = z.findFile(m.inSwb!);
      if (e == null) return null;
      final b = Uint8List.fromList(e.content as List<int>);
      // dentro do .swb os textos de data/ podem estar cifrados (como o Sketchware guarda)
      if (m.kind == 'xml' || m.kind == 'java') {
        final t = utf8.decode(b, allowMalformed: true).trimLeft();
        if (!t.startsWith('<') && !t.startsWith('package') && !t.startsWith('import') && !t.startsWith('/')) {
          try {
            return Uint8List.fromList(utf8.encode(SketchwareImport.decrypt(b)));
          } catch (_) {}
        }
      }
      return b;
    } catch (_) {
      return null;
    }
  }

  /// Texto para a IA: a lista dos materiais e o conteúdo dos pequenos (XML/Java), sem segredos.
  static Future<String> describe(List<LocalMaterial> ms, {int textBudget = 12000}) async {
    if (ms.isEmpty) return '';
    final b = StringBuffer()
      ..writeln('Materiais achados no aparelho (Download, Documentos, Sketchware) que combinam com o que falta.')
      ..writeln('Use só se servirem: imagens/fontes entram pelo campo "materials" da resposta ({ref, as}),')
      ..writeln('XML/Java você adapta direto no projectJson (resFiles, javaFiles, blocos). Nunca invente ref.');
    var budget = textBudget;
    for (final m in ms) {
      b.writeln('- ref: ${m.ref} | tipo: ${m.kind} | nome: ${m.name} | ${(m.size / 1024).ceil()} KB');
      if ((m.kind == 'xml' || m.kind == 'java') && m.size < 8000 && budget > 0) {
        final bytes = await read(m);
        if (bytes == null) continue;
        var t = PromptSanitizer.redactText(utf8.decode(bytes, allowMalformed: true));
        if (t.length > budget) t = t.substring(0, budget);
        budget -= t.length;
        b
          ..writeln('  conteúdo:')
          ..writeln(t.split('\n').map((l) => '    $l').join('\n'));
      }
    }
    return b.toString();
  }

  /// Copia para [q] os materiais que a IA pediu (só os que foram oferecidos). Devolve o que entrou.
  static Future<List<String>> bring(AppProject q, List<LocalMaterial> offered, Object? asked) async {
    final out = <String>[];
    if (asked is! List) return out;
    final byRef = {for (final m in offered) m.ref: m};
    for (final x in asked.take(20)) {
      if (x is! Map) continue;
      final m = byRef['${x['ref'] ?? ''}'];
      if (m == null) continue;
      var as = '${x['as'] ?? m.name}'.trim().toLowerCase();
      final bytes = await read(m);
      if (bytes == null) continue;
      switch (m.kind) {
        case 'image':
          if (!AppProject.validImage.hasMatch(as)) as = m.name;
          if (!AppProject.validImage.hasMatch(as)) continue;
          q.images[as] = base64Encode(bytes);
          out.add('imagem "$as" (de ${pth.basename(m.ref)})');
        case 'font':
          if (!AppProject.validFont.hasMatch(as)) as = m.name;
          if (!AppProject.validFont.hasMatch(as)) continue;
          q.fonts[as] = base64Encode(bytes);
          out.add('fonte "$as" (de ${pth.basename(m.ref)})');
        case 'xml':
          if (!AppProject.validResFile.hasMatch(as)) continue;
          q.resFiles[as] = utf8.decode(bytes, allowMalformed: true);
          out.add('recurso "$as" (de ${pth.basename(m.ref)})');
        case 'java':
          final file = as.endsWith('.java') ? '${x['as']}'.trim() : pth.basename(m.inSwb ?? m.path);
          if (!AppProject.validJavaFile.hasMatch(file)) continue;
          q.javaFiles[file] = utf8.decode(bytes, allowMalformed: true);
          out.add('Java "$file" (de ${pth.basename(m.ref)})');
      }
    }
    return out;
  }
}
