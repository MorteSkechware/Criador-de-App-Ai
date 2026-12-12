import 'dart:io';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/ai_blocks.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:flutter_test/flutter_test.dart';

/// Resposta que a IA daria para "crie um dashboard" (formato do Criar app com IA).
Map<String, dynamic> _dashboard() => {
      'summary': 'Painel com relatórios e usuários.',
      'name': 'Painel',
      'color': '#3F51B5',
      'darkTheme': false,
      'screens': [
        {
          'name': 'main',
          'title': 'Painel',
          'components': [
            {'id': 'saudacao', 'type': 'text', 'text': 'Olá!', 'children': [], 'events': []},
            {'id': 'relatorios', 'type': 'button', 'text': 'Relatórios', 'children': [], 'events': []},
            {'id': 'usuarios', 'type': 'button', 'text': 'Usuários', 'children': [], 'events': []},
          ],
          'onOpen': [],
          'vars': [
            {'kind': 'intent', 'name': 'intent', 'extra': ''},
            {'kind': 'number', 'name': 'aberturas', 'extra': ''},
          ],
          'onOpenBlocks': [
            {'op': 'setVarInt', 'args': ['aberturas', '=+(=var:aberturas, 1)'], 'inside': [], 'otherwise': []},
          ],
          'logic': [
            {
              'target': 'relatorios',
              'event': 'click',
              'blocks': [
                {'op': 'intentSetScreen', 'args': ['intent', 'relatorios'], 'inside': [], 'otherwise': []},
                {'op': 'intentPutExtra', 'args': ['intent', 'quem', '=getText(saudacao)'], 'inside': [], 'otherwise': []},
                {'op': 'startActivity', 'args': ['intent'], 'inside': [], 'otherwise': []},
              ],
            },
            {
              // tela que a IA esqueceu de criar, e Intent sem variável declarada
              'target': 'usuarios',
              'event': 'click',
              'blocks': [
                {'op': 'intentSetScreen', 'args': ['abrir', 'UsuariosActivity'], 'inside': [], 'otherwise': []},
                {'op': 'startActivity', 'args': ['abrir'], 'inside': [], 'otherwise': []},
              ],
            },
          ],
        },
        {
          'name': 'relatorios',
          'title': 'Relatórios',
          'components': [
            {'id': 'resumo', 'type': 'text', 'text': '', 'children': [], 'events': []},
            {'id': 'voltar', 'type': 'button', 'text': 'Voltar', 'children': [], 'events': []},
          ],
          'onOpen': [],
          'vars': [],
          'onOpenBlocks': [
            {'op': 'setText', 'args': ['resumo', '=intentGetString(quem)'], 'inside': [], 'otherwise': []},
            {'op': 'doToast', 'args': ['Relatórios abertos'], 'inside': [], 'otherwise': []},
          ],
          'logic': [
            {
              'target': 'voltar',
              'event': 'click',
              'blocks': [
                {'op': 'finishActivity', 'args': [], 'inside': [], 'otherwise': []},
              ],
            },
          ],
        },
      ],
    };

/// "Loja com lista de produtos": item desenhado numa Custom View, mais uma imagem que não existe.
Map<String, dynamic> _loja() => {
      'summary': 'Loja.',
      'name': 'Loja',
      'color': '#00897B',
      'darkTheme': false,
      'customViews': [
        {
          'name': 'ItemProduto',
          'components': [
            {'id': 'foto', 'type': 'image', 'text': 'foto_produto', 'children': [], 'events': []},
            {'id': 'nome_item', 'type': 'text', 'text': 'Produto', 'bold': true, 'children': [], 'events': []},
          ],
        },
      ],
      'screens': [
        {
          'name': 'main',
          'title': 'Loja',
          'components': [
            {'id': 'produtos', 'type': 'list', 'itemLayout': 'item_produto', 'children': [], 'events': []},
          ],
          'onOpen': [],
          'vars': [
            {'kind': 'listMap', 'name': 'lista', 'extra': ''},
          ],
          'onOpenBlocks': [
            {'op': 'addListMap', 'args': ['nome', 'Café', 'lista'], 'inside': [], 'otherwise': []},
            {'op': 'listSetCustomViewData', 'args': ['produtos', 'lista'], 'inside': [], 'otherwise': []},
          ],
          'logic': [
            {
              'target': 'produtos',
              'event': 'bindItem',
              'blocks': [
                {'op': 'setText', 'args': ['nome_item', '=getAtListMap(=arg:position, nome, lista)'], 'inside': [], 'otherwise': []},
              ],
            },
          ],
        },
      ],
    };

