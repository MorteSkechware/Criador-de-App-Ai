import '../models/app_project.dart';
import '../models/blocks.dart';
import 'block_java.dart';
import 'codegen.dart';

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
    final notes = <String>[];
    p.link();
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
    return notes;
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
    if (fits(now) || now is Block && now.op == 'getVar') return;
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
