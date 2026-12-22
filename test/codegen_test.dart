import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/block_java.dart';
import 'package:criador_apps_ia/models/templates.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/crash_screen.dart';
import 'package:flutter_test/flutter_test.dart';

/// App com TODAS as ações e componentes, para testar o gerador.
AppProject everything() {
  final p = AppProject(id: 'x', name: 'Teste "Tudo" & <Mais>', packageName: 'com.teste.tudo');
  final m = p.screens.first;
  final all = <AppAction>[
    for (final t in ActionType.values)
      AppAction(
        type: t,
        target: switch (t) {
          ActionType.listAdd || ActionType.listClear || ActionType.listRemoveItem => 'lista',
          ActionType.webLoad => 'web',
          ActionType.show || ActionType.hide => 'lista',
          _ => 'campo',
        },
        screen: 'segunda',
        text: t == ActionType.ifCond ? '{campo}' : 'Olá {campo} {num:pontos} {salvo:nome} "aspas" \\ barra\nlinha',
        text2: '10',
        key: 'pontos',
        number: 2,
        cond: 'maior',
        code: 'android.util.Log.d("teste", "ok");',
        then: [AppAction(type: ActionType.toast, text: 'sim')],
        otherwise: [AppAction(type: ActionType.toast, text: 'não')],
      ),
    AppAction(type: ActionType.setText, target: 'naoexiste', text: 'x'),
    AppAction(type: ActionType.ifCond, cond: 'marcado', text: 'caixa', then: [AppAction(type: ActionType.back)]),
  ];
  m.components.addAll([
    AppComponent(id: 'titulo', type: CompType.text, text: '@titulo com \'aspas\' e "duplas"', bold: true),
    AppComponent(id: 'campo', type: CompType.input, hint: '?dica'),
    AppComponent(id: 'botao', type: CompType.button, text: 'Botão', events: {EventType.click: all}),
    AppComponent(id: 'caixa', type: CompType.checkbox, text: 'Caixa', events: {EventType.change: all}),
    AppComponent(id: 'chave', type: CompType.toggle, text: 'Chave'),
    AppComponent(id: 'div', type: CompType.divider),
    AppComponent(id: 'esp', type: CompType.space, height: 24),
    AppComponent(id: 'lista', type: CompType.list, items: 'a\nb', saveItems: true, events: {EventType.itemClick: all}),
    AppComponent(id: 'web', type: CompType.web, height: 200, text: 'exemplo.com'),
  ]);
  m.onOpen.addAll(all);
  p.screens.add(AppScreen(name: 'segunda', title: 'Segunda'));
  return p;
}

