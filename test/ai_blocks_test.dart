import 'dart:convert';
import 'dart:io';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/ai_blocks.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Resposta que uma IA daria para "Gerar blocos".
final _answer = {
  'summary': 'Valida o nome e cumprimenta.',
  'blocks': [
    {
      'op': 'ifElse',
      'args': ['=stringEquals(=trim(=getText(nome)), "")'],
      'inside': [
        {'op': 'EditTextShowError', 'args': ['nome', 'Digite seu nome'], 'inside': [], 'otherwise': []},
      ],
      'otherwise': [
        {'op': 'setVarString', 'args': ['saudacao', '=stringJoin("Olá, ", =getText(nome))'], 'inside': [], 'otherwise': []},
        {'op': 'alertaBonito', 'args': ['Oi', '=var:saudacao'], 'inside': [], 'otherwise': []},
        {'op': 'setVarInt', 'args': ['vezes', '=+(=var:vezes, 1)'], 'inside': [], 'otherwise': []},
        {'op': 'setTextColor', 'args': ['nome', '#FF5722'], 'inside': [], 'otherwise': []},
        {'op': 'naoExiste', 'args': [], 'inside': [], 'otherwise': []},
      ],
    },
  ],
  'newBlocks': [
    {
      'name': 'alertaBonito',
      'spec': 'alerta título %s mensagem %s',
      'type': ' ',
      'java': 'new AlertDialog.Builder(MainActivity.this).setTitle({0}).setMessage({1}).setPositiveButton("OK", null).show();',
    },
  ],
  'newVars': [
    {'kind': 'string', 'name': 'saudacao', 'extra': ''},
    {'kind': 'number', 'name': 'vezes', 'extra': ''},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  AppProject app() {
    final p = AppProject(id: 'x', name: 'Ola', packageName: 'com.teste.ola');
    p.screens.first.components
      ..add(AppComponent(id: 'nome', type: CompType.input))
      ..add(AppComponent(id: 'ok', type: CompType.button, text: 'OK'));
    return p;
  }

  test('lê os blocos da IA (valores encaixados, variáveis, bloco novo)', () {
    final p = app();
    final s = p.screens.first;
    final d = AiBlocks.parse(_answer, p, s);
    expect(d.newBlocks.single.name, 'alertaBonito');
    expect(d.newVars.map((v) => v.name), ['saudacao', 'vezes']);
    expect(d.issues.single, contains('naoExiste'));
    final ifb = d.actions.single.block!;
    expect(ifb.op, 'ifElse');
    final cond = ifb.params.first as Block;
    expect(cond.op, 'stringEquals');
    expect(((cond.params[0] as Block).params[0] as Block).op, 'getText');
    expect(cond.params[1], '');
    expect(ifb.sub2.length, 4);
    final join = ifb.sub2.first.block!.params[1] as Block;
    expect(join.params[0], 'Olá, ');
    expect(ifb.sub2[3].block!.params[1], '0xFFFF5722');

    // aplica e gera Java sem avisos
    p.customBlocks.addAll(d.newBlocks);
    s.vars.addAll(d.newVars);
    s.components.last.events[EventType.click] = d.actions;
    expect(CodeGen.problems(p), isEmpty);
    final java = CodeGen.activity(p, s);
    expect(java, contains('nome.setError("Digite seu nome");'));
    expect(java, contains('.setTitle("Oi").setMessage(saudacao)'));
    expect(java, contains('vezes = (vezes + 1);'));
  });

  test('IA cria bloco novo e monta blocos pelo serviço', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final prompts = <String>[];
    server.listen((req) async {
      final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
      final user = '${((body['messages'] as List).last as Map)['content']}';
      prompts.add(user);
      final content = user.contains('Criar um bloco novo')
          ? jsonEncode({
              'name': 'dobro',
              'spec': 'dobro de %d',
              'type': 'd',
              'java': '(({0}) * 2)',
              'explanation': 'Devolve o número vezes 2.',
            })
          : jsonEncode(_answer);
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({
        'choices': [
          {'finish_reason': 'stop', 'message': {'role': 'assistant', 'content': content}},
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

    final nb = AiBlocks.customFrom(await ai.run(AiTask.newBlock, 'um bloco que dobra um número'));
    expect(nb!.problem, isNull);
    expect(nb.type, 'd');

    final p = app();
    useProjectBlocks([nb]);
    final r = await ai.run(AiTask.blocks, 'validar nome', context: 'Componentes: nome: EditText');
    expect(prompts.last, contains('setText | %m.textview definir texto %s'));
    expect(prompts.last, contains('dobro | dobro de %d')); // "Meus blocos" vão no pedido
    final d = AiBlocks.parse(r, p, p.screens.first);
    expect(d.actions, isNotEmpty);
    await server.close(force: true);
  });
}
