import 'dart:convert';

import '../models/app_project.dart';
import '../models/blocks.dart';

/// Proposta de blocos da IA (ainda não aplicada).
class AiBlocksDraft {
  AiBlocksDraft(this.summary, this.actions, this.newBlocks, this.newVars, this.issues);
  final String summary;
  final List<AppAction> actions;
  final List<CustomBlock> newBlocks;
  final List<ScreenVar> newVars;
  final List<String> issues;
}

/// Lê a resposta da IA (blocos com args "=op(...)") e monta os blocos do app.
class AiBlocks {
  AiBlocks._();

  static CustomBlock? customFrom(Map m) {
    final c = CustomBlock(
      name: '${m['name'] ?? ''}'.trim(),
      spec: '${m['spec'] ?? ''}'.trim(),
      type: CustomBlock.types.containsKey(m['type']) ? '${m['type']}' : ' ',
      java: '${m['java'] ?? ''}',
    );
    return c.name.isEmpty ? null : c;
  }

  /// Guarda em "Meus blocos" o bloco que a IA criou, já com um nome livre (mostrarAlerta, mostrarAlerta2…).
  /// Devolve null se guardou, ou o problema que impede guardar (aí ele precisa ser corrigido no editor).
  static String? keepNewBlock(AppProject p, CustomBlock c) {
    c.name = c.name.replaceAll(RegExp(r'\s+'), '_');
    final base = c.name;
    var n = 2;
    while (p.customBlocks.any((x) => x.name == c.name) || blockDefByOp.containsKey(c.name)) {
      c.name = '$base${n++}';
    }
    if (!CustomBlock.simpleName.hasMatch(c.name)) return 'Nome: use letras, números e _ (começando com letra).';
    final w = c.problem;
    if (w != null) return w;
    if (!p.customBlocks.contains(c)) p.customBlocks.add(c);
    return null;
  }

  static AiBlocksDraft parse(Map<String, dynamic> r, AppProject p, AppScreen s) {
    final issues = <String>[];
    final newBlocks = <CustomBlock>[];
    for (final m in (r['newBlocks'] as List? ?? const []).whereType<Map>()) {
      final c = customFrom(m);
      if (c == null) continue;
      if (p.customBlocks.any((x) => x.name == c.name)) {
        issues.add('Bloco novo "${c.name}" já existe em Meus blocos: mantido o seu.');
        continue;
      }
      final w = c.problem;
      if (w != null) {
        issues.add('Bloco novo "${c.name}": $w');
        continue;
      }
      newBlocks.add(c);
    }
    final newVars = <ScreenVar>[];
    for (final m in (r['newVars'] as List? ?? const []).whereType<Map>()) {
      final v = ScreenVar(kind: VarKind.from(m['kind']), name: '${m['name'] ?? ''}'.trim(), extra: '${m['extra'] ?? ''}'.trim());
      if (!ScreenVar.validName.hasMatch(v.name)) continue;
      if (s.vars.any((x) => x.name == v.name) || s.all.any((c) => c.id == v.name) || newVars.any((x) => x.name == v.name)) continue;
      newVars.add(v);
    }
    // registra os blocos novos para reconhecer os ops
    final saved = Map.of(customBlockDefs);
    for (final c in newBlocks) {
      customBlockDefs[c.name] = c.def;
    }
    final actions = <AppAction>[];
    try {
      for (final m in (r['blocks'] as List? ?? const []).whereType<Map>()) {
        final a = _stmt(m, issues);
        if (a != null) actions.add(a);
      }
    } finally {
      customBlockDefs
        ..clear()
        ..addAll(saved);
    }
    fixVars(actions, [...s.vars, ...newVars], issues);
    return AiBlocksDraft('${r['summary'] ?? ''}', actions, newBlocks, newVars, issues);
  }

  /// Acerta o tipo dos blocos de variável (texto/número/condição) pelas variáveis da tela.
  static void fixVars(List<AppAction> actions, List<ScreenVar> vars, List<String> issues) {
    void fix(Block b) {
      if (b.op == 'getVar') {
        final v = vars.where((v) => v.name == b.spec).firstOrNull;
        if (v == null) {
          issues.add('Variável "${b.spec}" não existe nesta tela.');
        } else {
          b.type = v.kind.reporter.isEmpty ? 's' : v.kind.reporter;
        }
      }
      _fixListArgs(b, vars, issues);
      for (final x in b.params) {
        if (x is Block) fix(x);
      }
      for (final a in [...b.sub1, ...b.sub2]) {
        if (a.block != null) fix(a.block!);
      }
    }

    for (final a in actions) {
      if (a.block != null) fix(a.block!);
    }
  }

