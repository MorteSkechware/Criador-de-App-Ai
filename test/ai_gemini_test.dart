import 'dart:convert';
import 'dart:io';

import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/screens/ai_settings_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null; // rede real só para o servidor local do teste

  test('Gemini: limite de saída maior, raciocínio e recuo sem raciocínio em modelo antigo', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final bodies = <Map>[];
    server.listen((req) async {
      final j = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
      bodies.add(j);
      req.response.headers.contentType = ContentType.json;
      if (j.containsKey('reasoning_effort')) {
        req.response.statusCode = 400;
        req.response.write(jsonEncode({'error': {'message': 'reasoning_effort is not supported for this model'}}));
      } else {
        req.response.write(jsonEncode({
          'choices': [
            {'finish_reason': 'stop', 'message': {'role': 'assistant', 'content': '{"code": "ok();"}'}},
          ]
        }));
      }
      await req.response.close();
    });

    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final ai = AiService.instance;
    await ai.load();
    await ai.setProvider(AiProvider.gemini);
    await ai.saveKey('chave-teste');
    await ai.saveSettings(baseUrl: 'http://127.0.0.1:${server.port}/v1beta/openai', model: 'gemini-velho', effort: 'high');

    final r = await ai.run(AiTask.assistant, 'Ajuste o projeto.');
    expect(r['code'], 'ok();');
    expect(bodies.first['reasoning_effort'], 'high');
    expect(bodies.first['max_tokens'], 65536);
    expect(bodies.last.containsKey('reasoning_effort'), isFalse);
    expect(bodies.last['max_tokens'], 65536);
    await server.close(force: true);
  });

  test('Gemini com pesquisa na web: API interactions com google_search', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    Map? sent;
    String? path, gkey, auth;
    server.listen((req) async {
      path = req.uri.path;
      gkey = req.headers.value('x-goog-api-key');
      auth = req.headers.value('authorization');
      sent = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({
        'status': 'completed',
        'steps': [
          {'type': 'google_search_call', 'queries': ['androidx versão']},
          {'type': 'model_output', 'content': [{'type': 'text', 'text': 'rascunho'}]},
          {
            'type': 'model_output',
            'content': [
              {'type': 'text', 'text': '```json\n{"code": "pesquisado();"}\n```'},
            ],
          },
        ],
      }));
      await req.response.close();
    });

    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    AiService.testAnyGeminiHost = true;
    final ai = AiService.instance;
    await ai.load();
    await ai.setProvider(AiProvider.gemini);
    await ai.saveKey('chave-teste');
    await ai.saveSettings(
        baseUrl: 'http://127.0.0.1:${server.port}/v1beta/openai', model: 'models/gemini-4-hydrogen', effort: 'high', webSearch: true);

    final r = await ai.run(AiTask.createApp, 'App de clima.');
    expect(r['code'], 'pesquisado();');
    expect(path, '/v1beta/interactions');
    expect(gkey, 'chave-teste');
    expect(auth, isNull);
    expect(sent!['model'], 'gemini-4-hydrogen');
    expect(sent!['tools'], [
      {'type': 'google_search'}
    ]);
    expect(sent!['generation_config'], {'max_output_tokens': 65536, 'thinking_level': 'high'});
    expect('${sent!['input']}', contains('JSON Schema'));

    // a escolha fica salva
    await ai.load();
    expect(ai.webSearch, isTrue);
    AiService.testAnyGeminiHost = false;
    await ai.saveSettings(webSearch: false);
    await server.close(force: true);
  });

  test('Gemini sem cota para a pesquisa: responde sem ela e não repete o pedido que falha', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final paths = <String>[];
    var chatStatus = 200;
    var error = '';
    server.listen((req) async {
      final sent = await utf8.decoder.bind(req).join();
      paths.add('${req.uri.path}${sent.contains('google_search') ? '?web' : ''}');
      req.response.headers.contentType = ContentType.json;
      if (req.uri.path.endsWith('/models')) {
        req.response.write(jsonEncode({
          'data': [
            for (final m in ['gemini-embedding-2', 'gemini-3.8-flash', 'gemini-3.5-flash-tts', 'gemini-3.5-flash-lite']) {'id': 'models/$m'},
          ]
        }));
      } else if (sent.contains('google_search')) {
        req.response.statusCode = 429;
        req.response.write(jsonEncode({'error': {'message': 'You exceeded your current quota, please check your plan and billing details.'}}));
      } else if (chatStatus != 200) {
        req.response.statusCode = chatStatus;
        req.response.write(jsonEncode([{'error': {'message': error}}]));
      } else {
        req.response.write(jsonEncode({
          'status': 'completed',
          'steps': [
            {'type': 'model_output', 'content': [{'type': 'text', 'text': '{"code": "ok();"}'}]},
          ],
        }));
      }
      await req.response.close();
    });
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    AiService.testAnyGeminiHost = true;
    final ai = AiService.instance;
    await ai.load();
    await ai.setProvider(AiProvider.gemini);
    await ai.saveKey('chave-teste');
    await ai.saveSettings(baseUrl: 'http://127.0.0.1:${server.port}/v1beta/openai', model: 'gemini-3.8-flash', webSearch: true);

    expect((await ai.run(AiTask.assistant, 'x'))['code'], 'ok();');
    expect(ai.searchSkipped, isTrue);
    expect(paths, ['/v1beta/interactions?web', '/v1beta/interactions']);
    await ai.run(AiTask.assistant, 'x');
    expect(ai.searchSkipped, isTrue);
    expect(paths.where((p) => p.endsWith('?web')).length, 1);

    // a lista só traz os modelos de texto
    expect(await ai.listModels(), ['gemini-3.5-flash-lite', 'gemini-3.8-flash']);

    Future<void> fails(int status, String message, String expected) async {
      chatStatus = status;
      error = message;
      await expectLater(ai.run(AiTask.assistant, 'x'), throwsA(isA<AiException>().having((e) => e.message, 'mensagem', contains(expected))));
    }

    await fails(429, 'You exceeded your current quota. Please retry in 34.2s.', 'Espere 35 segundos');
    await fails(429, 'You exceeded your current quota. Quota exceeded, limit: 0, model: x', 'não tem cota para o modelo gemini-3.8-flash');
    await fails(404, 'model not found', 'não está liberado para a sua chave');

    AiService.testAnyGeminiHost = false;
    await ai.saveSettings(webSearch: false);
    await server.close(force: true);
  });

  test('Gemini: modelo sem a API interactions vai pela outra, e o Criador acha um modelo que responde', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final model = (jsonDecode(await utf8.decoder.bind(req).join()) as Map)['model'];
      final chat = req.uri.path.endsWith('/chat/completions');
      if (model == 'gemini-3.8-flash') return; // travado
      req.response.headers.contentType = ContentType.json;
      if (chat && model == 'so-chat') {
        req.response.write(jsonEncode({
          'choices': [
            {'finish_reason': 'stop', 'message': {'content': '{"code": "chat();"}'}},
          ]
        }));
      } else if (model == 'gemini-3.5-flash-lite') {
        req.response.write('{}');
      } else {
        req.response.statusCode = 404;
        req.response.write(jsonEncode({'error': {'message': 'not found'}}));
      }
      await req.response.close();
    });
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    AiService.testAnyGeminiHost = true;
    final ai = AiService.instance;
    await ai.load();
    await ai.setProvider(AiProvider.gemini);
    await ai.saveKey('chave-teste');
    await ai.saveSettings(baseUrl: 'http://127.0.0.1:${server.port}/v1beta/openai', model: 'so-chat');
    expect((await ai.run(AiTask.assistant, 'x'))['code'], 'chat();');

    final normal = AiService.probeLimit;
    AiService.probeLimit = const Duration(seconds: 1);
    expect(await ai.findWorkingModel(['gemini-2.5-pro', 'gemini-3.5-flash-lite', 'gemini-3.7-flash', 'gemini-3.8-flash']), 'gemini-3.5-flash-lite');
    expect(await ai.findWorkingModel(['gemini-2.5-pro']), isNull);
    AiService.probeLimit = normal;
    AiService.testAnyGeminiHost = false;
    await server.close(force: true);
  });

  test('Modelo travado: o teste para sozinho e o pedido pode ser cancelado', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((_) {}); // recebe e nunca responde
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final ai = AiService.instance;
    await ai.load();
    await ai.setProvider(AiProvider.gemini);
    await ai.saveKey('chave-teste');
    await ai.saveSettings(baseUrl: 'http://127.0.0.1:${server.port}/v1beta/openai', model: 'gemini-3.7-flash', effort: 'high');

    Matcher fails(String text) => throwsA(isA<AiException>().having((e) => e.message, 'mensagem', contains(text)));
    final normal = AiService.testLimit;
    AiService.testLimit = const Duration(seconds: 1);
    await expectLater(ai.test(), fails('gemini-3.7-flash não respondeu'));
    AiService.testLimit = normal;
    expect(ai.effort, 'high');

    final pending = expectLater(ai.run(AiTask.createApp, 'x'), fails('Pedido cancelado'));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    ai.cancel();
    await pending;
    await server.close(force: true);
  });

  testWidgets('Configurar IA: o botão de achar modelo só aparece no Gemini', (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final ai = AiService.instance;
    await ai.load();
    await ai.setProvider(AiProvider.gemini);
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: AiSettingsScreen()));
    await tester.pump();
    expect(find.text('Achar um modelo que funciona'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await ai.setProvider(AiProvider.claude);
    await tester.pumpWidget(const MaterialApp(home: AiSettingsScreen()));
    await tester.pump();
    expect(find.text('Achar um modelo que funciona'), findsNothing);
  });

  test('Texto da resposta interactions: formato antigo (outputs) e vazio', () {
    expect(
        AiService.geminiInteractionText({
          'outputs': [
            {'type': 'thought', 'text': 'x'},
            {'type': 'text', 'text': '{"a":1}'},
          ]
        }),
        '{"a":1}');
    expect(AiService.geminiInteractionText({'status': 'incomplete'}), '');
  });
}
