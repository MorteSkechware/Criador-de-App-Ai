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

AppProject app() {
  final p = AppProject(id: 'x1', name: 'Teste', packageName: 'com.teste.assistente', icon: 'AAAA');
  p.screens.first.components.addAll([
    AppComponent(id: 'nome', type: CompType.input, hint: 'Nome'),
    AppComponent(id: 'ok', type: CompType.button, text: 'OK'),
  ]);
  return p;
}

/// O que a IA devolveria: põe nome+ok num Linear (H), cria um bloco e usa no botão.
Map<String, dynamic> answer(AppProject p) {
  final j = p.toJson()
    ..remove('icon')
    ..['packageName'] = 'com.hack.outro'
    ..['name'] = 'Teste 2';
  final s = (j['screens'] as List).first as Map<String, dynamic>;
  final comps = s['components'] as List;
  s['components'] = [
    {
      'id': 'linha',
      'type': 'linearH',
      'text': '',
      'textSize': 16,
      'color': 0,
      'align': 'start',
      'padding': 4,
      'children': [
        {...(comps[0] as Map), 'weight': 1},
        {
          ...(comps[1] as Map),
          'textSize': 20,
          'events': {
            'click': [
              {
                'type': 'block',
                'block': {
                  'op': 'saudar',
                  'p': [
                    {'op': 'getText', 'p': ['nome']},
                  ],
                },
              },
            ],
          },
        },
      ],
    },
  ];
  j['customBlocks'] = [
    {'name': 'saudar', 'spec': 'saudar %s', 'type': ' ', 'java': 'android.widget.Toast.makeText(MainActivity.this, "Olá, " + {0}, 0).show();', 'color': myBlocksColor},
  ];
  return {
    'summary': 'Coloquei o campo e o botão lado a lado e criei o bloco saudar.',
    'changes': ['main: linha com nome e ok', 'bloco novo saudar'],
    'projectJson': jsonEncode(j),
  };
}

