import 'dart:async';
import 'ai_memory.dart';
import 'dart:convert';

import '../models/app_project.dart';
import '../models/blocks.dart';
import 'ai_app_builder.dart';
import 'ai_blocks.dart';
import 'ai_blueprint.dart';
import 'ai_keep.dart';
import 'ai_service.dart';
import 'ai_wiring.dart';
import 'api_apps.dart';
import 'codegen.dart';
import 'local_materials.dart';
import 'prompt_sanitizer.dart';
import 'sample_images.dart';
import 'storage.dart';

/// O que a IA pode mudar (o criador escolhe antes de pedir).
class AiPermissions {
  bool layout = true; // componentes, layouts, tamanhos, cores
  bool logic = true; // ações, blocos e código Java
  bool newBlocks = true; // criar "Meus blocos"
  bool screens = true; // criar telas novas
  bool removeScreens = false; // remover telas (desligado: uma tela que a IA esquecer no JSON não some)

  /// Só o que pode e o que não pode (o plano não devolve projeto).
  String describePlan() => _allowed.join('\n');

  List<String> get _allowed => [
        'Permissões dadas pelo criador:',
        '- Mudar componentes, layouts, tamanhos e cores: ${layout ? 'SIM' : 'NÃO'}',
        '- Mudar ações, blocos e código Java: ${logic ? 'SIM' : 'NÃO'}',
        '- Criar blocos novos (Meus blocos): ${newBlocks ? 'SIM' : 'NÃO'}',
        '- Criar telas novas: ${screens ? 'SIM' : 'NÃO'}',
        '- Remover telas: ${removeScreens ? 'SIM' : 'NÃO'}',
      ];

  String describe() => [
        ..._allowed,
        'Devolva SÓ o que mudou: em "parts", cada tela ou Custom View que você mudou ou criou, inteira '
            '(name + json da tela); em "projectJson", só os campos gerais do projeto que mudaram (customBlocks, javaFiles, '
            'resFiles, permissions, useAndroidx…), ou "" se nenhum. O que você não devolver o Criador mantém como estava.',
        'Isto é uma mudança num app que JÁ FUNCIONA: faça só o que foi pedido. Componentes, eventos, blocos, variáveis e '
            'More Blocks que o pedido não cita voltam iguais, com os mesmos ids. Se o pedido mandar tirar algo, escreva em "removed" '
            '("tela.id", "tela.id.evento", "tela.onOpen", "tela.variavel"); o que sumir sem estar lá o Criador põe de volta.',
      ].join('\n');
}

/// Um pedido em andamento: [cancel] para o que está na rede e o que viria depois (partes, consertos).
class AiRun {
  bool cancelled = false;

  void cancel() {
    cancelled = true;
    AiService.instance.cancel();
  }

  void check() {
    if (cancelled) throw AiCancelled();
  }
}

/// Um passo do plano; o criador desmarca o que não quer.
class AiPlanStep {
  AiPlanStep({required this.title, this.where = '', this.detail = ''});
  final String title;
  final String where;
  final String detail;
  bool on = true;

  String get line => [title, if (where.isNotEmpty) '($where)', if (detail.isNotEmpty) ': $detail'].join(' ').replaceAll(' : ', ': ');
}

/// O que a IA pretende fazer, antes de mudar qualquer coisa.
class AiPlan {
  AiPlan({required this.summary, required this.steps, this.questions = const []});
  final String summary;
  final List<AiPlanStep> steps;
  final List<String> questions;

  factory AiPlan.fromJson(Map<String, dynamic> j) {
    String t(Object? v) => '${v ?? ''}'.trim();
    final steps = [
      for (final x in (j['steps'] is List ? j['steps'] as List : const []))
        if (x is Map && t(x['title']).isNotEmpty)
          AiPlanStep(title: t(x['title']), where: t(x['where']), detail: t(x['detail']))
        else if (x is String && t(x).isNotEmpty)
          AiPlanStep(title: t(x)),
    ];
    if (steps.isEmpty) throw AiException('A IA não montou o plano. Tente de novo ou desligue "Planejar antes".');
    return AiPlan(
      summary: t(j['summary']),
      steps: steps,
      questions: [for (final q in (j['questions'] is List ? j['questions'] as List : const [])) if (t(q).isNotEmpty) t(q)],
    );
  }

  /// O plano aprovado, como vai no pedido de mudança.
  String get forPrompt => [
        'PLANO APROVADO PELO CRIADOR. Faça todos estes passos, e só eles:',
        for (final (i, s) in steps.where((s) => s.on).indexed) '${i + 1}. ${s.line}',
        if (steps.any((s) => !s.on)) ...[
          'O criador recusou estes passos. NÃO faça:',
          for (final s in steps.where((s) => !s.on)) '- ${s.line}',
        ],
      ].join('\n');
}

/// Um pedido já aplicado e o que a IA fez.
class AiTurn {
  const AiTurn(this.request, this.done);
  final String request;
  final String done;
}

/// Proposta da IA, ainda não aplicada.
class AiProposal {
  AiProposal({this.diagnosis = const [], required this.summary, required this.changes, required this.project, required this.diff, required this.problems, required this.blocked});
  /// O que a IA achou no projeto antes de mudar (diagnóstico).
  final List<String> diagnosis;
  final String summary;
  final List<String> changes; // o que a IA disse que fez
  final AppProject project; // projeto novo (cópia)
  final List<String> diff; // o que mudou de verdade (calculado aqui)
  final List<String> problems; // problemas que ainda sobram
  final List<String> blocked; // mudanças fora das permissões (desfeitas)
  /// O que a IA tinha tirado sem o pedido mandar, e o Criador pôs de volta.
  List<String> kept = const [];

  /// Blocos que a IA trocou por outros sem avisar que tirava: (evento, blocos de antes em JSON).
  List<(String, String)> lost = const [];

  /// Materiais do aparelho oferecidos à IA e os que ela trouxe para o projeto.
  List<LocalMaterial> offered = const [];
  List<String> brought = const [];

  /// Materiais que a IA sugeriu (o criador marca os que quer antes de aplicar).
  List<MaterialSuggestion> suggested = const [];

  /// Quantas vezes a IA voltou para consertar o que tinha sobrado.
  int fixes = 0;
}

