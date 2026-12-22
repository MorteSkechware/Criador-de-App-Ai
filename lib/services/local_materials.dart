import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as pth;

import '../models/app_project.dart';
import 'codegen.dart';
import 'prompt_sanitizer.dart';
import 'motion_folder.dart';
import 'motion_java.dart';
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

  /// Pasta de recurso do XML (drawable, layout, values…), quando dá para saber pelo caminho.
  String? get resFolder {
    final m = RegExp(r'(?:^|/)res/([a-z]+(?:-[a-z0-9]+)*)/[^/]+\.xml$').firstMatch(inSwb ?? path);
    return m?.group(1)?.split('-').first;
  }

  /// Nome do arquivo de onde veio (curto, para mostrar).
  String get label => switch (kind) {
        'project' => 'Projeto ${pth.basename(path)}',
        'screen' => 'Tela "${inSwb!.substring(7)}" (do projeto ${pth.basename(path)})',
        'moreblock' => 'More Block "${inSwb!.substring(5).split('/').last}" (do projeto ${pth.basename(path)})',
        _ => inSwb == null ? pth.basename(path) : '${pth.basename(inSwb!)} (dentro de ${pth.basename(path)})',
      };
}

/// Material que a IA sugeriu usar, com o porquê. Só entra no projeto se o criador confirmar.
class MaterialSuggestion {
  MaterialSuggestion(this.material, this.as, this.why);
  final LocalMaterial material;
  final String as;
  final String why;

