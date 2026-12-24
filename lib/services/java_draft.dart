import '../models/app_project.dart';
import '../models/blocks.dart';
import 'block_java.dart';
import 'codegen.dart';

/// Java que a IA escreveu pela metade ou com marcador no lugar do valor: "{path}" onde devia ir a variável
/// e "..." no lugar do código (ex.: new Adapter() { ... }). Nada disso compila.
class JavaDraft {
  JavaDraft._();

  static const missing = 'o código Java está incompleto';

  /// Os avisos que só a IA (ou você) resolve: falta escrever o código.
  static bool isMissing(String problem) => problem.contains(missing);

  /// null = nada de errado; senão, o que falta no código.
  static String? problem(String code) {
    if (!code.contains('...') && !code.contains('…') && !_marker.hasMatch(code)) return null;
    final m = _mask(code);
    for (final x in RegExp(r'\.\.\.|…').allMatches(m)) {
      // "String... nomes" é Java de verdade
      final varargs = RegExp(r'[\w>\]]\s*$').hasMatch(m.substring(0, x.start)) && RegExp(r'^\s*[A-Za-z_]').hasMatch(m.substring(x.end));
      if (x[0] == '…' || !varargs) return '$missing: tem "..." no lugar do código';
    }
    final v = _values(code, m).firstOrNull;
    return v == null ? null : '$missing: "{${v[1]}}" não é uma variável nem um componente desta tela';
  }

  /// Arruma o que tem conserto certo no projeto todo. O que não tem continua aparecendo como problema.
  static List<String> fix(AppProject p) {
    final notes = <String>[];
    for (final c in p.customBlocks) {
      final java = _support(_customParams(c));
      if (java == c.java) continue;
      _setJava(c, java);
      notes.add('Bloco "${c.name}": o código Java usava o nome do campo no lugar do valor; foi arrumado.');
    }
    for (final e in p.javaFiles.entries.toList()) {
      final now = _support(_replace(e.value, (n, _) => RegExp('\\b${RegExp.escape(n)}\\b').allMatches(e.value).length > 1 ? n : null));
      if (now == e.value) continue;
      p.javaFiles[e.key] = now;
      notes.add('Java ${e.key}: o código tinha marcadores inválidos; foi arrumado.');
    }
    for (final s in [...p.screens, ...p.customViews]) {
      _walk(p, s, s, s.onOpen, const {}, notes);
      _walk(p, s, s, s.onFab, const {}, notes);
      for (final f in s.funcs) {
        _walk(p, s, s, f.actions, CodeGen.funcArgs(f).$1, notes);
      }
      for (final e in s.activityEvents.entries) {
        _walk(p, s, s, e.value, AppScreen.activityEventArgs(e.key), notes);
      }
      for (final c in s.all.toList()) {
        for (final e in c.events.entries.toList()) {
          final scope = e.key == EventType.bindItem ? p.bindScreen(s, c) : s;
          _walk(p, s, scope, e.value, CodeGen.eventJavaArgs(e.key), notes);
        }
      }
      for (final v in s.vars.toList()) {
        for (final e in v.events.entries) {
          final args = v.kind.events.where((x) => x.name == e.key).firstOrNull?.args ?? const {};
          _walk(p, s, s, e.value, {for (final a in args.entries) a.key: a.value.$1}, notes);
        }
      }
    }
    return notes;
  }

  static void _setJava(CustomBlock c, String java) {
    c.java = java;
    if (customBlockDefs.containsKey(c.name)) customBlockDefs[c.name] = c.def;
  }

  // ---------------------------------------------------------------------------
  // Leitura do Java
  // ---------------------------------------------------------------------------
  static final _marker = RegExp(r'\$?\{\s*((?:salvo:)?[A-Za-z_]\w*)\s*\}');

  /// O mesmo código, do mesmo tamanho, com o miolo dos textos e os comentários em branco.
  static String _mask(String code) {
    final b = StringBuffer();
    var i = 0;
    void blank(int to) {
      for (; i < to && i < code.length; i++) {
        b.write(code[i] == '\n' ? '\n' : ' ');
      }
    }

    while (i < code.length) {
      final c = code[i];
      if (code.startsWith('//', i)) {
        final e = code.indexOf('\n', i);
        blank(e < 0 ? code.length : e);
      } else if (code.startsWith('/*', i)) {
        final e = code.indexOf('*/', i + 2);
        blank(e < 0 ? code.length : e + 2);
      } else if (c == '"' || c == "'") {
        b.write(c);
        i++;
        var j = i;
        while (j < code.length && code[j] != c && code[j] != '\n') {
          j += code[j] == r'\' ? 2 : 1;
        }
        blank(j);
        if (i < code.length && code[i] == c) {
          b.write(c);
          i++;
        }
      } else {
        b.write(c);
        i++;
      }
    }
    return b.toString();
  }

