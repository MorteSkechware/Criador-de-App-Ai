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
    expect(find.text('Solte aqui para apagar'), findsOneWidget);
    await g.moveTo(t.getCenter(find.text('Solte aqui para apagar')));
    await t.pump();
    await g.moveBy(const Offset(1, 1));
    await t.pump();
    await g.up();
    await t.pumpAndSettle();
    expect(acts.map(_txt), ['AAA']);
    expect(find.text('Solte aqui para apagar'), findsNothing);
  });

  testWidgets('segurar sem mexer abre o menu da peça e não move nada', (t) async {
    await open(t);
    final g = await t.startGesture(t.getCenter(find.textContaining('BBB').first));
    await t.pump(const Duration(milliseconds: 400));
    await g.up();
    await t.pumpAndSettle();
    expect(find.text('Duplicar'), findsOneWidget);
    expect(acts.map(_txt), ['AAA', 'BBB', 'CCC']);
    expect(s.looseBlocks['Ao tocar em botao1'] ?? const [], isEmpty);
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
}
