import 'dart:convert';
import 'dart:io';

import 'package:criador_apps_ia/screens/ai_create_screen.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:criador_apps_ia/services/storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  testWidgets('app recém-criado: escrever uma mudança vai para o assistente, sem criar outro app', (t) async {
    await t.binding.setSurfaceSize(const Size(420, 2200));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final prompts = <String>[];
    late HttpServer server;
    HttpOverrides.global = _RealHttp();
    final tmp = Directory.systemTemp.createTempSync('criador_mudar');
    addTearDown(() => tmp.deleteSync(recursive: true));
    t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
    await t.runAsync(() async {
          server = await _server([
            {'name': 'Notas', 'summary': 'Pronto.', 'screens': [{'name': 'main', 'title': 'Notas', 'components': [{'id': 'txt', 'type': 'text', 'text': 'Minhas notas'}]}]},
            {'summary': 'Botão novo.', 'diagnosis': [], 'changes': [], 'projectJson': '', 'removed': [], 'parts': [{'name': 'main', 'json': jsonEncode({'name': 'main', 'components': [{'id': 'btn', 'type': 'button', 'text': 'Oi', 'events': {'click': [{'op': 'doToast', 'p': ['Oi']}]}}]})}]},
          ], prompts);
          await Storage.instance.init();
          Storage.instance.settings['aiPlanFirst'] = false; // o plano tem teste próprio (ai_plan_test)
        });
    Future<void> settle(Finder until) async {
      for (var i = 0; i < 60 && until.evaluate().isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await t.pumpWidget(const MaterialApp(home: AiCreateScreen()));
    await t.enterText(find.byType(TextField).first, 'app de notas');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('createOrChange')));
    await settle(find.text('Mudar este app (mantém o resto)'));
    expect(find.byKey(const ValueKey('createAgain')), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'app de notas, coloque um botão Oi');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('createOrChange')));
    await settle(find.textContaining('A IA tinha tirado'));
    expect(prompts, hasLength(2));
    expect(prompts[1], allOf(contains('coloque um botão Oi'), isNot(contains('Criar um app completo')), contains('Minhas notas')));
    expect(find.textContaining('"txt"'), findsWidgets);
    await t.runAsync(() => server.close(force: true));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20)); // espera de conexão do cliente HTTP
  });
}

class _RealHttp extends HttpOverrides {}
