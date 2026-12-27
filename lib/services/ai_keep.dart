import 'dart:convert';

import '../models/app_project.dart';
import '../models/blocks.dart';

/// Protege o que o app já tinha quando a IA faz uma melhoria. A IA devolve a tela inteira reescrita e costuma
/// esquecer partes: o que falta na resposta volta, a não ser que o pedido mande tirar ("removed" da resposta).
/// Trabalha no JSON, antes de virar projeto: ali ainda dá para saber se um campo veio ou foi esquecido.
class AiKeep {
  AiKeep(this.screen, Iterable<String> removed, this.notes, {this.broken = const {}}) : _removed = {for (final r in removed) r.trim().toLowerCase()};
  final String screen;
  final Set<String> _removed;

  /// O que a IA tinha tirado e voltou, em português.
  final List<String> notes;

  /// Blocos (op) que não existem e que a própria IA inventou neste pedido: se ela tira, é conserto, não esquecimento.
  final Set<String> broken;

  bool _gone(String what) =>
      _removed.contains('$screen.$what'.toLowerCase()) || _removed.contains('$screen.*'.toLowerCase());

  static List<Map<String, dynamic>> _maps(Object? v) => [for (final m in (v as List? ?? const []).whereType<Map>()) Map<String, dynamic>.from(m)];

  /// Eventos no formato do projeto ({click: [...]}) ou da IA ([{event, actions}]).
  static Map<String, dynamic> _events(Object? v) => v is List
      ? {for (final e in v.whereType<Map>()) '${e['event']}': e['actions']}
      : (v is Map ? {for (final e in v.entries) '${e.key}': e.value} : <String, dynamic>{});

  /// Itens que o próprio pedido manda tirar, para quando a IA tira e não avisa: "tire o botão Sair".
  static List<String> askedToRemove(String request, AppProject p) {
    final now = request.split('Pedido novo:').last.toLowerCase();
    if (RegExp(r'do zero|refa(ça|zer|z)\b|recri(e|ar)\b').hasMatch(now)) return [for (final s in [...p.screens, ...p.customViews]) '${s.name}.*'];
    if (!RegExp(r'(^|[^a-zà-ú])(remov|tir(e|a|ar|em)([^a-zà-ú]|$)|apag|exclu|delet|elimin)').hasMatch(now)) return const [];
    bool said(String t) => t.trim().length > 2 && RegExp('(^|[^a-zà-ú0-9_])${RegExp.escape(t.trim().toLowerCase())}([^a-zà-ú0-9_]|\$)').hasMatch(now);
    return [
      for (final s in [...p.screens, ...p.customViews]) ...[
        for (final c in s.all) if (said(c.id) || said(c.text)) '${s.name}.${c.id}',
        for (final v in s.vars) if (said(v.name)) '${s.name}.${v.name}',
        for (final f in s.funcs) if (said(f.name)) '${s.name}.${f.name}',
      ],
    ];
  }

  // ---------------------------------------------------------------------------
  // Tela
  // ---------------------------------------------------------------------------

  /// A tela nova [now] com o que ela perdeu de [old].
  Map<String, dynamic> merge(Map<String, dynamic> old, Map<String, dynamic> now) {
    final out = {...now};
    for (final e in old.entries) {
      if (!out.containsKey(e.key) || out[e.key] == null) out[e.key] = e.value;
    }
    _renamedBack(old, out);
    out['components'] = _tree(_maps(old['components']), _maps(out['components']));
    for (final k in ['onOpen', 'onFab']) {
      if (old[k] != null) out[k] = _actions(k, old[k], out[k], restore: true);
    }
    if (old['activityEvents'] is Map) out['activityEvents'] = _eventMap('', _events(old['activityEvents']), _events(out['activityEvents']), restore: true);
    for (final k in ['vars', 'funcs']) {
      out[k] = _named(k == 'vars' ? 'variável' : 'More Block', _maps(old[k]), _maps(out[k]));
    }
    if (old['drawerEvents'] is Map) out['drawerEvents'] = _nested(old['drawerEvents'] as Map, out['drawerEvents']);
    if (old['looseBlocks'] is Map && out['looseBlocks'] is Map) out['looseBlocks'] = {...old['looseBlocks'] as Map, ...out['looseBlocks'] as Map};
    if (old['imports'] is List && out['imports'] is List) out['imports'] = {...old['imports'] as List, ...out['imports'] as List}.toList();
    return out;
  }