class AiAssistant {
  /// Cópia de antes da última mudança aplicada, por projeto (para "Desfazer").
  static final undo = <String, Map<String, dynamic>>{};

  static const _binary = ['images', 'sounds', 'fonts', 'assets', 'nativeLibs', 'jars'];

  /// Projeto como vai para a IA: sem ícone, datas e dados de conta.
  static String context(AppProject p, {String? buildLog, String materials = ''}) {
    final j = p.toJson()
      ..remove('icon')
      ..remove('updatedAt');
    // arquivos (imagens, sons, fontes, assets) vão só pelo nome: são grandes e ficam no aparelho
    for (final k in _binary) {
      j.remove(k);
    }
    // JSON compacto: metade do tamanho (projeto grande de terceiros passava de 180 mil letras)
    final b = StringBuffer()..writeln(jsonEncode(j));
    b.writeln('Arquivos do projeto (só os nomes; não inclua estes campos no projectJson, eles são mantidos): '
        'imagens: ${p.images.keys.join(', ')}; sons: ${p.sounds.keys.join(', ')}; '
        'fontes: ${p.fonts.keys.join(', ')}; assets: ${p.assets.keys.join(', ')}.');
    final probs = CodeGen.problems(p);
    if (probs.isNotEmpty) {
      b
        ..writeln()
        ..writeln('Problemas encontrados no projeto:')
        ..writeln(probs.map((e) => '- $e').join('\n'));
    }
    if (buildLog != null && buildLog.trim().isNotEmpty) {
      final l = buildLog.length > 6000 ? buildLog.substring(buildLog.length - 6000) : buildLog;
      b
        ..writeln()
        ..writeln('Log do último build (com erro):')
        ..writeln(l);
    }
    if (materials.isNotEmpty) {
      b
        ..writeln()
        ..writeln(materials);
    }
    return b.toString();
  }

  /// [materials] = arquivos do aparelho já achados (Download, Documentos, Sketchware): os que combinam
  /// com o que falta vão para a IA, que pode trazê-los para o projeto (o criador revisa antes).
  /// [only] = nome da única tela que pode mudar ("Melhorar esta tela com IA"); telas novas e Custom Views podem.
  /// [plan] = plano que o criador aprovou; [fixLimit] = quantas vezes a IA pode voltar para consertar o que sobrar.
  static Future<AiProposal> ask(
    AppProject p,
    String request,
    AiPermissions perm, {
    String? buildLog,
    List<LocalMaterial>? materials,
    void Function(String?)? onStatus,
    String only = '',
    AiPlan? plan,
    AiRun? run,
    int? fixLimit,
  }) async {
    final limit = fixLimit ?? AiAssistant.fixLimit;
    final offered = materials == null
        ? const <LocalMaterial>[]
        : LocalMaterials.relevant(materials, {...LocalMaterials.wanted(request, buildLog, CodeGen.problems(p)), ...LocalMaterials.wantedForCreate(request)}, projects: 4);
    final mats = await LocalMaterials.describe(offered);
    // 1º o Criador conserta sozinho o que tem conserto certo (sem apagar nada); a IA trabalha por cima disso
    final fixed = AppProject.fromJson(p.toJson());
    final auto = _fixAlone(fixed);
    final base = fixed.toJson();
    final autoNotes = [for (final x in auto) 'Sem IA: $x'];
    final asked = AiKeep.askedToRemove(request, fixed);
    final onlyThis = only.isEmpty ? '' : '\n\nMude só a tela "$only". As outras telas que já existem ficam como estão: não as devolva.';
    final approved = plan == null ? '' : '\n\n${plan.forPrompt}';
    Future<Map<String, dynamic>> call(AppProject cur, String focus) async {
      run?.check();
      final r = await AiService.instance.run(
        AiTask.assistant,
        '${request.trim()}$approved\n\n${perm.describe()}$onlyThis$focus',
        context: context(cur, buildLog: buildLog, materials: mats),
      );
      return {
        ...r,
        'removed': [...(r['removed'] as List? ?? const []), ...asked],
        if (only.isNotEmpty && r['parts'] is List)
          'parts': [for (final x in r['parts'] as List) if (x is! Map || '${x['name']}'.trim() == only || p.screen('${x['name']}'.trim()) == null) x],
      };
    }

    Map<String, dynamic> r;
    AiProposal prop;
    try {
      final groups = only.isEmpty ? split(fixed) : [<String>[]];
      if (groups.length == 1) {
        try {
          r = await call(fixed, '');
          prop = parse(r, p, perm, base: base, before: autoNotes);
        } on AiException catch (e) {
          // resposta grande demais ou quebrada: tenta de novo em partes, uma tela de cada vez
          final each = split(fixed, limit: 1);
          if (only.isNotEmpty || each.length < 2 || !badShape(e)) rethrow;
          (r, prop) = await _inParts(p, perm, each, call, onStatus, base: base, before: autoNotes);
        }
      } else {
        (r, prop) = await _inParts(p, perm, groups, call, onStatus, base: base, before: autoNotes);
      }
      (r, prop) = await _untilOk(r, prop, p, perm, call, onStatus, autoNotes, limit);
    } on AiCancelled {
      onStatus?.call(null);
      rethrow;
    } on AiException catch (e) {
      onStatus?.call(null);
      if (auto.isEmpty) rethrow;
      // a IA não deu conta: fica o conserto feito sem IA (o criador revisa antes de aplicar)
      r = {'summary': 'A IA não respondeu direito (${e.message}). O Criador consertou sozinho o que tinha conserto certo.'};
      prop = _finish(base, r, p, perm, const [], before: autoNotes);
    }
    onStatus?.call(null);
    // fotos fictícias dos cards: desenho na hora e, com internet, foto de exemplo
    final pics = SampleImage.listFrom(r['images']).where((x) => !p.images.containsKey(x.name)).toList();
    if (pics.isNotEmpty) await SampleImages.fetchPhotos(prop.project, pics);
    // a IA só SUGERE os arquivos do aparelho; entram no projeto quando o criador confirma (useMaterials)
    return prop
      ..offered = offered
      ..suggested = LocalMaterials.suggestions(offered, r['materials']);
  }

  /// Quantas vezes a IA pode voltar para consertar o que sobrou (cada volta é mais um pedido).
  static int get fixLimit => ((Storage.instance.settings['aiFixLimit'] as num?)?.toInt() ?? 3).clamp(0, 5);