  /// Conserta um erro comum da IA nos blocos de lista: trocar a posição pela lista
  /// (ex.: "texto na posição [lista] de (position)") ou usar o id da ListView no lugar da variável.
  static void _fixListArgs(Block b, List<ScreenVar> vars, List<String> issues) {
    final d = b.def;
    if (d == null) return;
    final li = d.params.indexWhere((t) => t.startsWith('m.list') && t != 'm.listview');
    final di = d.params.indexOf('d');
    if (li < 0 || di < 0 || b.params.length <= li || b.params.length <= di) return;
    final kind = switch (d.params[li]) { 'm.listStr' => VarKind.listStr, 'm.listInt' => VarKind.listNum, 'm.listMap' => VarKind.listMap, _ => null };
    final lists = vars.where((v) => kind == null ? v.kind.menu.startsWith('list') : v.kind == kind).toList();
    bool isList(Object? x) => x is String && lists.any((v) => v.name == x.trim());
    final lp = b.params[li], dp = b.params[di];
    if (lp is Block && lp.op == 'getArg' && dp is String && double.tryParse(dp.trim()) == null) {
      b.params[li] = dp;
      b.params[di] = lp;
      issues.add('Bloco "${d.op}": posição e lista estavam trocadas; corrigido.');
    }
    final now = b.params[li];
    if (now is String && now.trim().isNotEmpty && !isList(now) && lists.length == 1) {
      issues.add('Bloco "${d.op}": "$now" não é uma lista; usei "${lists.single.name}".');
      b.params[li] = lists.single.name;
    }
  }

  /// Blocos no JSON do projeto ({"op", "p", "s1", "s2"}) escritos pela IA. Ela mistura este formato com o outro
  /// ("args", "inside", "otherwise" e valores "=op(...)"); lidos assim, os campos ficavam vazios ("falta escolher…").
  /// Devolve uma cópia com tudo no formato do projeto.
  static Object? fixJson(Object? x, {bool inParams = false}) {
    if (x is List) {
      return [
        for (final e in x)
          // bloco solto numa lista de ações: falta a "embalagem" {"type": "block"}
          if (!inParams && e is Map && e['op'] is String && e['type'] != 'block')
            {'type': 'block', 'block': fixJson(e)}
          else
            fixJson(e, inParams: inParams),
      ];
    }
    if (x is! Map) return x;
    final m = <String, dynamic>{for (final e in x.entries) '${e.key}': e.value};
    if (m['op'] is! String || (m['type'] == 'block' && m['block'] is Map)) return {for (final e in m.entries) e.key: fixJson(e.value)};
    if (m['type'] == 'block') m.remove('type');
    void alias(String to, List<String> from) {
      for (final k in from) {
        final v = m.remove(k);
        if (v is List && (m[to] as List? ?? const []).isEmpty) m[to] = v;
      }
    }

    alias('p', const ['args', 'params']);
    alias('s1', const ['inside', 'then']);
    alias('s2', const ['otherwise', 'else']);
    final toks = findBlockDef(m['op'] as String)?.params ?? const <String>[];
    final ps = m['p'] as List?;
    return {
      ...m,
      if (ps != null) 'p': [for (var i = 0; i < ps.length; i++) _fixParam(ps[i], i < toks.length ? toks[i] : 's')],
      if (m['s1'] is List) 's1': fixJson(m['s1']),
      if (m['s2'] is List) 's2': fixJson(m['s2']),
    };
  }

  static final _encoded = RegExp(r'^=\s*(var:|arg:|[^\s(]+\()');

  static Object? _fixParam(Object? v, String tok) {
    if (v is Map) return fixJson(v, inParams: true);
    if (v is! String || !_encoded.hasMatch(v.trim())) return v;
    final bad = <String>[];
    final out = value(v, tok, bad);
    return bad.isEmpty && out is Block ? out.toJson() : v; // não era bloco: fica o texto
  }

  /// Blocos (formato da IA: op/args/inside/otherwise) -> ações da tela [s].
  static List<AppAction> statements(Object? raw, AppScreen s, List<String> issues) {
    final out = <AppAction>[];
    for (final m in (raw as List? ?? const []).whereType<Map>()) {
      final a = _stmt(m, issues);
      if (a != null) out.add(a);
    }
    fixVars(out, s.vars, issues);
    return out;
  }

  static AppAction? _stmt(Map m, List<String> issues) {
    final op = '${m['op'] ?? ''}'.trim();
    final d = findBlockDef(op);
    if (d == null) {
      issues.add('Bloco "$op" não existe: ignorado.');
      return null;
    }
    if (d.isReporter) {
      issues.add('"$op" é bloco de valor e não pode ficar solto: ignorado.');
      return null;
    }
    final b = Block(op: op, params: _args(m['args'], d, issues));
    for (final x in (m['inside'] as List? ?? const []).whereType<Map>()) {
      final a = _stmt(x, issues);
      if (a != null) b.sub1.add(a);
    }
    for (final x in (m['otherwise'] as List? ?? const []).whereType<Map>()) {
      final a = _stmt(x, issues);
      if (a != null) b.sub2.add(a);
    }
    if (!d.hasSub1 && b.sub1.isNotEmpty) issues.add('"$op" não tem encaixe: blocos de dentro ignorados.');
    if (!d.hasSub1) b.sub1.clear();
    if (!d.hasSub2) b.sub2.clear();
    return AppAction.ofBlock(b);
  }

