import '../models/app_project.dart';
import '../models/blocks.dart';
import '../models/motion.dart';
import 'codegen.dart';
import 'fragment_java.dart';
import 'java_draft.dart';

class _Bad implements Exception {
  _Bad(this.reason);
  final String reason;
}

/// Converte blocos em Java para uma tela.
class BlockJava {
  BlockJava(this.p, this.s, this.writeActions);
  final AppProject p;
  final AppScreen s;

  /// Escreve uma lista de ações (para os encaixes dos blocos).
  final void Function(StringBuffer b, List<AppAction> list, int ind) writeActions;

  /// Argumentos do evento atual (ex.: position -> _pos).
  Map<String, String> args = const {};

  /// Tipo de cada argumento (s, d, b ou '' para objetos). Sem tipo: número.
  Map<String, String> argTypes = const {};

  /// Dentro do corpo de um More Block: o que ele devolve ('' = nada). null = fora de More Block.
  String? funcReturn;
  final issues = <String>[];
  int _u = 0;

  static String _pad(int n) => ' ' * n;

  /// Motivo de o bloco não gerar código (null = ok). Não escreve nada.
  String? check(Block b) {
    try {
      final tmp = StringBuffer();
      _stmt(tmp, b, 0);
      return null;
    } on _Bad catch (e) {
      return e.reason;
    }
  }

  void statement(StringBuffer out, Block b, int ind) {
    final tmp = StringBuffer();
    try {
      _stmt(tmp, b, ind);
      out.write(tmp);
    } on _Bad catch (e) {
      issues.add('${s.name}: bloco "${b.render()}": ${e.reason}');
      out.writeln('${_pad(ind)}// bloco ignorado (${e.reason}): ${b.render().replaceAll('\n', ' ')}');
    }
  }

  void _stmt(StringBuffer out, Block b, int ind) {
    final d = b.def;
    if (b.op == 'javaOff') throw _Bad('código desativado');
    if (b.op == 'definedFunc') {
      final f = s.func(b.funcName);
      if (f == null) throw _Bad('More Block "${b.funcName}" não existe nesta tela');
      out.writeln('${_pad(ind)}${_call(f, b)};');
      return;
    }
    if (b.op.startsWith('funcReturn')) {
      final want = switch (b.op) { 'funcReturnBool' => 'b', 'funcReturnNum' => 'd', 'funcReturnStr' => 's', _ => '' };
      final r = funcReturn;
      if (r == null) throw _Bad('"devolver" só funciona dentro de um More Block');
      if (r != want) {
        throw _Bad(r.isEmpty
            ? 'este More Block não devolve valor (use "sair do More Block")'
            : 'este More Block devolve ${ScreenFunc.returnTypes[r]}: use o "devolver" desse tipo');
      }
    }
    if (d == null) throw _Bad('bloco "${b.op}" ainda não é suportado');
    if (d.isReporter) throw _Bad('bloco de valor solto (precisa ficar dentro de outro bloco)');
    final need = _contextOnly[b.op];
    if (need != null && !args.containsKey(need.$1)) throw _Bad(need.$2);
    final comp = _needsComponent[b.op];
    if (comp != null && !s.vars.any((v) => v.kind == comp)) {
      throw _Bad('adicione o componente ${comp.name[0].toUpperCase()}${comp.name.substring(1)} nesta tela (aba Componente)');
    }
    _complete(b, d);
    var java = d.java;
    if (b.op == 'intentSetScreen' && b.params.length > 1 && (screenOf(p, '${b.params[1]}')?.isFragment ?? false)) {
      // um Fragment não abre por Intent: abre dentro da tela que mostra Fragments
      java = '{0}.setClass(getApplicationContext(), ${FragmentJava.hostClass}.class);\n{0}.putExtra("${FragmentJava.hostExtra}", {1}.class.getName());';
    }
    final values = _params(b, d);
    // "repeat" importado do Sketchware Pro com o id do bloco: a variável fica _repeat<id> (_r + epeat<id>),
    // como no Pro, para o código Java colado dentro do laço continuar achando ela
    final u = b.op == 'repeat' && RegExp(r'^\d+$').hasMatch(b.spec) ? 'epeat${b.spec}' : '${_u++}';
    final pad = _pad(ind);
    // {s1}/{s2} já vêm recuados; o que vem depois deles (ex.: "}") fica no recuo do bloco
    final body = java
        .split('\n')
        .map((l) => RegExp(r'^\s*\{s[12]\}').hasMatch(l)
            ? l.replaceFirstMapped(RegExp(r'^\s*(\{s[12]\})(.*)$'), (m) => '${m.group(1)}${m.group(2)!.isEmpty ? '' : '$pad${m.group(2)}'}')
            : '$pad$l')
        .join('\n');
    final code = body.replaceAllMapped(RegExp(r'\{(\d+|s1|s2|u)\}'), (m) {
      final k = m.group(1)!;
      if (k == 'u') return u;
      if (k == 's1' || k == 's2') {
        final sb = StringBuffer();
        writeActions(sb, k == 's1' ? b.sub1 : b.sub2, ind + 4);
        return sb.toString();
      }
      return values[int.parse(k)];
    });
    out.writeln(code.trimRight());
  }

