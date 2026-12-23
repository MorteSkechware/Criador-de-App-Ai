import '../models/app_project.dart';
import '../models/blocks.dart';
import 'block_java.dart';
import 'codegen.dart';
import 'java_draft.dart';

/// Liga o que a IA deixou solto nos blocos: escolhas vazias ("falta escolher…"), variáveis, listas e
/// componentes usados mas não criados. Só para o que a IA fez: num projeto importado isso esconderia erros.
/// Onde não dá para saber a escolha certa, nada muda e o problema continua aparecendo.
class AiWiring {
  AiWiring._();

  static const _lists = {VarKind.listNum, VarKind.listStr, VarKind.listMap};

  /// Valores e listas: criar um vazio só esconderia que falta a lógica que o preenche.
  static const _data = {VarKind.boolean, VarKind.number, VarKind.string, VarKind.map, ..._lists};

  /// Precisam de outra coisa pronta (um layout, as páginas, o código): não dá para criar só pelo nome.
  static const _manual = {VarKind.custom, VarKind.bottomSheet, VarKind.floatingMenu, VarKind.fragmentAdapter};

  static const _names = {
    VarKind.intent: 'intent', VarKind.file: 'dados', VarKind.timer: 'tempo', VarKind.requestNetwork: 'api', //
    VarKind.dialog: 'dialogo', VarKind.calendar: 'calendario',
  };

  static List<VarKind> _kindsOf(String menu) =>
      menu == 'list' ? _lists.toList() : [for (final k in VarKind.values) if (k.menu == menu && !_manual.contains(k)) k];

  static List<String> complete(AppProject p) {
    p.link();
    // antes de tudo: o Java arrumado diz quais variáveis existem
    final notes = JavaDraft.fix(p);
    for (final s in [...p.screens, ...p.customViews]) {
      final events = <_Event>[
        _Event(s, s.onOpen),
        _Event(s, s.onFab),
        for (final f in s.funcs) _Event(s, f.actions, args: {for (final (_, n) in f.params) n}),
        for (final e in s.activityEvents.entries) _Event(s, e.value, args: AppScreen.activityEventArgs(e.key).keys.toSet()),
        for (final c in s.all)
          for (final e in c.events.entries)
            _Event(e.key == EventType.bindItem ? p.bindScreen(s, c) : s, e.value, args: CodeGen.eventArgs(e.key), owner: c.id),
        for (final v in s.vars)
          for (final e in v.events.entries)
            _Event(s, e.value, args: v.kind.events.where((x) => x.name == e.key).firstOrNull?.args.keys.toSet() ?? const {}),
      ];
      // 1º as escolhas (dizem o tipo da variável), depois "%m.list" (qualquer lista) e por fim as leituras
      for (final anyList in [false, true]) {
        for (final e in events) {
          _choices(p, s, e, events, notes, anyList: anyList);
        }
      }
      for (final e in events) {
        _reads(s, e, notes);
        _closeOnce(e.actions);
      }
    }
    _extras(p, notes);
    _youtube(p, notes);
    return notes;
  }

  // ---------------------------------------------------------------------------
  // Dados que vão de uma tela para a outra e o player do YouTube
  // ---------------------------------------------------------------------------
  static const playOps = {'YTPVSetListener', 'YTPVSetListenerAutoplay'};
  static final _videoKey = RegExp(r'video|youtube|(^|_)yt(_|$)');
  static final _notVideo = RegExp(r'titulo|title|nome|name|canal|capa|thumb|desc|imagem|foto|duracao|views|autor');
  static bool _isVideoKey(String k) => _videoKey.hasMatch(k.toLowerCase()) && !_notVideo.hasMatch(k.toLowerCase());

  static AppAction _do(String op, List<Object?> params, [List<AppAction> then = const []]) {
    final b = Block(op: op, params: [...params]);
    b.sub1.addAll(then);
    return AppAction.ofBlock(b);
  }

  static Iterable<Block> _blocksOf(AppScreen s) sync* {
    for (final l in [
      s.onOpen, s.onFab, ...s.activityEvents.values, for (final f in s.funcs) f.actions, //
      for (final c in s.all) ...c.events.values, for (final v in s.vars) ...v.events.values,
    ]) {
      yield* _Event(s, l).blocks;
    }
  }