  /// Só monta o plano; o projeto não muda. [previous] e [feedback] = plano recusado e o que o criador quer diferente.
  static Future<AiPlan> makePlan(
    AppProject p,
    String request,
    AiPermissions perm, {
    String? buildLog,
    String only = '',
    AiPlan? previous,
    String feedback = '',
    AiRun? run,
  }) async {
    run?.check();
    final r = await AiService.instance.run(
      AiTask.plan,
      [
        request.trim(),
        perm.describePlan(),
        if (only.isNotEmpty) 'Só a tela "$only" pode mudar (telas novas podem ser criadas).',
        if (previous != null) '${previous.forPrompt.replaceFirst(RegExp(r'^[^\n]*'), 'Plano anterior, que o criador quer mudar:')}\n'
            'O que mudar no plano: ${feedback.trim()}\nDevolva o plano inteiro de novo, já corrigido.',
      ].join('\n\n'),
      context: context(p, buildLog: buildLog),
    );
    return AiPlan.fromJson(r);
  }

  /// Sobrou problema que o Criador não resolve sozinho: a IA vê a lista, termina o que deixou pela metade e o Criador
  /// confere de novo. Para quando passa, quando uma volta não melhora nada ou no [limit]; fica sempre a melhor resposta.
  static Future<(Map<String, dynamic>, AiProposal)> _untilOk(
    Map<String, dynamic> first,
    AiProposal prop,
    AppProject p,
    AiPermissions perm,
    Future<Map<String, dynamic>> Function(AppProject, String) call,
    void Function(String?)? onStatus,
    List<String> before,
    int limit,
  ) async {
    int left(AiProposal x) => x.problems.length + x.lost.length;
    if (!perm.logic) return (first, prop);
    var all = first;
    for (var n = 1; n <= limit && left(prop) > 0; n++) {
      onStatus?.call('Conserto $n de até $limit: a IA está terminando ${left(prop)} ponto(s) que ficaram incompletos…');
      try {
        final r = await call(
            prop.project,
            '\n\nO pedido acima JÁ FOI FEITO no projeto do contexto. Agora só termine o que ficou incompleto, sem mudar o resto:\n'
            '${prop.problems.take(20).map((x) => '- $x').join('\n')}'
            '${prop.lost.isEmpty ? '' : '\nEstes blocos funcionavam antes e sumiram do evento. Ponha de volta no lugar certo, junto com os novos. '
                'Só deixe de fora o que os blocos novos já fazem, e então escreva o evento em "removed":\n'
                '${prop.lost.take(10).map((x) => '- ${x.$1}: ${x.$2}').join('\n')}'}');
        final joined = {
          ...r,
          'apis': const [], // já ligadas na primeira resposta
          'summary': '${all['summary'] ?? ''}',
          'diagnosis': all['diagnosis'],
          for (final k in ['removed', 'changes', 'images', 'materials'])
            k: [...(all[k] as List? ?? const []), ...(r[k] as List? ?? const [])],
        };
        final next = parse(joined, p, perm, base: prop.project.toJson(), before: before, broken: _invented(p, prop.project));
        if (next.problems.length > prop.problems.length || left(next) >= left(prop)) break; // não melhorou: insistir só gasta
        // cada resposta parte da anterior: o que já tinha voltado continua valendo
        next
          ..kept = {...prop.kept, ...next.kept}.toList()
          ..fixes = n;
        all = joined;
        prop = next;
      } on AiException {
        break; // sem cota, cancelado ou resposta quebrada: vale a melhor até aqui
      }
    }
    return (all, prop);
  }

  /// Blocos que não existem em [q] e que o projeto de antes, [p], não tinha: a IA inventou.
  static Set<String> _invented(AppProject p, AppProject q) {
    Set<String> ops(AppProject x) => {for (final m in RegExp(r'"op":"([^"]+)"').allMatches(jsonEncode([...x.screens, ...x.customViews]))) m[1]!};
    useProjectBlocks(q.customBlocks);
    final out = ops(q).difference(ops(p)).where((op) => findBlockDef(op) == null).toSet();
    useProjectBlocks(p.customBlocks);
    return out;
  }

  /// Traz para a proposta os materiais que o criador confirmou e refaz a verificação.
  static Future<AiProposal> useMaterials(AppProject p, AiProposal prop, List<MaterialSuggestion> chosen) async {
    if (chosen.isEmpty) return prop;
    final brought = await LocalMaterials.bringChosen(prop.project, chosen);
    if (brought.isEmpty) return prop;
    // telas novas que vieram de outro projeto: ligadas às telas deste
    AiAppBuilder.complete(prop.project, reportIdle: false, known: p);
    useProjectBlocks(prop.project.customBlocks);
    final problems = CodeGen.problems(prop.project);
    useProjectBlocks(p.customBlocks);
    return AiProposal(
      summary: prop.summary,
      changes: prop.changes,
      project: prop.project,
      diagnosis: prop.diagnosis,
      diff: [...diff(p, prop.project), for (final x in brought) 'Do aparelho: $x'],
      problems: problems,
      blocked: prop.blocked,
    )
      ..kept = prop.kept
      ..lost = prop.lost
      ..fixes = prop.fixes
      ..offered = prop.offered
      ..suggested = prop.suggested
      ..brought = brought;
  }

  /// Conserto sem IA: 1º liga o que está solto (senão o bloco seria desativado), depois o resto.
  static List<String> _fixAlone(AppProject p) {
    useProjectBlocks(p.customBlocks);
    return [...AiAppBuilder.repairBlocks(p), ...AiWiring.complete(p), ...CodeGen.autoFix(p)];
  }

  /// Lê a resposta. Lança [AiException] se o JSON do projeto não servir.
  static AiProposal parse(Map<String, dynamic> r, AppProject p, AiPermissions perm,
      {Map<String, dynamic>? base, List<String> before = const [], Set<String> broken = const {}}) {
    final skipped = <String>[], kept = <String>[];
    final j = mergeAnswer(r, base ?? p.toJson(), skipped, kept: kept, broken: broken);
    return _finish(j, r, p, perm, skipped, before: before)..kept = kept;
  }