  /// Os "{nome}" usados como valor. Não confunde com vetor (new String[]{nome}), anotação ou bloco de código.
  static Iterable<RegExpMatch> _values(String code, String masked) sync* {
    for (final m in _marker.allMatches(masked)) {
      if (const {'s1', 's2', 'u'}.contains(m[1])) continue;
      final before = masked.substring(0, m.start).trimRight();
      if (before.isEmpty) continue;
      final last = before[before.length - 1];
      final after = masked.substring(m.end).trimLeft();
      if (last == '(' || last == ',') {
        final open = _openAt(before);
        if (open < 0 || before[open] != '(' || RegExp(r'@[\w.]+\s*$').hasMatch(before.substring(0, open))) continue;
      } else if (last == '=') {
        if (RegExp(r'\[\s*\]\s*\w*(\s*\[\s*\])*\s*=$').hasMatch(before)) continue;
        final open = _openAt(before);
        if (open >= 0 && before[open] == '(' && RegExp(r'@[\w.]+\s*$').hasMatch(before.substring(0, open))) continue;
      } else if (!'+-*/%!<&|?'.contains(last) && !RegExp(r'\breturn$').hasMatch(before) && !after.startsWith('.')) {
        continue;
      }
      yield m;
    }
  }

  /// Onde abriu o parêntese, colchete ou chave em que o fim de [before] está (-1 = nenhum).
  static int _openAt(String before) {
    var depth = 0;
    for (var i = before.length - 1; i >= 0; i--) {
      if (')]}'.contains(before[i])) depth++;
      if ('([{'.contains(before[i]) && --depth < 0) return i;
    }
    return -1;
  }

  /// Fim (depois do fechamento) do que abre em [open], ou -1.
  static int _closeOf(String masked, int open) {
    var depth = 0;
    for (var i = open; i < masked.length; i++) {
      if ('([{'.contains(masked[i])) depth++;
      if (')]}'.contains(masked[i]) && --depth == 0) return i + 1;
    }
    return -1;
  }

  static String _replace(String code, String? Function(String name, bool isTarget) value) {
    final masked = _mask(code);
    final b = StringBuffer();
    var last = 0;
    for (final m in _values(code, masked)) {
      final v = value(m[1]!, masked.substring(m.end).trimLeft().startsWith('.'));
      if (v == null) continue;
      b
        ..write(code.substring(last, m.start))
        ..write(v);
      last = m.end;
    }
    return last == 0 ? code : '$b${code.substring(last)}';
  }