void main() {
  test('IA trocou posição e lista (como no lojafuncional): conserta sozinho', () {
    final s = AppScreen(name: 'main', title: 'Loja', components: [AppComponent(id: 'lista_produtos', type: CompType.list)]);
    s.vars.add(ScreenVar(kind: VarKind.listStr, name: 'produtos'));
    final issues = <String>[];
    final acts = AiBlocks.statements([
      {'op': 'doToast', 'args': ['=getAtListStr(lista_produtos, =arg:position)'], 'inside': [], 'otherwise': []},
    ], s, issues);
    s.components.first.events[EventType.itemClick] = acts;
    final p = AppProject(id: 'x', name: 'Loja', packageName: 'com.teste.loja', screens: [s]);
    expect(CodeGen.problems(p), isEmpty, reason: '$issues');
    final java = CodeGen.generate(p).entries.firstWhere((e) => e.key.endsWith('MainActivity.java')).value as String;
    expect(java, contains('produtos.get((int)(_pos))'));
  });

  test('IA cria a Custom View do item junto, e o que não existe no projeto sai', () {
    final notes = <String>[];
    final p = AiService.projectFrom(_loja(), notes: notes);
    expect(p.customViews.map((v) => v.name), ['item_produto']);
    final lista = p.screens.first.find('produtos')!;
    expect(lista.itemLayout, 'item_produto');
    expect(lista.events[EventType.bindItem], isNotEmpty, reason: '$notes');
    expect(p.customViews.first.find('foto')!.text, '');
    expect(notes.join(' '), contains('foto_produto'));
    expect(CodeGen.problems(p), isEmpty);
    final java = CodeGen.generate(p).entries.firstWhere((e) => e.key.endsWith('MainActivity.java')).value as String;
    expect(java, contains('nome_item'));
    final out = Platform.environment['GEN_OUT']; // GEN_OUT=pasta para testar com javac
    if (out != null) {
      for (final e in CodeGen.generate(p).entries) {
        if (e.value is String) (File('$out/${p.packageName}/${e.key}')..createSync(recursive: true)).writeAsStringSync('${e.value}');
      }
    }
  });

  test('IA cria o app inteiro: telas que os botões abrem e lógica em blocos', () {
    final notes = <String>[];
    final p = AiService.projectFrom(_dashboard(), notes: notes);
    expect(p.screens.map((s) => s.name), ['main', 'relatorios', 'usuarios']);
    final main = p.screen('main')!;
    // blocos no evento e ao abrir
    expect(main.onOpen.single.block!.op, 'setVarInt');
    final click = main.all.firstWhere((c) => c.id == 'relatorios').events[EventType.click]!;
    expect(click.map((a) => a.block!.op), ['intentSetScreen', 'intentPutExtra', 'startActivity']);
    // variável Intent "abrir" criada e a tela que faltava também (com voltar)
    expect(main.vars.where((v) => v.kind == VarKind.intent).map((v) => v.name).toSet(), {'intent', 'abrir'});
    final usuarios = p.screen('usuarios')!;
    final voltar = usuarios.all.firstWhere((c) => c.id == 'voltar');
    expect(voltar.events[EventType.click]!.single.block!.op, 'finishActivity');
    final open = main.all.firstWhere((c) => c.id == 'usuarios').events[EventType.click]!;
    expect(open.first.block!.params[1], 'usuarios');
    expect(notes.any((n) => n.contains('usuarios')), isTrue);
    // o projeto não tem problemas e o Java leva a navegação
    expect(CodeGen.problems(p), isEmpty);
    final files = CodeGen.generate(p);
    final java = files.entries.firstWhere((e) => e.key.endsWith('MainActivity.java')).value as String;
    expect(java, contains('intent.setClass(getApplicationContext(), RelatoriosActivity.class);'));
    expect(java, contains('abrir.setClass(getApplicationContext(), UsuariosActivity.class);'));
    expect(files.keys.any((k) => k.endsWith('UsuariosActivity.java')), isTrue);
    // e exporta para o Sketchware
    final back = SketchwareImport.convert(SketchwareImport.fromSwb(SketchwareExport.export(p).swb, 'x.swb')).project;
    expect(back.screens.map((s) => s.name), p.screens.map((s) => s.name));
  });

  test('pedido de app inclui regras de app completo e esquema com lógica', () {
    expect(AiService.debugRules(AiTask.createApp), contains('APP COMPLETO'));
    final schema = AiService.debugSchema(AiTask.createApp);
    final screen = ((schema['properties'] as Map)['screens'] as Map)['items'] as Map;
    expect((screen['properties'] as Map).keys, containsAll(['vars', 'onOpenBlocks', 'logic']));
  });
}
