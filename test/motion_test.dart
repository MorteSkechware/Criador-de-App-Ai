import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/models/motion.dart';
import 'package:criador_apps_ia/screens/motion_studio_page.dart';
import 'package:criador_apps_ia/screens/motions_page.dart';
import 'package:criador_apps_ia/screens/screen_editor.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/cloud_build.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/motion_folder.dart';
import 'package:criador_apps_ia/services/motion_java.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:criador_apps_ia/services/storage.dart';
import 'package:criador_apps_ia/widgets/entry_effect_dialog.dart';
import 'package:criador_apps_ia/widgets/motion_view.dart';
import 'package:criador_apps_ia/widgets/phone_preview.dart';

const _png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

/// App com todos os modelos, uma imagem, um traço e todos os efeitos de entrada.
AppProject offlineProject() {
  final p = AppProject(id: 'm', name: 'Loja da Ana', packageName: 'com.teste.animado', color: 0xFF00796B);
  final s = p.screens.first;
  p.images['foto'] = _png;
  for (final t in Motion.templates.entries) {
    final n = p.addMotion(t.key, t.value(p.name, p.color));
    s.components.add(MotionFolder.component(p, s, n));
  }
  p.motions['letreiro']!.layers.addAll([
    MotionLayer(kind: MotionKind.image, name: 'Foto', image: 'foto', tint: 0xFFFF5722, w: 40, h: 40, y: 50)..applyMove('Quicar', 3000),
    MotionLayer(
      kind: MotionKind.draw,
      name: 'Traço',
      strokes: [
        MotionStroke([0, 0, 20, 10, 40, 0], color: 0xFF000000, width: 4),
      ],
    ),
  ]);
  s.components.add(AppComponent(id: 'titulo', type: CompType.text, text: 'Oi'));
  for (final e in EntryEffect.presets.entries) {
    final id = 'b${s.onOpen.length}';
    s.components.add(AppComponent(id: id, type: CompType.button, text: e.key));
    EntryAnimation.set(s, id, e.key, ms: e.value.ms, delay: 100, curve: e.value.curve, loop: e.value.loop);
  }
  s.find('b0')!.events[EventType.click] = [
    AppAction.ofBlock(Block(op: 'pararEfeito', params: ['b8'])),
    AppAction.ofBlock(Block(op: 'textoDegrade', params: ['titulo', '0xFF00796B', '0xFF004D40'])),
  ];
  return p;
}

/// O que a IA responde: só o nome do modelo e o título.
AppProject aiProject() => AiService.projectFrom({
  'name': 'Café',
  'color': '#795548',
  'screens': [
    {
      'name': 'main',
      'title': 'Café',
      'components': [
        {'id': 'capa', 'type': 'linearV', 'width': 'match', 'height': 160, 'bgImage': 'letreiro:Café da Bia'},
        {'id': 'entrar', 'type': 'button', 'text': 'Entrar'},
      ],
      'onOpen': [
        {
          'type': 'block',
          'block': {
            'op': 'animarEfeito',
            'p': ['entrar', 'De baixo', '600', '200', 'Desacelera', 'false'],
          },
        },
      ],
    },
  ],
});

