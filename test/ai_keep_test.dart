import 'dart:convert';
import 'dart:io';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/ai_assistant.dart';
import 'package:criador_apps_ia/services/ai_keep.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Daniel (23/12): "ao pedir uma melhoria ele edita tudo e tira o que estava, deixando o aplicativo defeituoso".
AppAction _a(String op, List<Object?> p, [List<AppAction> inside = const []]) => AppAction.ofBlock(Block(op: op, params: [...p])..sub1.addAll(inside));

AppProject _app() {
  final p = AppProject(id: 'k', name: 'Notas', packageName: 'com.teste.notas', permissions: ['android.permission.VIBRATE'], resFiles: {'drawable/fundo.xml': '<shape/>'});
  p.screens.first
    ..title = 'Notas'
    ..vars.addAll([ScreenVar(kind: VarKind.file, name: 'dados'), ScreenVar(kind: VarKind.listStr, name: 'notas')])
    ..funcs.add(ScreenFunc(name: 'salvar', spec: 'salvar', actions: [_a('doToast', ['Salvo'])]))
    ..onOpen.addAll([_a('fileSetFileName', ['dados', 'notas']), _a('addListStr', ['oi', 'notas'])])
    ..components.addAll([
      AppComponent(id: 'cartao', type: CompType.card, width: 'match', children: [
        AppComponent(id: 'campoNota', type: CompType.input, hint: 'Sua nota', margin: 12, customAttrs: {'android:maxLength': '80'}),
        AppComponent(id: 'btnSalvar', type: CompType.button, text: 'Salvar', events: {
          EventType.click: [_a('definedFunc', []), _a('setText', ['campoNota', ''])],
        }),
      ]),
      AppComponent(id: 'btn_sair', type: CompType.button, text: 'Sair', events: {EventType.click: [_a('finishActivity', [])]}),
    ]);
  final call = p.screens.first.find('btnSalvar')!.events[EventType.click]!.first.block!;
  call
    ..spec = 'salvar'
    ..type = ' ';
  p.screens.add(AppScreen(name: 'sobre', title: 'Sobre', components: [AppComponent(id: 'txt', type: CompType.text, text: 'Oi')]));
  p.customViews.add(AppScreen(name: 'item', components: [AppComponent(id: 'linha', type: CompType.text, text: '-')]));
  p.link();
  return p;
}

AiProposal _ask(AppProject p, Map<String, Object?> screen, {List<String> removed = const [], Object general = '', AiPermissions? perm}) => AiAssistant.parse({
      'summary': '',
      'parts': [{'name': screen['name'] ?? 'main', 'json': jsonEncode({'name': 'main', ...screen})}],
      'projectJson': general is String ? general : jsonEncode(general),
      'removed': removed,
    }, p, perm ?? AiPermissions());

Future<HttpServer> _server(List<Object> replies, List<String> prompts) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
    prompts.add('${((body['messages'] as List).last as Map)['content']}');
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode({
      'choices': [{'finish_reason': 'stop', 'message': {'role': 'assistant', 'content': jsonEncode(replies[(prompts.length - 1).clamp(0, replies.length - 1)])}}],
    }));
    await req.response.close();
  });
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  await AiService.instance.load();
  await AiService.instance.setProvider(AiProvider.local);
  await AiService.instance.saveSettings(baseUrl: 'http://127.0.0.1:${server.port}/v1', model: 'teste');
  return server;
}

