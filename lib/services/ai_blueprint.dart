import '../models/app_project.dart';
import '../models/blocks.dart';
import 'codegen.dart';
import 'storage.dart';

/// Um problema achado pelo gabarito (código fixo, onde e o que é).
class ValidationIssue {
  const ValidationIssue({
    required this.code,
    required this.message,
    required this.path,
    this.screen = '',
    this.blocking = false,
    this.fixed = false,
  });

  final String code;
  final String message;

  /// tela/id (ex.: main/botao_enviar).
  final String path;
  final String screen;

  /// Quebra o APK (ou some com widgets) se não for corrigido.
  final bool blocking;

  /// Já foi corrigido pela correção automática.
  final bool fixed;

  /// Trava a build: quebra e não foi corrigido.
  bool get isBlocking => blocking && !fixed;

  /// Linha em português para mostrar ao criador.
  String get note => fixed ? '$screen: $message' : '$screen (${isBlocking ? 'erro' : 'aviso'}): $message';

  @override
  String toString() => '[${isBlocking ? 'BLOCK' : fixed ? 'FIXED' : 'WARN'}] $code @ $path: $message';
}

class ValidationReport {
  const ValidationReport(this.issues);
  final List<ValidationIssue> issues;

  bool get isValid => !issues.any((i) => i.isBlocking);
  List<ValidationIssue> get blockers => issues.where((i) => i.isBlocking).toList();
  List<ValidationIssue> get fixed => issues.where((i) => i.fixed).toList();
  List<ValidationIssue> get warnings => issues.where((i) => !i.isBlocking && !i.fixed).toList();
}

/// Gabarito da IA: um funil de etapas que a IA segue ao montar telas e lógica, e a conferência
/// (com correção automática, se ligada em Configurações) do que ela mesma devolveu.
/// As regras vêm dos próprios tipos de componente, então ficam sempre iguais às do editor.
class AiBlueprint {
  AiBlueprint._();

  /// Chave em Configurações: corrigir sozinho o que foge do gabarito (padrão: ligada).
  static const settingKey = 'aiAutoFix';
  static bool get autoFix {
    try {
      return Storage.instance.settings[settingKey] != false;
    } catch (_) {
      return true;
    }
  }

  /// Etapas do funil, na ordem (também aparecem na página "Gabarito da IA").
  static const steps = <(String, String)>[
    ('0. Referência', 'Código do Sketchware Pro (ou de .swb/.zip) serve só para entender o padrão. Reescreva a lógica usando '
        'estritamente os types desta tabela, os blocos da lista e os componentes/variáveis do projeto; nunca copie classes, '
        'bibliotecas ou ids de lá.'),
    ('1. Telas', 'Liste as telas (a primeira é "main", nomes minúsculos com _). Cada botão que leva a outro lugar abre uma tela que existe.'),
    ('2. Estrutura', 'Monte a árvore: só os layouts da tabela guardam "children". Widget comum nunca tem children.'),
    ('3. Tamanhos', 'Na Linear (H) e Scroll (H) a largura vem do conteúdo: para dividir o espaço use weight (nunca width "match"). '
        'Na Linear (V) use weight só se ela tiver altura fixa ou ocupar a tela; dentro de Scroll (V) não use weight nem height -1. '
        'Scroll dentro de Scroll da mesma direção não pode. '
        'Se a tela tem um Linear (V) ou Cartão de fora (a "página"), ele usa height -1 para ocupar a tela inteira; '
        'uma lista dentro dele fica sem height e ocupa o resto, e o que vem depois (ex.: campo e botão de enviar do chat) fica no fim da tela.'),
    ('4. Ids', 'Ids únicos na tela, minúsculos, começando com letra, sem palavras do Java (new, class, switch, default…).'),
    ('5. Eventos', 'Cada widget só recebe os eventos da tabela. Lógica de lista vai na lista; de botão, no botão.'),
    ('6. Blocos', 'Use só blocos da lista e componentes/variáveis que existem na tela. Lista e posição na ordem do bloco.'),
    ('7. Conferir', 'Antes de responder, revise as etapas 0 e 2 a 6 e corrija o que fugiu do gabarito.'),
  ];

  /// Linha da tabela: tipo, se guarda outros dentro e eventos aceitos.
  static String _row(CompType t) =>
      '${t.name} | ${t.isContainer ? 'sim' : 'não'} | ${t.events.isEmpty ? '-' : t.events.map((e) => e.name).join(', ')}';

  /// Texto para o prompt da IA (createApp, editScreen e Assistente).
  static String get forPrompt => '''
GABARITO (siga as etapas na ordem; o Criador confere e corrige o que fugir dele):
${steps.map((s) => '${s.$1}: ${s.$2}').join('\n')}
Tabela (type | guarda children | eventos aceitos):
${CompType.values.map(_row).join('\n')}''';