  /// Expressão Java de um bloco de valor, já convertida para o tipo [want] (s, d, b).
  String expr(Block b, String want) {
    final (code, type) = _expr(b);
    return _coerce(code, type, want);
  }

  /// Código escrito à mão (código direto ou "Meus blocos") com pedaço faltando não compila: fica de fora, com o aviso.
  static void _complete(Block b, BlockDef d) {
    final code = d.category == myBlocksCategory ? d.java : (_written.contains(b.op) && b.params.firstOrNull is String ? b.params.first as String : null);
    final w = code == null ? null : JavaDraft.problem(code);
    if (w != null) throw _Bad(w);
  }

  static const _written = {'addSourceDirectly', 'asdString', 'asdNumber', 'asdBoolean', 'asdView'};

  (String, String) _expr(Block b) {
    if (b.op == 'getVar') {
      final v = s.vars.where((v) => v.name == b.spec).firstOrNull;
      if (v == null) throw _Bad('variável "${b.spec}" não existe nesta tela');
      final t = v.kind.reporter.isEmpty ? 's' : v.kind.reporter;
      return (v.kind.reporter.isEmpty ? 'String.valueOf(${v.name})' : v.name, t);
    }
    if (b.op == 'getArg') {
      final a = args[b.spec];
      if (a == null) throw _Bad('"${b.spec}" não existe neste evento');
      final ty = argTypes[b.spec] ?? switch (b.spec) { 'isChecked' => 'b', 'charSeq' || 'letter' || 'pattern' => 's', _ => 'd' };
      if (ty.isEmpty) throw _Bad('"${b.spec}" é um componente/lista: use numa escolha, não como valor');
      return (a, ty);
    }
    if (b.op == 'definedFunc') {
      final f = s.func(b.funcName);
      if (f == null) throw _Bad('More Block "${b.funcName}" não existe nesta tela');
      if (f.returns.isEmpty) throw _Bad('More Block "${f.name}" não devolve valor');
      return (_call(f, b), f.returns);
    }
    final d = b.def;
    if (d == null) throw _Bad('bloco "${b.op}" ainda não é suportado');
    if (!d.isReporter) throw _Bad('"${d.spec}" não é um bloco de valor');
    _complete(b, d);
    final values = _params(b, d);
    final code = d.java.replaceAllMapped(RegExp(r'\{(\d+)\}'), (m) => values[int.parse(m.group(1)!)]);
    return (code, d.type);
  }

  /// Chamada de um More Block: _nome(valores…).
  String _call(ScreenFunc f, Block b) {
    final ps = f.params;
    final vals = <String>[
      for (var i = 0; i < ps.length; i++) _param(i < b.params.length ? b.params[i] : '', ps[i].$1),
    ];
    return '_${f.name}(${vals.join(', ')})';
  }

  static String _coerce(String code, String from, String want) {
    if (from == want) return code;
    return switch ((from, want)) {
      ('d', 's') => '_fmt($code)',
      ('b', 's') => 'String.valueOf($code)',
      ('s', 'd') => '_num($code)',
      ('b', 'd') => '(($code) ? 1 : 0)',
      ('s', 'b') => 'Boolean.parseBoolean($code)',
      ('d', 'b') => '(($code) != 0)',
      _ => code,
    };
  }

  List<String> _params(Block b, BlockDef d) {
    final out = <String>[];
    final toks = d.params;
    for (var i = 0; i < toks.length; i++) {
      final v = i < b.params.length ? b.params[i] : '';
      final t = toks[i];
      if (_patternParam(b.op, i, v, out) case final dots?) {
        out.add(dots);
        continue;
      }
      if (d.category == myBlocksCategory && t.startsWith('m.') && !_knownMenu(t.substring(2))) {
        out.add(v is Block ? expr(v, 's') : '${v ?? ''}'); // escolha que só o Sketchware conhece: valor cru
        continue;
      }
      out.add(_param(v, t));
    }
    return out;
  }