void main() {
  tearDown(() => useProjectBlocks(const []));

  test('a IA devolve só a novidade: o resto da tela, a lógica e os recursos continuam', () {
    final p = _app();
    expect(CodeGen.problems(p), isEmpty);
    final r = _ask(p, {
      'components': [
        {'id': 'cartao', 'type': 'card', 'children': [
          {'id': 'campoNota', 'type': 'input', 'hint': 'Escreva aqui'},
          {'id': 'novo_botao', 'type': 'button', 'text': 'Limpar', 'events': {'click': [{'op': 'setText', 'p': ['campoNota', '']}]}},
        ]},
      ],
      'onOpen': [{'op': 'doToast', 'p': ['Bem-vindo']}],
    }, general: {'resFiles': {'drawable/novo.xml': '<shape/>'}, 'permissions': ['android.permission.CAMERA'], 'customViews': []});
    final s = r.project.screen('main')!;
    expect(s.all.map((c) => c.id), ['cartao', 'campoNota', 'btnSalvar', 'novo_botao', 'btn_sair']);
    final campo = s.find('campoNota')!;
    expect((campo.hint, campo.margin, campo.customAttrs['android:maxLength']), ('Escreva aqui', 12, '80'));
    expect(s.find('btnSalvar')!.events[EventType.click], hasLength(2));
    expect(s.onOpen.map((a) => a.block!.op), containsAll(['fileSetFileName', 'addListStr', 'doToast']));
    expect(s.vars.map((v) => v.name), containsAll(['dados', 'notas']));
    expect(s.funcs.single.actions, hasLength(1));
    expect(s.title, 'Notas');
    expect(r.project.resFiles.keys, containsAll(['drawable/fundo.xml', 'drawable/novo.xml']));
    expect(r.project.permissions, containsAll(['android.permission.VIBRATE', 'android.permission.CAMERA']));
    expect(r.project.customView('item'), isNotNull);
    expect(r.kept.join('\n'), allOf(contains('"btnSalvar"'), contains('"btn_sair"')));
    expect(r.lost, isEmpty);
    expect(r.problems, isEmpty);
    expect(r.project.screen('sobre')!.toJson(), p.screen('sobre')!.toJson(), reason: 'tela fora do pedido não muda');
  });

  test('o que o pedido manda tirar sai', () {
    final p = _app();
    final only = {'components': [for (final c in p.screens.first.components.take(1)) c.toJson()], 'onOpen': <Object>[]};
    final r = _ask(p, only, removed: ['main.btn_sair', 'main.onOpen']);
    expect(r.project.screen('main')!.find('btn_sair'), isNull);
    expect(r.project.screen('main')!.onOpen, isEmpty);
    expect(r.kept, isEmpty);
    // a IA não avisou, mas o pedido falou do botão
    expect(AiKeep.askedToRemove('Pode tirar o botão Sair', p), ['main.btn_sair']);
    expect(AiKeep.askedToRemove('coloque um botão Sair igual', p), isEmpty);
    expect(AiKeep.askedToRemove('- pedido: tire o Sair\n\nPedido novo: mude a cor', p), isEmpty);
    expect(AiKeep.askedToRemove('refaça a tela do zero', p), contains('main.*'));
    // tela: só com a permissão
    expect(_ask(p, only, removed: ['sobre']).project.screen('sobre'), isNotNull);
    expect(_ask(p, only, removed: ['sobre'], perm: AiPermissions()..removeScreens = true).project.screen('sobre'), isNull);
  });

  test('id trocado pela IA volta; layout novo em volta não duplica componentes', () {
    final p = _app();
    final r = _ask(p, {
      'components': [
        {'id': 'coluna', 'type': 'linearV', 'children': [
          {'id': 'campoNota', 'type': 'input', 'hint': 'Sua nota'},
          {'id': 'botao_salvar', 'type': 'materialButton', 'text': 'Salvar'},
          {'id': 'btn_sair', 'type': 'button', 'text': 'Sair'},
          {'id': 'x', 'type': 'button', 'text': 'Focar', 'events': {'click': [{'op': 'setText', 'p': ['botao_salvar', 'ok']}]}},
        ]},
      ],
    });
    final s = r.project.screen('main')!;
    expect(s.all.map((c) => c.id), ['coluna', 'campoNota', 'btnSalvar', 'btn_sair', 'x']);
    expect(s.find('x')!.events[EventType.click]!.single.block!.params.first, 'btnSalvar');
    expect(s.find('btnSalvar')!.events[EventType.click], hasLength(2));
    expect(r.problems, isEmpty);
  });

  test('blocos trocados num evento: a IA é cobrada uma vez para pôr de volta', () async {
    final p = _app();
    Map<String, Object> answer(List<Object> click) => {
          'summary': 'Validei.', 'diagnosis': [], 'changes': [], 'projectJson': '', 'removed': [],
          'parts': [{'name': 'main', 'json': jsonEncode({'name': 'main', 'components': [{'id': 'btnSalvar', 'type': 'button', 'text': 'Salvar', 'events': {'click': click}}]})}],
        };
    const warn = {'op': 'doToast', 'p': ['Escreva algo']};
    final prompts = <String>[];
    final server = await _server([
      answer([warn]),
      answer([warn, {'op': 'definedFunc', 'spec': 'salvar', 'type': ' ', 'p': []}, {'op': 'setText', 'p': ['campoNota', '']}]),
    ], prompts);
    final r = await AiAssistant.ask(p, 'valide antes de salvar', AiPermissions(), only: 'main');
    await server.close(force: true);
    expect(prompts, hasLength(2));
    expect(prompts[0], contains('Mude só a tela "main"'));
    expect(prompts[1], allOf(contains('main.btnSalvar.click'), contains('definedFunc')));
    expect(r.lost, isEmpty);
    expect(r.project.screen('main')!.find('btnSalvar')!.events[EventType.click], hasLength(3));
    // sem a segunda resposta, o criador é avisado
    final alone = _ask(p, {'components': [{'id': 'btnSalvar', 'type': 'button', 'text': 'Salvar', 'events': {'click': [warn]}}]});
    expect(alone.lost.single.$1, 'main.btnSalvar.click');
    expect(AiKeep.names(alone.lost.single.$2), isNotEmpty);
  });

  test('resposta igual ao projeto não muda nada, nem blocos do jeito do .swb', () {
    final p = _app();
    final s = p.screens.first;
    s.components.add(AppComponent(id: 'lista', type: CompType.list, itemLayout: 'item', events: {
      EventType.bindItem: [
        _a('setText', [Block(op: 'getVar', spec: 'linha', type: 'v'), Block(op: 'getAtListMap', params: [Block(op: 'getArg', spec: 'position', type: 'd'), 'mapa', Block(op: 'getArg', spec: 'data', type: 'l')])]),
      ],
    }));
    s.vars.addAll([ScreenVar(kind: VarKind.listMap, name: 'mapa'), ScreenVar(kind: VarKind.intent, name: 'ir')]);
    s.onFab.addAll([_a('intentSetScreen', ['ir', 'SobreActivity']), _a('startActivity', ['ir'])]);
    // largura "match" dentro de Linear(H): o gabarito mudaria, mas a tela não está no pedido
    s.components.add(AppComponent(id: 'fila', type: CompType.linearH, children: [
      AppComponent(id: 'a', type: CompType.text, text: 'a', width: 'match'),
      AppComponent(id: 'b', type: CompType.text, text: 'b'),
    ]));
    p.link();
    final r = AiAssistant.parse({
      'summary': '', 'projectJson': '', 'removed': [],
      'parts': [for (final x in p.screens) {'name': x.name, 'json': jsonEncode(x.toJson())}],
    }, p, AiPermissions());
    expect(r.diff, isEmpty);
    expect(r.project.screens.first.toJson(), s.toJson());
    expect(r.kept, isEmpty);
    expect(r.lost, isEmpty);
  });
}
