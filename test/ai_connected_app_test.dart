import 'dart:io';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/ai_app_builder.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> comp(String id, String type, {String text = '', List children = const [], String itemLayout = '', String bgImage = ''}) =>
    {'id': id, 'type': type, 'text': text, 'itemLayout': itemLayout, 'bgImage': bgImage, 'children': children, 'events': []};

/// Resposta "preguiçosa" da IA: telas soltas, lista sem dados, mais painel, menu flutuante,
/// fundo em degradê e um bloco novo.
Map<String, dynamic> _resposta() => {
      'summary': 'Loja com perfil e ajustes.',
      'name': 'Loja Ligada',
      'color': '#6A1B9A',
      'darkTheme': false,
      'screens': [
        {
          'name': 'main',
          'title': 'Loja',
          'components': [
            comp('cabecalho', 'linearV', bgImage: 'fundo_roxo', children: [comp('titulo', 'text', text: 'Loja')]),
            comp('btn_perfil', 'button', text: 'Meu perfil'),
            comp('produtos', 'list', itemLayout: 'item_produto'),
            comp('nomes', 'list'),
            comp('btn_opcoes', 'button', text: 'Opções'),
            comp('linear_painel', 'linearV', children: [comp('txt_painel', 'text', text: 'Filtros'), comp('fechar_painel', 'button', text: 'Fechar')]),
            comp('linear_menu', 'linearV', children: [comp('chave_turbo', 'toggle', text: 'Turbo')]),
          ],
          'onOpen': [],
          'vars': [
            {'kind': 'bottomSheet', 'name': 'painel', 'extra': 'linear_painel'},
            {'kind': 'floatingMenu', 'name': 'menu', 'extra': 'linear_menu|apps'},
            {'kind': 'number', 'name': 'total', 'extra': ''},
          ],
          'onOpenBlocks': [
            {'op': 'floatingMenuShow', 'args': ['menu']},
            {'op': 'setCornerRadiusView', 'args': ['btn_perfil', '24', '#6A1B9A']},
            {'op': 'setVarInt', 'args': ['total', '=dobrar(21)']},
          ],
          'logic': [
            {'target': 'btn_opcoes', 'event': 'click', 'blocks': [{'op': 'bottomSheetShow', 'args': ['painel']}]},
            {'target': 'fechar_painel', 'event': 'click', 'blocks': [{'op': 'bottomSheetDismiss', 'args': ['painel']}]},
          ],
        },
        {'name': 'perfil', 'title': 'Meu perfil', 'components': [comp('nome', 'text', text: 'Ana')], 'onOpen': []},
        {'name': 'ajustes', 'title': 'Ajustes', 'components': [comp('tema', 'toggle', text: 'Escuro')], 'onOpen': []},
      ],
      'customViews': [
        {'name': 'item_produto', 'components': [comp('nome_produto', 'text', text: 'Tênis'), comp('preco', 'text', text: 'R\$ 99')]},
      ],
      'images': [],
      'newBlocks': [
        {'name': 'dobrar', 'spec': 'dobro de %d', 'type': 'd', 'java': '({0} * 2)'},
      ],
      'resFiles': [
        {
          'path': 'drawable/fundo_roxo.xml',
          'content': '<shape xmlns:android="http://schemas.android.com/apk/res/android"><gradient android:startColor="#6A1B9A" '
              'android:endColor="#AB47BC" android:angle="45"/><corners android:radius="16dp"/></shape>',
        },
      ],
    };

void main() {
  test('IA: telas ligadas, listas com dados, painéis, degradê e bloco novo', () {
    final notes = <String>[];
    final p = AiService.projectFrom(_resposta(), notes: notes);
    final main = p.screen('main')!;
    // "Meu perfil" já existia sem ação: passa a abrir a tela perfil; "ajustes" ganha um botão
    final perfil = main.find('btn_perfil')!.events[EventType.click]!;
    expect(perfil.map((a) => a.block!.op), ['intentSetScreen', 'startActivity']);
    expect(perfil.first.block!.params[1], 'perfil');
    final aj = main.all.firstWhere((c) => c.id == 'btn_ajustes');
    expect(aj.events[EventType.click]!.first.block!.params[1], 'ajustes');
    expect(main.vars.any((v) => v.kind == VarKind.intent && v.name == 'intent'), isTrue);
    // telas sem botão ganham "Voltar"
    expect(p.screen('perfil')!.find('voltar'), isNotNull);
    // lista com Custom View: dados + ao montar cada item
    expect(main.vars.any((v) => v.name == 'dados_produtos' && v.kind == VarKind.listMap), isTrue);
    expect(main.onOpen.any((a) => a.block?.op == 'listSetCustomViewData'), isTrue);
    expect(main.find('produtos')!.events[EventType.bindItem]!.length, 2);
    expect(main.find('nomes')!.items, contains('Item 1'));
    // degradê e bloco novo
    expect(p.resFiles['drawable/fundo_roxo.xml'], contains('gradient'));
    expect(main.find('cabecalho')!.bgImage, 'fundo_roxo');
    expect(p.customBlocks.map((c) => c.name), ['dobrar']);
    expect(CodeGen.problems(p), isEmpty, reason: '$notes');
    final files = CodeGen.generate(p);
    final java = files.entries.firstWhere((e) => e.key.endsWith('MainActivity.java')).value as String;
    expect(java, contains('painel.setContentView(linear_painel);'));
    expect(java, contains('new FloatingMenu(this, linear_menu, true)'));
    File('/tmp/gai_main.java').writeAsStringSync(java);
    expect(java, contains('(21 * 2)'));
    final out = Platform.environment['GEN_OUT'];
    if (out != null) {
      for (final e in files.entries) {
        final f = File('$out/${e.key}')..createSync(recursive: true);
        final v = e.value;
        if (v is String) f.writeAsStringSync(v); else f.writeAsBytesSync(v as List<int>);
      }
    }
  });

  test('material sugerido: a referência espera a confirmação e sai se for recusado', () {
    final r = _resposta();
    ((r['screens'] as List).first['components'] as List).add(comp('icone_carrinho', 'image', text: 'carrinho'));
    final p = AiService.projectFrom(r, keep: {'carrinho'});
    expect(p.screen('main')!.find('icone_carrinho')!.text, 'carrinho');
    final notes = AiAppBuilder.dropMissingRefs(p, only: {'carrinho'});
    expect(p.screen('main')!.find('icone_carrinho')!.text, '');
    expect(notes.single, contains('carrinho'));
    expect(CodeGen.problems(p), isEmpty);
  });
}