void main() {
  test('assistente: aplica só o que foi aprovado e respeita permissões', () {
    final p = app();
    final r = AiAssistant.parse(answer(p), p, AiPermissions());
    // id, pacote e ícone nunca mudam
    expect(r.project.id, 'x1');
    expect(r.project.packageName, 'com.teste.assistente');
    expect(r.project.icon, 'AAAA');
    expect(r.diff, contains('main: componente novo "linha" (Linear (H))'));
    expect(r.diff, contains('main: "nome" foi para dentro de "linha"'));
    expect(r.diff.any((l) => l.contains('Bloco novo: saudar')), isTrue);
    expect(r.diff.any((l) => l.contains('eventos de "ok"')), isTrue);
    expect(r.problems, isEmpty, reason: r.problems.join('\n'));
    expect(r.blocked, isEmpty);
    // ainda não mudou nada
    expect(p.screens.first.components.length, 2);
    expect(p.customBlocks, isEmpty);

    AiAssistant.apply(p, r);
    expect(p.name, 'Teste 2');
    expect(p.screens.first.find('linha')!.children.length, 2);
    expect(p.customBlocks.single.name, 'saudar');
    final java = CodeGen.generate(p).entries.firstWhere((e) => e.key.endsWith('MainActivity.java')).value as String;
    expect(java, contains('"Olá, " + nome.getText().toString()'));

    // desfazer volta como era
    expect(AiAssistant.canUndo(p), isTrue);
    AiAssistant.revert(p);
    expect(p.name, 'Teste');
    expect(p.screens.first.components.map((c) => c.id), ['nome', 'ok']);
    expect(p.customBlocks, isEmpty);
    useProjectBlocks(const []);
  });

  test('assistente: sem permissão, layout e blocos novos são desfeitos', () {
    final p = app();
    final perm = AiPermissions()
      ..layout = false
      ..newBlocks = false;
    final r = AiAssistant.parse(answer(p), p, perm);
    expect(r.project.screens.first.components.map((c) => c.id), ['nome', 'ok']);
    expect(r.project.customBlocks, isEmpty);
    expect(r.blocked.length, 2);
    // o evento novo usa um bloco que não foi permitido: aparece como problema
    expect(r.problems, isNotEmpty);
    useProjectBlocks(const []);
  });

  test('assistente: o que a IA esquece no JSON não some, e recursos trazidos são aplicados', () {
    final p = app()
      ..customBlocks.add(CustomBlock(name: 'meuBloco', spec: 'meu bloco', java: 'x();'))
      ..javaFiles['Util.java'] = 'class Util {}'
      ..sounds['clique'] = 'AAAA';
    p.screens.add(AppScreen(name: 'tela2', title: 'Tela 2'));
    p.customViews.add(AppScreen(name: 'item_lista', title: 'item'));
    // a IA devolve só a tela main, sem customBlocks/javaFiles, e cria a tela "sobre"
    final j = p.toJson();
    final main = (j['screens'] as List).first;
    final out = {
      'name': 'Teste',
      'screens': [
        main,
        {'name': 'sobre', 'title': 'Sobre', 'components': []},
      ],
      'customBlocks': [
        {'name': 'novoBloco', 'spec': 'novo', 'type': ' ', 'java': 'y();'},
      ],
    };
    final r = AiAssistant.parse({'summary': '', 'changes': [], 'projectJson': jsonEncode(out)}, p, AiPermissions());
    expect(r.project.screens.map((s) => s.name), ['main', 'tela2', 'sobre']);
    expect(r.project.customBlocks.map((b) => b.name), containsAll(['meuBloco', 'novoBloco']));
    expect(r.project.javaFiles.keys, ['Util.java']);
    expect(r.diff, contains('Tela nova: sobre'));
    expect(r.blocked.single, contains('tela2'));

    // um som que a IA trouxe do aparelho entra no projeto ao aplicar
    r.project.sounds['novo_som'] = 'BBBB';
    AiAssistant.apply(p, r);
    expect(p.screen('sobre'), isNotNull);
    expect(p.sounds.keys, containsAll(['clique', 'novo_som']));
    expect(p.customViews.single.name, 'item_lista');
    expect(p.screen('sobre')!.owner, same(p));
    // e continua tudo lá depois de salvar e abrir de novo
    final again = AppProject.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>);
    expect(again.screens.map((s) => s.name), ['main', 'tela2', 'sobre']);
    expect(again.customBlocks.map((b) => b.name), containsAll(['meuBloco', 'novoBloco']));
    useProjectBlocks(const []);
  });

  test('assistente: JSON quebrado vira erro claro', () {
    final p = app();
    expect(() => AiAssistant.parse({'summary': '', 'changes': [], 'projectJson': '{quebrado'}, p, AiPermissions()),
        throwsA(isA<AiException>()));
  });

  test('assistente pelo serviço: manda o projeto e o log, sem ícone', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final prompts = <String>[];
    final p = app();
    server.listen((req) async {
      final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
      prompts.add('${((body['messages'] as List).last as Map)['content']}');
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({
        'choices': [
          {'finish_reason': 'stop', 'message': {'role': 'assistant', 'content': jsonEncode(answer(p))}},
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

    final r = await AiAssistant.ask(p, 'Corrija o erro', AiPermissions(), buildLog: 'MainActivity.java:10: error: cannot find symbol');
    expect(prompts.single, contains('Ajustar o projeto (assistente)'));
    expect(prompts.single, contains('cannot find symbol'));
    expect(prompts.single, contains('"id":"nome"')); // JSON compacto (metade do tamanho)
    expect(prompts.single, contains('Criar telas novas: SIM'));
    expect(prompts.single, isNot(contains('AAAA'))); // ícone não vai
    expect(r.diff, isNotEmpty);
    useProjectBlocks(const []);
    await server.close(force: true);
  });
}
