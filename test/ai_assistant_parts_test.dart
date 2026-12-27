import 'dart:convert';
import 'dart:io';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/ai_assistant.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Daniel (21/12): no projeto grande de terceiros o Assistente IA dava sempre "A resposta não veio em JSON válido"
// (a IA tinha de devolver o projeto INTEIRO como texto; cortava no meio) e não consertava nada do diagnóstico.
// Agora: o Criador conserta sozinho o que tem conserto certo, sem apagar (o bloco com erro fica desativado com o
// original dentro); a IA devolve só as telas que mudou ("parts"); projeto grande vai em partes, uma tela por vez.

AppProject _quebrado() =>
    AppProject.fromJson(jsonDecode(File('test/fixtures/teste_quebrado.criadorapp.json').readAsStringSync()) as Map<String, dynamic>);

/// Projeto "grande": 3 telas com muitos componentes (mais que AiAssistant.splitAt de JSON).
AppProject _grande() {
  final p = AppProject(id: 'g', name: 'Grande', packageName: 'com.teste.grande');
  p.screens
    ..clear()
    ..addAll([for (final n in ['main', 'chat', 'perfil']) AppScreen(name: n, title: n)]);
  for (final s in p.screens) {
    for (var i = 0; i < 160; i++) {
      s.components.add(AppComponent(id: '${s.name}_t$i', type: CompType.text, text: 'Texto número $i da tela ${s.name} com bastante coisa escrita'));
    }
  }
  return p;
}

Future<(HttpServer, List<String>)> _server(Object? Function(String prompt) reply) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final prompts = <String>[];
  server.listen((req) async {
    final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
    final prompt = '${((body['messages'] as List).last as Map)['content']}';
    prompts.add(prompt);
    final r = reply(prompt);
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode({
      'choices': [
        {'finish_reason': 'stop', 'message': {'role': 'assistant', 'content': r is String ? r : jsonEncode(r)}},
      ],
    }));
    await req.response.close();
  });
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final ai = AiService.instance;
  await ai.load();
  await ai.setProvider(AiProvider.local);
  await ai.saveSettings(baseUrl: 'http://127.0.0.1:${server.port}/v1', model: 'teste');
  return (server, prompts);
}

