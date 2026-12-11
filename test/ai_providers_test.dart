import 'dart:convert';
import 'dart:io';

import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null; // rede real só para o servidor local do teste

  test('IA compatível com OpenAI: modelos, recuo de formato e JSON em bloco de código', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final formats = <String>[];
    String? auth;
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      auth = req.headers.value('authorization');
      req.response.headers.contentType = ContentType.json;
      if (req.uri.path == '/v1/models') {
        req.response.write(jsonEncode({
          'data': [
            {'id': 'modelo-b'},
            {'id': 'modelo-a'},
          ]
        }));
      } else if (req.uri.path == '/v1/chat/completions') {
        final j = jsonDecode(body) as Map;
        final f = (j['response_format'] as Map?)?['type'] ?? 'nenhum';
        formats.add('$f');
        if (f == 'json_schema') {
          req.response.statusCode = 400;
          req.response.write(jsonEncode({'error': {'message': 'response_format json_schema não suportado'}}));
        } else {
          req.response.write(jsonEncode({
            'choices': [
              {
                'finish_reason': 'stop',
                'message': {'role': 'assistant', 'content': 'Aqui está:\n```json\n{"code": "Toast.makeText(this, \\"ok\\", 0).show();"}\n```'},
              }
            ]
          }));
        }
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });

    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final ai = AiService.instance;
    await ai.load();
    await ai.setProvider(AiProvider.custom);
    await ai.saveKey('chave-teste');
    await ai.saveSettings(baseUrl: 'http://127.0.0.1:${server.port}/v1/', model: 'modelo-a');

    expect(await ai.listModels(), ['modelo-a', 'modelo-b']);
    expect(auth, 'Bearer chave-teste');

    final r = await ai.run(AiTask.javaCode, 'mostrar ok');
    expect('${r['code']}', contains('Toast'));
    expect(r['explanation'], ''); // campo que faltou foi completado
    expect(formats, ['json_schema', 'json_object']);

    // a chave de cada empresa fica separada
    await ai.setProvider(AiProvider.claude);
    expect(ai.hasKey, isFalse);
    await ai.setProvider(AiProvider.custom);
    expect(ai.hasKey, isTrue);
    expect(ai.model, 'modelo-a');
    await server.close(force: true);
  });

  test('limite (429): espera e tenta de novo; sem crédito explica que a API é cobrada à parte', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var calls = 0;
    var mode = 'rate';
    server.listen((req) async {
      await utf8.decoder.bind(req).join();
      calls++;
      req.response.headers.contentType = ContentType.json;
      if (mode == 'quota') {
        req.response.statusCode = 429;
        req.response.write(jsonEncode({'error': {'message': 'You exceeded your current quota, please check your plan and billing details.', 'code': 'insufficient_quota'}}));
      } else if (calls == 1) {
        req.response.statusCode = 429;
        req.response.headers.set('retry-after', '1');
        req.response.write(jsonEncode({'error': {'message': 'Rate limit reached. Please try again in 1s.'}}));
      } else {
        req.response.write(jsonEncode({
          'choices': [
            {'finish_reason': 'stop', 'message': {'role': 'assistant', 'content': '{"code": "x();", "explanation": ""}'}},
          ]
        }));
      }
      await req.response.close();
    });
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final ai = AiService.instance;
    await ai.load();
    await ai.setProvider(AiProvider.openai);
    await ai.saveKey('chave-teste');
    await ai.saveSettings(baseUrl: 'http://127.0.0.1:${server.port}/v1', model: 'm');
    final r = await ai.run(AiTask.javaCode, 'x');
    expect(r['code'], 'x();');
    expect(calls, 2); // esperou o limite por minuto e tentou de novo
    mode = 'quota';
    calls = 0;
    await expectLater(
      ai.run(AiTask.javaCode, 'x'),
      throwsA(isA<AiException>().having((e) => e.message, 'mensagem', allOf(contains('sem crédito'), contains('platform.openai.com'), contains('exceeded your current quota')))),
    );
    expect(calls, 1); // sem crédito não adianta repetir
    await server.close(force: true);
  });
}