  String _param(Object? v, String tok) {
    if (tok.startsWith('m.')) {
      if (v is Block) {
        // ação do Intent aceita texto (ex.: "android.settings.WIFI_SETTINGS" vindo de variável ou bloco)
        if (tok == 'm.intentAction' && !(v.op == 'getArg' && args.containsKey(v.spec))) return expr(v, 's');
        if (v.op == 'getVar') return _menu(tok.substring(2), v.spec);
        if (v.op == 'getArg' && args.containsKey(v.spec)) {
          // lista/mapa/variável só aceita parâmetro do More Block do mesmo jeito (ex.: "position" é número, não lista)
          final kind = tok.substring(2);
          final asList = !_compKinds.containsKey(kind) && (kind.startsWith('list') || kind == 'varMap');
          if (asList && argTypes[v.spec] != '') {
            throw _Bad('"${v.spec}" é um número, não ${kind == 'varMap' ? 'um mapa' : 'uma lista'}: escolha a lista certa no bloco');
          }
          return args[v.spec]!; // parâmetro do More Block
        }
        // como no Sketchware Pro (Fx.java): qualquer bloco encaixado numa escolha vira o código dele
        if (_written.contains(v.op) && v.params.isNotEmpty && v.params.first is String) {
          final code = (v.params.first as String).trim().replaceAll(RegExp(r';+$'), '');
          if (code.isNotEmpty) return code;
        }
        if (v.op == 'getArg') return '_${v.spec}'; // parâmetro de More Block com o nome que o Pro usa
        final t = v.blockType.trim();
        if (t.isNotEmpty) return expr(v, const {'s', 'd', 'b'}.contains(t) ? t : 's');
        throw _Bad('escolha "${tok.substring(2)}" não aceita bloco');
      }
      return _menu(tok.substring(2), '${v ?? ''}'.trim());
    }
    if (tok == 's.inputOnly') return v is Block ? expr(v, 's') : '${v ?? ''}';
    final want = tok.startsWith('s') ? 's' : tok;
    if (v is Block) return expr(v, want);
    final t = '${v ?? ''}';
    switch (want) {
      case 'd':
        final n = double.tryParse(t.trim().replaceAll(',', '.'));
        if (n == null) return '0';
        if (n != n.roundToDouble() || n.abs() >= 1e15) return '$n';
        // inteiro maior que um int do Java (ex.: 9999999999) vira long, senão não compila
        return n.abs() > 2147483647 ? '${n.toInt()}L' : '${n.toInt()}';
      case 'b':
        return t.trim() == 'false' ? 'false' : (t.trim().isEmpty ? 'false' : 'true');
      default:
        return CodeGen.javaStr(t);
    }
  }

  /// Blocos que só funcionam dentro de certos eventos (como no Sketchware).
  static const _contextOnly = <String, (String, String)>{
    'returnTitle': ('@titulo', 'só funciona no evento "Título de cada página" (onTabAdded) do FragmentAdapter'),
    'returnFragment': ('@fragment', 'só funciona no evento "Fragment de cada página" (onFragmentAdded) do FragmentAdapter'),
    'setRecyclerViewLayoutParams': ('@view', 'só funciona em "ao montar cada item" (onBindCustomView)'),
    'menuAddItem': ('@menu', 'só funciona em "Ao criar o menu" (onCreateOptionsMenu)'),
    'menuAddSubmenu': ('@menu', 'só funciona em "Ao criar o menu" (onCreateOptionsMenu)'),
    'submenuAddItem': ('@menu', 'só funciona em "Ao criar o menu" (onCreateOptionsMenu)'),
    'menuClear': ('@menu', 'só funciona em "Ao criar o menu" (onCreateOptionsMenu)'),
    'menuFindItem': ('@menu', 'só funciona em "Ao criar o menu" (onCreateOptionsMenu)'),
    'menuInflater': ('@menu', 'só funciona em "Ao criar o menu" (onCreateOptionsMenu)'),
    'menuAddMenuItem': ('@menu', 'só funciona em "Ao criar o menu" (onCreateOptionsMenu)'),
  };

  /// Blocos sem escolha de componente que precisam de um componente na tela (como no Sketchware Pro).
  static const _needsComponent = <String, VarKind>{
    'datePickerDialogShow': VarKind.datePickerDialog,
  };