  /// Só o conserto sem IA (botão "Consertar sem IA"): nada é apagado, o criador revisa antes de aplicar.
  static AiProposal autoFixOnly(AppProject p, AiPermissions perm) {
    final fixed = AppProject.fromJson(p.toJson());
    final auto = _fixAlone(fixed);
    return _finish(
      fixed.toJson(),
      {'summary': auto.isEmpty ? 'Nada com conserto certo sem IA. Peça à IA.' : 'O Criador consertou ${auto.length} coisa(s) sem IA. O que tinha erro ficou desativado, com o original guardado.'},
      p,
      perm,
      const [],
      before: auto,
    );
  }

  /// Tamanho (JSON compacto das telas e Custom Views) a partir do qual o pedido vai em partes.
  static const splitAt = 30000;

  /// Partes do pedido: `[[]]` = tudo numa resposta só; senão grupos de telas/Custom Views (por nome),
  /// cada grupo com até [limit] letras de JSON (uma tela maior que isso vai sozinha).
  static List<List<String>> split(AppProject p, {int limit = splitAt}) {
    final all = [...p.screens, ...p.customViews];
    final sizes = {for (final s in all) s.name: jsonEncode(s.toJson()).length};
    if (limit == splitAt && sizes.values.fold<int>(0, (a, b) => a + b) <= limit) return [[]];
    final groups = <List<String>>[];
    var cur = <String>[];
    var size = 0;
    for (final s in all) {
      final n = sizes[s.name]!;
      if (cur.isNotEmpty && size + n > limit) {
        groups.add(cur);
        cur = [];
        size = 0;
      }
      cur.add(s.name);
      size += n;
    }
    if (cur.isNotEmpty) groups.add(cur);
    return groups;
  }

  /// Pede em partes: cada etapa vê o projeto já com as mudanças das anteriores e devolve só o seu grupo.
  static Future<(Map<String, dynamic>, AiProposal)> _inParts(
    AppProject p,
    AiPermissions perm,
    List<List<String>> groups,
    Future<Map<String, dynamic>> Function(AppProject, String) call,
    void Function(String?)? onStatus, {
    Map<String, dynamic>? base,
    List<String> before = const [],
  }) async {
    var merged = base ?? p.toJson();
    final skipped = <String>[], kept = <String>[];
    final agg = <String, dynamic>{'summary': <String>[], 'removed': [], 'diagnosis': [], 'changes': [], 'images': [], 'materials': [], 'apis': []};
    AiException? last;
    var ok = 0;
    for (var i = 0; i < groups.length; i++) {
      final g = groups[i];
      onStatus?.call('Projeto grande: parte ${i + 1} de ${groups.length} (${g.join(', ')})…');
      final focus = '\n\nPROJETO GRANDE, FEITO EM PARTES. Esta é a parte ${i + 1} de ${groups.length}: '
          'leia o projeto todo, mas mude e devolva em "parts" SÓ: ${g.join(', ')} (só as que mudarem). '
          'As outras telas ficam para as outras partes: não as devolva. Campos gerais (customBlocks, javaFiles…) '
          'só se esta parte precisar.';
      AppProject cur;
      try {
        cur = AppProject.fromJson(merged);
      } catch (_) {
        cur = p;
      }
      try {
        final r = await call(cur, focus);
        merged = mergeAnswer(r, merged, skipped, kept: kept);
        ok++;
        final s = '${r['summary'] ?? ''}'.trim();
        if (s.isNotEmpty) (agg['summary'] as List).add(s);
        for (final k in ['diagnosis', 'changes', 'images', 'materials', 'apis', 'removed']) {
          (agg[k] as List).addAll(r[k] as List? ?? const []);
        }
      } on AiException catch (e) {
        if (!badShape(e)) rethrow; // sem chave, sem internet…: parar já
        last = e;
        skipped.add('${g.join(', ')}: a IA não respondeu direito nesta parte (${e.message}). Ficou como estava.');
      }
    }
    if (ok == 0) throw last ?? AiException('A IA não respondeu.');
    final r = {...agg, 'summary': (agg['summary'] as List).join(' ')};
    return (r, _finish(merged, r, p, perm, skipped, before: before)..kept = kept);
  }

  /// Erro de resposta grande/quebrada (vale tentar em partes), não de chave, rede ou limite.
  static bool badShape(AiException e) =>
      RegExp(r'JSON|cortada|formato válido|nenhuma mudança|tem erro', caseSensitive: false).hasMatch(e.message);

  static Map<String, dynamic>? _decodeLoose(Object? v) {
    if (v is Map) return Map<String, dynamic>.from(v);
    var raw = '${v ?? ''}'.trim();
    if (raw.isEmpty) return null;
    final fence = RegExp(r'^```[a-zA-Z]*\s*([\s\S]*?)\s*```$').firstMatch(raw);
    if (fence != null) raw = fence.group(1)!;
    try {
      final d = jsonDecode(raw);
      if (d is Map) return Map<String, dynamic>.from(d);
    } catch (_) {}
    try {
      return AiService.parseAiJson(raw); // conserta quebras de linha, vírgulas sobrando…
    } on AiException {
      return null;
    }
  }

