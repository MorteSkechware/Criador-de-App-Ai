import 'dart:convert';
import 'dart:io';

import 'package:criador_apps_ia/services/ai_service.dart';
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
