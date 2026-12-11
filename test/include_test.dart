import 'dart:io';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/xml_layout.dart';
import 'package:flutter_test/flutter_test.dart';

/// Projeto com uma Custom View "cartao" incluída duas vezes na tela principal.
AppProject includeApp() {
  final cartao = AppScreen(name: 'cartao', components: [
    AppComponent(id: 'linear1', type: CompType.linearV, children: [
      AppComponent(id: 'titulo', type: CompType.text, text: 'Título'),
      AppComponent(id: 'botao', type: CompType.button, text: 'Abrir'),
      AppComponent(id: 'marcar', type: CompType.checkbox, text: 'Favorito'),
    ]),
  ]);
  final card1 = AppComponent(id: 'card1', type: CompType.include, itemLayout: 'cartao');
  final card2 = AppComponent(id: 'card2', type: CompType.include, itemLayout: 'cartao');
  final p = AppProject(
    id: 'inc',
    name: 'Include',
    packageName: 'com.teste.include',
    customViews: [cartao],
    screens: [
      AppScreen(name: 'main', title: 'Include', components: [card1, card2]),
    ],
  );
  final main = p.screens.first;
  // cada cópia tem os seus widgets e eventos
  final b1 = main.all.firstWhere((c) => c.id == 'card1_botao');
  b1.events[EventType.click] = [
    AppAction.ofBlock(Block(op: 'setText', params: ['card1_titulo', 'clicou no 1'])),
  ];
  final m2 = main.all.firstWhere((c) => c.id == 'card2_marcar');
  m2.events[EventType.change] = [
    AppAction.ofBlock(Block(op: 'doToast', params: ['marcou o 2'])),
  ];
  return p;
}

void main() {
  test('include: widgets de cada cópia aparecem com id próprio e guardam os eventos no include', () {
    final p = includeApp();
    final ids = p.screens.first.all.map((c) => c.id).toList();
    expect(ids, containsAll(['card1', 'card1_linear1', 'card1_titulo', 'card1_botao', 'card2_titulo', 'card2_marcar']));
    final card1 = p.screens.first.components.first;
    expect(card1.includeEvents['botao']![EventType.click], hasLength(1));
    // salvar e abrir de novo mantém os eventos de dentro
    final back = AppProject.fromJson(p.toJson());
    final b = back.screens.first.all.firstWhere((c) => c.id == 'card1_botao');
    expect(b.events[EventType.click], hasLength(1));
    expect(back.screens.first.all.firstWhere((c) => c.id == 'card2_botao').events[EventType.click] ?? const [], isEmpty);
    // os widgets das cópias não são salvos como componentes da tela
    expect(back.screens.first.components.map((c) => c.id), ['card1', 'card2']);
  });

  test('include: XML com <include> e Java procurando dentro de cada cópia', () {
    final p = includeApp();
    expect(CodeGen.problems(p), isEmpty);
    final files = CodeGen.generate(p);
    final xml = files['res/layout/main.xml'] as String;
    expect(xml, contains('<include'));
    expect(xml, contains('layout="@layout/cartao"'));
    expect(xml, contains('android:id="@+id/card1"'));
    expect(xml, isNot(contains('android:text=')), reason: 'o include não repete os widgets');
    expect(files['res/layout/cartao.xml'] as String, contains('@+id/titulo'));
    final java = files['src/com/teste/include/MainActivity.java'] as String;
    expect(java, contains('card1_titulo = (TextView) findViewById(R.id.card1).findViewById(R.id.titulo);'));
    expect(java, contains('card2_titulo = (TextView) findViewById(R.id.card2).findViewById(R.id.titulo);'));
    expect(java, contains('card1_botao.setOnClickListener'));
    expect(java, contains('card1_titulo.setText'));
    expect(java, contains('card2_marcar.setOnCheckedChangeListener'));
    final out = Platform.environment['GEN_OUT'];
    if (out != null) {
      for (final e in files.entries) {
        final f = File('$out/${p.packageName}/${e.key}')..createSync(recursive: true);
        final v = e.value;
        if (v is String) {
          f.writeAsStringSync(v);
        } else {
          f.writeAsBytesSync(v as List<int>);
        }
      }
    }
  });

  test('include: id repetido e Custom View que não existe viram aviso', () {
    final p = includeApp();
    p.screens.first.components.add(AppComponent(id: 'card1_titulo', type: CompType.text));
    p.screens.first.components.add(AppComponent(id: 'card3', type: CompType.include, itemLayout: 'nao_existe'));
    final w = CodeGen.problems(p).join('\n');
    expect(w, contains('card1_titulo'));
    expect(w, contains('card3'));
  });

  test('include: editor XML lê e escreve <include layout=...>', () {
    final p = includeApp();
    final s = p.screens.first;
    final xml = CodeGen.layout(p, s);
    final back = XmlLayout(p, s).parse(xml).components;
    final inc = back.firstWhere((c) => c.id == 'card1');
    expect(inc.type, CompType.include);
    expect(inc.itemLayout, 'cartao');
  });
}