  /// Junta a resposta da IA ao projeto [base] (JSON): "parts" trocam ou criam telas/Custom Views pelo nome e
  /// "projectJson" traz só os campos gerais que mudaram (o formato antigo, com o projeto inteiro, também serve).
  /// O que a resposta esqueceu de uma tela volta ([AiKeep]) e vai para [kept]; "removed" diz o que é para tirar mesmo.
  /// Uma parte quebrada fica como estava e vai para [skipped]; sem nada aproveitável lança [AiException].
  static Map<String, dynamic> mergeAnswer(Map<String, dynamic> r, Map<String, dynamic> base, List<String> skipped, {List<String>? kept, Set<String> broken = const {}}) {
    final j = Map<String, dynamic>.from(jsonDecode(jsonEncode(base)) as Map);
    final parts = r['parts'] is List ? r['parts'] as List : const [];
    final removed = [for (final x in (r['removed'] as List? ?? const [])) '$x'.trim()];
    final back = kept ?? <String>[];
    Map<String, dynamic> withOld(String key, Map<String, dynamic> now) {
      final old = (base[key] as List? ?? const []).whereType<Map>().where((x) => x['name'] == now['name']).firstOrNull;
      return old == null ? now : AiKeep('${now['name']}', removed, back, broken: broken).merge(_copy(old), now);
    }

    var used = false;
    final rawProject = '${r['projectJson'] ?? ''}'.trim();
    if (rawProject.isNotEmpty || r['projectJson'] is Map) {
      final d = _decodeLoose(r['projectJson']);
      if (d == null) {
        if (parts.isEmpty) throw AiException('A IA não devolveu o projeto num formato válido. Tente de novo ou peça algo menor.');
        skipped.add('Os campos gerais do projeto vieram com erro e ficaram como estavam.');
      } else {
        final now = AiBlocks.fixJson(d) as Map<String, dynamic>;
        _keepGeneral(base, now, removed, back);
        for (final key in ['screens', 'customViews']) {
          if (now[key] is List) now[key] = [for (final x in (now[key] as List).whereType<Map>()) withOld(key, Map<String, dynamic>.from(x))];
        }
        j.addAll(now);
        used = true;
      }
    }
    for (final part in parts) {
      if (part is! Map) continue;
      var name = '${part['name'] ?? ''}'.trim();
      final loose = _decodeLoose(part['json']);
      final s = loose == null ? null : AiBlocks.fixJson(loose) as Map<String, dynamic>;
      if (s == null) {
        skipped.add('A parte "$name" veio com erro e ficou como estava.');
        continue;
      }
      if (name.isEmpty) name = '${s['name'] ?? ''}'.trim();
      if (name.isEmpty) continue;
      s['name'] = name;
      bool has(String k) => (j[k] as List? ?? const []).any((x) => x is Map && x['name'] == name);
      final key = has('customViews') ? 'customViews' : 'screens';
      final list = List<Object?>.from(j[key] as List? ?? const []);
      final i = list.indexWhere((x) => x is Map && x['name'] == name);
      if (i >= 0) {
        list[i] = withOld(key, s);
      } else {
        list.add(s);
      }
      j[key] = list;
      used = true;
    }
    // telas que o pedido mandou apagar (sem a permissão "Remover telas", elas voltam em _enforce)
    for (final key in ['screens', 'customViews']) {
      if (j[key] is List && removed.isNotEmpty) j[key] = [for (final x in j[key] as List) if (x is! Map || x['name'] == 'main' || !removed.contains('${x['name']}')) x];
    }
    if (!used && rawProject.isEmpty && parts.isEmpty) {
      throw AiException('A IA não devolveu nenhuma mudança. Tente de novo ou peça algo mais direto.');
    }
    return j;
  }

  static Map<String, dynamic> _copy(Map m) => Map<String, dynamic>.from(jsonDecode(jsonEncode(m)) as Map);

  /// Campos gerais: a IA devolve só o arquivo, a permissão ou o bloco novo, e os outros não podem sumir por isso.
  static void _keepGeneral(Map<String, dynamic> old, Map<String, dynamic> now, List<String> removed, List<String> back) {
    for (final k in ['javaFiles', 'resFiles']) {
      if (now[k] == null || old[k] is! Map) continue;
      final files = {...(now[k] is Map ? now[k] as Map : const {})};
      for (final e in (old[k] as Map).entries) {
        if (files.containsKey(e.key) && '${files[e.key] ?? ''}'.trim().isNotEmpty || removed.contains('${e.key}')) continue;
        files[e.key] = e.value;
      }
      now[k] = files;
    }
    if (now['permissions'] is List) {
      now['permissions'] = {...(old['permissions'] as List? ?? const []).where((x) => !removed.contains('$x')), ...now['permissions'] as List}.toList();
    }
    for (final (k, what) in [('customBlocks', ''), ('customViews', 'Custom View')]) {
      if (now[k] is! List) continue;
      final list = [...now[k] as List];
      for (final o in (old[k] as List? ?? const []).whereType<Map>()) {
        if (list.any((x) => x is Map && x['name'] == o['name']) || removed.contains('${o['name']}')) continue;
        list.add(o);
        if (what.isNotEmpty) back.add('$what "${o['name']}"');
      }
      now[k] = list;
    }
    // trechos do manifesto: se o novo não repete nada do antigo, é um acréscimo
    for (final k in ['manifestApp', 'manifestTop']) {
      final a = '${old[k] ?? ''}'.trim(), b = '${now[k] ?? ''}'.trim();
      if (now[k] == null || a.isEmpty || removed.contains(k)) continue;
      final names = RegExp(r'android:name="([^"]+)"').allMatches(a).map((m) => m[1]!);
      if (b.isEmpty) {
        now[k] = a;
      } else if (!b.contains(a) && !names.any(b.contains)) {
        now[k] = '$a\n$b';
      }
    }
  }

