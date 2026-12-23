import 'dart:convert';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/ai_assistant.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/ai_wiring.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:flutter_test/flutter_test.dart';

AppProject _new() => AppProject(id: 'w', name: 'Fios', packageName: 'com.teste.fios');
AppAction _a(String op, List<Object?> params, {List<AppAction>? sub1}) => AppAction.ofBlock(Block(op: op, params: params, sub1: sub1));

/// Resposta do assistente com a tela main inteira.
AiProposal _answer(AppProject p, Map<String, dynamic> main) => AiAssistant.parse({
      'summary': 'ok',
      'parts': [
        {'name': 'main', 'json': jsonEncode({'name': 'main', 'title': 'Main', 'components': [], ...main})},
      ],
    }, p, AiPermissions());

void main() {
  test('IA mistura os formatos de bloco (args, inside, "=op()"): nada fica sem escolher', () {
    final r = _answer(_new(), {
      'vars': [
        {'kind': 'listMap', 'name': 'filmes'},
        {'kind': 'listMap', 'name': 'favoritos'},
        {'kind': 'file', 'name': 'dados'},
      ],
      'onOpen': [
        {'op': 'strToListMap', 'args': ['=fileGetData(dados, lista)', 'filmes']},
        {
          'type': 'block',
          'block': {
            'op': 'if',
            'args': ['=isEmpty(listMapToStr(favoritos))'],
            'inside': [
              {'op': 'doToast', 'args': ['Lista vazia']},
            ],
          },
        },
      ],
    });
    expect(r.problems, isEmpty);
    final java = CodeGen.activity(r.project, r.project.screens.first);
    expect(java, contains('filmes.addAll(_jsonListMap(dados.getString("lista", "")))'));
    expect(java, contains('_listMapJson(favoritos).isEmpty()'));
    expect(java, contains('"Lista vazia"'));
  });

  test('variáveis e componentes usados e não criados são criados com o tipo certo', () {
    final r = _answer(_new(), {
      'onOpen': [
        {'op': 'strToListMap', 'p': [{'op': 'fileGetData', 'p': ['dados', 'lista']}, 'filmes']},
        {'op': 'setVarInt', 'p': ['total', {'op': 'lengthList', 'p': ['filmes']}]},
        {'op': 'doToast', 'p': [{'op': 'getVar', 'spec': 'total', 'type': 'd'}]},
        {'op': 'requestnetworkStartRequestNetwork', 'p': ['', 'GET', 'https://x', 't']},
      ],
    });
    expect(r.problems, isEmpty);
    final vars = {for (final v in r.project.screens.first.vars) v.name: v.kind};
    expect(vars, {'filmes': VarKind.listMap, 'dados': VarKind.file, 'total': VarKind.number, 'api': VarKind.requestNetwork});
  });

  test('lista vazia: usa a do mesmo evento; lista no campo errado volta para o lugar', () {
    final p = _new();
    final s = p.screens.first;
    s.vars.addAll([for (final n in ['a', 'b']) ScreenVar(kind: VarKind.listMap, name: n)]);
    s.onOpen.addAll([
      _a('addListMap', ['nome', 'Ana', 'b']),
      _a('setListMap', ['idade', '3', '0', '']),
      _a('strToListMap', ['a', Block(op: 'listMapToStr', params: ['b'])]),
    ]);
    final notes = AiWiring.complete(p);
    expect(notes, hasLength(2));
    expect(s.onOpen[1].block!.params.last, 'b');
    expect(s.onOpen[2].block!.params.last, 'a');
    expect(CodeGen.problems(p), isEmpty);
    expect(AiWiring.complete(p), isEmpty, reason: 'rodar de novo não muda nada');
  });

  test('sem como saber a escolha certa, o problema continua aparecendo com nome claro', () {
    final p = _new();
    final s = p.screens.first;
    s.onOpen.add(_a('strToListMap', ['[]', '']));
    expect(AiWiring.complete(p), isEmpty);
    expect(CodeGen.problems(p).join(), contains('falta escolher "Lista de mapas"'));
    s.vars.addAll([for (final n in ['a', 'b']) ScreenVar(kind: VarKind.listMap, name: n)]);
    expect(AiWiring.complete(p), isEmpty, reason: 'duas listas e nenhuma pista');
  });

  test('texto que só parece bloco continua texto', () {
    final r = _answer(_new(), {
      'onOpen': [
        {'op': 'doToast', 'p': ['=) oi (teste)']},
        {'op': 'doToast', 'p': ['=naoexiste(1)']},
      ],
    });
    expect([for (final a in r.project.screens.first.onOpen) a.block!.params.single], ['=) oi (teste)', '=naoexiste(1)']);
  });

  test('app criado do zero: a lista que a IA esqueceu de escolher vem ligada', () {
    final p = AiService.projectFrom({
      'name': 'Filmes',
      'screens': [
        {
          'name': 'main',
          'title': 'Filmes',
          'components': [],
          'vars': [{'kind': 'listMap', 'name': 'filmes', 'extra': ''}],
          'onOpenBlocks': [
            {'op': 'strToListMap', 'args': ['=fileGetData(salvos, lista)'], 'inside': [], 'otherwise': []},
          ],
        },
      ],
    });
    expect(CodeGen.problems(p), isEmpty);
    expect(p.screens.first.onOpen.first.block!.params.last, 'filmes');
    expect(p.screens.first.vars.any((v) => v.name == 'salvos' && v.kind == VarKind.file), isTrue);
  });
}