  static const javaWords = {
    'abstract', 'assert', 'boolean', 'break', 'byte', 'case', 'catch', 'char', 'class', 'const', 'continue', 'default', //
    'do', 'double', 'else', 'enum', 'extends', 'final', 'finally', 'float', 'for', 'goto', 'if', 'implements', 'import',
    'instanceof', 'int', 'interface', 'long', 'native', 'new', 'package', 'private', 'protected', 'public', 'return',
    'short', 'static', 'strictfp', 'super', 'switch', 'synchronized', 'this', 'throw', 'throws', 'transient', 'try',
    'void', 'volatile', 'while', 'true', 'false', 'null', 'var', 'record', 'yield',
  };

  /// Confere o projeto pelo gabarito. Com [fix] (padrão: a chave de Configurações) conserta;
  /// sem, só devolve os avisos. Devolve uma linha por problema.
  static List<String> apply(AppProject p, {bool? fix}) => validate(p, fix: fix, ai: true).issues.map((i) => i.note).toList();

  /// Confere uma tela (também usada no "Melhorar tela com IA").
  static List<String> applyScreen(AppScreen s, {bool? fix, bool isItem = false}) =>
      validateScreen(s, fix: fix, isItem: isItem, ai: true).map((i) => i.note).toList();

  /// Relatório do projeto inteiro (o mesmo usado antes da build para travar o que quebra o APK).
  /// [ai]: o que a IA acabou de criar (também ajusta a "página" para ocupar a tela inteira).
  static ValidationReport validate(AppProject p, {bool? fix, bool ai = false}) {
    final doFix = fix ?? autoFix;
    p.link();
    return ValidationReport([
      for (final s in [...p.screens, ...p.customViews])
        ...validateScreen(s, fix: doFix, isItem: p.customViews.contains(s), ai: ai && !p.freeLayout),
    ]);
  }

  /// Profundidade máxima de layouts uns dentro dos outros (como o maxDepth do contrato do Daniel).
  static const maxDepth = 12;
  static const _fakePrefixes = ['fake_', 'stub_', 'todo_', 'mock_'];
  static final _fakeCode = RegExp(r'^\s*(//\s*)?(todo|fixme|stub|fake|mock)\b|^\s*$', caseSensitive: false);