  static AiProposal _finish(Map<String, dynamic> j, Map<String, dynamic> r, AppProject p, AiPermissions perm, List<String> skipped, {List<String> before = const []}) {
    // o que nunca muda
    final old = p.toJson();
    // partes que a IA esqueceu de devolver ficam como estavam (antes sumiam: blocos, Java, recursos…)
    for (final e in old.entries) {
      j.putIfAbsent(e.key, () => e.value);
    }
    for (final k in ['id', 'packageName', 'versionName', 'versionCode', 'icon', 'updatedAt', ..._binary]) {
      if (old.containsKey(k)) {
        j[k] = old[k];
      } else {
        j.remove(k);
      }
    }
    AppProject q;
    try {
      q = AppProject.fromJson(j);
    } catch (e) {
      throw AiException('O projeto devolvido pela IA tem erro: $e');
    }

    final blocked = <String>[...skipped];
    _enforce(p, q, perm, blocked);
    q.link();
    for (final s in q.screens) {
      _fixIds(s);
    }
    // busca em API que o pedido precisa: a IA escolhe qual, o Criador monta os blocos
    final apiNotes = <String>[];
    if ((r['apis'] as List? ?? const []).isNotEmpty) {
      if (perm.layout && perm.logic && perm.newBlocks) {
        ApiApps.connect(q, r['apis'], apiNotes, known: p);
      } else {
        blocked.add('Busca em API não foi criada: precisa de "Componentes", "Ações" e "Criar blocos novos" ligados.');
      }
    }
    // antes dos consertos automáticos: só o que a IA mexeu no visual
    final restyled = {
      for (final s in [...q.screens, ...q.customViews])
        if ((p.screen(s.name) ?? p.customView(s.name)) case final old when old == null || _shape(old) != _shape(s)) s.name,
    };
    // telas que os botões abrem e variáveis Intent que faltaram
    final added = perm.screens ? AiAppBuilder.complete(q, reportIdle: false, known: p) : const <String>[];
    // conserta enganos comuns nos blocos (e a IA aprende com eles)
    final repaired = [...AiAppBuilder.repairBlocks(q), ...AiWiring.complete(q), ..._blueprint(p, q, restyled)];
    unawaited(AiMemory.instance.learnFromNotes(repaired));
    // fotos fictícias dos cards (o desenho entra já; a foto de exemplo vem depois, em ask)
    final pics = SampleImage.listFrom(r['images']).where((x) => !p.images.containsKey(x.name)).toList();
    final picsAdded = SampleImages.addPlaceholders(q, pics) > 0;

    // os blocos novos precisam estar registrados para checar o projeto
    useProjectBlocks(q.customBlocks);
    final problems = CodeGen.problems(q);
    useProjectBlocks(p.customBlocks);

    return AiProposal(
      diagnosis: [...(r['diagnosis'] as List? ?? const []).map((e) => '$e'.trim()).where((e) => e.isNotEmpty)],
      summary: '${r['summary'] ?? ''}'.trim(),
      changes: [...before, ...(r['changes'] as List? ?? const []).map((e) => '$e'.trim()).where((e) => e.isNotEmpty), ...added, ...repaired],
      project: q,
      diff: [...apiNotes, ...diff(p, q), if (picsAdded) 'Imagens de exemplo: ${pics.map((x) => x.name).join(', ')}'],
      problems: problems,
      blocked: blocked,
    )..lost = perm.logic ? AiKeep.lost(p, q, [for (final x in (r['removed'] as List? ?? const [])) '$x']) : const [];
  }

  /// Gabarito só nas telas novas e nas que a IA mexeu no visual ([restyled]): as outras não mudam de aparência.
  static List<String> _blueprint(AppProject p, AppProject q, Set<String> restyled) {
    q.link();
    return [
      for (final s in [...q.screens, ...q.customViews])
        if (restyled.contains(s.name) || (p.screen(s.name) ?? p.customView(s.name)) == null)
          for (final i in AiBlueprint.validateScreen(s,
              isItem: q.customViews.contains(s), ai: (p.screen(s.name) ?? p.customView(s.name)) == null && !q.freeLayout))
            i.note,
    ];
  }

  /// Desfaz o que a IA mudou sem permissão.
  static void _enforce(AppProject p, AppProject q, AiPermissions perm, List<String> blocked) {
    if (!perm.screens) {
      final oldNames = p.screens.map((s) => s.name).toSet();
      final extra = q.screens.where((s) => !oldNames.contains(s.name)).map((s) => s.name).toList();
      if (extra.isNotEmpty) {
        q.screens.removeWhere((s) => extra.contains(s.name));
        blocked.add('Telas novas não foram criadas (${extra.join(', ')}).');
      }
    }
    if (!perm.removeScreens) {
      final gone = p.screens.where((s) => q.screen(s.name) == null).toList();
      if (gone.isNotEmpty) {
        for (final s in gone) {
          q.screens.insert(p.screens.indexOf(s).clamp(0, q.screens.length), AppScreen.fromJson(s.toJson()));
        }
        blocked.add('Telas não foram removidas (${gone.map((s) => s.name).join(', ')}).');
      }
    }
    // "Meus blocos" que a IA não devolveu continuam (ela só cria e muda blocos; apagar é com você)
    for (final b in p.customBlocks) {
      if (!q.customBlocks.any((x) => x.name == b.name)) q.customBlocks.add(CustomBlock.fromJson(b.toJson()));
    }
    if (!perm.newBlocks) {
      final oldNames = p.customBlocks.map((b) => b.name).toSet();
      final extra = q.customBlocks.where((b) => !oldNames.contains(b.name)).toList();
      if (extra.isNotEmpty) {
        q.customBlocks
          ..clear()
          ..addAll(p.customBlocks.map((b) => CustomBlock.fromJson(b.toJson())));
        blocked.add('Blocos novos não foram criados (${extra.map((b) => b.name).join(', ')}).');
      }
    }
    var layoutUndone = false, logicUndone = false;
    for (final qs in q.screens) {
      final ps = p.screen(qs.name);
      if (ps == null) continue;
      if (!perm.layout) {
        // volta componentes e layouts; a lógica nova da IA continua onde o componente existe
        if (_shape(ps) != _shape(qs) || ps.title != qs.title) layoutUndone = true;
        final logic = {for (final c in qs.all) c.id: c.events};
        qs.components
          ..clear()
          ..addAll(ps.components.map((c) => c.copy()));
        qs.title = ps.title;
        if (perm.logic) {
          for (final c in qs.all) {
            final ev = logic[c.id];
            if (ev != null) {
              c.events
                ..clear()
                ..addAll(ev);
            }
          }
        }
      }
      if (!perm.logic) {
        final pl = {for (final c in ps.all) c.id: c};
        String logicOf(AppScreen s) => jsonEncode([
              s.onOpen.map((a) => a.toJson()).toList(),
              s.vars.map((v) => v.toJson()).toList(),
              for (final c in s.all) _ev(c),
            ]);
        final before = logicOf(qs);
        qs.onOpen = ps.onOpen.map((a) => a.copy()).toList();
        for (final c in qs.all) {
          final old = pl[c.id];
          c.events
            ..clear()
            ..addAll({for (final e in (old?.events ?? const <EventType, List<AppAction>>{}).entries) e.key: e.value.map((a) => a.copy()).toList()});
        }
        qs.vars
          ..clear()
          ..addAll(ps.vars.map((v) => ScreenVar.fromJson(v.toJson())));
        if (before != logicOf(qs)) logicUndone = true;
      }
    }
    // recursos do projeto: Java/permissões/manifesto contam como lógica; recursos XML e fundo da tela como layout
    String mj(Map m) => jsonEncode(m);
    if (!perm.logic) {
      if (mj(p.javaFiles) != mj(q.javaFiles) || p.permissions.join(',') != q.permissions.join(',') ||
          p.manifestApp != q.manifestApp || p.manifestTop != q.manifestTop) {
        logicUndone = true;
      }
      q
        ..javaFiles = Map.of(p.javaFiles)
        ..permissions = List.of(p.permissions)
        ..manifestApp = p.manifestApp
        ..manifestTop = p.manifestTop;
    }
    if (!perm.layout) {
      if (mj(p.resFiles) != mj(q.resFiles) || p.useAndroidx != q.useAndroidx || p.material3 != q.material3) layoutUndone = true;
      q
        ..resFiles = Map.of(p.resFiles)
        ..useAndroidx = p.useAndroidx
        ..material3 = p.material3
        ..themePalette = p.themePalette
        ..secondaryColor = p.secondaryColor
        ..tertiaryColor = p.tertiaryColor
        ..highContrast = p.highContrast
        ..dynamicColors = p.dynamicColors;
      for (final qs in q.screens) {
        final ps = p.screen(qs.name);
        if (ps == null) continue;
        qs
          ..rootScroll = ps.rootScroll
          ..rootPadding = ps.rootPadding
          ..background = ps.background;
      }
    }
    // só o que é válido passa
    q.javaFiles.removeWhere((k, _) => !AppProject.validJavaFile.hasMatch(k));
    q.resFiles.removeWhere((k, v) => !AppProject.validResFile.hasMatch(k) || !v.trimLeft().startsWith('<'));
    q.permissions.removeWhere((x) => !AppProject.validPermission.hasMatch(x));
    if (layoutUndone) blocked.add('Mudanças em componentes e layouts foram desfeitas (sem permissão).');
    if (logicUndone) blocked.add('Mudanças em ações, blocos e variáveis foram desfeitas (sem permissão).');
  }

