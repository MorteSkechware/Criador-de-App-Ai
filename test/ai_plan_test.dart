import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/ai_assistant.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/ai_usage.dart';
import 'package:criador_apps_ia/services/storage.dart';
import 'package:criador_apps_ia/widgets/ai_assistant.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RealHttp extends HttpOverrides {}

AppProject _app([String id = 'plano1']) {
  final p = AppProject(id: id, name: 'Notas', packageName: 'com.teste.plano');
  p.screens.first.components.add(AppComponent(id: 'ok', type: CompType.button, text: 'OK'));
  return p;
}

Map<String, dynamic> _change(List<Object> click, {String summary = 'Feito.'}) => {
      'summary': summary, 'diagnosis': [], 'changes': [], 'projectJson': '', 'removed': [],
      'parts': [
        {'name': 'main', 'json': jsonEncode({'name': 'main', 'components': [{'id': 'ok', 'type': 'button', 'text': 'OK', 'events': {'click': click}}]})},
      ],
    };

const _toast = {'op': 'doToast', 'p': ['Oi']};
/// Bloco que não existe: vira problema que o Criador não resolve sozinho.
Map<String, Object> _bad(int n) => {'op': 'blocoQueNaoExiste$n', 'spec': 'faz $n', 'type': ' ', 'p': []};

const _plan = {
  'summary': 'O botão passa a avisar.',
  'steps': [
    {'title': 'Mostrar aviso', 'where': 'main (ok)', 'detail': 'Ao tocar aparece Oi'},
    {'title': 'Trocar a cor', 'where': 'main', 'detail': 'Fundo azul'},
  ],
  'questions': ['Qual texto?'],
};