void main() {
  tearDown(() => useProjectBlocks(const []));

  test('conserto sem IA: tela parecida, chave limpa e bloco com erro desativado com o original dentro', () {
    final p = _quebrado();
    useProjectBlocks(p.customBlocks);
    final before = CodeGen.problems(p);
    expect(before.join('\n'), contains('tela "configuracoes" não existe'));
    final fix = CodeGen.autoFix(p);
    expect(fix.join('\n'), contains('agora vai para "ajustes"'));
    expect(fix.join('\n'), contains('agora usa "dados"'));
    final after = CodeGen.problems(p).join('\n');
    expect(after, isNot(contains('não existe ou não tem texto')));
    expect(after, isNot(contains('tela "configuracoes"')));
    // nada foi apagado: o que tinha erro está desativado, com o original guardado
    final off = [for (final s in p.screens) ...CodeGen.actionsOf(s)].where((a) => a.block?.op == 'javaOff').toList();
    expect(off, hasLength(2));
    expect(off.map((a) => a.block!.sub1.single.toJson()).toList().toString(), allOf(contains('sumiu'), contains('nao_existe')));
    expect(() => CodeGen.generate(p), returnsNormally);
    expect(CodeGen.autoFix(p), isEmpty, reason: 'rodar de novo não muda mais nada');
  });

  test('resposta só com as telas que mudaram ("parts") junta no projeto; parte quebrada fica como estava', () {
    final p = _grande();
    final chat = p.screen('chat')!.toJson()..['title'] = 'Conversa';
    final skipped = <String>[];
    final j = AiAssistant.mergeAnswer({
      'parts': [
        {'name': 'chat', 'json': jsonEncode(chat)},
        {'name': 'perfil', 'json': '{"name":"perfil", "components": [ quebrado'},
        {'name': 'nova', 'json': jsonEncode(AppScreen(name: 'nova', title: 'Nova').toJson())},
      ],
      'projectJson': jsonEncode({'permissions': ['android.permission.INTERNET']}),
    }, p.toJson(), skipped);
    final q = AppProject.fromJson(j);
    expect(q.screen('chat')!.title, 'Conversa');
    expect(q.screen('perfil')!.components, hasLength(160), reason: 'parte quebrada fica como estava');
    expect(q.screen('main')!.components, hasLength(160));
    expect(q.screen('nova'), isNotNull);
    expect(q.permissions, ['android.permission.INTERNET']);
    expect(skipped.single, contains('perfil'));
  });

  test('projeto grande vai em partes: uma tela por pedido, cada uma vendo as mudanças das anteriores', () async {
    final p = _grande();
    expect(AiAssistant.split(p), hasLength(3));
    final (server, prompts) = await _server((prompt) {
      final m = RegExp(r'devolva em "parts" SÓ: (\w+)').firstMatch(prompt)!;
      final name = m.group(1)!;
      return {
        'summary': 'Arrumei $name.',
        'diagnosis': [],
        'changes': ['$name: título novo'],
        'parts': [
          {'name': name, 'json': jsonEncode({'name': name, 'title': 'Arrumada $name', 'components': []})},
        ],
        'projectJson': '',
      };
    });
    final status = <String?>[];
    final r = await AiAssistant.ask(p, 'arrume esse projeto', AiPermissions(), onStatus: status.add);
    expect(prompts, hasLength(3));
    expect(prompts[1], contains('"title":"Arrumada main"'), reason: 'a 2ª parte já vê a 1ª arrumada');
    expect(r.project.screens.map((s) => s.title), ['Arrumada main', 'Arrumada chat', 'Arrumada perfil']);
    expect(r.summary, contains('Arrumei chat'));
    expect(status.whereType<String>().first, contains('parte 1 de 3'));
    await server.close(force: true);
  });

  test('IA com resposta cortada: tenta em partes e, se nada vier, fica o conserto sem IA', () async {
    final p = _quebrado();
    useProjectBlocks(p.customBlocks);
    final (server, prompts) = await _server((_) => '{"summary":"ok","parts":[{"name":"main","json":"{\\"name\\":');
    final r = await AiAssistant.ask(p, 'pode arrumar esse projeto', AiPermissions());
    expect(prompts.length, greaterThan(1), reason: 'tentou de novo em partes');
    expect(r.summary, contains('consertou sozinho'));
    expect(r.changes.join('\n'), contains('agora vai para "ajustes"'));
    expect(r.project.screen('main'), isNotNull);
    await server.close(force: true);
  });

  test('sobrou problema: a IA recebe a lista e termina, uma vez só', () async {
    final p = AppProject(id: 't', name: 'Termina', packageName: 'com.teste.termina');
    Map<String, Object> answer(List<Object> onOpen) => {
          'summary': 'Fiz a lista.',
          'diagnosis': [],
          'changes': [],
          'parts': [
            {'name': 'main', 'json': jsonEncode({'name': 'main', 'title': 'Main', 'components': [], 'onOpen': onOpen})},
          ],
          'projectJson': '',
        };
    var n = 0;
    final (server, prompts) = await _server((_) => answer([
          {'type': 'block', 'block': {'op': 'strToListMap', 'p': ['[]', if (n++ > 0) 'filmes']}},
        ]));
    final r = await AiAssistant.ask(p, 'crie a lista', AiPermissions());
    expect(prompts, hasLength(2));
    expect(prompts[1], contains('falta escolher'));
    expect(r.problems, isEmpty);
    expect(r.summary, 'Fiz a lista.');
    await server.close(force: true);
  });
}