  /// Componentes sem os eventos (para comparar só o visual).
  static String _shape(AppScreen s) => jsonEncode(s.components.map((c) {
        Map<String, dynamic> strip(Map<String, dynamic> j) => {
              for (final e in j.entries)
                if (e.key != 'events') e.key: e.key == 'children' ? (e.value as List).map((x) => strip(Map<String, dynamic>.from(x as Map))).toList() : e.value,
            };
        return strip(c.toJson());
      }).toList());

  /// Ids de componentes repetidos ou inválidos ganham um novo nome. Um id válido fica como está, mesmo com letra
  /// maiúscula (comum nos .swb importados): os blocos da tela usam ele assim.
  static void _fixIds(AppScreen s) {
    final seen = <String>{};
    for (final c in s.all) {
      var id = AppComponent.validId.hasMatch(c.id) ? c.id : c.id.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_');
      if (!RegExp(r'^[A-Za-z]').hasMatch(id)) id = 'c_$id';
      if (id == 'raiz') id = 'raiz_1';
      final base = id;
      var n = 2;
      while (seen.contains(id)) {
        id = '$base$n';
        n++;
      }
      seen.add(id);
      c.id = id;
    }
  }

  /// O que mudou, em português simples.
  static List<String> diff(AppProject a, AppProject b) {
    final out = <String>[];
    if (a.name != b.name) out.add('Nome do app: "${a.name}" → "${b.name}"');
    if (a.color != b.color) out.add('Cor do app mudou');
    if (a.darkTheme != b.darkTheme) out.add(b.darkTheme ? 'Tema escuro ligado' : 'Tema escuro desligado');
    void files(String what, Map<String, String> x, Map<String, String> y) {
      for (final k in y.keys) {
        if (!x.containsKey(k)) {
          out.add('$what novo: $k');
        } else if (x[k] != y[k]) {
          out.add('$what alterado: $k');
        }
      }
      for (final k in x.keys) {
        if (!y.containsKey(k)) out.add('$what removido: $k');
      }
    }
    files('Arquivo Java', a.javaFiles, b.javaFiles);
    files('Recurso XML', a.resFiles, b.resFiles);
    for (final x in b.permissions) {
      if (!a.permissions.contains(x)) out.add('Permissão nova: $x');
    }
    for (final x in a.permissions) {
      if (!b.permissions.contains(x)) out.add('Permissão removida: $x');
    }
    if (a.manifestApp != b.manifestApp || a.manifestTop != b.manifestTop) out.add('AndroidManifest (trechos extras) mudou');
    if (a.useAndroidx != b.useAndroidx) out.add(b.useAndroidx ? 'AppCompat/Material (AndroidX) ligado' : 'AppCompat/Material (AndroidX) desligado');
    for (final s in b.screens) {
      if (a.screen(s.name) == null) out.add('Tela nova: ${s.name}');
    }
    for (final s in a.screens) {
      if (b.screen(s.name) == null) out.add('Tela removida: ${s.name}');
    }
    for (final sb in b.screens) {
      final sa = a.screen(sb.name);
      if (sa == null) continue;
      final ca = {for (final c in sa.all) c.id: c};
      final cb = {for (final c in sb.all) c.id: c};
      final n = sb.name;
      if (sa.title != sb.title) out.add('$n: título → "${sb.title}"');
      for (final id in cb.keys.where((k) => !ca.containsKey(k))) {
        out.add('$n: componente novo "$id" (${cb[id]!.type.label})');
      }
      for (final id in ca.keys.where((k) => !cb.containsKey(k))) {
        out.add('$n: componente removido "$id"');
      }
      for (final id in cb.keys.where(ca.containsKey)) {
        final x = ca[id]!, y = cb[id]!;
        final props = <String>[];
        if (x.type != y.type) props.add('tipo');
        if (x.text != y.text) props.add('texto');
        if (x.hint != y.hint) props.add('dica');
        if (x.textSize != y.textSize) props.add('tamanho do texto');
        if (x.bold != y.bold) props.add('negrito');
        if (x.color != y.color || x.background != y.background) props.add('cores');
        if (x.buttonLook != y.buttonLook) props.add('estilo do botão');
        if (x.align != y.align) props.add('alinhamento');
        if (x.height != y.height) props.add('altura');
        if (x.padding != y.padding && y.type.isContainer) props.add('espaço interno');
        if (x.weight != y.weight) props.add('peso');
        if (x.items != y.items || x.saveItems != y.saveItems) props.add('itens');
        if (props.isNotEmpty) out.add('$n: "$id" mudou ${props.join(', ')}');
        if (_ev(x) != _ev(y)) out.add('$n: eventos de "$id" mudaram');
        final px = sa.parentOf(x)?.id, py = sb.parentOf(y)?.id;
        if (px != py) out.add('$n: "$id" foi para ${py == null ? 'a tela' : 'dentro de "$py"'}');
      }
      if (jsonEncode(sa.onOpen.map((e) => e.toJson()).toList()) != jsonEncode(sb.onOpen.map((e) => e.toJson()).toList())) {
        out.add('$n: ações ao abrir a tela mudaram');
      }
      final va = sa.vars.map((v) => v.name).toSet();
      for (final v in sb.vars.where((v) => !va.contains(v.name))) {
        out.add('$n: variável nova "${v.name}" (${v.kind.label})');
      }
      String order(AppScreen s) => s.all.map((c) => c.id).join(',');
      if (out.where((l) => l.startsWith('$n:')).isEmpty && order(sa) != order(sb)) out.add('$n: ordem dos componentes mudou');
    }
    final ba = {for (final c in a.customBlocks) c.name: c};
    for (final c in b.customBlocks) {
      final old = ba[c.name];
      if (old == null) {
        out.add('Bloco novo: ${c.name} ("${c.spec}")');
      } else if (jsonEncode(old.toJson()) != jsonEncode(c.toJson())) {
        out.add('Bloco mudou: ${c.name}');
      }
    }
    for (final c in a.customBlocks) {
      if (!b.customBlocks.any((x) => x.name == c.name)) out.add('Bloco removido: ${c.name}');
    }
    return out;
  }