  /// Nomes com que o projeto pode citar este material (imagem/fundo/drawable).
  Set<String> get names => {material.name, pth.basenameWithoutExtension(as).toLowerCase()};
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
  static const _maxZip = 25 * 1024 * 1024;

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
          // .zip de código aberto (GitHub etc.): imagens, fontes, XML de res/ e classes Java de dentro
          if (ext == '.zip') {
            if (size < _maxZip) out.addAll(await _zip(f));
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
        // o projeto inteiro: telas, lógica e More Blocks podem ser reaproveitados
        LocalMaterial(path: f.path, name: _resName(pth.basenameWithoutExtension(f.path)), kind: 'project', size: await f.length()),
        for (final e in z.files)
          if (e.isFile && !secret(e.name) && e.size < _maxFile && e.size > 8)
            if (_swbKind(e.name) case final k?) LocalMaterial(path: f.path, name: _resName(pth.basename(e.name)), kind: k, size: e.size, inSwb: e.name),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Itens úteis de um .zip de código aberto (projeto Android, biblioteca, pacote de ícones).
  static Future<List<LocalMaterial>> _zip(File f) async {
    try {
      final z = ZipDecoder().decodeBytes(await f.readAsBytes());
      final out = <LocalMaterial>[];
      for (final e in z.files) {
        if (!e.isFile || secret(e.name) || e.size >= _maxFile || e.size <= 8) continue;
        final n = e.name.replaceAll('\\', '/');
        if (n.split('/').any((x) => x.startsWith('.') || x == 'build' || x == '__MACOSX')) continue;
        final ext = pth.extension(n).toLowerCase();
        final kind = _exts[ext];
        if (kind == null) continue;
        // XML só os recursos (res/…); o resto (manifestos, configs) não serve como material
        if (kind == 'xml' && !RegExp(r'(?:^|/)res/[a-z]').hasMatch(n)) continue;
        out.add(LocalMaterial(path: f.path, name: _resName(pth.basename(n)), kind: kind, size: e.size, inSwb: n));
        if (out.length >= 800) break;
      }
      return out;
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

  static const _stop = {
    'para', 'com', 'uma', 'que', 'tela', 'telas', 'app', 'aplicativo', 'botao', 'botão', 'quero', 'crie', 'criar', 'fazer',
    'onde', 'cada', 'mais', 'tudo', 'todos', 'todas', 'outra', 'outro', 'lista', 'dentro', 'simples', 'como', 'tambem', 'também',
  };

  /// Palavras do pedido de criação (ex.: "loja", "chat", "receitas") para achar materiais parecidos.
  static Set<String> wantedForCreate(String request) => {
        for (final m in RegExp(r'[A-Za-zÀ-ú0-9_]{4,}').allMatches(request))
          if (!_stop.contains(m.group(0)!.toLowerCase())) _resName(m.group(0)!),
      }..removeWhere((w) => w.length < 4);

  /// Os materiais que combinam com o que falta, melhores primeiro (no máximo [max]).
  static List<LocalMaterial> relevant(List<LocalMaterial> all, Set<String> wanted, {int max = 20, int projects = 0}) {
    if (wanted.isEmpty && projects == 0) return const [];
    final picked = _relevant(all, wanted, max);
    // projetos .swb do aparelho vão junto mesmo sem o nome bater (a IA olha as telas e os blocos de dentro)
    final extra = all.where((m) => m.kind == 'project' && !picked.contains(m)).take(projects);
    return [...picked, ...extra];
  }

  static List<LocalMaterial> _relevant(List<LocalMaterial> all, Set<String> wanted, int max) {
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

  static String? _zPath;
  static Archive? _zArc;
  static final _projects = <String, AppProject?>{};

  /// Abre um .swb do aparelho como projeto do Criador (guardado enquanto o app está aberto).
  static Future<AppProject?> swbProject(String path) async {
    if (_projects.containsKey(path)) return _projects[path];
    AppProject? p;
    try {
      p = SketchwareImport.convert(SketchwareImport.fromSwb(await File(path).readAsBytes(), path)).project;
    } catch (_) {}
    if (_projects.length > 8) _projects.remove(_projects.keys.first);
    return _projects[path] = p;
  }

  /// Telas e More Blocks de um .swb, cada um com o seu ref, para a IA escolher o que reaproveitar.
  static Future<int> _describeProject(StringBuffer b, LocalMaterial m, int budget) async {
    final p = await swbProject(m.path);
    if (p == null || budget <= 0) return 0;
    final start = b.length;
    b.writeln('- projeto ${pth.basename(m.path)} ("${p.name}"): telas e More Blocks que podem ser reaproveitados');
    for (final s in p.screens) {
      final kinds = <String>{for (final c in s.all) c.type.name};
      final blocks = CodeGen.actionsOf(s).length;
      final grad = s.all.any((c) => c.bgImage.isNotEmpty) || CodeGen.actionsOf(s).any((a) => a.block?.op == 'setGradientBackground');
      b.writeln('  - ref: ${m.path}!screen:${s.name} | tela "${s.title.isEmpty ? s.name : s.title}" | ${s.all.length} widgets '
          '(${kinds.take(10).join(', ')}) | $blocks bloco(s)${grad ? ' | fundo/degradê' : ''}'
          '${s.vars.isEmpty ? '' : ' | componentes: ${s.vars.map((v) => v.kind.name).toSet().join(', ')}'}');
      for (final f in s.funcs) {
        b.writeln('  - ref: ${m.path}!func:${s.name}/${f.name} | More Block "${f.spec}" (${f.actions.length} bloco(s))');
      }
      if (b.length - start > budget) break;
    }
    return b.length - start;
  }

  /// Bytes do material (lê o arquivo ou o item de dentro do .swb).
  static Future<Uint8List?> read(LocalMaterial m) async {
    try {
      final f = File(m.path);
      if (m.inSwb == null) return await f.readAsBytes();
      // o mesmo .zip/.swb é lido uma vez só quando vários itens dele são usados
      if (_zPath != m.path || _zArc == null) {
        _zArc = ZipDecoder().decodeBytes(await f.readAsBytes());
        _zPath = m.path;
      }
      final z = _zArc!;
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
      ..writeln('Se algum servir, SUGIRA no campo "materials" da resposta: {ref, as (nome no projeto: imagem/fonte = nome_minusculo,')
      ..writeln('xml = pasta/nome.xml, java = Classe.java), why (por que usar, em 1 frase simples)}. O criador confirma cada um')
      ..writeln('antes de entrar no projeto, então o app precisa funcionar mesmo se ele recusar. Nunca invente ref.')
      ..writeln('Telas e More Blocks de projetos .swb: sugira o ref deles (…!screen:nome ou …!func:tela/nome) quando já fizerem')
      ..writeln('o que o pedido quer (login, lista, chat, drawer, fundo com degradê…); a tela vem inteira, com widgets, lógica,')
      ..writeln('Custom Views e imagens, e é ligada às outras telas. Em "why" diga o que ela já traz pronto.');
    var budget = textBudget;
    for (final m in ms) {
      if (m.kind == 'project') {
        budget -= await _describeProject(b, m, budget);
        continue;
      }
      b.writeln('- ref: ${m.ref} | tipo: ${m.kind} | nome: ${m.name}${m.resFolder == null ? '' : ' | pasta: ${m.resFolder}'} | ${(m.size / 1024).ceil()} KB');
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

  /// Copia uma tela (com Custom Views, imagens, fontes e blocos que ela usa) ou um More Block de um .swb.
  static Future<String?> _bringFromProject(AppProject q, LocalMaterial m) async {
    final src = await swbProject(m.path);
    if (src == null) return null;
    void bringBlocks() {
      for (final c in src.customBlocks) {
        if (!q.customBlocks.any((x) => x.name == c.name)) q.customBlocks.add(c);
      }
    }

    if (m.kind == 'moreblock') {
      final parts = m.inSwb!.substring(5).split('/');
      final from = src.screen(parts.first);
      final f = from?.funcs.where((x) => x.name == parts.last).firstOrNull;
      if (f == null) return null;
      final to = q.screen('main') ?? q.screens.first;
      if (to.funcs.any((x) => x.name == f.name)) return null;
      to.funcs.add(ScreenFunc.fromJson(jsonDecode(jsonEncode(f.toJson())) as Map<String, dynamic>));
      bringBlocks();
      return 'More Block "${f.name}" na tela ${to.name} (de ${pth.basename(m.path)})';
    }
    final s = src.screen(m.inSwb!.substring(7));
    if (s == null) return null;
    final copy = AppScreen.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
    var name = copy.name;
    for (var i = 2; q.screen(name) != null || q.customView(name) != null; i++) {
      name = '${copy.name}_$i';
    }
    copy.name = name;
    // o que a tela usa vem junto
    for (final c in copy.all) {
      if (MotionJava.uses(src, c)) MotionFolder.bring(src, q, c.bgImage, (n) => c.bgImage = n);
      for (final img in [c.text, c.bgImage]) {
        if (img.isNotEmpty && src.images.containsKey(img) && !q.images.containsKey(img)) q.images[img] = src.images[img]!;
      }
      if (c.itemLayout.isNotEmpty && q.customView(c.itemLayout) == null) {
        final v = src.customView(c.itemLayout);
        if (v != null) q.customViews.add(AppScreen.fromJson(jsonDecode(jsonEncode(v.toJson())) as Map<String, dynamic>));
      }
    }
    if (copy.drawer.isNotEmpty && q.customView(copy.drawer) == null) {
      final v = src.customView(copy.drawer);
      if (v != null) q.customViews.add(AppScreen.fromJson(jsonDecode(jsonEncode(v.toJson())) as Map<String, dynamic>));
    }
    for (final e in src.fonts.entries) {
      q.fonts.putIfAbsent(e.key, () => e.value);
    }
    for (final e in src.resFiles.entries) {
      q.resFiles.putIfAbsent(e.key, () => e.value);
    }
    bringBlocks();
    q.screens.add(copy);
    q.link();
    return 'tela "$name" com ${copy.all.length} widgets e a lógica dela (de ${pth.basename(m.path)})';
  }

  /// Sugestões da IA (só as que foram oferecidas), para o criador confirmar.
  static List<MaterialSuggestion> suggestions(List<LocalMaterial> offered, Object? asked) {
    if (asked is! List) return const [];
    final byRef = {for (final m in offered) m.ref: m};
    final out = <MaterialSuggestion>[];
    for (final x in asked.take(20)) {
      if (x is! Map) continue;
      final ref = '${x['ref'] ?? ''}';
      var m = byRef[ref];
      // tela ou More Block de dentro de um projeto .swb oferecido
      final sub = RegExp(r'^(.*)!(screen:[A-Za-z0-9_]+|func:[A-Za-z0-9_]+/[A-Za-z0-9_]+)$').firstMatch(ref);
      if (m == null && sub != null && byRef[sub.group(1)]?.kind == 'project') {
        final part = sub.group(2)!;
        m = LocalMaterial(
          path: sub.group(1)!,
          name: _resName(part.split(RegExp('[:/]')).last),
          kind: part.startsWith('screen:') ? 'screen' : 'moreblock',
          size: 0,
          inSwb: part,
        );
      }
      if (m == null || m.kind == 'project' || out.any((o) => o.material.ref == m!.ref)) continue;
      final as = '${x['as'] ?? ''}'.trim();
      out.add(MaterialSuggestion(m, as.isEmpty ? m.name : as, '${x['why'] ?? ''}'.trim()));
    }
    return out;
  }

  /// Copia para [q] os materiais que a IA pediu (só os que foram oferecidos). Devolve o que entrou.
  static Future<List<String>> bring(AppProject q, List<LocalMaterial> offered, Object? asked) =>
      bringChosen(q, suggestions(offered, asked));

  /// Copia para [q] os materiais confirmados. Devolve o que entrou.
  static Future<List<String>> bringChosen(AppProject q, List<MaterialSuggestion> chosen) async {
    final out = <String>[];
    for (final sg in chosen) {
      final m = sg.material;
      final x = {'as': sg.as};
      var as = sg.as.trim().toLowerCase();
      if (m.kind == 'screen' || m.kind == 'moreblock') {
        final got = await _bringFromProject(q, m);
        if (got != null) out.add(got);
        continue;
      }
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
          if (!AppProject.validResFile.hasMatch(as) && m.resFolder != null) as = '${m.resFolder}/${m.name}.xml';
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