/// Responde na ordem; null = nunca responde.
Future<HttpServer> _server(List<Map<String, dynamic>?> replies, List<String> prompts) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
    prompts.add('${((body['messages'] as List).last as Map)['content']}');
    final r = replies[(prompts.length - 1).clamp(0, replies.length - 1)];
    if (r == null) return;
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode({
      'choices': [{'finish_reason': 'stop', 'message': {'role': 'assistant', 'content': jsonEncode(r)}}],
      'usage': {'prompt_tokens': 1000, 'completion_tokens': 200, 'total_tokens': 1200},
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
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late HttpServer server;
  setUp(() async {
    HttpOverrides.global = _RealHttp();
    tmp = Directory.systemTemp.createTempSync('criador_plano');
    binding.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => tmp.path);
    Storage.instance.settings.clear();
    AiAssistant.undo.clear();
    await Storage.instance.init();
  });
  tearDown(() {
    useProjectBlocks(const []);
    tmp.deleteSync(recursive: true);
  });

  test('gasto: lê os tokens de cada empresa', () {
    AiUsage u(Map m) => AiUsage.fromResponse({'usage': m});
    expect(u({'input_tokens': 10, 'cache_read_input_tokens': 5, 'cache_creation_input_tokens': 1, 'output_tokens': 7}).total, 23);
    // Google: o raciocínio vem separado (exemplo da documentação: 7 + 23 + 49 = 79)
    expect(u({'total_input_tokens': 7, 'total_output_tokens': 23, 'total_thought_tokens': 49, 'total_tokens': 79}).total, 79);
    // Gemini compatível com OpenAI: o raciocínio só aparece no total
    expect(u({'prompt_tokens': 10, 'completion_tokens': 5, 'total_tokens': 40}).output, 30);
    expect(u({'prompt_tokens': 10, 'completion_tokens': 5}).total, 15);
    expect(AiUsage.fromResponse({'choices': []}).label, '1 pedido à IA. A empresa não informou os tokens.');
    expect(AiUsage.number(1234567), '1.234.567');
    expect(AiUsage.number(999), '999');
  });

  test('conserta até passar: volta enquanto melhora e soma o gasto', () async {
    final prompts = <String>[];
    server = await _server([
      _change([_bad(1), _bad(2)], summary: 'Primeira.'),
      _change([_toast, _bad(2)]),
      _change([_toast, _toast]),
    ], prompts);
    final before = AiUsageMeter.instance.session;
    final r = await AiAssistant.ask(_app(), 'avise ao tocar', AiPermissions());
    await server.close(force: true);
    expect(prompts, hasLength(3));
    expect(r.problems, isEmpty);
    expect(r.fixes, 2);
    expect(r.summary, 'Primeira.');
    final spent = AiUsageMeter.instance.session - before;
    expect((spent.calls, spent.input, spent.output), (3, 3000, 600));
    // o total fica guardado no aparelho
    await AiUsageMeter.instance.load();
    expect(AiUsageMeter.instance.total.calls, 3);
  });

  test('conserto para no limite, e quando uma volta não melhora nada', () async {
    var prompts = <String>[];
    server = await _server([_change([_bad(1), _bad(2)]), _change([_bad(1)]), _change([_toast])], prompts);
    var r = await AiAssistant.ask(_app(), 'avise', AiPermissions(), fixLimit: 1);
    await server.close(force: true);
    expect(prompts, hasLength(2));
    expect(r.problems, isNotEmpty);

    prompts = [];
    server = await _server([_change([_bad(1)])], prompts); // sempre a mesma resposta ruim
    r = await AiAssistant.ask(_app(), 'avise', AiPermissions(), fixLimit: 5);
    await server.close(force: true);
    expect(prompts, hasLength(2));

    prompts = [];
    server = await _server([_change([_bad(1)])], prompts);
    await AiAssistant.ask(_app(), 'avise', AiPermissions(), fixLimit: 0);
    await server.close(force: true);
    expect(prompts, hasLength(1));
  });

  test('cancelar: para na hora, sem virar "conserto sem IA" nem mandar outro pedido', () async {
    final prompts = <String>[];
    server = await _server([null], prompts);
    final run = AiRun();
    final p = _app();
    p.screens.first.components.first.events[EventType.click] = [AppAction(type: ActionType.goTo, target: 'telaQueNaoExiste')];
    final f = AiAssistant.ask(p, 'avise', AiPermissions(), run: run);
    unawaited(Future.doWhile(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return prompts.isEmpty;
    }).then((_) => run.cancel()));
    await expectLater(f.timeout(const Duration(seconds: 10)), throwsA(isA<AiCancelled>()));
    await server.close(force: true);
    expect(prompts, hasLength(1));
    await expectLater(AiAssistant.ask(p, 'avise', AiPermissions(), run: run), throwsA(isA<AiCancelled>()));
    expect(prompts, hasLength(1));
  });

  test('conversa e Desfazer continuam depois de fechar o app', () async {
    final p = _app();
    await Storage.instance.save(p);
    for (final t in ['primeiro', 'segundo sk-ant-abcdefghijklmnop']) {
      final r = AiAssistant.parse(_change([_toast], summary: 'fiz $t'), p, AiPermissions());
      r.project.name = t.split(' ').first;
      await AiAssistant.apply(p, r, request: t);
      await Storage.instance.save(p);
    }
    // "fecha e abre": some o que estava só na memória
    AiAssistant.undo.clear();
    await Storage.instance.init();
    final q = (await Storage.instance.list()).single;
    expect(q.name, 'segundo');
    final t = await AiAssistant.turns(q);
    expect(t.map((x) => x.request), ['primeiro', 'segundo [REMOVIDO]']);
    expect(AiAssistant.withTurns(t, 'terceiro'), allOf(contains('pedido: primeiro'), endsWith('Pedido novo: terceiro')));

    expect(AiAssistant.canUndo(q), isTrue);
    expect(await AiAssistant.revert(q), isTrue);
    expect(q.name, 'primeiro');
    expect(AiAssistant.canUndo(q), isFalse);
    // o pedido desfeito não vai mais para a IA como feito
    expect((await AiAssistant.turns(q)).map((x) => x.request), ['primeiro']);

    await Storage.instance.delete(q.id);
    expect(Storage.instance.hasAi(q.id, AiSaved.conversa), isFalse);
  });

  testWidgets('tela: plano, tirar passo, refazer, aprovar, aplicar e cancelar', (t) async {
    await t.binding.setSurfaceSize(const Size(420, 2600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    HttpOverrides.global = _RealHttp();
    final prompts = <String>[];
    await t.runAsync(() async => server = await _server([_plan, _plan, _change([_toast]), null], prompts));
    Future<void> settle(bool Function() until) async {
      for (var i = 0; i < 80 && !until(); i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(until(), isTrue);
    }

    bool on(String k) => find.byKey(ValueKey(k)).evaluate().isNotEmpty;
    final p = _app('tela1');
    await t.pumpWidget(MaterialApp(home: AiAssistantPage(project: p)));
    await t.enterText(find.byType(TextField).first, 'avise ao tocar');
    await t.tap(find.byKey(const ValueKey('aiAsk')));
    await settle(() => on('planGo') && !on('aiCancel'));
    expect(p.screens.first.components.single.events, isEmpty);
    expect(prompts.single, allOf(contains('NÃO mude nada agora'), isNot(contains('Devolva SÓ o que mudou'))));
    expect(find.textContaining('Qual texto?'), findsOneWidget);

    await t.enterText(find.byKey(const ValueKey('planFix')), 'o texto é Oi');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('planAgain')));
    await settle(() => prompts.length == 2 && on('planGo') && !on('aiCancel'));
    expect(prompts.last, allOf(contains('Plano anterior'), contains('o texto é Oi')));

    await t.tap(find.byKey(const ValueKey('planStep:1')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('planGo')));
    await settle(() => on('applyContinue'));
    expect(prompts.last, contains('1. Mostrar aviso (main (ok)): Ao tocar aparece Oi'));
    expect(prompts.last, contains('NÃO faça:\n- Trocar a cor'));
    // plano (2x) + mudança
    expect(find.text('Gasto: 3.600 tokens (3.000 enviados, 600 recebidos) em 3 pedidos à IA'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('applyContinue')));
    await settle(() => on('aiConversation'));
    expect(p.screens.first.components.single.events[EventType.click], hasLength(1));

    await t.enterText(find.byType(TextField).first, 'outra coisa');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('aiAsk')));
    await settle(() => prompts.length == 4 && on('aiCancel'));
    expect(prompts.last, contains('pedido: avise ao tocar'));
    await t.tap(find.byKey(const ValueKey('aiCancel')));
    await settle(() => !on('aiCancel'));
    expect(find.text('Pedido cancelado.'), findsOneWidget);
    await t.runAsync(() => server.close(force: true));
    // o pedido cancelado termina quando a conexão cai
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump();
    }
    await t.pumpWidget(const SizedBox());
  });
}