  static const _compKinds = <String, Set<CompType>>{
    'view': {...CompType.values},
    'textview': {
      CompType.text,
      CompType.button,
      CompType.input,
      CompType.checkbox,
      CompType.toggle,
      CompType.radio,
      CompType.autoComplete,
      CompType.multiAutoComplete,
      CompType.materialButton,
      CompType.textInput,
    },
    'edittext': {CompType.input, CompType.autoComplete, CompType.multiAutoComplete, CompType.textInput},
    'textinputlayout': {CompType.textInput},
    'tablayout': {CompType.tabLayout},
    'bottomnavigation': {CompType.bottomNav},
    'swiperefreshlayout': {CompType.swipeRefresh},
    'actv': {CompType.autoComplete},
    'mactv': {CompType.multiAutoComplete},
    'videoview': {CompType.video},
    'searchview': {CompType.search},
    'checkbox': {CompType.checkbox, CompType.toggle, CompType.radio},
    'compoundButton': {CompType.checkbox, CompType.toggle, CompType.radio},
    'imageview': {CompType.image, CompType.circleImage},
    'seekbar': {CompType.seek, CompType.progress},
    'progressbar': {CompType.progress, CompType.seek},
    'spinner': {CompType.spinner},
    'switch': {CompType.toggle},
    'listview': {CompType.list, CompType.grid},
    'webview': {CompType.web},
    'cardview': {CompType.card},
    'gridview': {CompType.grid},
    'recyclerview': {CompType.recycler},
    'viewpager': {CompType.viewPager},
    'calendarview': {CompType.calendarView},
    'timepicker': {CompType.timePicker},
    'datepicker': {CompType.datePicker},
    'ratingbar': {CompType.rating},
    'patternview': {CompType.patternLock},
    'drawpad': {CompType.drawPad},
    'youtubeview': {CompType.youtube},
  };

  /// Escolha de componente visual (ex.: %m.textview).
  static bool isViewMenu(String k) => _compKinds.containsKey(k);

  /// Peça que mudou de nome: troca nos campos de escolha de peça, também nos blocos encaixados.
  static void renameView(Block b, String old, String name) {
    final kinds = b.def?.params ?? const <String>[];
    for (var i = 0; i < b.params.length; i++) {
      final v = b.params[i];
      if (v is Block) {
        renameView(v, old, name);
      } else if (v == old && i < kinds.length && kinds[i].startsWith('m.') && isViewMenu(kinds[i].substring(2))) {
        b.params[i] = name;
      }
    }
  }

  static bool _knownMenu(String k) =>
      _compKinds.containsKey(k) ||
      k == 'list' ||
      VarKind.values.any((v) => v.menu == k) ||
      fixedMenus.containsKey(k) ||
      const {
        'activity', 'visible', 'color', 'calendarField', 'intentAction', 'resource', 'sound', 'font', 'submenu', //
        'fragment', 'dialogFragment', 'resource_bg', 'image', 'drawable', 'Permission', 'ResString', 'menu', 'menuitem', 'inputstream', 'import', 'efeitoAnim', 'curvaAnim',
      }.contains(k);