  /// Telas de verdade com os eventos delas; os itens das listas entram pela Custom View.
  static Iterable<_Event> _tapEvents(AppProject p, AppScreen s) sync* {
    for (final c in s.all) {
      for (final e in c.events.entries) {
        yield _Event(e.key == EventType.bindItem ? p.bindScreen(s, c) : s, e.value, args: CodeGen.eventArgs(e.key), owner: c.id);
      }
    }
  }

  /// Nome do campo do vídeo nas linhas dessa lista ("" = a lista não guarda vídeos).
  static Set<String> _keysOf(AppScreen s, String list) {
    final keys = <String>{};
    for (final b in _blocksOf(s)) {
      if (b.op == 'addListMap' && b.params.length > 2 && '${b.params[2]}' == list && b.params[0] is String) keys.add('${b.params[0]}');
      if (b.op == 'strToListMap' && b.params.length > 1 && '${b.params[1]}' == list && b.params[0] is String) {
        keys.addAll(RegExp(r'"([^"\\]+)"\s*:').allMatches('${b.params[0]}').map((m) => m[1]!));
      }
      if (b.op == 'getAtListMap' && b.params.length > 2 && '${b.params[2]}' == list && b.params[1] is String) keys.add('${b.params[1]}');
    }
    return keys;
  }

  /// Lista de mapas que a tela mostra nesse componente.
  static String? _rowsOf(AppProject p, AppScreen s, String owner) =>
      _shownBy(owner, [_Event(s, s.onOpen), for (final f in s.funcs) _Event(s, f.actions), ..._tapEvents(p, s), for (final v in s.vars) for (final l in v.events.values) _Event(s, l)],
          (x) => x is String && s.vars.any((v) => v.kind == VarKind.listMap && v.name == x.trim()));

  static Block _cell(String key, String rows) => Block(op: 'getAtListMap', params: [Block(op: 'getArg', spec: 'position', type: 'd'), key, rows]);

  /// O toque no item abre uma tela que lê um valor que ninguém mandou: manda o campo de mesmo nome da linha tocada.
  static void _extras(AppProject p, List<String> notes) {
    for (final s in p.screens) {
      for (final e in _tapEvents(p, s)) {
        if (!e.args.contains('position')) continue;
        final rows = _rowsOf(p, s, e.owner);
        if (rows == null) continue;
        final keys = _keysOf(s, rows);
        void walk(List<AppAction> l) {
          for (var i = 0; i < l.length; i++) {
            final b = l[i].block;
            if (b == null) continue;
            walk(b.sub1);
            walk(b.sub2);
            if (b.op != 'intentSetScreen' || b.params.length < 2) continue;
            final to = BlockJava.screenOf(p, '${b.params[1]}');
            if (to == null || to == s) continue;
            final sent = {for (final x in e.blocks) if (x.op == 'intentPutExtra' && x.params.length > 1) '${x.params[1]}'};
            for (final x in _blocksOf(to).where((x) => x.op == 'intentGetString').toList()) {
              final k = '${x.params.firstOrNull ?? ''}';
              if (!keys.contains(k) || !sent.add(k)) continue;
              l.insert(++i, _do('intentPutExtra', [b.params[0], k, _cell(k, rows)]));
              notes.add('${s.name}: o toque no item agora manda "$k" para a tela ${to.name}.');
            }
          }
        }

        walk(e.actions);
      }
    }
  }