  static String _ev(AppComponent c) =>
      jsonEncode({for (final e in c.events.entries) e.key.name: e.value.map((a) => a.toJson()).toList()});

  /// Aplica a proposta no projeto. A cópia de antes fica guardada no aparelho, para desfazer mesmo depois de
  /// fechar o app; com [request], o pedido entra na conversa do projeto.
  static Future<void> apply(AppProject p, AiProposal r, {String request = ''}) async {
    final old = undo[p.id] = p.toJson();
    _copyInto(p, r.project);
    await Storage.instance.writeAi(p.id, AiSaved.desfazer, old);
    final done = r.summary.isEmpty ? r.diff.take(4).join('; ') : r.summary;
    // um registro por mudança, mesmo sem pedido escrito: "Desfazer" tira o último
    await _saveTurns(p, [...await turns(p), AiTurn(request.trim().isEmpty ? 'Mudança sem pedido escrito' : request.trim(), done)]);
  }

  static bool canUndo(AppProject p) => undo.containsKey(p.id) || Storage.instance.hasAi(p.id, AiSaved.desfazer);

  /// Volta o projeto para antes da última mudança da IA. false = a cópia não existe mais ou está quebrada.
  static Future<bool> revert(AppProject p) async {
    final Object? j = undo.remove(p.id) ?? await Storage.instance.readAi(p.id, AiSaved.desfazer);
    AppProject? old;
    try {
      if (j is Map) old = AppProject.fromJson(Map<String, dynamic>.from(j));
    } catch (_) {
      // cópia quebrada: o projeto fica como está
    }
    if (old != null) _copyInto(p, old);
    await Storage.instance.writeAi(p.id, AiSaved.desfazer, null);
    if (old == null) return false;
    // a mudança desfeita não pode ir para a IA como "já aplicada"
    final t = await turns(p);
    if (t.isNotEmpty) await _saveTurns(p, t.sublist(0, t.length - 1));
    return true;
  }

  /// Quantos pedidos a conversa guarda, e quantos (os mais novos) vão junto com um pedido novo.
  static const maxTurns = 30, sentTurns = 8;

  /// Conversa guardada do projeto, do mais antigo para o mais novo.
  static Future<List<AiTurn>> turns(AppProject p) async {
    final l = await Storage.instance.readAi(p.id, AiSaved.conversa);
    return [
      for (final m in (l is List ? l : const []))
        if (m is Map) AiTurn('${m['pedido'] ?? ''}', '${m['feito'] ?? ''}'),
    ];
  }

  static Future<void> clearTurns(AppProject p) => Storage.instance.writeAi(p.id, AiSaved.conversa, null);

  static Future<void> _saveTurns(AppProject p, List<AiTurn> t) => Storage.instance.writeAi(p.id, AiSaved.conversa, [
        for (final x in t.skip(t.length > maxTurns ? t.length - maxTurns : 0))
          {'pedido': PromptSanitizer.redactText(x.request), 'feito': PromptSanitizer.redactText(x.done)},
      ]);

  /// O pedido com a conversa antes dele ("Pedido novo:" separa o que é de agora).
  static String withTurns(List<AiTurn> t, String request) => t.isEmpty
      ? request
      : 'Conversa até aqui (já aplicado no projeto; mantenha tudo isso funcionando):\n'
          '${t.skip(t.length > sentTurns ? t.length - sentTurns : 0).map((h) => '- pedido: ${h.request}\n  feito: ${h.done}').join('\n')}'
          '\n\nPedido novo: $request';

  static void _copyInto(AppProject p, AppProject q) {
    p
      ..name = q.name
      ..color = q.color
      ..darkTheme = q.darkTheme
      ..freeLayout = q.freeLayout
      ..crashScreen = q.crashScreen
      ..screens = q.screens
      ..customViews = q.customViews
      ..customBlocks = q.customBlocks
      ..javaFiles = q.javaFiles
      ..resFiles = q.resFiles
      ..permissions = q.permissions
      ..manifestApp = q.manifestApp
      ..manifestTop = q.manifestTop
      ..useAndroidx = q.useAndroidx
      ..material3 = q.material3
      ..themePalette = q.themePalette
      ..secondaryColor = q.secondaryColor
      ..tertiaryColor = q.tertiaryColor
      ..highContrast = q.highContrast
      ..dynamicColors = q.dynamicColors
      ..images = q.images
      ..sounds = q.sounds // antes ficavam de fora: sons e assets trazidos pela IA sumiam
      ..fonts = q.fonts
      ..assets = q.assets
      ..updatedAt = DateTime.now();
    p.link(); // telas novas passam a pertencer a este projeto (includes e Custom Views)
    useProjectBlocks(p.customBlocks);
  }
}