AppProject swb(AppProject p) => SketchwareImport.convert(SketchwareImport.fromSwb(SketchwareExport.export(p).swb, 'x.swb')).project;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('motion');
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => tmp.path,
    );
    await Storage.instance.init();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('o projeto guarda as animações; JSON estranho não derruba', () {
    final p = offlineProject();
    final q = AppProject.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>);
    expect({for (final e in q.motions.entries) e.key: e.value.encode()}, {for (final e in p.motions.entries) e.key: e.value.encode()});
    final m = Motion.fromJson({
      'height': 'x',
      'duration': -1,
      'layers': [
        1,
        {
          'kind': 'nada',
          'keys': [
            {'t': 'a'},
          ],
          'corners': [1],
          'w': null,
        },
      ],
    });
    expect(m.height, 160);
    expect(m.duration, 300);
  });

  test('curvas e quadros', () {
    for (final c in MotionCurve.presets.values) {
      expect(c.transform(0), 0);
      expect(c.transform(1), 1);
      expect(MotionCurve.parse(c.java), c);
      expect(MotionCurve.parse(c.label), c);
    }
    expect(MotionCurve.parse('0.42,0,0.58,1')!.transform(0.5), closeTo(0.5, 0.01));
    final l = MotionLayer(kind: MotionKind.shape, name: 'a')..keys = [MotionKey(0, x: 0), MotionKey(1000, x: 100, curve: MotionCurve.linear)];
    expect(l.at(500).x, closeTo(50, 0.1));
    expect(l.at(5000).x, 100);
  });

  test('código: classes, fundo no onCreate e nada quando não há animação', () {
    final p = offlineProject();
    expect(CodeGen.problems(p), isEmpty);
    final java = CodeGen.generate(p);
    final main = java.entries.firstWhere((e) => e.key.endsWith('MainActivity.java')).value;
    expect(main, contains('animacao1.setBackground(new AnimLetreiro(animacao1.getContext()));'));
    expect(java.keys.where((k) => k.endsWith('AnimacaoDrawable.java')), hasLength(1));
    final plain = CodeGen.generate(AppProject(id: 'x', name: 'X', packageName: 'com.x.y'));
    expect(plain.keys.where((k) => k.contains('Anim')), isEmpty);
  });

  test('.swb: o Sketchware recebe Java comum e o Criador lê tudo de volta', () {
    final p = offlineProject();
    final q = swb(p);
    expect(q.motions.keys, unorderedEquals(p.motions.keys));
    for (final n in p.motions.keys) {
      expect(q.motions[n]!.encode(), p.motions[n]!.encode(), reason: n);
    }
    expect(q.javaFiles.keys.where((k) => k.startsWith('Anim')), isEmpty);
    expect(q.images['foto'], isNotNull);
    final a = p.screens.first, b = q.screens.first;
    for (final c in a.all) {
      expect(b.find(c.id)?.bgImage, c.bgImage, reason: c.id);
      expect(EntryAnimation.label(b, c.id), EntryAnimation.label(a, c.id), reason: c.id);
    }
    expect(b.onOpen.length, a.onOpen.length);
    expect(CodeGen.problems(q), isEmpty);
    // de novo, sem acumular nada
    expect(swb(q).screens.first.onOpen.length, a.onOpen.length);
  });

  test('pasta: guarda em .swb e traz para outro projeto com as imagens', () async {
    final p = offlineProject();
    p.fonts['letra'] = base64Encode(List.filled(64, 7));
    p.motions['letreiro']!.layers.firstWhere((l) => l.kind == MotionKind.text).font = 'projeto:letra';
    final f = await MotionFolder.save(p, 'letreiro', dir: '${tmp.path}/Animacoes');
    expect(await MotionFolder.list(dir: '${tmp.path}/Animacoes'), hasLength(1));
    final q = AppProject(id: 'q', name: 'Outro', packageName: 'com.outro.app')..images['foto'] = 'AAAA';
    expect(await MotionFolder.load(q, f), ['letreiro']);
    expect(q.images['foto'], 'AAAA');
    expect(q.images['foto_2'], isNotNull);
    expect(q.motions['letreiro']!.layers.firstWhere((l) => l.kind == MotionKind.image).image, 'foto_2');
    expect(q.fonts['letra'], p.fonts['letra']);
    // trazer outra vez não duplica
    expect(await MotionFolder.load(q, f), ['letreiro']);
    expect(q.motions, hasLength(1));
  });

  test('IA: "letreiro:Título" vira animação de verdade e o bloco de entrada passa na checagem', () {
    final p = aiProject();
    final s = p.screens.first;
    expect(p.motions, hasLength(1));
    expect(p.motions[s.find('capa')!.bgImage]!.layers.any((l) => l.text == 'Café da Bia'), isTrue);
    expect(EntryAnimation.label(s, 'entrar'), 'De baixo');
    expect(CodeGen.problems(p), isEmpty);
  });

  Future<void> pump(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(412 * 2, 860 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: w));
    await t.pump(const Duration(milliseconds: 400));
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('sem IA: cria do modelo, edita, desfaz, salva e põe na tela', (t) async {
    final p = AppProject(id: 'u', name: 'Loja', packageName: 'com.u.u');
    await pump(t, MotionsPage(project: p, screen: p.screens.first));
    await t.tap(find.byKey(const ValueKey('animNew')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('modelo_Letreiro')));
    await settle(t);
    expect(find.byType(MotionStudioPage), findsOneWidget);
    // arrasta a camada no palco
    await t.drag(find.byKey(const ValueKey('animStage')), const Offset(30, 0));
    await settle(t);
    await t.tap(find.byTooltip('Desfazer'));
    await settle(t);
    await t.tap(find.byTooltip('Refazer'));
    await settle(t);
    // texto
    await t.tap(find.byKey(const ValueKey('anim_Texto')));
    await settle(t);
    await t.enterText(find.byType(TextField).last, 'Minha loja');
    await t.tap(find.text('Salvar').last);
    await settle(t);
    // movimento e curva
    await t.tap(find.byKey(const ValueKey('animTab1')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('anim_Movimento')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('choice:Quicar')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('animPlay')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('animTab2')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('curva_Linear')));
    await settle(t);
    await t.drag(find.byKey(const ValueKey('curveEditor')), const Offset(20, -20));
    await settle(t);
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('animSave')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await settle(t);
    expect(p.motions.keys, ['letreiro']);
    expect(p.motions['letreiro']!.layers.any((l) => l.text == 'Minha loja'), isTrue);
    await t.runAsync(() async {
      await t.tap(find.byTooltip('Pôr na tela'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await settle(t);
    expect(p.screens.first.components.first.bgImage, 'letreiro');
    expect(CodeGen.problems(p), isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('editor: animação de entrada no painel, renomear leva o bloco', (t) async {
    final p = AppProject(id: 'e', name: 'Ed', packageName: 'com.e.e');
    final s = p.screens.first;
    s.components.add(AppComponent(id: 'ok', type: CompType.button, text: 'OK'));
    await pump(
      t,
      Scaffold(
        body: Builder(
          builder: (c) => TextButton(onPressed: () => pickEntryAnimation(c, s, s.components.last), child: const Text('abrir')),
        ),
      ),
    );
    await t.tap(find.text('abrir'));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('efeito_Quicar')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('entrada_salvar')));
    await settle(t);
    expect(EntryAnimation.label(s, 'ok'), 'Quicar');
    expect(s.onOpen.single.block!.params, ['ok', 'Quicar', '1000', '0', 'Quique', 'false']);
    expect(CodeGen.problems(p), isEmpty);
    // o editor abre com a animação na prévia
    p.addMotion('capa', Motion.templates['Letreiro']!('Ed', p.color));
    s.components.insert(0, MotionFolder.component(p, s, 'capa'));
    await pump(t, ScreenEditor(project: p, screen: s));
    await settle(t);
    expect(find.byType(MotionView), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('ícone pronto vira PNG do projeto', (t) async {
    await t.runAsync(() async {
      final b = await iconPng(motionIcons['estrela']!);
      expect(b.take(4), [137, 80, 78, 71]);
    });
  });

  testWidgets('prévia do celular toca a animação', (t) async {
    final p = offlineProject();
    await pump(
      t,
      Scaffold(
        body: PhonePreview(project: p, screen: p.screens.first),
      ),
    );
    expect(find.byType(MotionView), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('fotos do estúdio', (t) async {
    final out = Platform.environment['SHOTS'];
    if (out == null) return;
    await t.runAsync(() async {
      final dir = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
      for (final (f, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
        await (FontLoader(f)..addFont(File('$dir/$file').readAsBytes().then((b) => ByteData.sublistView(b)))).load();
      }
    });
    final p = offlineProject();
    p.motions['letreiro']!.layers.firstWhere((l) => l.kind == MotionKind.image).image = 'estrela';
    await t.runAsync(() async => p.images['estrela'] = base64Encode(await iconPng(motionIcons['estrela']!)));
    Future<void> shot(String n) async {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await settle(t);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('$out/$n.png'));
    }

    await pump(t, MotionStudioPage(project: p, name: 'letreiro'));
    await shot('estudio');
    await t.tap(find.byKey(const ValueKey('animTab1')));
    await shot('movimento');
    await t.tap(find.byKey(const ValueKey('animTab2')));
    await shot('curva');
    await pump(t, MotionsPage(project: p));
    await shot('lista');
    final s = p.screens.first;
    await pump(t, Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => pickEntryAnimation(c, s, s.find('b3')!), child: const Text('abrir')))));
    await t.tap(find.text('abrir'));
    await shot('entrada');
    await pump(t, ScreenEditor(project: p, screen: s));
    await shot('editor');
  });

  test('gravar projetos de diagnóstico', () {
    final out = Platform.environment['DIAG_OUT'];
    if (out == null) return;
    final p = offlineProject();
    for (final (n, q) in [('direto', p), ('volta', swb(p)), ('ia', aiProject())]) {
      for (final e in GradleExport.files(q).entries) {
        final v = e.value, f = File('$out/$n/${e.key}')..createSync(recursive: true);
        v is String ? f.writeAsStringSync(v) : f.writeAsBytesSync(v as List<int>);
      }
    }
    expect(MotionJava.files(p), isNotEmpty);
    expect(Storage.instance, isNotNull);
  });
}