  static List<Object?> _args(Object? raw, BlockDef d, List<String> issues) {
    final list = (raw as List? ?? const []).map((e) => '${e ?? ''}').toList();
    final toks = d.params;
    return [
      for (var i = 0; i < toks.length; i++) value(i < list.length ? list[i] : '', toks[i], issues),
    ];
  }

  /// Um valor: texto puro, "=var:x", "=arg:x" ou "=op(a, b)".
  static Object value(String v, String tok, List<String> issues) {
    final t = v.trim();
    if (t.startsWith(r'\=')) return v.replaceFirst(r'\=', '=');
    if (!t.startsWith('=')) {
      if (tok == 'm.color' && RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(t)) return '0xFF${t.substring(1).toUpperCase()}';
      if (tok == 'b') return t.toLowerCase() == 'false' ? 'false' : 'true';
      return tok.startsWith('m.') ? t : v;
    }
    try {
      final p = _Parser(t.substring(1));
      final b = p.reporter(issues);
      return b;
    } on FormatException catch (e) {
      issues.add('Valor "$t" não entendido (${e.message}).');
      return tok.startsWith('m.') ? '' : t;
    }
  }
}

class _Parser {
  _Parser(this.src);
  final String src;
  int i = 0;

  void _ws() {
    while (i < src.length && src[i] == ' ') {
      i++;
    }
  }

  Block reporter(List<String> issues) {
    _ws();
    final m = RegExp(r'(var|arg):([A-Za-z_][A-Za-z0-9_]*)').matchAsPrefix(src, i);
    if (m != null) {
      i = m.end;
      if (m.group(1) == 'arg') return Block(op: 'getArg', spec: m.group(2)!, type: switch (m.group(2)) { 'isChecked' => 'b', 'charSeq' || 'letter' || 'pattern' || 'response' || 'message' || 'tag' || 'result' => 's', _ => 'd' });
      return Block(op: 'getVar', spec: m.group(2)!, type: 's');
    }
    final name = RegExp(r'[A-Za-z_<>=+\-*/%&|][A-Za-z0-9_&|]*').matchAsPrefix(src, i);
    if (name == null) throw const FormatException('falta o nome do bloco');
    i = name.end;
    final op = name.group(0)!;
    final d = findBlockDef(op);
    if (d == null) throw FormatException('bloco "$op" não existe');
    if (!d.isReporter) throw FormatException('"$op" não é bloco de valor');
    final args = <String>[];
    _ws();
    if (i < src.length && src[i] == '(') {
      i++;
      while (true) {
        _ws();
        if (i < src.length && src[i] == ')') {
          i++;
          break;
        }
        args.add(_arg());
        _ws();
        if (i < src.length && src[i] == ',') {
          i++;
          continue;
        }
        if (i < src.length && src[i] == ')') {
          i++;
          break;
        }
        throw const FormatException('parênteses não fecham');
      }
    }
    final toks = d.params;
    return Block(op: op, params: [
      for (var k = 0; k < toks.length; k++) AiBlocks.value(k < args.length ? args[k] : '', toks[k], issues),
    ]);
  }

  /// Um argumento até "," ou ")" no mesmo nível (respeita aspas e parênteses).
  String _arg() {
    if (i < src.length && src[i] == '"') {
      final end = _quoted();
      return end;
    }
    final start = i;
    var depth = 0;
    var inStr = false;
    while (i < src.length) {
      final ch = src[i];
      if (inStr) {
        if (ch == r'\') {
          i += 2;
          continue;
        }
        if (ch == '"') inStr = false;
      } else if (ch == '"') {
        inStr = true;
      } else if (ch == '(') {
        depth++;
      } else if (ch == ')') {
        if (depth == 0) break;
        depth--;
      } else if (ch == ',' && depth == 0) {
        break;
      }
      i++;
    }
    final raw = src.substring(start, i);
    final t = raw.trim();
    // a IA esquece o "=" do bloco de dentro: isEmpty(listMapToStr(x)) compararia com o texto "listMapToStr(x)"
    final inner = RegExp(r'^([A-Za-z_]\w*)\(.*\)$').firstMatch(t)?.group(1);
    return inner != null && (findBlockDef(inner)?.isReporter ?? false) ? '=$t' : t;
  }

  String _quoted() {
    final start = i;
    i++;
    while (i < src.length && src[i] != '"') {
      if (src[i] == r'\') i++;
      i++;
    }
    i++;
    try {
      return jsonDecode(src.substring(start, i.clamp(0, src.length))) as String;
    } catch (_) {
      return src.substring(start + 1, (i - 1).clamp(start + 1, src.length));
    }
  }
}