  /// Player do YouTube: todo player precisa saber qual vídeo tocar, parar quando a tela fecha e avisar quando não dá.
  static void _youtube(AppProject p, List<String> notes) {
    for (final s in p.screens) {
      for (final c in s.all.where((c) => c.type == CompType.youtube && !c.isIncluded).toList()) {
        bool uses(String op) => _blocksOf(s).any((b) => b.op == op && '${b.params.firstOrNull}' == c.id);
        // código Java que fala com o player: a pessoa (ou a IA) cuida dele por lá
        final byCode = RegExp('\\b${RegExp.escape(c.id)}\\b').hasMatch([
          for (final b in _blocksOf(s)) if (b.op == 'addSourceDirectly') '${b.params.firstOrNull}',
          for (final l in [s.onOpen, for (final x in s.all) ...x.events.values]) for (final a in l) if (a.type == ActionType.java) a.code,
        ].join('\n'));
        if (byCode) continue;
        if (!uses('YTPVLifecycle')) s.onOpen.insert(0, _do('YTPVLifecycle', [c.id]));
        if (youtubeId(c.text).isEmpty && !playOps.any(uses)) {
          final from = _playFrom(p, s, c.id);
          notes.add(from == null
              ? '${s.name}: o player "${c.id}" ainda não tem vídeo. Coloque o link nas propriedades dele ou use o bloco "tocar o vídeo".'
              : '${s.name}: o player "${c.id}" não tocava nada; agora toca $from.');
        }
        if (!uses('ytOnError') && (youtubeId(c.text).isNotEmpty || playOps.any(uses))) {
          s.onOpen.add(_do('ytOnError', [c.id], [_do('doToast', ['Este vídeo não pode ser tocado aqui.'])]));
        }
      }
    }
  }

  /// Descobre de onde vem o vídeo e liga no player. Devolve a explicação, ou null se não der para saber.
  static String? _playFrom(AppProject p, AppScreen s, String player) {
    AppAction play(Object? video) => _do('YTPVSetListenerAutoplay', [player, video]);
    // 1º: outra tela já manda o vídeo para esta
    for (final other in p.screens.where((o) => o != s)) {
      for (final e in [_Event(other, other.onOpen), ..._tapEvents(p, other), for (final f in other.funcs) _Event(other, f.actions)]) {
        if (!e.blocks.any((b) => b.op == 'intentSetScreen' && b.params.length > 1 && BlockJava.screenOf(p, '${b.params[1]}') == s)) continue;
        for (final b in e.blocks.where((b) => b.op == 'intentPutExtra' && b.params.length > 1)) {
          final k = '${b.params[1]}';
          if (!_isVideoKey(k)) continue;
          s.onOpen.add(play(Block(op: 'intentGetString', params: [k])));
          return 'o vídeo que a tela ${other.name} manda ("$k")';
        }
      }
    }
    // 2º: lista de vídeos na mesma tela: tocar no item troca o vídeo, e o primeiro já fica pronto
    for (final list in s.all.where((c) => const {CompType.list, CompType.grid, CompType.recycler}.contains(c.type))) {
      final rows = _rowsOf(p, s, list.id);
      final key = rows == null ? null : _keysOf(s, rows).where(_isVideoKey).firstOrNull;
      if (rows == null || key == null) continue;
      if (list.type == CompType.recycler) {
        final bind = list.events[EventType.bindItem] ??= [];
        final root = p.customView(list.itemLayout)?.components.firstOrNull;
        if (root == null || bind.any((a) => a.block?.op == 'viewOnClick')) continue;
        bind.add(_do('viewOnClick', [root.id], [play(_cell(key, rows))]));
      } else {
        final tap = list.events[EventType.itemClick] ??= [];
        if (tap.isNotEmpty) continue;
        tap.add(play(_cell(key, rows)));
      }
      return 'o vídeo do item tocado na lista ${list.id}';
    }
    // 3º: campo para colar o link e um botão que ainda não faz nada
    final input = s.all.where((c) => c.type == CompType.input && (_isVideoKey(c.id) || RegExp('youtube|v[ií]deo|link').hasMatch(c.hint.toLowerCase()))).firstOrNull;
    final button = s.all
        .where((c) => const {CompType.button, CompType.materialButton}.contains(c.type) &&
            RegExp('assistir|tocar|play|abrir|carregar|ver').hasMatch('${c.id} ${c.text}'.toLowerCase()) &&
            (c.events[EventType.click] ?? const []).every((a) => a.type == ActionType.toast || a.block?.op == 'doToast'))
        .firstOrNull;
    if (input == null || button == null) return null;
    button.events[EventType.click] = [play(Block(op: 'getText', params: [input.id]))];
    return 'o link digitado em "${input.id}"';
  }

  static bool _free(AppScreen s, String n) =>
      ScreenVar.validName.hasMatch(n) && !s.vars.any((v) => v.name == n) && !s.all.any((c) => c.id == n);