  /// Bibliotecas de suporte antigas: hoje são AndroidX (as antigas não existem mais no SDK).
  static String _support(String code) {
    if (!code.contains('android.support.')) return code;
    var out = code;
    for (final (from, to) in const [
      ('android.support.v7.widget.CardView', 'androidx.cardview.widget.CardView'),
      ('android.support.v7.widget.Toolbar', 'androidx.appcompat.widget.Toolbar'),
      ('android.support.v7.widget.', 'androidx.recyclerview.widget.'),
      ('android.support.v7.app.', 'androidx.appcompat.app.'),
      ('android.support.v4.content.', 'androidx.core.content.'),
      ('android.support.v4.app.Fragment', 'androidx.fragment.app.Fragment'),
      ('android.support.v4.app.', 'androidx.core.app.'),
      ('android.support.v4.view.ViewPager', 'androidx.viewpager.widget.ViewPager'),
      ('android.support.v4.widget.SwipeRefreshLayout', 'androidx.swiperefreshlayout.widget.SwipeRefreshLayout'),
    ]) {
      out = out.replaceAll(from, to);
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // "{nome}"
  // ---------------------------------------------------------------------------

  /// Bloco novo: "{path}" é o campo %s.path (ou o que vem depois da palavra "path") do texto do bloco.
  static String _customParams(CustomBlock c) {
    final toks = BlockDef.specToken.allMatches(c.spec).toList();
    if (toks.isEmpty) return c.java;
    int? indexOf(String n) {
      for (var i = 0; i < toks.length; i++) {
        final word = RegExp(r'([A-Za-zÀ-ú_]\w*)\W*$').firstMatch(c.spec.substring(i == 0 ? 0 : toks[i - 1].end, toks[i].start))?[1];
        if (toks[i][0]!.split('.').last == n || word?.toLowerCase() == n.toLowerCase()) return i;
      }
      return toks.length == 1 && !c.java.contains('{0}') ? 0 : null;
    }

    return _replace(c.java, (n, _) {
      final i = indexOf(n);
      return i == null ? null : '{$i}';
    });
  }

  /// O que "{nome}" quer dizer nesse evento (null = não dá para saber).
  static String? _valueOf(AppProject p, AppScreen s, AppScreen scope, Map<String, String> args, String name, bool isTarget) {
    if (name.startsWith('salvo:')) return '_prefs.getString("${name.substring(6)}", "")';
    if (args[name] case final a?) return a;
    final c = scope.find(name) ?? s.find(name);
    if (c != null) {
      return !isTarget && const {CompType.input, CompType.text, CompType.button, CompType.materialButton, CompType.autoComplete, CompType.textInput}.contains(c.type)
          ? '${c.id}.getText().toString()'
          : c.id;
    }
    if (s.vars.any((v) => v.name == name) || BlockJava.declaredInCode(p, s, name)) return name;
    // outra tela manda esse valor ao abrir esta
    final sent = p.screens.where((o) => o != s).any((o) => CodeGen.actionsOf(o)
        .any((a) => a.block?.op == 'intentPutExtra' && a.block!.params.length > 1 && '${a.block!.params[1]}' == name));
    if (sent && !s.isFragment) return '_extra("$name")';
    // só uma variável de texto parecida (apk_path para path)
    final near = [
      for (final v in s.vars)
        if (v.kind == VarKind.string && v.name.toLowerCase().split('_').contains(name.toLowerCase())) v.name,
    ];
    return near.length == 1 ? near.single : null;
  }

  /// "area.canvas" e "area.bitmap" pela classe: no Sketchware Pro a Área de desenho é um LinearLayout.
  static String _drawPads(AppScreen s, String code) {
    var out = code;
    for (final c in s.all.where((c) => c.type == CompType.drawPad)) {
      final id = RegExp.escape(c.id);
      if (RegExp('\\b(Canvas|Bitmap)\\s+$id\\b').hasMatch(out)) continue; // variável do código com o mesmo nome
      final masked = _mask(out);
      final b = StringBuffer();
      var last = 0;
      for (final m in RegExp('(?<![\\w.])$id(?=\\s*\\.\\s*(?:(?:bitmap|canvas)\\b(?!\\s*\\()|(?:setImageBitmap|setBitmap|getBitmap)\\s*\\())').allMatches(masked)) {
        b.write('${out.substring(last, m.start)}DesenhoView.of(${c.id})');
        last = m.end;
      }
      out = '$b${out.substring(last)}';
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Eventos
  // ---------------------------------------------------------------------------
  static const _direct = {'addSourceDirectly', 'asdString', 'asdNumber', 'asdBoolean', 'asdView'};

  static void _walk(AppProject p, AppScreen s, AppScreen scope, List<AppAction> l, Map<String, String> args, List<String> notes) {
    String fixed(String code) {
      final out = _support(_replace(code, (n, t) => _valueOf(p, s, scope, args, n, t)));
      final pads = _drawPads(scope, out);
      if (out != code) notes.add('${s.name}: o código Java tinha marcadores inválidos (ex.: {path} no lugar de path); foi arrumado.');
      return pads;
    }

    void block(Block b) {
      if (b.op == 'javaOff') return;
      if (_direct.contains(b.op) && b.params.isNotEmpty && b.params[0] is String) b.params[0] = fixed(b.params[0] as String);
      for (final x in b.params) {
        if (x is Block) block(x);
      }
      _walk(p, s, scope, b.sub1, args, notes);
      _walk(p, s, scope, b.sub2, args, notes);
    }

    for (var i = 0; i < l.length; i++) {
      final a = l[i], b = a.block;
      if (a.type == ActionType.java) a.code = fixed(a.code);
      if (b != null) block(b);
      _walk(p, s, scope, a.then, args, notes);
      _walk(p, s, scope, a.otherwise, args, notes);

      final custom = b == null ? null : p.customBlocks.where((c) => c.name == b.op).firstOrNull;
      if (custom != null) {
        // marcador que não é campo do bloco: vale o que existe na tela onde ele é usado
        final now = _replace(custom.java, (n, t) => _valueOf(p, s, scope, args, n, t));
        if (now != custom.java) {
          _setJava(custom, now);
          notes.add('Bloco "${custom.name}": o código Java tinha marcadores inválidos; foi arrumado.');
        }
      }
      final code = a.type == ActionType.java
          ? a.code
          : custom?.java ?? (b?.op == 'addSourceDirectly' && b!.params.firstOrNull is String ? b.params.first as String : null);
      if (code == null) continue;
      final (rest, shown) = _adapters(p, s, code, notes);
      if (shown.isEmpty) continue;
      if (a.type == ActionType.java) {
        a.code = rest;
      } else if (custom != null) {
        _setJava(custom, rest);
      } else {
        b!.params[0] = rest;
      }
      final empty = rest.trim().isEmpty && custom == null;
      if (empty) l.removeAt(i);
      l.insertAll(empty ? i : i + 1, shown);
      i += shown.length - (empty ? 1 : 0);
    }
  }

  // ---------------------------------------------------------------------------
  // lista.setAdapter(new ... { ... })
  // ---------------------------------------------------------------------------
  static const _show = {
    CompType.list: 'listSetCustomViewData',
    CompType.grid: 'gridSetCustomViewData',
    CompType.recycler: 'recyclerSetCustomViewData',
    CompType.viewPager: 'pagerSetCustomViewData',
  };

  /// Adaptador que a IA não escreveu ("{ ... }"): sai do código e entra o bloco "mostrar dados" da lista,
  /// que já monta o adaptador. Devolve o código que sobrou e os blocos novos.
  static (String, List<AppAction>) _adapters(AppProject p, AppScreen s, String code, List<String> notes) {
    final out = <AppAction>[];
    var rest = code, from = 0;
    while (true) {
      final masked = _mask(rest);
      final m = RegExp(r'\b(\w+)\s*\.\s*setAdapter\s*(\()\s*new\b').allMatches(masked, from).firstOrNull;
      if (m == null) break;
      from = m.end;
      final open = masked.indexOf('(', m.start);
      var end = _closeOf(masked, open);
      if (end < 0) break;
      final body = masked.substring(open, end);
      final hollow = body.contains('...') && problem(rest.substring(open, end)) != null || RegExp(r'\)\s*\{\s*\}\s*\)$').hasMatch(body);
      final c = s.all.where((c) => c.id == m[1] && !c.isIncluded && _show.containsKey(c.type)).firstOrNull;
      if (!hollow || c == null) continue;
      final lists = [for (final v in s.vars) if (v.kind == VarKind.listMap) v.name];
      // a lista que o código acabou de encher; senão, a única da tela
      final filled = RegExp(r'\b(\w+)\s*\.\s*add\s*\(').allMatches(masked.substring(0, m.start)).map((x) => x[1]!).where(lists.contains).lastOrNull;
      final rows = filled ?? (lists.length == 1 ? lists.single : null);
      if (rows == null) continue;
      final tail = RegExp(r'^\s*;').firstMatch(masked.substring(end));
      if (tail != null) end += tail.end;
      _itemOf(p, s, c, rows, rest);
      rest = rest.substring(0, m.start) + rest.substring(end);
      from = m.start;
      out.add(AppAction.ofBlock(Block(op: _show[c.type]!, params: [c.id, rows])));
      notes.add('${s.name}: a IA não escreveu o adaptador da lista "${c.id}"; agora ela mostra "$rows" com os blocos do Criador.');
    }
    return (rest, out);
  }

  /// Item da lista: usa a Custom View escolhida (ou cria uma simples) e mostra nela os campos de cada linha.
  static void _itemOf(AppProject p, AppScreen s, AppComponent c, String rows, String code) {
    final keys = <String>{
      for (final m in RegExp(r'\.put\s*\(\s*"(\w+)"').allMatches(code)) m[1]!,
      for (final a in CodeGen.actionsOf(s))
        if (a.block case final b? when b.op == 'addListMap' && b.params.length > 2 && '${b.params[2]}' == rows && b.params[0] is String) '${b.params[0]}',
    };
    if (keys.isEmpty) return;
    var item = p.customView(c.itemLayout);
    if (item == null) {
      var name = 'item_${c.id}';
      while (p.customView(name) != null || p.screen(name) != null) {
        name = '${name}_';
      }
      var first = true;
      final texts = <AppComponent>[];
      for (final k in keys) {
        final id = AppComponent.validId.hasMatch('txt_$k') ? 'txt_$k' : 'txt_${texts.length + 1}';
        texts.add(AppComponent(id: id, type: CompType.text, text: k, textSize: first ? 16 : 13, bold: first));
        first = false;
      }
      item = AppScreen(name: name, title: name, components: [
        AppComponent(id: 'linha', type: CompType.linearV, width: 'match', padding: 12, children: texts),
      ]);
      p.customViews.add(item);
      c.itemLayout = name;
      p.link();
    }
    final bind = c.events[EventType.bindItem] ??= [];
    if (bind.isNotEmpty) return;
    final fields = item.all.where((x) => x.type == CompType.text).toList();
    final free = [...fields];
    for (final k in keys) {
      final f = free.where((x) => x.id == k || x.id.endsWith('_$k')).firstOrNull ?? free.firstOrNull;
      if (f == null) break;
      free.remove(f);
      bind.add(AppAction.ofBlock(Block(op: 'setText', params: [
        f.id,
        Block(op: 'getAtListMap', params: [Block(op: 'getArg', spec: 'position', type: 'd'), k, rows]),
      ])));
    }
  }
}