  static List<ValidationIssue> validateScreen(AppScreen s, {bool? fix, bool isItem = false, bool ai = false}) {
    final doFix = fix ?? autoFix;
    final notes = <ValidationIssue>[];
    void note(String code, String id, String m, {bool block = false, bool fixable = true}) => notes.add(ValidationIssue(
          code: code,
          message: m,
          path: id.isEmpty ? s.name : '${s.name}/$id',
          screen: s.name,
          blocking: block,
          fixed: doFix && fixable,
        ));

    // etapa 2: children só em layouts (senão somem no APK): sobem para o lado do widget
    void lift(List<AppComponent> l) {
      for (var i = 0; i < l.length; i++) {
        final c = l[i];
        if (!c.type.isContainer && c.children.isNotEmpty) {
          note('CHILDREN_IN_WIDGET', c.id, '${c.id} (${c.type.label}) não guarda widgets dentro; ${c.children.length} foram para o lado dele.', block: true);
          if (doFix) {
            l.insertAll(i + 1, c.children);
            c.children = [];
          }
        }
        lift(c.children);
      }
    }

    lift(s.components);

    // etapa 3a (só no que a IA cria): a "página" (único Linear (V)/Cartão de fora) ocupa a tela inteira.
    // Antes ela ficava do tamanho do conteúdo (sobrava branco embaixo) e a lista do chat ficava com 300dp,
    // deixando o campo de mensagem no meio da tela em vez de no fim.
    if (ai && !isItem && !s.rootScroll && s.components.length == 1) {
      final page = s.components.first;
      if ((page.type == CompType.linearV || page.type == CompType.card) && page.height == 0 && page.weight <= 0) {
        note('PAGE_NOT_FULL', page.id, '${page.id} é a página da tela e ficava menor que a tela; agora ocupa a tela inteira.');
        if (doFix) page.height = -1;
      }
      if (CodeGen.fullPage(page) && !page.children.any(CodeGen.growsInPage)) {
        final list = page.children
            .where((c) => ((c.type.hasItemLayout && c.type != CompType.spinner) || c.type == CompType.web) && c.height > 0)
            .firstOrNull;
        if (list != null) {
          note('LIST_FIXED_IN_PAGE', list.id, '${list.id} tinha altura fixa (${list.height.round()}dp); agora ocupa o resto da tela.');
          if (doFix) list.height = 0;
        }
      }
    }

    // etapa 3: tamanhos de acordo com o layout de cima
    final rootScrolls = CodeGen.rootScrolls(s, item: isItem);
    void sizes(List<AppComponent> l, AppComponent? parent, [int depth = 1]) {
      final row = parent != null && parent.type.isRow;
      final inScrollV = parent?.type == CompType.scrollV || (parent == null && rootScrolls);
      final linearV = parent == null || parent.type == CompType.linearV;
      final linear = parent == null || parent.type == CompType.linearV || parent.type == CompType.linearH || parent.type == CompType.radioGroup || _scroll(parent.type);
      for (final c in l) {
        if (depth == maxDepth + 1 && c.children.isNotEmpty) {
          note('MAX_DEPTH_EXCEEDED', c.id, '${c.id} passa de $maxDepth layouts um dentro do outro (fica lento e pode travar); simplifique.', fixable: false);
        }
        if (c.weight < 0) {
          note('LINEAR_INVALID_WEIGHT', c.id, '${c.id} com peso negativo; agora é 0.');
          if (doFix) c.weight = 0;
        }
        if (row && c.width.trim() == 'match') {
          note('LINEAR_MATCH_IN_ROW', c.id, '${c.id} com largura "match" dentro de ${parent.id} empurrava os outros para fora; agora divide o espaço (peso 1).');
          if (doFix) {
            c.width = '';
            if (c.weight <= 0 && parent.type == CompType.linearH) c.weight = 1;
          }
        }
        if (c.weight > 0 && !linear) {
          note('WEIGHT_WRONG_PARENT', c.id, '${c.id} tinha peso, mas ${parent.id} (${parent.type.label}) não usa peso; tirado.');
          if (doFix) c.weight = 0;
        } else if (c.weight > 0 && !row && (inScrollV || (parent?.type == CompType.scrollH))) {
          note('WEIGHT_IN_SCROLL', c.id, '${c.id} tinha peso dentro de rolagem (ficaria com altura 0, invisível); tirado.');
          if (doFix) c.weight = 0;
        } else if (c.weight > 0 && !row && linearV && parent != null && parent.height == 0 && parent.weight <= 0) {
          note('WEIGHT_IN_WRAP_LINEAR', c.id, '${c.id} tinha peso numa Linear (V) de altura automática (ficaria invisível); tirado.');
          if (doFix) c.weight = 0;
        } else if (c.weight > 0 && parent?.type == CompType.scrollH) {
          note('WEIGHT_IN_SCROLL', c.id, '${c.id} tinha peso dentro de Scroll (H); tirado.');
          if (doFix) c.weight = 0;
        }
        // a página cheia no topo de uma tela que rola é permitida (vira peso 1 com fillViewport)
        if (c.height == -1 && inScrollV && !(parent == null && CodeGen.fullPage(c))) {
          note('MATCH_IN_SCROLL', c.id, '${c.id} com altura "match" dentro de rolagem; agora é automática.');
          if (doFix) c.height = 0;
        }
        if (c.height < -1 || c.height > 3000) {
          note('INVALID_DIMENSION', c.id, '${c.id} com altura ${c.height.round()} inválida; agora é automática.');
          if (doFix) c.height = 0;
        }
        final w = c.width.trim();
        if (w.isNotEmpty && w != 'match' && w != 'wrap' && (int.tryParse(w) == null || int.parse(w) < 0 || int.parse(w) > 2000)) {
          note('INVALID_DIMENSION', c.id, '${c.id} com largura "$w" inválida; agora é a padrão.');
          if (doFix) c.width = '';
        }
        if (c.type.hasText && (c.textSize < 6 || c.textSize > 120)) {
          note('INVALID_TEXT_SIZE', c.id, '${c.id} com texto tamanho ${c.textSize.round()}; ajustado.');
          if (doFix) c.textSize = c.textSize <= 0 ? 16 : c.textSize.clamp(6, 120).toDouble();
        }
        if (c.padding < 0 || c.padding > 500) {
          note('INVALID_PADDING', c.id, '${c.id} com espaço interno ${c.padding}; ajustado.');
          if (doFix) c.padding = c.padding.clamp(0, 500);
        }
        if (c.margin < -1 || c.margin > 500) {
          note('INVALID_MARGIN', c.id, '${c.id} com margem ${c.margin}; ajustada.');
          if (doFix) c.margin = c.margin.clamp(-1, 500);
        }
        // scroll dentro de scroll da mesma direção trava a rolagem: o de dentro vira Linear
        if (parent != null && _scroll(c.type) && c.type == parent.type) {
          note('NESTED_SCROLL', c.id, '${c.id} era ${c.type.label} dentro de outro ${parent.type.label}; virou Linear.');
          if (doFix) c.type = c.type == CompType.scrollV ? CompType.linearV : CompType.linearH;
        }
        sizes(c.children, c, depth + 1);
      }
    }

    sizes(s.components, null);

    // etapa 4: ids únicos e que compilam
    final taken = <String>{for (final v in s.vars) v.name, 'raiz'};
    for (final c in s.all.where((c) => !c.isIncluded)) {
      var id = c.id;
      if (!AppComponent.validId.hasMatch(id)) {
        id = id.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_');
        if (!RegExp(r'^[a-z]').hasMatch(id)) id = 'c_$id';
      }
      if (javaWords.contains(id)) id = '${id}_1';
      final base = id;
      var n = 2;
      while (taken.contains(id)) {
        id = '${base}_$n';
        n++;
      }
      taken.add(id);
      if (id != c.id) {
        final dup = s.all.where((o) => o.id == c.id).length > 1;
        note(dup ? 'DUPLICATE_VIEW_ID' : 'INVALID_VIEW_ID', c.id, 'id "${c.id}" ${dup ? 'repetido' : 'inválido'}; agora é "$id".', block: true);
        if (doFix) {
          // repetido: as ações continuam no primeiro; inválido: as ações vão junto
          if (!dup) _renameRefs(s, c.id, id);
          c.id = id;
        }
      }
    }

    // etapa 5: só os eventos que o widget aceita
    for (final c in s.all.where((c) => !c.isIncluded)) {
      final bad = c.events.keys.where((e) => !c.type.events.contains(e) && (c.events[e]?.isNotEmpty ?? false)).toList();
      for (final e in bad) {
        note('EVENT_NOT_SUPPORTED', c.id, '${c.id} (${c.type.label}) não tem o evento "${e.label}"; ${doFix ? 'os blocos dele foram tirados' : 'os blocos dele não rodam'}.');
        if (doFix) c.events.remove(e);
      }
    }

    // etapa 6: ações de mentira (stub/TODO) e blocos que o gerador não conhece
    void acts(List<AppAction> l, String where) {
      for (final a in l) {
        if (a.type == ActionType.java && _fakeCode.hasMatch(a.code)) {
          note('FAKE_EVENT_ACTION', where, '$where: código Java vazio ou só "TODO"; a ação não faz nada.', fixable: false);
        }
        final b = a.block;
        if (b != null) {
          void visit(Block x) {
            final op = x.op.toLowerCase();
            if (_fakePrefixes.any(op.startsWith)) {
              note('FAKE_EVENT_ACTION', where, '$where: bloco "${x.op}" é de mentira (stub); tire ou troque por um bloco real.', block: true, fixable: false);
            } else if (findBlockDef(x.op) == null && !_specialOps.contains(x.op) && !(s.owner?.customBlocks.any((c) => c.name == x.op) ?? false)) {
              note('UNIMPLEMENTED_ACTION', where, '$where: bloco "${x.op}" não existe no Criador (vira comentário; use "Criar com IA os blocos que faltam").', fixable: false);
            }
            for (final y in x.params) {
              if (y is Block) visit(y);
            }
            acts(x.sub1, where);
            acts(x.sub2, where);
          }

          visit(b);
        }
        acts(a.then, where);
        acts(a.otherwise, where);
      }
    }

    acts(s.onOpen, 'ao abrir');
    acts(s.onFab, 'botão flutuante');
    for (final c in s.all.where((c) => !c.isIncluded)) {
      for (final e in c.events.entries) {
        acts(e.value, '${c.id}.${e.key.name}');
      }
    }
    for (final v in s.vars) {
      for (final e in v.events.entries) {
        acts(e.value, '${v.name}.${e.key}');
      }
    }
    for (final f in s.funcs) {
      acts(f.actions, f.name);
    }
    return notes;
  }

  static const _specialOps = {'definedFunc', 'getVar', 'getArg', 'javaOff'};

  static bool _scroll(CompType t) => t == CompType.scrollV || t == CompType.scrollH;

  static void _renameRefs(AppScreen s, String old, String n) {
    void block(Block b) {
      for (var i = 0; i < b.params.length; i++) {
        final x = b.params[i];
        if (x == old) b.params[i] = n;
        if (x is Block) block(x);
      }
    }

    for (final a in CodeGen.actionsOf(s)) {
      if (a.target == old) a.target = n;
      if (a.type == ActionType.ifCond && a.cond == 'marcado' && a.text == old) a.text = n;
      a.text = a.text.replaceAll('{$old}', '{$n}');
      a.text2 = a.text2.replaceAll('{$old}', '{$n}');
      if (a.block != null) block(a.block!);
    }
  }
}