  static void _choices(AppProject p, AppScreen s, _Event e, List<_Event> all, List<String> notes, {required bool anyList}) {
    final blocks = e.blocks;
    for (var at = 0; at < blocks.length; at++) {
      final b = blocks[at];
      if (b.op == 'definedFunc' || b.op == 'javaOff') continue;
      final toks = b.def?.params ?? const <String>[];
      for (var i = 0; i < toks.length; i++) {
        if (!toks[i].startsWith('m.')) continue;
        final menu = toks[i].substring(2);
        if ((menu == 'list') != anyList) continue;
        while (b.params.length < toks.length) {
          b.params.add('');
        }
        final kinds = _kindsOf(menu);
        if (kinds.isEmpty) {
          _component(p, s, e, b, i, menu, notes);
          continue;
        }
        bool fits(Object? x) => x is String && s.vars.any((v) => v.name == x.trim() && kinds.contains(v.kind));
        if (kinds.any(_lists.contains)) _swapped(s, e, b, i, toks, fits, notes);

        final v = b.params[i];
        if (v is Block && v.op != 'getVar') continue;
        final name = (v is Block ? v.spec : '${v ?? ''}').trim();
        if (name.isNotEmpty && (fits(name) || e.args.contains(name))) continue;
        // o id da ListView no lugar da lista: escolhe a lista como se estivesse vazio
        final isWidget = kinds.any(_lists.contains) && s.all.any((c) => c.id == name);
        if (name.isNotEmpty && !isWidget) {
          if (!_free(s, name) || BlockJava.declaredInCode(p, s, name)) continue;
          final kind = anyList ? VarKind.listStr : kinds.first;
          s.vars.add(ScreenVar(kind: kind, name: name));
          notes.add('${s.name}: ${kind.label} "$name" era usada nos blocos e não existia; foi criada.');
          continue;
        }
        final options = [for (final x in s.vars) if (kinds.contains(x.kind)) x.name];
        String? pick;
        if (options.length == 1) {
          pick = options.single;
        } else if (options.isEmpty) {
          if (kinds.any(_data.contains)) continue;
          pick = _names[kinds.first] ?? kinds.first.name;
          while (!_free(s, pick!)) {
            pick = '${pick}_';
          }
          s.vars.add(ScreenVar(kind: kinds.first, name: pick));
        } else if (!kinds.any(_data.contains) || kinds.any(_lists.contains) || kinds.contains(VarKind.map)) {
          pick = _shownBy(e.owner, all, fits) ?? _nearest(blocks, at, fits);
        }
        if (pick == null) continue;
        b.params[i] = pick;
        notes.add('${s.name}: o bloco "${b.def!.op}" estava sem ${kinds.first.label.toLowerCase()}; agora usa "$pick".');
      }
    }
  }

  /// A IA escreveu a lista no lugar da posição ou do texto (ex.: strToListMap(lista, json)).
  static void _swapped(AppScreen s, _Event e, Block b, int i, List<String> toks, bool Function(Object?) fits, List<String> notes) {
    final now = b.params[i];
    // lista que vem do evento (ex.: "data" do Ao montar o item) também está certa
    if (fits(now) || now is Block && const {'getVar', 'getArg'}.contains(now.op)) return;
    for (var k = 0; k < toks.length; k++) {
      if (k == i || !fits(b.params[k])) continue;
      // num campo de texto, o nome da lista pode ser só um texto: exige o valor trocado do outro lado
      if (toks[k] != 'd' && !(toks[k] == 's' && now is Block)) continue;
      b.params[i] = (b.params[k] as String).trim();
      b.params[k] = toks[k] == 'd' && now is! Block && '$now'.trim().isEmpty && e.args.contains('position')
          ? Block(op: 'getArg', spec: 'position', type: 'd')
          : now;
      notes.add('${s.name}: o bloco "${b.op}" estava com a lista no campo errado; foi arrumado.');
      return;
    }
  }