  List<Map<String, dynamic>> _named(String what, List<Map<String, dynamic>> old, List<Map<String, dynamic>> now) {
    for (final o in old) {
      final name = '${o['name']}';
      final i = now.indexWhere((x) => x['name'] == o['name']);
      if (i < 0) {
        if (_gone(name)) continue;
        now.add(o);
        notes.add('$screen: $what "$name"');
        continue;
      }
      final n = now[i] = {...o, ...now[i]};
      if (o['actions'] != null) n['actions'] = _actions(name, o['actions'], n['actions']);
      if (o['events'] != null) n['events'] = _eventMap(name, _events(o['events']), _events(n['events']));
    }
    return now;
  }

  Map<String, dynamic> _nested(Map old, Object? now) {
    final n = now is Map ? {for (final e in now.entries) '${e.key}': e.value} : <String, dynamic>{};
    for (final e in old.entries) {
      n['${e.key}'] = _eventMap('${e.key}', _events(e.value), _events(n['${e.key}']));
    }
    return n;
  }

  Map<String, dynamic> _eventMap(String owner, Map<String, dynamic> old, Map<String, dynamic> now, {bool restore = false}) {
    for (final e in old.entries) {
      now[e.key] = _actions(owner.isEmpty ? e.key : '$owner.${e.key}', e.value, now[e.key], restore: restore);
    }
    return now;
  }

  // ---------------------------------------------------------------------------
  // Componentes
  // ---------------------------------------------------------------------------
  static Iterable<Map<String, dynamic>> _flat(List<Map<String, dynamic>> l) sync* {
    for (final c in l) {
      yield c;
      yield* _flat(_maps(c['children']));
    }
  }

  static String _family(Object? type) => type == 'materialButton' ? 'button' : '$type';

  /// A IA trocou o id de um componente que continua lá (mesmo tipo e texto): volta o id de antes, senão os blocos
  /// das outras partes ficam sem ele e o componente apareceria duas vezes.
  static void _renamedBack(Map<String, dynamic> old, Map<String, dynamic> now) {
    final a = _flat(_maps(old['components'])).toList(), b = _flat(_maps(now['components'])).toList();
    final ids = {for (final c in a) '${c['id']}'}, newIds = {for (final c in b) '${c['id']}'};
    bool same(Map x, Map y) => _family(x['type']) == _family(y['type']) && '${x['text'] ?? ''}${x['hint'] ?? ''}'.trim().isNotEmpty &&
        x['text'] == y['text'] && (x['hint'] ?? '') == (y['hint'] ?? '');
    final names = <String, String>{};
    for (final o in a.where((c) => !newIds.contains('${c['id']}'))) {
      final hits = b.where((c) => !ids.contains('${c['id']}') && same(o, c)).toList();
      if (hits.length == 1 && a.where((c) => same(o, c)).length == 1) names['${hits.single['id']}'] = '${o['id']}';
    }
    if (names.isEmpty) return;
    Object? walk(Object? v, [String key = '']) => switch (v) {
          final Map m => {for (final e in m.entries) '${e.key}': walk(e.value, '${e.key}')},
          final List l => [for (final x in l) walk(x, key)],
          // ids aparecem no próprio componente, no alvo das ações e nos parâmetros dos blocos
          final String s when const {'id', 'target', 'p'}.contains(key) => names[s] ?? s,
          _ => v,
        };
    for (final k in now.keys.toList()) {
      now[k] = walk(now[k], k);
    }
  }