/// App com todos os blocos do catálogo (cada um com parâmetros válidos).
AppProject blocksApp() {
  final p = AppProject(id: 'b', name: 'Blocos', packageName: 'com.teste.blocos');
  p.screens.add(AppScreen(name: 'outra', title: 'Outra'));
  final s = p.screens.first;
  s.components.addAll([
    AppComponent(id: 'texto', type: CompType.text, text: 'Oi'),
    AppComponent(id: 'campo', type: CompType.input),
    AppComponent(id: 'caixa', type: CompType.checkbox, text: 'c'),
    AppComponent(id: 'chave', type: CompType.toggle, text: 't'),
    AppComponent(id: 'lista', type: CompType.list, height: 200),
    AppComponent(id: 'web', type: CompType.web, height: 200),
    AppComponent(id: 'botao', type: CompType.button, text: 'b'),
    AppComponent(id: 'img', type: CompType.image, text: 'foto'),
    AppComponent(id: 'barra', type: CompType.seek, value: 30, max: 50, events: {
      EventType.progress: [AppAction.ofBlock(Block(op: 'doToast', params: [Block(op: 'getArg', spec: 'progressValue', type: 'd')]))],
    }),
    AppComponent(id: 'prog', type: CompType.progress, value: 10),
    AppComponent(id: 'escolha', type: CompType.spinner, items: 'um\ndois', events: {
      EventType.itemSelect: [AppAction.ofBlock(Block(op: 'doToast', params: [Block(op: 'getArg', spec: 'position', type: 'd')]))],
    }),
    AppComponent(id: 'opcao', type: CompType.radio, text: 'Opção'),
    AppComponent(id: 'grupo', type: CompType.radioGroup, children: [
      AppComponent(id: 'op_a', type: CompType.radio, text: 'A'),
      AppComponent(id: 'op_b', type: CompType.radio, text: 'B'),
    ]),
    AppComponent(id: 'cartao', type: CompType.card, background: 0xFFFFF3E0, children: [AppComponent(id: 'no_cartao', type: CompType.text, text: 'c')]),
    AppComponent(id: 'grade', type: CompType.grid, items: 'a\nb\nc', columns: 3, events: {
      EventType.itemClick: [AppAction.ofBlock(Block(op: 'doToast', params: [Block(op: 'getArg', spec: 'position', type: 'd')]))],
    }),
    AppComponent(id: 'nota', type: CompType.rating, value: 3, max: 5, events: {
      EventType.progress: [AppAction.ofBlock(Block(op: 'doToast', params: [Block(op: 'getArg', spec: 'progressValue', type: 'd')]))],
    }),
    AppComponent(id: 'faixa', type: CompType.scrollH, children: [AppComponent(id: 'dentro', type: CompType.text, text: 'x')]),
    AppComponent(id: 'sugere', type: CompType.autoComplete, items: 'maçã\nbanana', hint: 'Fruta'),
    AppComponent(id: 'sugere2', type: CompType.multiAutoComplete, items: 'a\nb'),
    AppComponent(id: 'mbotao', type: CompType.materialButton, text: 'Material', color: 0xFFFFFFFF),
    AppComponent(id: 'desenho', type: CompType.drawPad, hint: 'espessura=6; grade'),
    AppComponent(id: 'avatar', type: CompType.circleImage, text: 'foto', height: 64),
    AppComponent(id: 'busca', type: CompType.search, hint: 'Buscar', events: {
      EventType.querySubmit: [AppAction.ofBlock(Block(op: 'doToast', params: [Block(op: 'getArg', spec: 'charSeq', type: 's')]))],
      EventType.queryChange: [AppAction.ofBlock(Block(op: 'doToast', params: [Block(op: 'getArg', spec: 'charSeq', type: 's')]))],
    }),
    AppComponent(id: 'video', type: CompType.video, height: 200, events: {
      EventType.videoEnd: [AppAction.ofBlock(Block(op: 'doToast', params: ['fim']))],
    }),
    AppComponent(
      id: 'estilizado',
      type: CompType.text,
      text: 'Props',
      width: '200',
      margin: 4,
      padding: 12,
      layoutGravity: 'center_horizontal',
      lines: 2,
      italic: true,
      bold: true,
      bgImage: 'foto',
      rotation: 10,
      alpha: 0.8,
      translationX: 4,
      translationY: -2,
      scaleX: 1.1,
      scaleY: 0.9,
      customAttrs: {'android:letterSpacing': '0.1', 'android:id': '@+id/nao'},
    ),
    AppComponent(id: 'abas', type: CompType.tabLayout, items: 'Um\nDois', events: {
      EventType.tabSelected: [AppAction.ofBlock(Block(op: 'doToast', params: [Block(op: 'getArg', spec: 'position', type: 'd')]))],
    }),
    AppComponent(id: 'campo_mat', type: CompType.textInput, hint: 'Nome', text: 'oi'),
    AppComponent(id: 'puxar', type: CompType.swipeRefresh, events: {
      EventType.refresh: [AppAction.ofBlock(Block(op: 'swipeRefreshSetRefreshing', params: ['puxar', 'false']))],
    }, children: [AppComponent(id: 'no_puxar', type: CompType.text, text: 'puxe')]),
    AppComponent(id: 'nav', type: CompType.bottomNav, items: 'Início\nBusca', events: {
      EventType.navSelected: [AppAction.ofBlock(Block(op: 'doToast', params: [Block(op: 'getArg', spec: 'itemId', type: 'd')]))],
    }),
    AppComponent(id: 'relativo', type: CompType.relative, children: [AppComponent(id: 'no_rel', type: CompType.text, text: 'r')]),
    AppComponent(id: 'calendario', type: CompType.calendarView, height: 300),
    AppComponent(id: 'senha', type: CompType.patternLock, height: 300),
    AppComponent(id: 'clipe', type: CompType.youtube, height: 200),
  ]);
  p.screens.add(AppScreen(name: 'parte_fragment', title: 'Parte'));
  p.screens.add(AppScreen(name: 'aviso_dialog_fragment', title: 'Aviso'));
  // PNG mínimo 1x1
  p.images['foto'] = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
  // More Block com parâmetros, chamado no onCreate
  s.funcs.add(ScreenFunc(name: 'aviso', spec: 'aviso %s.msg %d.vezes %m.textview.alvo %b.forte', actions: [
    AppAction.ofBlock(Block(op: 'setText', params: [Block(op: 'getArg', spec: 'alvo', type: 's'), Block(op: 'getArg', spec: 'msg', type: 's')])),
    AppAction.ofBlock(Block(op: 'repeat', params: [Block(op: 'getArg', spec: 'vezes', type: 'd')], sub1: [
      AppAction.ofBlock(Block(op: 'doToast', params: [Block(op: 'getArg', spec: 'msg', type: 's')])),
    ])),
  ]));
  s.onOpen.add(AppAction.ofBlock(Block(op: 'definedFunc', spec: 'aviso %s.msg %d.vezes %m.textview.alvo %b.forte', type: ' ', params: ['oi', '2', 'texto', 'true'])));
  // More Blocks que devolvem valor (número, texto, boolean) e "sair"
  s.funcs.add(ScreenFunc(name: 'dobro', spec: 'dobro %d.x', returns: 'd', actions: [
    AppAction.ofBlock(Block(op: 'funcReturnNum', params: [Block(op: '*', params: [Block(op: 'getArg', spec: 'x', type: 'd'), '2'])])),
  ]));
  s.funcs.add(ScreenFunc(name: 'saudacao', spec: 'saudacao para %s.nome', returns: 's', actions: [
    AppAction.ofBlock(Block(op: 'if', params: [Block(op: 'getArg', spec: 'nome', type: 's')], sub1: [])),
    AppAction.ofBlock(Block(op: 'funcReturnStr', params: [Block(op: 'getArg', spec: 'nome', type: 's')])),
  ]));
  s.funcs.add(ScreenFunc(name: 'positivo', spec: 'positivo %d.n', returns: 'b', actions: [
    AppAction.ofBlock(Block(op: 'funcReturnBool', params: ['true'])),
  ]));
  s.funcs.add(ScreenFunc(name: 'talvez', spec: 'talvez', actions: [
    AppAction.ofBlock(Block(op: 'funcReturnVoid')),
  ]));
  s.onOpen.add(AppAction.ofBlock(Block(op: 'doToast', params: [Block.func('dobro %d.x', returns: 'd')..params[0] = '4'])));
  s.onOpen.add(AppAction.ofBlock(Block(op: 'doToast', params: [Block.func('saudacao para %s.nome', returns: 's')..params[0] = 'Ana'])));
  s.onOpen.add(AppAction.ofBlock(Block(op: 'if', params: [Block.func('positivo %d.n', returns: 'b')..params[0] = '3'], sub1: [
    AppAction.ofBlock(Block.func('talvez')),
  ])));
  // Lista personalizada: Custom View como item + evento ao montar cada item
  s.vars.add(ScreenVar(kind: VarKind.listMap, name: 'dados_lista'));
  s.components.add(AppComponent(id: 'lista2', type: CompType.list, itemLayout: 'item_linha', events: {
    EventType.bindItem: [
      AppAction.ofBlock(Block(op: 'setText', params: ['titulo', Block(op: 'getAtListMap', params: [Block(op: 'getArg', spec: 'position', type: 'd'), 'nome', 'dados_lista'])])),
    ],
  }));
  s.onOpen.add(AppAction.ofBlock(Block(op: 'listSetCustomViewData', params: ['lista2', 'dados_lista'])));
  // RecyclerView e ViewPager com Custom View (como no Sketchware Pro)
  s.components.add(AppComponent(id: 'recicla', type: CompType.recycler, itemLayout: 'item_linha', events: {
    EventType.bindItem: [
      AppAction.ofBlock(Block(op: 'setRecyclerViewLayoutParams', params: ['MATCH_PARENT', 'WRAP_CONTENT'])),
      AppAction.ofBlock(Block(op: 'setText', params: ['titulo', Block(op: 'getAtListMap', params: [Block(op: 'getArg', spec: 'position', type: 'd'), 'nome', 'dados_lista'])])),
    ],
  }));
  s.components.add(AppComponent(id: 'paginas', type: CompType.viewPager, itemLayout: 'item_linha', events: {
    EventType.bindItem: [AppAction.ofBlock(Block(op: 'setText', params: ['titulo', 'página']))],
    EventType.pageSelected: [AppAction.ofBlock(Block(op: 'doToast', params: [Block(op: 'getArg', spec: 'position', type: 'd')]))],
  }));
  // menu da barra (onCreateOptionsMenu / onOptionsItemSelected)
  s.activityEvents['onCreateOptionsMenu'] = [
    AppAction.ofBlock(Block(op: 'menuClear')),
    AppAction.ofBlock(Block(op: 'menuAddItem', params: ['1', 'Sobre'])),
    AppAction.ofBlock(Block(op: 'menuAddSubmenu', params: ['submenu1', 'Mais'], sub1: [
      AppAction.ofBlock(Block(op: 'submenuAddItem', params: ['submenu1', '2', 'Ajuda'])),
    ])),
  ];
  s.activityEvents['onOptionsItemSelected'] = [
    AppAction.ofBlock(Block(op: 'doToast', params: [Block(op: 'getArg', spec: 'title', type: 's')])),
    AppAction.ofBlock(Block(op: 'doToast', params: [Block(op: 'getArg', spec: 'id', type: 'd')])),
  ];
  // botão flutuante
  s.fab = true;
  s.onFab.add(AppAction.ofBlock(Block(op: 'doToast', params: ['FAB'])));
  // Custom View (layout de item)
  p.customViews.add(AppScreen(name: 'item_linha', title: 'item_linha', components: [
    AppComponent(id: 'titulo', type: CompType.text, text: 'Título'),
    AppComponent(id: 'icone', type: CompType.image, text: 'foto'),
  ]));
  // menu lateral (drawer) com um botão e Firebase configurado
  p.customViews.add(AppScreen(name: 'drawer_main', title: 'drawer_main', components: [
    AppComponent(id: 'menu_sair', type: CompType.button, text: 'Sair'),
  ]));
  s.drawer = 'drawer_main';
  p.link();
  s.drawerEvents['menu_sair'] = {
    EventType.click: [AppAction.ofBlock(Block(op: 'closeDrawer'))],
  };
  p.firebaseUrl = 'teste-default-rtdb.firebaseio.com';
  p.firebaseApiKey = 'AIzaTeste';
  for (final k in VarKind.values) {
    s.vars.add(ScreenVar(kind: k, name: 'v_${k.name}', extra: switch (k) {
      VarKind.custom => 'private int v_custom = 3',
      VarKind.filePicker => 'image/*',
      VarKind.bottomSheet => 'relativo',
      VarKind.floatingMenu => 'faixa|apps',
      _ => '',
    }));
  }
  // som do projeto (res/raw) e eventos dos componentes não-visuais
  p.sounds['musica'] = base64Encode([0x49, 0x44, 0x33, 3, 0, 0, 0, 0, 0, 0, 0xFF, 0xFB, 0x90, 0x64]);
  AppAction toast(Block b) => AppAction.ofBlock(Block(op: 'doToast', params: [b]));
  ScreenVar v(VarKind k) => s.vars.firstWhere((x) => x.kind == k);
  v(VarKind.objectAnimator).events['onAnimationEnd'] = [toast(Block(op: 'currentTime'))];
  v(VarKind.speechToText).events
    ..['onSpeechResult'] = [AppAction.ofBlock(Block(op: 'setText', params: ['texto', Block(op: 'getArg', spec: 'result', type: 's')]))]
    ..['onSpeechError'] = [toast(Block(op: 'getArg', spec: 'errorMessage', type: 's'))];
  v(VarKind.requestNetwork).events
    ..['onResponse'] = [
      AppAction.ofBlock(Block(op: 'setText', params: ['texto', Block(op: 'getArg', spec: 'response', type: 's')])),
      toast(Block(op: 'getArg', spec: 'tag', type: 's')),
    ]
    ..['onErrorResponse'] = [toast(Block(op: 'getArg', spec: 'message', type: 's'))];
  v(VarKind.filePicker).events
    ..['onFilesPicked'] = [AppAction.ofBlock(Block(op: 'listSetData', params: ['lista', Block(op: 'getArg', spec: 'filePath', type: 's')]))]
    ..['onFilesPickedCancel'] = [toast(Block(op: 'mathPi'))];
  Object fill(String tok, int depth) {
    if (tok.startsWith('m.')) {
      final o = BlockJava.options(p, s, tok.substring(2));
      return o.isEmpty ? '' : (tok == 'm.activity' ? 'outra' : o.first);
    }
    return switch (tok) { 'd' => '2', 'b' => 'true', 's.inputOnly' => 'int _x = 1;', _ => 'abc' };
  }

  Block make(BlockDef d) => switch (d.op) {
        'asdString' => Block(op: d.op, params: ['"txt" + 1']),
        'asdNumber' => Block(op: d.op, params: ['Math.max(1, 2)']),
        'asdView' => Block(op: d.op, params: ['String.valueOf(1)']),
        'getResStr' => Block(op: d.op, params: ['app_name']),
        'asdBoolean' => Block(op: d.op, params: ['"a".isEmpty()']),
        _ => Block(op: d.op, params: [for (final t in d.params) fill(t, 0)]),
      };
  AppAction wrap(Block r) => AppAction.ofBlock(switch (r.blockType) {
        's' => Block(op: 'setVarString', params: ['v_string', r]),
        'd' => Block(op: 'setVarInt', params: ['v_number', r]),
        _ => Block(op: 'setVarBoolean', params: ['v_boolean', r]),
      });
  final acts = <AppAction>[];
  for (final d in blockDefs) {
    if (const {'setRecyclerViewLayoutParams', 'menuAddItem', 'menuAddSubmenu', 'submenuAddItem', 'menuClear', 'returnTitle', 'returnFragment'}.contains(d.op)) continue; // testados nos eventos certos
    if (d.op == 'break' || d.op == 'continue' || d.category == moreBlocksCategory) continue; // "devolver" só vale dentro de More Block
    final b = make(d);
    if (d.isReporter) {
      acts.add(wrap(b));
      continue;
    }
    if (d.hasSub1) b.sub1.add(AppAction(type: ActionType.toast, text: 'dentro {campo}'));
    if (d.hasSub2) b.sub2.add(AppAction.ofBlock(Block(op: 'doToast', params: ['senão'])));
    if (d.op == 'forever') b.params[0] = Block.variable('v_boolean', 'b');
    if (d.op == 'repeat') b.sub1.add(AppAction.ofBlock(Block(op: 'break')));
    if (d.op == 'finishActivity') continue;
    if (d.op == 'httpRequest') {
      b.params = ['POST', 'https://exemplo.com/api', '{"a":1}', 'Authorization: Bearer x|Accept: application/json'];
      b.sub1.add(AppAction.ofBlock(Block(op: 'setText', params: ['texto', Block(op: 'jsonValue', params: [Block(op: 'httpResponse'), 'choices.0.message.content'])])));
      b.sub1.add(AppAction.ofBlock(Block(op: 'if', params: [Block(op: 'httpOk')], sub1: [
        AppAction.ofBlock(Block(op: 'doToast', params: [Block(op: 'httpError')])),
      ])));
    }
    acts.add(AppAction.ofBlock(b));
  }
  // bloco de valor dentro de outro + variáveis + argumento do evento
  acts.add(AppAction.ofBlock(Block(op: 'setText', params: ['texto', Block(op: 'stringJoin', params: [Block.variable('v_string', 's'), Block(op: '+', params: [Block.variable('v_number', 'd'), '1'])])])));
  s.onOpen.addAll(acts);
  s.components.firstWhere((c) => c.id == 'lista').events[EventType.itemClick] = [
    AppAction.ofBlock(Block(op: 'doToast', params: [Block(op: 'getArg', spec: 'position', type: 'd')])),
  ];
  s.components.firstWhere((c) => c.id == 'botao').events[EventType.click] = [
    AppAction.ofBlock(Block(op: 'finishActivity')),
  ];
  return p;
}