  /// Escolhas com opções fixas (os valores são os mesmos do Sketchware).
  static const fixedMenus = <String, List<String>>{
    'animatorproperty': ['rotation', 'alpha', 'translationX', 'translationY', 'scaleX', 'scaleY', 'rotationX', 'rotationY'],
    'patternviewmode': ['CORRECT', 'AUTO_DRAW', 'WRONG'],
    'aniRepeatMode': ['RESTART', 'REVERSE'],
    'aniInterpolator': ['Linear', 'Accelerate', 'Decelerate', 'AccelerateDeccelerate', 'Bounce'],
    'intentFlags': ['CLEAR_TOP', 'NEW_TASK', 'SINGLE_TOP', 'CLEAR_TASK', 'NO_HISTORY'],
    'cacheMode': ['LOAD_DEFAULT', 'LOAD_NO_CACHE', 'LOAD_CACHE_ONLY', 'LOAD_CACHE_ELSE_NETWORK'],
    'method': ['GET', 'POST', 'PUT', 'DELETE', 'PATCH'],
    'requestType': ['REQUEST_PARAM', 'REQUEST_BODY'],
    'providerType': ['GPS_PROVIDER', 'NETWORK_PROVIDER'],
    'directoryType': [
      'DIRECTORY_DOWNLOADS', 'DIRECTORY_PICTURES', 'DIRECTORY_DCIM', 'DIRECTORY_MUSIC', 'DIRECTORY_MOVIES',
      'DIRECTORY_DOCUMENTS', 'DIRECTORY_ALARMS', 'DIRECTORY_NOTIFICATIONS', 'DIRECTORY_PODCASTS', 'DIRECTORY_RINGTONES',
    ],
    'typeface': ['normal', 'bold', 'italic', 'bold|italic'],
    'fabVisible': ['show', 'hide'],
    'LayoutParam': ['MATCH_PARENT', 'WRAP_CONTENT'],
    'gridstretchmode': ['NO_STRETCH', 'STRETCH_SPACING', 'STRETCH_COLUMN_WIDTH', 'STRETCH_SPACING_UNIFORM'],
    // listas do Sketchware Pro (a/a/a/uq.java)
    'til_box_mode': ['NONE', 'OUTLINED', 'FILLED'],
    'fabsize': ['AUTO', 'MINI', 'NORMAL'],
    'menuaction': ['SHOW_AS_ACTION_ALWAYS', 'SHOW_AS_ACTION_COLLAPSE_ACTION_VIEW', 'SHOW_AS_ACTION_IF_ROOM', 'SHOW_AS_ACTION_NEVER', 'SHOW_AS_ACTION_WITH_TEXT'],
    'porterduff': ['MULTIPLY', 'SCREEN', 'ADD', 'SRC_IN', 'SRC_ATOP', 'SRC_OVER'],
    'transcriptmode': ['TRANSCRIPT_MODE_NORMAL', 'TRANSCRIPT_MODE_DISABLED', 'TRANSCRIPT_MODE_ALWAYS_SCROLL'],
    'listscrollparam': ['SCROLL_STATE_IDLE', 'SCROLL_STATE_FLING', 'SCROLL_STATE_TOUCH_SCROLL'],
    'recyclerscrollparam': ['SCROLL_STATE_IDLE', 'SCROLL_STATE_SETTLING', 'SCROLL_STATE_DRAGGING'],
    'pagerscrollparam': ['SCROLL_STATE_IDLE', 'SCROLL_STATE_SETTLING', 'SCROLL_STATE_DRAGGING'],
    'gravity_v': ['TOP', 'BOTTOM', 'CENTER_VERTICAL'],
    'gravity_h': ['LEFT', 'RIGHT', 'CENTER_HORIZONTAL'],
    'gravity_t': ['TOP', 'CENTER', 'BOTTOM'],
    'styleprogress': ['STYLE_HORIZONTAL', 'STYLE_SPINNER'],
    'Command': ['insert', 'add', 'replace', 'find-replace', 'find-replace-first', 'find-replace-all'],
    'Permission': [
      'INTERNET', 'ACCESS_NETWORK_STATE', 'CAMERA', 'RECORD_AUDIO', 'READ_EXTERNAL_STORAGE', 'WRITE_EXTERNAL_STORAGE',
      'READ_MEDIA_IMAGES', 'READ_MEDIA_VIDEO', 'READ_MEDIA_AUDIO', 'ACCESS_FINE_LOCATION', 'ACCESS_COARSE_LOCATION',
      'VIBRATE', 'CALL_PHONE', 'READ_CONTACTS', 'WRITE_CONTACTS', 'SEND_SMS', 'READ_SMS', 'RECEIVE_SMS', 'POST_NOTIFICATIONS',
      'BLUETOOTH', 'BLUETOOTH_ADMIN', 'BLUETOOTH_CONNECT', 'BLUETOOTH_SCAN', 'WAKE_LOCK', 'FOREGROUND_SERVICE',
      'RECEIVE_BOOT_COMPLETED', 'SYSTEM_ALERT_WINDOW', 'REQUEST_INSTALL_PACKAGES', 'SET_WALLPAPER', 'READ_PHONE_STATE',
    ],
  };

  /// Permissão de um bloco addPermission/removePermission no nome completo (android.permission.X).
  static String? fullPermission(Object? v) {
    var t = '${v ?? ''}'.trim();
    if (t.startsWith('Manifest.permission.')) t = t.substring('Manifest.permission.'.length);
    if (RegExp(r'^[A-Z][A-Z0-9_]*$').hasMatch(t)) return 'android.permission.$t';
    return AppProject.validPermission.hasMatch(t) ? t : null;
  }

  String? _code;

  /// O código Java escrito à mão nesta tela (código direto, ações Java, declarações) declara [name]?
  /// O código Java da tela [s] já declara essa variável?
  static bool declaredInCode(AppProject p, AppScreen s, String name) => BlockJava(p, s, (_, _, _) {})._declaredInCode(name);

