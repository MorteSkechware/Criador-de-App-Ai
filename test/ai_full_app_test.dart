import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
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

void main() {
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