void main() {
  test('Java com RequestNetwork do Sketchware é avisado antes do build', () {
    final p = blocksApp();
    p.screens.first.onOpen.add(AppAction(type: ActionType.java, code: '_api_request_listener.onResponse("GroqChat", resposta, null);'));
    expect(CodeGen.problems(p).join(' '), contains('_api_request_listener'));
  });

  test('eventos do Sketchware: toque longo, digitar, tela, getDip, _toolbar e raiz', () {
    final p = AppProject(id: 'e', name: 'Ev', packageName: 'com.teste.ev');
    final s = p.screens.first;
    final b = AppComponent(id: 'botao', type: CompType.button, text: 'b');
    final c = AppComponent(id: 'campo', type: CompType.input);
    s.components.addAll([b, c]);
    b.events[EventType.longClick] = [AppAction(type: ActionType.java, code: 'showMessage("longo");')];
    c.events[EventType.textChange] = [AppAction(type: ActionType.java, code: 'float d = getDip(4); _toolbar.setTitle("x"); linear1.setAlpha(1f);')];
    s.activityEvents['onResume'] = [AppAction(type: ActionType.java, code: 'android.util.Log.d("t", "r");')];
    s.rootId = 'linear1';
    final j = jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>;
    final back = AppScreen.fromJson(j);
    expect(back.activityEvents['onResume'], hasLength(1));
    expect(back.rootId, 'linear1');
    final java = '${CodeGen.generate(p)['src/com/teste/ev/MainActivity.java']}';
    expect(java, contains('setOnLongClickListener'));
    expect(java, contains('addTextChangedListener'));
    expect(java, contains('final String _charSeq = _cs.toString();'));
    expect(java, contains('protected void onResume()'));
    expect(java, contains('public float getDip(int _input)'));
    expect(java, contains('public void showMessage(String _s)'));
    expect(java, contains('private android.widget.Toolbar _toolbar;'));
    expect(java, contains('linear1 = (LinearLayout) findViewById(R.id.raiz);'));
    expect(java, isNot(contains('getLocationX')));
  });

  test('propriedades do painel Básico vão para o XML', () {
    final p = blocksApp();
    final x = CodeGen.layout(p, p.screens.first);
    final i = x.indexOf('@+id/estilizado');
    final part = x.substring(i, x.indexOf('/>', i));
    for (final a in [
      'android:layout_width="200dp"',
      'android:layout_margin="4dp"',
      'android:padding="12dp"',
      'android:layout_gravity="center_horizontal"',
      'android:lines="2"',
      'android:textStyle="bold|italic"',
      'android:background="@drawable/foto"',
      'android:rotation="10"',
      'android:alpha="0.8"',
      'android:translationX="4dp"',
      'android:translationY="-2dp"',
      'android:scaleX="1.1"',
      'android:scaleY="0.9"',
      'android:letterSpacing="0.1"',
    ]) {
      expect(part, contains(a));
    }
    expect(part, isNot(contains('layout_marginTop')));
    expect(part, isNot(contains('@+id/nao')));
    // JSON ida e volta
    final c = p.screens.first.find('estilizado')!;
    final back = AppComponent.fromJson(c.toJson());
    expect(back.toJson(), c.toJson());
  });

  test('layout livre: nada automático (como Sketchware Pro)', () {
    final p = blocksApp()..freeLayout = true;
    final x = CodeGen.layout(p, p.screens.first);
    expect(x, isNot(contains('<ScrollView')));
    expect(x, isNot(contains('android:padding="16dp"')));
    expect(x, isNot(contains('layout_marginTop')));
    final i = x.indexOf('@+id/texto');
    expect(x.substring(i, x.indexOf('/>', i)), contains('android:layout_width="wrap_content"'));
    final l = x.indexOf('@+id/lista');
    expect(x.substring(l, x.indexOf('/>', l)), contains('android:layout_width="match_parent"'));
    // largura escolhida no painel vale mais que o padrão
    p.screens.first.find('texto')!.width = 'match';
    final y = CodeGen.layout(p, p.screens.first);
    final j = y.indexOf('@+id/texto');
    expect(y.substring(j, y.indexOf('/>', j)), contains('android:layout_width="match_parent"'));
  });

  test('AndroidX/Material: tema, Activity, XML e eventos', () {
    final p = blocksApp();
    expect(CodeGen.usesAndroidx(p), isTrue);
    expect(CodeGen.styles(p), contains('Theme.MaterialComponents'));
    expect(CodeGen.manifest(p), contains('androidx.startup.InitializationProvider'));
    final x = CodeGen.layout(p, p.screens.first);
    expect(x, contains('<com.google.android.material.textfield.TextInputLayout'));
    expect(x, contains('android:id="@+id/campo_mat_layout"'));
    expect(x, contains('<androidx.swiperefreshlayout.widget.SwipeRefreshLayout'));
    final j = CodeGen.activity(p, p.screens.first);
    expect(j, contains('extends androidx.appcompat.app.AppCompatActivity'));
    expect(j, contains('abas.addTab(abas.newTab().setText("Um"));'));
    expect(j, contains('onNavigationItemSelected'));
    expect(j, contains('puxar.setRefreshing(false);'));
    // sem os widgets, o app continua sem bibliotecas
    expect(CodeGen.usesAndroidx(appTemplates.first.build('x')), isFalse);
  });

  test('recursos XML, fundo por drawable e tela que rola', () {
    final p = appTemplates.first.build('Recursos');
    p.freeLayout = true;
    p.resFiles['drawable/cartao.xml'] = '<shape xmlns:android="http://schemas.android.com/apk/res/android"><corners android:radius="12dp"/></shape>';
    p.resFiles['values/cores.xml'] = '<resources><color name="azul">#1769F5</color></resources>';
    p.resFiles['values/strings.xml'] = '<resources><string name="ola">Olá</string></resources>';
    final s = p.screens.first
      ..rootScroll = true
      ..background = 0xFFF3F6FF;
    s.components.add(AppComponent(id: 'caixa', type: CompType.linearV, bgImage: 'cartao', children: [
      AppComponent(id: 'titulo', type: CompType.text, text: 'Oi', customAttrs: {'android:textColor': '@color/azul'}),
    ]));
    final files = CodeGen.generate(p);
    expect(files['res/drawable/cartao.xml'], contains('<shape'));
    expect(files['res/values/cores.xml'], contains('azul'));
    expect(files['res/values/strings_projeto.xml'], contains('ola'), reason: 'não troca o strings.xml do app');
    final x = files['res/layout/main.xml'] as String;
    expect(x, startsWith('<?xml version="1.0" encoding="utf-8"?>\n<ScrollView'));
    expect(x, contains('android:background="#FFF3F6FF"'));
    expect(x, contains('android:background="@drawable/cartao"'));
    expect(x, contains('android:textColor="@color/azul"'));
    final back = AppProject.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>);
    expect(back.resFiles.length, 3);
    expect(back.screens.first.rootScroll, isTrue);
    expect(back.screens.first.background, 0xFFF3F6FF);
  });

  test('todos os blocos geram código', () {
    final p = blocksApp();
    expect(CodeGen.problems(p), isEmpty);
    final j = CodeGen.activity(p, p.screens.first);
    expect(j, isNot(contains('bloco ignorado')));
    expect(j, contains('recicla_custom = new androidx.recyclerview.widget.RecyclerView.Adapter'));
    expect(j, contains('paginas_custom = new androidx.viewpager.widget.PagerAdapter()'));
    expect(j, contains('public boolean onCreateOptionsMenu(Menu menu)'));
    expect(j, contains('SubMenu submenu1 = menu.addSubMenu("Mais");'));
    // fora do evento certo, o bloco de menu é recusado
    final q = blocksApp();
    q.screens.first.onOpen.add(AppAction.ofBlock(Block(op: 'menuAddItem', params: ['1', 'x'])));
    expect(CodeGen.problems(q).any((x) => x.contains('onCreateOptionsMenu')), isTrue);
  });

  test('tela de erro amigável: Application + DebugActivity no manifesto, e dá para desligar', () {
    final p = appTemplates.first.build('Erro');
    final files = CodeGen.generate(p);
    final m = CodeGen.manifest(p);
    expect(m, contains('android:name=".CriadorApplication"'));
    expect(m, contains('<activity android:name=".CriadorDebugActivity"'));
    final pkg = p.packageName.replaceAll('.', '/');
    expect(files['src/$pkg/CriadorApplication.java'], contains('package ${p.packageName};'));
    expect(files['src/$pkg/CriadorDebugActivity.java'], contains('NumberFormatException'));
    p.crashScreen = false;
    expect(CodeGen.manifest(p), isNot(contains('CriadorApplication')));
    expect(CodeGen.generate(p).keys.any((k) => k.contains('Criador')), isFalse);
    expect(AppProject.fromJson(p.toJson()).crashScreen, isFalse);
    // projeto com Application própria não ganha a nossa
    final q = appTemplates.first.build('Outro')..javaFiles['MeuApp.java'] = 'public class MeuApp extends Application {}';
    expect(CodeGen.manifest(q), isNot(contains('CriadorApplication')));
  });

  test('número grande vira long e classes do AndroidX pelo nome curto ganham import', () {
    final p = appTemplates.first.build('Grande')..useAndroidx = true;
    p.screens.first.onOpen.addAll([
      AppAction.ofBlock(Block(op: 'setVarInt', params: ['x', Block(op: 'random', params: ['1111111111', '9999999999'])])),
      AppAction(type: ActionType.java, code: 'LinearLayoutManager lm = new LinearLayoutManager(this);'),
    ]);
    p.screens.first.vars.add(ScreenVar(kind: VarKind.number, name: 'x'));
    final j = CodeGen.activity(p, p.screens.first);
    expect(j, contains('9999999999L'));
    expect(j, contains('import androidx.recyclerview.widget.LinearLayoutManager;'));
    p.useAndroidx = false;
    expect(CodeGen.activity(p, p.screens.first), isNot(contains('import androidx.recyclerview')));
  });

  test('gera todos os modelos e o app "tudo"', () {
    final out = Platform.environment['GEN_OUT'];
    final livre = blocksApp()
      ..freeLayout = true
      ..packageName = 'com.teste.livre';
    final projects = [for (final t in appTemplates) t.build('App ${t.title}'), everything(), blocksApp(), livre];
    for (final p in projects) {
      final files = CodeGen.generate(p);
      expect(files.keys.where((k) => k.endsWith('.java')).length, p.screens.length + (usesCrashScreen(p) ? 2 : 0) + (CodeGen.usesFirebase(p) ? 1 : 0) + (p.screens.any((s) => s.vars.any((v) => v.kind == VarKind.bluetooth)) ? 1 : 0) + files.keys.where((k) => k.endsWith('/FileUtil.java') || k.endsWith('/DesenhoView.java') || k.endsWith('/SketchwareUtil.java') || k.endsWith('/FloatingMenu.java') || k.startsWith('src/criador/') || k.endsWith('/CriadorFragmentActivity.java')).length);
      if (out != null) {
        for (final e in files.entries) {
          final f = File('$out/${p.packageName}/${e.key}')..createSync(recursive: true);
          final v = e.value;
          if (v is String) {
            f.writeAsStringSync(v);
          } else {
            f.writeAsBytesSync(v as Uint8List);
          }
        }
      }
    }
    expect(CodeGen.problems(everything()).any((s) => s.contains('naoexiste')), isTrue);
    for (final t in appTemplates) {
      expect(CodeGen.problems(t.build('X')), isEmpty, reason: t.id);
    }
  });
}