  bool _declaredInCode(String name) {
    if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(name)) return false;
    _code ??= [
      for (final a in CodeGen.actionsOf(s)) ...[
        if (a.type == ActionType.java) a.code,
        if (a.block != null) ...[for (final x in _allParams(a.block!)) if (x is String) x],
      ],
      for (final v in s.vars) if (v.kind == VarKind.custom) v.extra,
    ].join('\n');
    final n = RegExp.escape(name);
    // "Tipo nome =", "Tipo nome;" ou "Tipo<..> nome ="
    return RegExp('[A-Za-z_][\\w.<>,\\[\\]]*\\s+$n\\s*[=;,)]').hasMatch(_code!);
  }

  static Iterable<Object?> _allParams(Block b) sync* {
    for (final x in b.params) {
      yield x;
      if (x is Block) yield* _allParams(x);
    }
  }

  /// Variáveis "Declaração Java" da tela com esse tipo (ex.: "private File arq;" para %m.File).
  static List<String> customTypeVars(AppScreen s, String type) => [
        for (final v in s.vars)
          if (v.kind == VarKind.custom)
            for (final m in [RegExp(r'^(?:(?:private|public|protected|static|final)\s+)*([A-Za-z_][\w.<>,\s]*?)\s+([A-Za-z_]\w*)\s*(=|;|$)').firstMatch(v.extra.trim())])
              if (m != null && m.group(1)!.split('.').last.replaceAll(RegExp(r'<.*'), '').trim() == type) m.group(2)!,
      ];

  /// Nomes de R.string do projeto (app_name e os de values/*.xml do Editor de recursos).
  static Set<String> _resStrings(AppProject p) => {
        'app_name',
        for (final e in p.resFiles.entries)
          if (e.key.startsWith('values'))
            for (final m in RegExp(r'<string\s+name="([A-Za-z0-9_]+)"').allMatches(e.value)) m.group(1)!,
      };

  /// Opções possíveis para um parâmetro `%m.kind` nesta tela.
  static List<String> options(AppProject p, AppScreen s, String kind) {
    final ck = _compKinds[kind];
    if (ck != null) return [for (final c in s.all) if (ck.contains(c.type)) c.id];
    if (kind == 'list') {
      return [for (final v in s.vars) if (const {VarKind.listNum, VarKind.listStr, VarKind.listMap}.contains(v.kind)) v.name];
    }
    final vk = VarKind.values.where((k) => k.menu == kind).firstOrNull;
    if (vk != null) return [for (final v in s.vars) if (v.kind == vk) v.name];
    return switch (kind) {
      'activity' => [for (final x in p.screens) x.name],
      'fragment' => [for (final x in p.screens) if (x.type == ScreenType.fragment) x.name],
      'dialogFragment' => [for (final x in p.screens) if (x.type.isDialog) x.name],
      'resource' || 'resource_bg' || 'image' => [...p.images.keys],
      'drawable' => [...p.images.keys, ...p.xmlDrawables],
      'menu' => [for (final k in p.resFiles.keys) if (k.startsWith('menu/')) k.substring(5, k.length - 4)],
      'ResString' => [for (final n in _resStrings(p)) 'R.string.$n'],
      _ when !fixedMenus.containsKey(kind) && customTypeVars(s, kind).isNotEmpty => customTypeVars(s, kind),
      'sound' => [...p.sounds.keys],
      'font' => ['default_font', ...p.fonts.keys],
      'efeitoAnim' => EntryEffect.presets.keys.toList(),
      'curvaAnim' => MotionCurve.presets.keys.toList(),
      _ when fixedMenus.containsKey(kind) => fixedMenus[kind]!,
      'visible' => const ['VISIBLE', 'INVISIBLE', 'GONE'],
      'submenu' => const ['submenu1', 'submenu2', 'submenu3'],
      'color' => const [
          '0xFF000000', '0xFFFFFFFF', '0xFF9E9E9E', '0xFFF44336', '0xFFE91E63', '0xFF9C27B0', '0xFF3F51B5',
          '0xFF2196F3', '0xFF009688', '0xFF4CAF50', '0xFFFFEB3B', '0xFFFF9800', '0xFF795548', '0x00000000',
        ],
      'calendarField' => const ['YEAR', 'MONTH', 'DAY_OF_MONTH', 'HOUR_OF_DAY', 'MINUTE', 'SECOND', 'MILLISECOND'],
      'intentAction' => const ['ACTION_VIEW', 'ACTION_SEND', 'ACTION_DIAL', 'ACTION_CALL', 'ACTION_EDIT'],
      _ => const [],
    };
  }

  /// Tela pelo nome ("home_fragment") ou pela classe ("HomeFragmentActivity"), como o Sketchware Pro grava.
  static AppScreen? screenOf(AppProject p, String v) =>
      p.screens.where((x) => x.activity == v).firstOrNull ??
      p.screen(v.endsWith('Activity') ? v.substring(0, v.length - 8).toLowerCase() : v);

  /// Desenho do PatternLock escolhido num bloco: o do evento (parâmetro "pattern") ou, sem escolha, o que está na tela.
  String? _patternParam(String op, int i, Object? v, List<String> before) {
    if (i != 1 || !op.startsWith('patternTo')) return null;
    final name = v is Block ? (v.op == 'getArg' ? v.spec : '') : '${v ?? ''}'.trim();
    if (v is! Block && name.isEmpty) return '${before.first}.getPatternDots()';
    return name == 'pattern' ? args['@pontos'] ?? (args.containsKey('pattern') ? '_pontos' : null) : null;
  }

  String _menu(String kind, String v) {
    if (v.isEmpty) {
      final label = kind == 'list' ? 'Lista' : VarKind.values.where((k) => k.menu == kind).firstOrNull?.label;
      throw _Bad('falta escolher "${label ?? kind}"');
    }
    final ck = _compKinds[kind];
    if (ck != null) {
      final c = s.all.where((c) => c.id == v).firstOrNull;
      if (c == null) {
        // como no Sketchware Pro: o nome vai direto para o Java; vale quando o código da tela declara essa
        // variável (ex.: botão de um diálogo inflado por código direto)
        if (_declaredInCode(v)) return v;
        // a raiz da tela do Sketchware (ex.: linear1) vira a raiz do XML; o código ganha um campo com esse nome
        if (v == s.rootId && (kind == 'view' || kind == 'linear')) return v;
        throw _Bad('componente "$v" não existe nesta tela');
      }
      if (!ck.contains(c.type)) throw _Bad('"$v" (${c.type.label}) não serve aqui');
      return v;
    }
    switch (kind) {
      case 'method':
        // método fixo (GET, POST…) ou uma variável de texto com o método escolhido
        if (fixedMenus['method']!.contains(v)) return 'RequestNetworkController.$v';
        if (s.vars.any((x) => x.name == v && x.kind == VarKind.string)) return v;
        throw _Bad('opção "$v" inválida para "method"');
      case 'activity':
        final sc = screenOf(p, v);
        if (sc == null) throw _Bad('tela "$v" não existe');
        return sc.activity;
      case 'fragment' || 'dialogFragment':
        final sc = screenOf(p, v);
        if (sc == null) throw _Bad('tela "$v" não existe');
        final dialog = kind == 'dialogFragment';
        if (dialog ? !sc.type.isDialog : sc.type != ScreenType.fragment) {
          throw _Bad('a tela "$v" é ${sc.type.label}; aqui precisa ser ${dialog ? 'DialogFragment ou BottomSheet' : 'Fragment'} (crie uma em Nova tela)');
        }
        return sc.activity;
      case 'color':
        return _color(v);
      case 'visible':
        if (!const {'VISIBLE', 'INVISIBLE', 'GONE'}.contains(v)) throw _Bad('visibilidade "$v"');
        return v;
      case 'resource' || 'resource_bg' || 'image':
        if (!p.images.containsKey(v)) throw _Bad('imagem "$v" não está no projeto (adicione em Imagens)');
        return CodeGen.drawableName(v);
      case 'drawable':
        if (p.xmlDrawables.contains(v)) return v;
        if (!p.images.containsKey(v)) throw _Bad('drawable "$v" não está no projeto (Imagens ou Gerenciador de recursos)');
        return CodeGen.drawableName(v);
      case 'menu':
        if (!p.resFiles.containsKey('menu/$v.xml')) throw _Bad('menu "$v" não existe (crie res/menu/$v.xml no Gerenciador de recursos)');
        return v;
      case 'ResString':
        final n = v.startsWith('R.string.') ? v.substring(9) : v;
        if (!_resStrings(p).contains(n)) throw _Bad('texto R.string.$n não existe (crie em values/strings.xml no Editor de recursos)');
        return 'R.string.$n';
      case 'Permission':
        if (fullPermission(v) == null) throw _Bad('permissão "$v" inválida');
        return v;
      case 'menuitem' || 'inputstream':
        // nome de uma variável nova, como no Pro
        if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(v)) throw _Bad('nome "$v" inválido');
        return v;
      case 'import':
        if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*(\.([A-Za-z_][A-Za-z0-9_]*|\*))+$').hasMatch(v)) throw _Bad('import "$v" inválido');
        return v;
      case 'sound':
        if (!p.sounds.containsKey(v)) throw _Bad('som "$v" não está no projeto (adicione em Sons do projeto)');
        return v;
      case 'font':
        if (v != 'default_font' && !p.fonts.containsKey(v)) throw _Bad('fonte "$v" não está no projeto (adicione em Fontes)');
        return '"$v"';
      case 'typeface':
        return switch (v) {
          'bold' => 'Typeface.BOLD',
          'italic' => 'Typeface.ITALIC',
          'bold|italic' => 'Typeface.BOLD_ITALIC',
          _ => 'Typeface.NORMAL',
        };
      case 'submenu':
        if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(v)) throw _Bad('nome de submenu "$v" inválido');
        return v;
      case 'fabVisible':
        return v == 'hide' ? 'GONE' : 'VISIBLE';
      case 'efeitoAnim':
        final e = EntryEffect.presets[EntryEffect.nameOf(v)];
        if (e != null) return e.java;
        // efeito com números próprios, escrito à mão no Sketchware Pro
        if (RegExp(r'^new float\[\] ?\{(-?[\d.]+f?, ?){4}-?[\d.]+f?\}$').hasMatch(v)) return v;
        throw _Bad('efeito "$v" não existe (use ${EntryEffect.presets.keys.join(', ')})');
      case 'curvaAnim':
        final c = MotionCurve.parse(v);
        if (c == null) throw _Bad('curva "$v" não existe (use ${MotionCurve.presets.keys.join(', ')})');
        return c.java;
      case 'aniInterpolator':
        return switch (v) {
          'Accelerate' => 'new android.view.animation.AccelerateInterpolator()',
          'Decelerate' => 'new android.view.animation.DecelerateInterpolator()',
          'AccelerateDeccelerate' => 'new android.view.animation.AccelerateDecelerateInterpolator()',
          'Bounce' => 'new android.view.animation.BounceInterpolator()',
          _ => 'new android.view.animation.LinearInterpolator()',
        };
      case _ when fixedMenus.containsKey(kind):
        if (!fixedMenus[kind]!.contains(v)) throw _Bad('opção "$v" inválida para "$kind"');
        return v;
      case 'intentAction':
        if (RegExp(r'^[A-Z_]+$').hasMatch(v)) return 'Intent.$v';
        // ação completa, como no Sketchware Pro: android.settings.WIFI_SETTINGS, android.media.action.IMAGE_CAPTURE
        if (RegExp(r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$').hasMatch(v)) return CodeGen.javaStr(v);
        throw _Bad('ação "$v" inválida');
      case 'calendarField':
        if (!RegExp(r'^[A-Z_]+$').hasMatch(v)) throw _Bad('valor "$v" inválido');
        return v;
    }
    final names = options(p, s, kind);
    if (names.isEmpty && !VarKind.values.any((k) => k.menu == kind) && kind != 'list') {
      // como no Pro: "%m.File", "%m.MenuItem"… escolhem variáveis Java declaradas com esse tipo
      if (RegExp(r'^[A-Z][A-Za-z0-9_]*$').hasMatch(kind)) throw _Bad('declare uma variável Java do tipo $kind (Variáveis → Declaração Java)');
      throw _Bad('escolha "$kind" ainda não é suportada (precisa de biblioteca)');
    }
    if (!names.contains(v)) {
      if (_declaredInCode(v)) return v;
      throw _Bad('"$v" não existe nas variáveis desta tela');
    }
    return v;
  }

  static String _color(String v) {
    final t = v.trim();
    if (RegExp(r'^0x[0-9A-Fa-f]{8}$').hasMatch(t)) return t.toUpperCase().replaceFirst('0X', '0x');
    if (RegExp(r'^0x[0-9A-Fa-f]{6}$').hasMatch(t)) return '0xFF${t.substring(2).toUpperCase()}';
    if (RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(t)) return '0xFF${t.substring(1).toUpperCase()}';
    if (RegExp(r'^#[0-9A-Fa-f]{8}$').hasMatch(t)) return '0x${t.substring(1).toUpperCase()}';
    if (RegExp(r'^Color\.[A-Z_]+$').hasMatch(t)) return t;
    final n = int.tryParse(t);
    if (n != null) return '0x${(n & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0').toUpperCase()}';
    throw _Bad('cor "$v" inválida');
  }

  /// Ações dentro dos blocos (para varrer o projeto).
  static Iterable<AppAction> nested(Block b) sync* {
    yield* b.sub1;
    yield* b.sub2;
  }
}