  List<Map<String, dynamic>> _tree(List<Map<String, dynamic>> old, List<Map<String, dynamic>> now) {
    final olds = {for (final c in _flat(old)) '${c['id']}': c};
    List<Map<String, dynamic>> fill(List<Map<String, dynamic>> l) => [
          for (final c in l) _component(olds['${c['id']}'], {...c, 'children': fill(_maps(c['children']))}),
        ];
    final tree = fill(now);
    final here = {for (final c in _live(tree)) '${c['id']}'};

    bool keepsAny(Map<String, dynamic> c) => _live(_childrenOf(c)).any((x) => here.contains('${x['id']}'));
    // o componente esquecido, sem os de dentro que o pedido mandou tirar
    Map<String, dynamic> pruned(Map<String, dynamic> c) => {
          ...c,
          'children': [for (final x in _childrenOf(c)) if (!_gone('${x['id']}')) pruned(x)],
        };

    void back(List<Map<String, dynamic>> siblings, String parent) {
      for (var i = 0; i < siblings.length; i++) {
        final c = siblings[i];
        final id = '${c['id']}';
        if (here.contains(id)) {
          back(_childrenOf(c), id);
          continue;
        }
        if (_gone(id)) continue;
        if (keepsAny(c)) {
          // só o layout em volta mudou: o que estava dentro dele continua na tela
          back(_childrenOf(c), parent);
          continue;
        }
        final x = pruned(c);
        _place(tree, siblings, i, parent, x);
        here.addAll([for (final y in _live([x])) '${y['id']}']);
        notes.add('$screen: "$id" (${CompType.from(c['type']).label})');
      }
    }

    back(old.map(_deep).toList(), '');
    return tree;
  }

  static Map<String, dynamic> _deep(Map<String, dynamic> c) => {...c, 'children': [for (final x in _maps(c['children'])) _deep(x)]};
  static List<Map<String, dynamic>> _childrenOf(Map<String, dynamic> c) => c['children'] as List<Map<String, dynamic>>? ?? const [];

  /// Como [_flat], sem copiar: dá para mexer nas listas.
  static Iterable<Map<String, dynamic>> _live(List<Map<String, dynamic>> l) sync* {
    for (final c in l) {
      yield c;
      yield* _live(_childrenOf(c));
    }
  }

  /// Põe [c] de volta ao lado do vizinho que ele tinha; sem vizinho, dentro do mesmo layout; senão no fim da tela.
  static void _place(List<Map<String, dynamic>> tree, List<Map<String, dynamic>> siblings, int at, String parent, Map<String, dynamic> c) {
    List<Map<String, dynamic>>? listOf(String id, List<Map<String, dynamic>> l) {
      if (l.any((x) => x['id'] == id)) return l;
      for (final x in l) {
        final r = listOf(id, _childrenOf(x));
        if (r != null) return r;
      }
      return null;
    }

    for (var i = at - 1; i >= 0; i--) {
      final l = listOf('${siblings[i]['id']}', tree);
      if (l != null) return l.insert(l.indexWhere((x) => x['id'] == siblings[i]['id']) + 1, c);
    }
    for (var i = at + 1; i < siblings.length; i++) {
      final l = listOf('${siblings[i]['id']}', tree);
      if (l != null) return l.insert(l.indexWhere((x) => x['id'] == siblings[i]['id']), c);
    }
    final box = _live(tree).where((x) => x['id'] == parent).firstOrNull;
    (box == null ? tree : _childrenOf(box)).add(c);
  }

  Map<String, dynamic> _component(Map<String, dynamic>? old, Map<String, dynamic> now) {
    if (old == null) return now;
    final sameType = old['type'] == now['type'];
    for (final e in old.entries) {
      if (e.key == 'children' || now[e.key] != null) continue;
      if (!sameType && const {'customAttrs', 'buttonStyle'}.contains(e.key)) continue;
      now[e.key] = e.value;
    }
    final id = '${old['id']}';
    if (old['events'] != null) now['events'] = _eventMap(id, _events(old['events']), _events(now['events']));
    if (old['includeEvents'] is Map) now['includeEvents'] = _nested(old['includeEvents'] as Map, now['includeEvents']);
    return now;
  }

  // ---------------------------------------------------------------------------
  // Blocos de um evento
  // ---------------------------------------------------------------------------

  /// O que identifica a ação: o bloco e em quem ele mexe. Mudar o texto de uma mensagem não é tirar a mensagem.
  static String _sig(Map a) {
    final b = a['block'];
    if (b is! Map) return '${a['type']}|${a['target'] ?? ''}|${a['key'] ?? ''}|${a['screen'] ?? ''}';
    final p = (b['p'] as List? ?? const []).firstOrNull;
    // só conta a escolha (%m): um texto digitado pode mudar
    final pick = (findBlockDef('${b['op']}')?.params.firstOrNull ?? '').startsWith('m.');
    return '${b['op']}|${pick && p is String ? p : ''}|${b['op'] == 'definedFunc' ? b['spec'] : ''}';
  }

