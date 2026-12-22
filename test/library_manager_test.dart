import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:criador_apps_ia/services/storage.dart';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/screens/library_manager_page.dart';
import 'package:criador_apps_ia/widgets/phone_preview.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:criador_apps_ia/widgets/action_list.dart' show askCollectionName;

import 'palette_pro_test.dart' show paletteProject;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('libm');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Storage.instance.init();
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  test('Gerenciador de bibliotecas: ids do AdMob e chave do Maps vão para o manifesto e o layout', () {
    final p = paletteProject()
      ..admobOn = true
      ..admobAppId = 'ca-app-pub-1111~2222'
      ..admobBanner = 'ca-app-pub-1111/3333'
      ..mapsOn = true
      ..mapsApiKey = 'AIzaMapa';
    final f = CodeGen.generate(p);
    expect('${f['AndroidManifest.xml']}', contains('android:value="ca-app-pub-1111~2222"'));
    expect('${f['AndroidManifest.xml']}', contains('android:value="AIzaMapa"'));
    expect('${f['res/layout/main.xml']}', contains('app:adUnitId="ca-app-pub-1111/3333"'));
    // sem ids: os de teste do Google
    final t = CodeGen.generate(paletteProject());
    expect('${t['AndroidManifest.xml']}', contains(CodeGen.testAdmobAppId));
    expect('${t['res/layout/main.xml']}', contains(CodeGen.testAdmobBanner));
  });

  test('AdMob, Google Maps e App ID do Firebase vão e voltam no .swb (Library Manager do Pro)', () {
    final p = paletteProject()
      ..admobOn = true
      ..admobAppId = 'ca-app-pub-1~2'
      ..admobBanner = 'ca-app-pub-1/3'
      ..admobInterstitial = 'ca-app-pub-1/4'
      ..admobRewarded = 'ca-app-pub-1/5'
      ..mapsOn = true
      ..mapsApiKey = 'AIzaX'
      ..firebaseUrl = 'teste-default-rtdb.firebaseio.com'
      ..firebaseAppId = '1:2:android:3'
      ..firebaseApiKey = 'AIzaF';
    final back = SketchwareImport.convert(SketchwareImport.fromSwb(SketchwareExport.export(p).swb, 'x.swb')).project;
    expect(back.admobOn, isTrue);
    expect(back.admobAppId, 'ca-app-pub-1~2');
    expect(back.admobBanner, 'ca-app-pub-1/3');
    expect(back.admobInterstitial, 'ca-app-pub-1/4');
    expect(back.admobRewarded, 'ca-app-pub-1/5');
    expect(back.mapsOn, isTrue);
    expect(back.mapsApiKey, 'AIzaX');
    expect(back.firebaseAppId, '1:2:android:3');
    // e no JSON do Criador
    final j = AppProject.fromJson(p.toJson());
    expect([j.admobOn, j.admobAppId, j.mapsOn, j.mapsApiKey, j.firebaseAppId], [true, 'ca-app-pub-1~2', true, 'AIzaX', '1:2:android:3']);
  });

  test('Firebase desligado: dados guardados, mas o app não usa', () {
    final p = AppProject(id: 'f', name: 'F', packageName: 'com.t.f')
      ..firebaseUrl = 'x-default-rtdb.firebaseio.com'
      ..firebaseOff = true;
    expect(p.firebaseOn, isFalse);
    expect(AppProject.fromJson(p.toJson()).firebaseOff, isTrue);
    expect(AppProject.fromJson(p.toJson()).firebaseUrl, 'x-default-rtdb.firebaseio.com');
  });

  testWidgets('página do Gerenciador de bibliotecas: itens do Pro, ON/OFF e salvar o AdMob', (t) async {
    t.view.physicalSize = const Size(1080, 2200);
    t.view.devicePixelRatio = 2.5;
    addTearDown(t.view.reset);
    final p = AppProject(id: 'l', name: 'L', packageName: 'com.t.l');
    await t.pumpWidget(MaterialApp(home: LibraryManagerPage(project: p)));
    for (final k in ['libCompat', 'libMaterial3', 'libFirebase', 'libAdmob', 'libMaps', 'libLocal', 'libNative', 'libProguard']) {
      expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
    }
    expect(find.text('OFF'), findsNWidgets(6));
    await t.tap(find.byKey(const ValueKey('libAdmob')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('libSwitch')));
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('adAppId')), 'ca-app-pub-9~9');
    await t.tap(find.byKey(const ValueKey('libSave')));
    await t.pumpAndSettle();
    expect(p.admobOn, isTrue);
    expect(p.admobAppId, 'ca-app-pub-9~9');
    expect(find.text('ON'), findsOneWidget);
  });

  testWidgets('salvar bloco na coleção: explica e não aceita nome repetido (como o Pro)', (t) async {
    await t.runAsync(() => Storage.instance.addToCollection('meu bloco', []));
    String? got = 'nada';
    await t.pumpWidget(MaterialApp(home: Builder(builder: (ctx) => TextButton(
      onPressed: () async => got = await askCollectionName(ctx),
      child: const Text('abrir'),
    ))));
    await t.tap(find.text('abrir'));
    await t.pumpAndSettle();
    expect(find.textContaining('todos os projetos'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('collectionName')), 'Meu Bloco');
    await t.pump();
    expect(find.text('Este nome já está em uso'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('collectionSave'))).onPressed, isNull);
    await t.enterText(find.byKey(const ValueKey('collectionName')), 'outro');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('collectionSave')));
    await t.pumpAndSettle();
    expect(got, 'outro');
  });

  testWidgets('CircleImageView: seleção do tamanho do círculo, não uma faixa da largura toda', (t) async {
    final p = AppProject(id: 'c', name: 'C', packageName: 'com.t.c');
    p.screens.first.components
      ..clear()
      ..add(AppComponent(id: 'foto', type: CompType.circleImage));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 360, height: 640,
        child: PhonePreview(project: p, screen: p.screens.first, selected: 'foto', onTap: (_) {}, frame: false)))));
    await t.pump();
    final g = find.ancestor(of: find.byType(ClipOval), matching: find.byType(GestureDetector)).first;
    expect(t.getSize(g).width, lessThan(120), reason: 'tamanho: ${t.getSize(g)}');
  });

  testWidgets('RadioButton sai de dentro de um Linear arrastando (como no Pro)', (t) async {
    final p = AppProject(id: 'r', name: 'R', packageName: 'com.t.r');
    final radio = AppComponent(id: 'radio1', type: CompType.radio, text: 'RadioButton');
    final top = p.screens.first.components
      ..clear()
      ..add(AppComponent(id: 'titulo', type: CompType.text, text: 'Título'))
      ..add(AppComponent(id: 'linear1', type: CompType.linearV, padding: 8, children: [radio]));
    List<AppComponent>? movedTo;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 360, height: 640,
        child: PhonePreview(project: p, screen: p.screens.first, onTap: (_) {}, frame: false,
            onMove: (c, into, at) => movedTo = into)))));
    await t.pump();
    final g = await t.startGesture(t.getCenter(find.text('RadioButton')));
    await t.pump(const Duration(milliseconds: 300));
    await g.moveBy(const Offset(0, 10));
    await t.pump();
    final to = t.getTopLeft(find.text('Título')) + const Offset(5, 2);
    await g.moveTo(to);
    await t.pump();
    await g.moveTo(to + const Offset(0, 1));
    await t.pump();
    await g.up();
    await t.pump();
    expect(identical(movedTo, top), isTrue, reason: 'o RadioButton foi para a tela, fora do Linear');
  });

  test('RadioGroup horizontal (padrão do Pro): XML, prévia em linha e ida e volta no .swb', () {
    final p = AppProject(id: 'g', name: 'G', packageName: 'com.t.g');
    final g = AppComponent(id: 'grupo', type: CompType.radioGroup, width: 'match', children: [
      AppComponent(id: 'r1', type: CompType.radio, text: 'A'),
      AppComponent(id: 'r2', type: CompType.radio, text: 'B'),
    ])..customAttrs['android:orientation'] = 'horizontal';
    p.screens.first.components
      ..clear()
      ..add(g);
    expect(g.rowLayout, isTrue);
    final xml = CodeGen.layoutBody(p, p.screens.first);
    expect(xml, contains('<RadioGroup'));
    expect(RegExp('android:orientation="horizontal"').allMatches(xml).length, 1, reason: xml);
    final back = SketchwareImport.convert(SketchwareImport.fromSwb(SketchwareExport.export(p).swb, 'x.swb')).project;
    final g2 = back.screens.first.all.firstWhere((c) => c.type == CompType.radioGroup);
    expect(g2.rowLayout, isTrue);
    expect(g2.children.map((c) => c.id), ['r1', 'r2']);
    // vazio também volta (antes um RadioGroup sem RadioButton sumia ao restaurar)
    g.children.clear();
    final back2 = SketchwareImport.convert(SketchwareImport.fromSwb(SketchwareExport.export(p).swb, 'x.swb')).project;
    expect(back2.screens.first.all.where((c) => c.type == CompType.radioGroup), hasLength(1));
  });

  testWidgets('centralizar: gravity do Linear e layout_gravity do filho mexem na prévia', (t) async {
    final p = AppProject(id: 'g', name: 'G', packageName: 'com.t.g', freeLayout: true);
    final img = AppComponent(id: 'imagem1', type: CompType.image);
    final lin = AppComponent(id: 'linear1', type: CompType.linearV, height: -1, align: 'center', children: [img]);
    p.screens.first.components
      ..clear()
      ..add(lin);
    Future<Rect> place() async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 360, height: 640,
          child: PhonePreview(key: UniqueKey(), project: p, screen: p.screens.first, onTap: (_) {}, frame: false)))));
      await t.pump();
      final g = find.ancestor(of: find.byIcon(Icons.image_outlined).first, matching: find.byType(GestureDetector)).first;
      return t.getRect(g);
    }

    var r = await place();
    final area = t.getRect(find.byType(PhonePreview));
    expect((r.center.dx - area.center.dx).abs(), lessThan(30), reason: 'meio na horizontal: $r em $area');
    expect(r.top, greaterThan(150), reason: 'desceu para o meio: $r');
    lin.align = 'start';
    img.layoutGravity = 'end';
    r = await place();
    expect(r.right, greaterThan(300), reason: 'layout_gravity end: $r');
    expect(r.top, lessThan(150));
  });
}
