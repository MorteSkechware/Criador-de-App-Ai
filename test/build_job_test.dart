import 'dart:async';
import 'dart:io';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/screens/app_ideas_page.dart';
import 'package:criador_apps_ia/screens/build_screen.dart';
import 'package:criador_apps_ia/services/apk_builder.dart';
import 'package:criador_apps_ia/services/build_job.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

AppProject _app(String id, {String name = 'Meu App'}) => AppProject(id: id, name: name, packageName: 'com.teste.$id', screens: [
      AppScreen(name: 'main', title: name, components: [
        AppComponent(id: 'button1', type: CompType.button, text: 'OK', color: 0xFFFFFFFF),
      ]),
    ]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Future<File> Function(AppProject, Map<String, Object>, bool) original;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('build_job');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (c) async => dir.path,
    );
    await Storage.instance.init();
    original = BuildJob.compile;
  });
  tearDown(() {
    BuildJob.compile = original;
    dir.deleteSync(recursive: true);
  });

  Future<void> openPage(WidgetTester t, AppProject p, {bool autoStart = false}) async {
    await t.pumpWidget(MaterialApp(home: BuildScreen(key: UniqueKey(), project: p, autoStart: autoStart)));
    await t.pump();
  }

  Future<void> leave(WidgetTester t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold()));
    await t.pump();
  }

  testWidgets('sair da tela e voltar mostra a build rodando, e depois o resultado', (t) async {
    final done = Completer<File>();
    var builds = 0;
    BuildJob.compile = (_, _, _) {
      builds++;
      return done.future;
    };
    await openPage(t, _app('a'));
    await t.tap(find.text('Gerar APK'));
    await t.pump();
    expect(find.text('Gerando APK…'), findsOneWidget);
    await leave(t);

    // a lista relê o projeto do disco: volta com outra cópia do mesmo projeto
    await openPage(t, _app('a'), autoStart: true);
    await t.pump();
    expect(find.text('Gerando APK…'), findsOneWidget);
    expect(find.textContaining('já está sendo gerado'), findsOneWidget);
    expect(find.text('Falhou'), findsNothing);
    expect(builds, 1);
    await leave(t);

    // outro projeto no meio do caminho: avisa, sem "Falhou" nem IA
    await openPage(t, _app('b', name: 'Outro'));
    await t.tap(find.text('Gerar APK'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('"Meu App" ainda está sendo gerado'), findsOneWidget);
    expect(find.text('Falhou'), findsNothing);
    await leave(t);

    await t.runAsync(() async {
      done.complete(File('${dir.path}/a.apk')..writeAsBytesSync([1, 2, 3]));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    expect(BuildJob.running, isNull);
    expect(dir.listSync(recursive: true).any((f) => f.path.endsWith('a.json')), isFalse, reason: 'com a tela fechada não grava o projeto');

    // terminou com a tela fechada: o APK está lá; na visita seguinte começa do zero
    await openPage(t, _app('a'));
    expect(find.text('Instalar'), findsOneWidget);
    await leave(t);
    await openPage(t, _app('a'));
    expect(find.text('Instalar'), findsNothing);
    expect(find.text('Gerar APK'), findsOneWidget);
    await leave(t);
  });

  testWidgets('instalar sem permissão explica o que fazer', (t) async {
    const ch = MethodChannel('criadorapps/builder');
    var answer = 'permission';
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async => c.method == 'install' ? answer : null);
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, null));
    BuildJob.compile = (_, _, _) async => File('${dir.path}/c.apk')..writeAsBytesSync([1]);
    await openPage(t, _app('c'));
    await t.runAsync(() async {
      await t.tap(find.text('Gerar APK'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Instalar'));
    answer = 'ok';
    await t.tap(find.text('Instalar'));
    await t.pump();
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text(ApkBuilder.permissionMessage), findsNothing);
    answer = 'permission';
    await t.tap(find.text('Instalar'));
    await t.pump();
    // continua lá na volta da tela de permissão do Android
    await t.pump(const Duration(minutes: 1));
    expect(find.text(ApkBuilder.permissionMessage), findsOneWidget);
    answer = 'ok';
    await t.tap(find.text('Instalar'));
    await t.pumpAndSettle();
    expect(find.text(ApkBuilder.permissionMessage), findsNothing);
    await leave(t);
  });

  test('botão sem cor de fundo sai na cor do app, com letra legível', () {
    final p = _app('d')..color = 0xFF1976D2;
    final plain = AppComponent(id: 'button2', type: CompType.button, text: 'X');
    p.screens.first.components.add(plain);
    final f = CodeGen.generate(p);
    expect('${f['res/values/styles.xml']}', contains('<item name="android:colorButtonNormal">#FF1976D2</item>'));
    String button2() => '${CodeGen.generate(p)['res/layout/main.xml']}'.split('button2').last;
    expect(button2(), contains('android:textColor="#FFFFFFFF"'));
    plain.background = 0xFFEEEEEE; // com fundo escolhido, a letra fica como estava
    expect(button2(), isNot(contains('android:textColor')));
  });

  test('ícone padrão: borda da letra lisa e inicial com acento', () {
    final icon = img.decodePng(CodeGen.iconPng(0xFF1976D2, 'Sol'))!;
    expect((icon.width, icon.height), (192, 192));
    // tons entre a cor do app e o branco = borda suavizada (antes só havia as duas cores)
    expect({for (final px in icon) if (px.a == 255) px.r.toInt()}.length, greaterThan(20));
    Uint8List of(String n) => CodeGen.iconPng(0xFF1976D2, n);
    expect(of('Éden'), of('eden'));
    expect(of('Éden'), isNot(of('Ana')));
    expect(of(''), of('😀'));
  });

  testWidgets('Ideias de app: gerar fica à vista e a tela vai até a ideia', (t) async {
    t.view
      ..physicalSize = const Size(400, 800)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: AppIdeasPage()));
    await t.ensureVisible(find.byKey(const ValueKey('niche:financas')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('niche:financas')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('ideaNiche')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('ideaOffline')));
    await t.pumpAndSettle();
    final y = t.getTopLeft(find.byKey(const ValueKey('ideaName'))).dy;
    expect(y, inInclusiveRange(56, 400));
  });
}
