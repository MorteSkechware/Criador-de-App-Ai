import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/models/templates.dart';
import 'package:criador_apps_ia/screens/screen_editor.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/storage.dart';
import 'package:criador_apps_ia/widgets/blocks_ui.dart';

AppAction _toast(String t) => AppAction.ofBlock(Block(op: 'doToast', params: [t]));
String _txt(AppAction a) => '${a.block!.params.first}';

/// Área de blocos livre, como no Sketchware Pro: arrastar peças colocadas, soltar em qualquer lugar, lixeira.
void main() {
  late Directory tmp;
  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('canvas');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Storage.instance.init();
    await AiService.instance.load();
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  late AppProject p;
  late AppScreen s;
  late List<AppAction> acts;

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    p = appTemplates.first.build('Canvas');
    s = p.screens.first..looseBlocks.clear();
    acts = [_toast('AAA'), _toast('BBB'), _toast('CCC')];
    await t.pumpWidget(MaterialApp(
      home: EventBlocksPage(project: p, screen: s, title: 'Ao tocar em botao1', actions: acts, onChanged: () {}),
    ));
    await t.pumpAndSettle();
    // a paleta abre à direita; fecha para testar só a área de blocos
    await t.tap(find.byKey(const ValueKey('paletteFab')));
    await t.pumpAndSettle();
  }

  /// Segura a peça e arrasta até [to] (como o dedo no celular).
  Future<void> drag(WidgetTester t, Finder piece, Offset to) async {
    final g = await t.startGesture(t.getCenter(piece));
    await t.pump(const Duration(milliseconds: 400));
    await g.moveBy(const Offset(0, 30));
    await t.pump();
    await g.moveTo(to);
    await t.pump();
    await g.moveTo(to + const Offset(1, 1));
    await t.pump();
    await g.up();
    await t.pumpAndSettle();
  }

  testWidgets('arrastar uma peça para o vazio: ela e as de baixo ficam soltas e saem do código', (t) async {
    await open(t);
    await drag(t, find.textContaining('BBB').first, const Offset(60, 700));
    expect(acts.map(_txt), ['AAA']);
    final loose = s.looseBlocks['Ao tocar em botao1']!;
    expect(loose, hasLength(1));
    expect(loose.first.actions.map(_txt), ['BBB', 'CCC']);
    final java = CodeGen.actionsJava(p, s, acts);
    expect(java, contains('AAA'));
    expect(java, isNot(contains('BBB')));
    // continua salvo no projeto
    final back = AppScreen.fromJson(s.toJson());
    expect(back.looseBlocks['Ao tocar em botao1']!.first.actions.map(_txt), ['BBB', 'CCC']);
  });

  testWidgets('arrastar a pilha solta de volta para baixo do evento encaixa de novo', (t) async {
    await open(t);
    final where = t.getTopLeft(find.textContaining('BBB').first);
    await drag(t, find.textContaining('BBB').first, const Offset(60, 700));
    expect(acts, hasLength(1));
    // solta perto de onde a peça estava (logo abaixo da AAA): encaixa por proximidade
    await drag(t, find.textContaining('BBB').first, where + const Offset(20, 10));
    expect(acts.map(_txt), ['AAA', 'BBB', 'CCC']);
    expect(s.looseBlocks['Ao tocar em botao1'] ?? const [], isEmpty);
  });

  testWidgets('arrastar para a lixeira apaga a peça e as de baixo', (t) async {
    await open(t);
    final g = await t.startGesture(t.getCenter(find.textContaining('BBB').first));
    await t.pump(const Duration(milliseconds: 400));
    await g.moveBy(const Offset(0, 30));
    await t.pump();
    expect(find.byKey(const ValueKey('topMenu:delete')), findsOneWidget);
    await g.moveTo(t.getCenter(find.byKey(const ValueKey('topMenu:delete'))));
    await t.pump();
    await g.moveBy(const Offset(1, 1));
    await t.pump();
    await g.up();
    await t.pumpAndSettle();
    expect(acts.map(_txt), ['AAA']);
    expect(find.byKey(const ValueKey('topMenu:delete')), findsNothing);
  });

  testWidgets('segurar sem mexer não move nada (sem menu, como no Sketchware Pro)', (t) async {
    await open(t);
    final g = await t.startGesture(t.getCenter(find.textContaining('BBB').first));
    await t.pump(const Duration(milliseconds: 400));
    await g.up();
    await t.pumpAndSettle();
    expect(find.text('Duplicar'), findsNothing);
    expect(acts.map(_txt), ['AAA', 'BBB', 'CCC']);
    expect(s.looseBlocks['Ao tocar em botao1'] ?? const [], isEmpty);
  });

  testWidgets('menu de cima: duplicar deixa uma cópia solta', (t) async {
    await open(t);
    final g = await t.startGesture(t.getCenter(find.textContaining('CCC').first));
    await t.pump(const Duration(milliseconds: 400));
    await g.moveBy(const Offset(0, 30));
    await t.pump();
    await g.moveTo(t.getCenter(find.byKey(const ValueKey('topMenu:copy'))));
    await t.pump();
    await g.moveBy(const Offset(1, 1));
    await t.pump();
    await g.up();
    await t.pumpAndSettle();
    expect(acts.map(_txt), ['AAA', 'BBB', 'CCC']);
    expect(s.looseBlocks['Ao tocar em botao1'], hasLength(1));
  });

  testWidgets('desfazer volta a pilha solta para o lugar', (t) async {
    await open(t);
    await drag(t, find.textContaining('CCC').first, const Offset(60, 700));
    expect(acts.map(_txt), ['AAA', 'BBB']);
    await t.tap(find.byTooltip('Desfazer'));
    await t.pumpAndSettle();
    expect(acts.map(_txt), ['AAA', 'BBB', 'CCC']);
    expect(s.looseBlocks['Ao tocar em botao1'] ?? const [], isEmpty);
  });

  group('campos das peças direto na área (como no Sketchware)', () {
    Future<void> openWith(WidgetTester t, List<AppAction> list, {double width = 1080}) async {
      t.view.physicalSize = Size(width, 2400);
      t.view.devicePixelRatio = 2.75;
      addTearDown(t.view.reset);
      p = appTemplates.first.build('Campos');
      s = p.screens.first..looseBlocks.clear();
      acts = list;
      await t.pumpWidget(MaterialApp(
        home: EventBlocksPage(project: p, screen: s, title: 'Ao tocar em botao1', actions: acts, onChanged: () {}),
      ));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('paletteFab')));
      await t.pumpAndSettle();
    }

    testWidgets('tocar no campo branco abre um diálogo pequeno para digitar (sem abrir outra tela)', (t) async {
      await openWith(t, [_toast('AAA')]);
      await t.tap(find.text('AAA'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Bloco'), findsNothing); // não abriu a tela cheia
      await t.enterText(find.byKey(const ValueKey('slotField')), 'Olá');
      await t.tap(find.text('Salvar'));
      await t.pumpAndSettle();
      expect(_txt(acts.first), 'Olá');
      expect(CodeGen.actionsJava(p, s, acts), contains('"Olá"'));
    });

    testWidgets('campo de número só aceita número', (t) async {
      await openWith(t, [AppAction.ofBlock(Block(op: 'setVarInt', params: ['', '5']))]);
      await t.tap(find.text('5'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('slotField')), 'abc');
      await t.tap(find.text('Salvar'));
      await t.pumpAndSettle();
      expect(find.textContaining('Só número'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('slotField')), '42');
      await t.tap(find.text('Salvar'));
      await t.pumpAndSettle();
      expect(acts.first.block!.params[1], '42');
    });

    testWidgets('a setinha abre a lista de escolha (spinner) e escolher muda o campo', (t) async {
      final ids = [for (final c in appTemplates.first.build('x').screens.first.all) if (c.type.name.toLowerCase().contains('text') || c.type.name.toLowerCase().contains('button')) c.id];
      await openWith(t, [AppAction.ofBlock(Block(op: 'setText', params: ['', 'oi']))]);
      await t.tap(find.byKey(const ValueKey('slot:setText:0')));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      final tiles = find.descendant(of: find.byType(AlertDialog), matching: find.byType(ListTile));
      expect(tiles, findsWidgets, reason: 'componentes com texto: $ids');
      final first = (t.widget<ListTile>(tiles.first).title as Text).data!;
      await t.tap(tiles.first);
      await t.pumpAndSettle();
      expect(acts.first.block!.params[0], first);
    });

    testWidgets('arrastar uma peça de valor de um campo para outro do mesmo formato e depois para a lixeira', (t) async {
      final join = Block(op: 'stringJoin', params: ['a', 'b']);
      await openWith(t, [AppAction.ofBlock(Block(op: 'doToast', params: [join])), _toast('BBB')]);
      // segura a peça encaixada e solta no campo de texto da outra peça
      await drag(t, find.text('juntar').first, t.getCenter(find.text('BBB')));
      expect(acts[0].block!.params[0], '');
      expect(acts[1].block!.params[0], isA<Block>());
      expect(CodeGen.actionsJava(p, s, acts), contains('("a" + "b")'));
      // agora tira e joga na lixeira
      final g = await t.startGesture(t.getCenter(find.text('juntar').first));
      await t.pump(const Duration(milliseconds: 400));
      await g.moveBy(const Offset(0, 30));
      await t.pump();
      expect(find.byKey(const ValueKey('topMenu:delete')), findsOneWidget);
      await g.moveTo(t.getCenter(find.byKey(const ValueKey('topMenu:delete'))));
      await t.pump();
      await g.moveBy(const Offset(1, 1));
      await t.pump();
      await g.up();
      await t.pumpAndSettle();
      expect(acts[1].block!.params[0], '');
      expect(find.byKey(const ValueKey('topMenu:delete')), findsNothing);
      // desfazer devolve a peça
      await t.tap(find.byTooltip('Desfazer'));
      await t.pumpAndSettle();
      expect(acts[1].block!.params[0], isA<Block>());
    });

    testWidgets('peça de formato diferente não encaixa (número redondo não entra no campo de texto)', (t) async {
      final sum = Block(op: '+', params: ['1', '2']);
      await openWith(t, [
        AppAction.ofBlock(Block(op: 'setVarInt', params: ['', sum])),
        _toast('BBB'),
      ]);
      await drag(t, find.text('+').first, t.getCenter(find.text('BBB')));
      expect(acts[1].block!.params[0], 'BBB');
      expect(acts[0].block!.params[1], isA<Block>());
    });

    testWidgets('paleta à direita mostra as peças de valor e arrastar uma até o campo encaixa', (t) async {
      // tela larga: a pilha e a paleta lado a lado sem cobrir o campo
      await openWith(t, [_toast('AAA')], width: 1800);
      await t.tap(find.byKey(const ValueKey('paletteFab')));
      await t.pumpAndSettle();
      expect(find.byType(BlockPalette), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('cat:Operadores')));
      await t.pumpAndSettle();
      final from = find.descendant(of: find.byType(BlockPalette), matching: find.text('juntar'));
      await t.scrollUntilVisible(from, 120,
          scrollable: find.descendant(of: find.descendant(of: find.byType(BlockPalette), matching: find.byType(ListView)).first, matching: find.byType(Scrollable)).first);
      await t.pumpAndSettle();
      final g = await t.startGesture(t.getCenter(from.first));
      await t.pump(const Duration(milliseconds: 300));
      final to = t.getCenter(find.text('AAA'));
      await g.moveTo(to + const Offset(0, 4));
      await t.pump();
      await g.moveTo(to);
      await t.pump();
      await g.up();
      await t.pumpAndSettle();
      expect(acts, hasLength(1));
      expect((acts.first.block!.params[0] as Block).op, 'stringJoin');
      // tocar numa peça de valor da paleta não a joga solta na pilha
      await t.tap(find.descendant(of: find.byType(BlockPalette), matching: find.text('juntar')).first);
      await t.pumpAndSettle();
      expect(acts, hasLength(1));
      expect(find.textContaining('Segure e arraste esta peça'), findsOneWidget);
    });

    test('formato do campo decide quais peças encaixam', () {
      Block r(String op) => Block.of(findBlockDef(op)!);
      expect(slotAccepts('s', r('stringJoin')), isTrue);
      expect(slotAccepts('d', r('stringJoin')), isFalse);
      expect(slotAccepts('d', r('+')), isTrue);
      expect(slotAccepts('s', r('+')), isFalse);
      expect(slotAccepts('b', Block.variable('ok', 'b')), isTrue);
      expect(slotAccepts('s', Block.variable('ok', 'b')), isFalse);
      expect(slotAccepts('m.textview', r('getText')), isFalse);
      expect(slotAccepts('s.inputOnly', r('getText')), isFalse);
      expect(slotAccepts('s', r('doToast')), isFalse);
    });
  });
}