  static Set<String> _sigs(Object? l) {
    final out = <String>{};
    void walk(Object? l) {
      for (final a in (l as List? ?? const []).whereType<Map>()) {
        out.add(_sig(a));
        final b = a['block'];
        if (b is Map) {
          walk(b['s1']);
          walk(b['s2']);
        }
        walk(a['then']);
        walk(a['otherwise']);
      }
    }

    walk(l);
    return out;
  }

  /// Ações de [old] que não estão em [now] (nem dentro de outro bloco). Bloco desativado é para ser trocado.
  static List<Map> _missing(Object? old, Object? now) {
    final has = _sigs(now);
    return [
      for (final a in (old as List? ?? const []).whereType<Map>())
        if (!has.contains(_sig(a)) &&
            (a['block'] as Map?)?['op'] != 'javaOff' &&
            // estava sem a escolha (bloco incompleto) e agora tem
            !(_sig(a).endsWith('||') && a['block'] != null && has.any((x) => x.startsWith(_sig(a).substring(0, _sig(a).length - 1)))))
          a,
    ];
  }

  /// Blocos de um evento: se a IA só perdeu blocos, eles voltam. Se ela trocou uns por outros, não dá para saber
  /// onde encaixar os de antes: fica a troca, e [lost] avisa. [restore]: ao abrir a tela, onde a IA costuma
  /// devolver só os blocos novos, os de antes voltam sempre.
  Object? _actions(String where, Object? old, Object? now, {bool restore = false}) {
    if (old is! List || old.isEmpty || _gone(where) || _gone(where.split('.').first)) return now;
    if (now is! List || now.isEmpty) {
      notes.add('$screen: blocos de "$where"');
      return old;
    }
    final gone = _missing(old, now).where((a) => !broken.contains('${(a['block'] as Map?)?['op']}')).toList();
    if (gone.isEmpty) return now;
    if (!restore && _sigs(now).difference(_sigs(old)).isNotEmpty) return now;
    final out = [...now];
    for (var i = 0; i < old.length; i++) {
      if (!gone.contains(old[i])) continue;
      // logo depois do bloco que vinha antes dele
      var at = 0;
      for (var k = i - 1; k >= 0; k--) {
        final j = out.indexWhere((x) => x is Map && old[k] is Map && _sig(x) == _sig(old[k] as Map));
        if (j >= 0) {
          at = j + 1;
          break;
        }
      }
      out.insert(at, old[i]);
    }
    notes.add('$screen: ${gone.length} bloco(s) de "$where"');
    return out;
  }

  // ---------------------------------------------------------------------------
  // Conferência final
  // ---------------------------------------------------------------------------

  /// Blocos que o app tinha e não estão mais no mesmo evento, sem o pedido mandar tirar: (onde, blocos em JSON).
  static List<(String, String)> lost(AppProject a, AppProject b, Iterable<String> removed) {
    final out = <(String, String)>[];
    for (final (olds, find) in [(a.screens, b.screen), (a.customViews, b.customView)]) {
      for (final s in olds) {
        final n = find(s.name);
        if (n == null) continue;
        final keep = AiKeep(s.name, removed, []);
        final x = _byEvent(s), y = _byEvent(n);
        for (final e in x.entries) {
          if (keep._gone(e.key) || keep._gone(e.key.split('.').first)) continue;
          final gone = _missing(e.value, y[e.key]);
          if (gone.isNotEmpty) out.add(('${s.name}.${e.key}', jsonEncode(gone)));
        }
      }
    }
    return out;
  }

  /// Nome dos blocos de [lost] para mostrar ao criador.
  static String names(String blocks) => [
        for (final a in (jsonDecode(blocks) as List).whereType<Map>()) AppAction.fromJson(Map<String, dynamic>.from(a)).summary,
      ].join(' · ');

  static Map<String, List<Map<String, dynamic>>> _byEvent(AppScreen s) {
    List<Map<String, dynamic>> js(List<AppAction> l) => [for (final a in l) a.toJson()];
    return {
      'onOpen': js(s.onOpen),
      'onFab': js(s.onFab),
      for (final e in s.activityEvents.entries) e.key: js(e.value),
      for (final f in s.funcs) f.name: js(f.actions),
      for (final v in s.vars) for (final e in v.events.entries) '${v.name}.${e.key}': js(e.value),
      for (final c in s.all) for (final e in c.events.entries) '${c.id}.${e.key.name}': js(e.value),
    };
  }
}