  /// Componente que falta escolher: só quando a tela tem um único que serve.
  static void _component(AppProject p, AppScreen s, _Event e, Block b, int i, String menu, List<String> notes) {
    if (!BlockJava.isViewMenu(menu) || b.params[i] is Block || '${b.params[i] ?? ''}'.trim().isNotEmpty) return;
    final options = BlockJava.options(p, e.scope, menu);
    if (options.length != 1) return;
    b.params[i] = options.single;
    notes.add('${s.name}: o bloco "${b.op}" estava sem componente; agora usa "${options.single}".');
  }

  /// "Ao montar o item" e "ao clicar no item": a lista que a tela mostra nesse componente.
  static String? _shownBy(String owner, List<_Event> all, bool Function(Object?) fits) {
    if (owner.isEmpty) return null;
    for (final e in all) {
      for (final b in e.blocks) {
        if (b.op.endsWith('SetCustomViewData') && b.params.length > 1 && b.params[0] == owner && fits(b.params[1])) return '${b.params[1]}'.trim();
      }
    }
    return null;
  }

  /// A variável do mesmo tipo usada no bloco mais perto, no mesmo evento.
  static String? _nearest(List<Block> blocks, int at, bool Function(Object?) fits) {
    for (var d = 0; d < blocks.length; d++) {
      for (final k in {at - d, at + d}) {
        if (k < 0 || k >= blocks.length) continue;
        final toks = blocks[k].def?.params ?? const <String>[];
        for (var i = 0; i < toks.length && i < blocks[k].params.length; i++) {
          if (toks[i].startsWith('m.') && fits(blocks[k].params[i])) return '${blocks[k].params[i]}'.trim();
        }
      }
    }
    return null;
  }

  /// "Fechar a tela" duas vezes seguidas: a segunda não faz nada.
  static void _closeOnce(List<AppAction> l) {
    for (var i = l.length - 1; i > 0; i--) {
      if (l[i].block?.op == 'finishActivity' && l[i - 1].block?.op == 'finishActivity') l.removeAt(i);
    }
  }

  /// "=var:x" sem a variável x: argumento do evento, texto de um campo ou variável nova.
  static void _reads(AppScreen s, _Event e, List<String> notes) {
    for (final b in e.blocks) {
      if (b.op != 'getVar' || s.vars.any((v) => v.name == b.spec)) continue;
      // só leitura de valor: tipo "v" (.swb) é o próprio componente, passado para o bloco
      if (!const {'', 's', 'd', 'b'}.contains(b.type)) continue;
      final n = b.spec.trim();
      if (e.args.contains(n)) {
        b.op = 'getArg';
        notes.add('${s.name}: "$n" é do evento, não uma variável; foi arrumado.');
      } else if (e.scope.all.any((c) => c.id == n && const {CompType.input, CompType.text}.contains(c.type))) {
        b
          ..op = 'getText'
          ..spec = ''
          ..type = ''
          ..params.clear()
          ..params.add(n);
        notes.add('${s.name}: "$n" é um componente; o bloco agora lê o texto dele.');
      } else if (_free(s, n)) {
        final kind = switch (b.type) { 'd' => VarKind.number, 'b' => VarKind.boolean, _ => VarKind.string };
        s.vars.add(ScreenVar(kind: kind, name: n));
        notes.add('${s.name}: variável "$n" (${kind.label.toLowerCase()}) era usada nos blocos e não existia; foi criada.');
      }
    }
  }
}

/// Os blocos de um evento, na ordem em que aparecem (com os encaixados).
class _Event {
  _Event(this.scope, this.actions, {this.args = const {}, this.owner = ''}) {
    void walk(Block b) {
      blocks.add(b);
      for (final x in b.params) {
        if (x is Block) walk(x);
      }
      for (final a in [...b.sub1, ...b.sub2]) {
        if (a.block != null) walk(a.block!);
      }
    }

    void each(List<AppAction> l) {
      for (final a in l) {
        if (a.block != null) walk(a.block!);
        each(a.then);
        each(a.otherwise);
      }
    }

    each(actions);
  }

  /// Tela onde o evento roda (no "ao montar o item", com os widgets da Custom View).
  final AppScreen scope;
  final List<AppAction> actions;
  final Set<String> args;

  /// Id do componente dono do evento ('' = evento da tela, de variável ou More Block).
  final String owner;
  final blocks = <Block>[];
}
