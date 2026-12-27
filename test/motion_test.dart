import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/rendering.dart';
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
import 'package:criador_apps_ia/widgets/prop_dialogs.dart';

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
    expect(main, contains('animacao1.setBackground(new AnimLetreiro(animacao1.getContext())); animacao1.setBackgroundTintList(null);'));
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
    await t.ensureVisible(find.byKey(const ValueKey('animTab3')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('animTab3')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('anim_Zoom')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('animPlay')));
    await settle(t);
    await t.ensureVisible(find.byKey(const ValueKey('animTab4')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('animTab4')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('anim_Curva')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('curva_Linear')));
    await settle(t);
    await t.drag(find.byKey(const ValueKey('curveEditor')), const Offset(20, -20));
    await settle(t);
    await t.tapAt(const Offset(200, 60));
    await settle(t);
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('animSave')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await settle(t);
    expect(p.motions.keys, ['letreiro']);
    expect(p.motions['letreiro']!.layers.any((l) => l.text == 'Minha loja'), isTrue);
    // ao salvar uma nova, já pergunta onde pôr
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('choice:topo')));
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

  Motion oneShape({double w = 30}) => Motion(layers: [
        MotionLayer(kind: MotionKind.shape, name: 'Grande', w: 280, h: 140, c1: 0xFF00FF00, c3: 0xFF00FF00),
        MotionLayer(kind: MotionKind.shape, name: 'Pequena', w: w, h: 30)..applyMove('Zoom', 3000),
      ]);

  testWidgets('arrastar pega a camada que está debaixo do dedo, mesmo pequena', (t) async {
    final p = AppProject(id: 'd', name: 'D', packageName: 'com.d.d')..motions['a'] = oneShape();
    await pump(t, MotionStudioPage(project: p, name: 'a'));
    await t.timedDrag(find.byKey(const ValueKey('animStage')), const Offset(80, 60), const Duration(milliseconds: 400));
    await settle(t);
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('animSave')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    expect(p.motions['a']!.layers[0].x, 0, reason: 'a de trás não pode andar');
    expect(p.motions['a']!.layers[1].x, greaterThan(20));
  });

  testWidgets('dois toques em salvar não criam duas animações', (t) async {
    final p = AppProject(id: 's', name: 'S', packageName: 'com.s.s');
    await pump(t, MotionStudioPage(project: p, motion: oneShape(), newName: 'a'));
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('animSave')));
      await t.tap(find.byKey(const ValueKey('animSave')), warnIfMissed: false);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    expect(p.motions, hasLength(1));
  });

  testWidgets('a curva acompanha o dedo também para cima e para baixo', (t) async {
    var c = MotionCurve.smooth;
    await pump(
      t,
      Scaffold(
        body: StatefulBuilder(
          builder: (_, set) => ListView(children: [CurveEditor(curve: c, onChanged: (v) => set(() => c = v)), const SizedBox(height: 2000)]),
        ),
      ),
    );
    await t.timedDrag(find.byType(CurveEditor), const Offset(0, 40), const Duration(milliseconds: 300));
    expect(c, isNot(MotionCurve.smooth));
  });

  testWidgets('efeito próprio não some ao abrir e salvar o balão', (t) async {
    final p = AppProject(id: 'k', name: 'K', packageName: 'com.k.k');
    final s = p.screens.first;
    s.components.add(AppComponent(id: 'ok', type: CompType.button, text: 'OK'));
    const own = 'new float[] {5f, 6f, 1f, 0f, 0f}';
    s.onOpen.add(AppAction.ofBlock(Block(op: 'animarEfeito', params: ['ok', own, '700', '0', 'Suave', 'false'])));
    await pump(t, Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => pickEntryAnimation(c, s, s.components.last), child: const Text('abrir')))));
    await t.tap(find.text('abrir'));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('entrada_salvar')));
    await settle(t);
    expect(s.onOpen.single.block!.params[1], own);
  });

  test('nomes parecidos não viram a mesma classe; imagem nova não esconde a animação', () {
    final p = AppProject(id: 'n', name: 'N', packageName: 'com.n.n');
    p.addMotion('letreiro', Motion());
    p.addMotion('letreiro', Motion());
    p.addMotion('letreiro2', Motion());
    expect({for (final n in p.motions.keys) MotionJava.className(n).toLowerCase()}, hasLength(3));
  });

  /// Toca num cartão do painel, rolando até ele.
  Future<void> card(WidgetTester t, String label) async {
    final f = find.byKey(ValueKey('anim_$label'));
    final list = find.byWidgetPredicate((w) => w is ListView && '${w.key}'.contains('animProps'));
    await t.scrollUntilVisible(f, 90, scrollable: find.descendant(of: list, matching: find.byType(Scrollable)));
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t);
  }

  Future<void> tab(WidgetTester t, int i) async {
    await t.ensureVisible(find.byKey(ValueKey('animTab$i')));
    await t.pump();
    await t.tap(find.byKey(ValueKey('animTab$i')));
    await settle(t);
  }

  Future<void> number(WidgetTester t, String v) async {
    await t.enterText(find.byKey(const ValueKey('numField')), v);
    await t.tap(find.byKey(const ValueKey('numOk')));
    await settle(t);
  }

  testWidgets('do zero: em branco, fundo com degradê, texto, forma, desenho, movimento, salvar e compilar', (t) async {
    final p = AppProject(id: 'z', name: 'Zero', packageName: 'com.z.z');
    final s = p.screens.first;
    s.components.add(AppComponent(id: 'velho', type: CompType.text, text: 'Oi'));
    await pump(t, MotionsPage(project: p, screen: s));
    await t.tap(find.byKey(const ValueKey('animNew')));
    await settle(t);
    await t.ensureVisible(find.byKey(const ValueKey('modelo_Em branco')));
    await t.tap(find.byKey(const ValueKey('modelo_Em branco')));
    await settle(t);
    // "Fundo" outra vez leva às cores do que já existe, em vez de esconder um atrás do outro
    await t.tap(find.byKey(const ValueKey('animAdd')));
    await settle(t);
    await t.ensureVisible(find.byKey(const ValueKey('nova_background')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('nova_background')));
    await settle(t);
    await card(t, 'Degradê');
    await t.tap(find.byKey(const ValueKey('degrade_Oceano')));
    await settle(t);
    // texto: já abre para escrever
    await t.tap(find.byKey(const ValueKey('animAdd')));
    await settle(t);
    await t.ensureVisible(find.byKey(const ValueKey('nova_text')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('nova_text')));
    await settle(t);
    await t.enterText(find.byType(TextField).last, 'Do zero');
    await t.tap(find.text('Salvar').last);
    await settle(t);
    await card(t, 'Tamanho');
    await number(t, '40');
    await tab(t, 1);
    await card(t, 'Degradê');
    await t.tap(find.byKey(const ValueKey('degrade_Cereja')));
    await settle(t);
    await tab(t, 3);
    await card(t, 'Quicar');
    await card(t, 'Começa em');
    await number(t, '0,5');
    await card(t, 'Dura');
    await number(t, '1');
    // forma e desenho (um toque só já faz um ponto)
    await t.tap(find.byKey(const ValueKey('animAdd')));
    await settle(t);
    await t.ensureVisible(find.byKey(const ValueKey('nova_shape')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('nova_shape')));
    await settle(t);
    await tab(t, 3);
    await card(t, 'Flutuar');
    await t.tap(find.byKey(const ValueKey('animAdd')));
    await settle(t);
    await t.ensureVisible(find.byKey(const ValueKey('nova_draw')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('nova_draw')));
    await settle(t);
    await t.tapAt(t.getCenter(find.byKey(const ValueKey('animStage'))));
    await t.drag(find.byKey(const ValueKey('animStage')), const Offset(15, 10));
    await settle(t);
    // desfazer o desenho todo não prende o palco no lápis
    for (var i = 0; i < 3; i++) {
      await t.tap(find.byTooltip('Desfazer'));
      await settle(t);
    }
    await t.tap(find.byTooltip('Refazer'));
    await settle(t);
    await t.tap(find.byTooltip('Refazer'));
    await settle(t);
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('animSave')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await settle(t);
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('choice:fundo')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await settle(t);
    final m = p.motions.values.single;
    expect([for (final l in m.layers) l.kind], [MotionKind.background, MotionKind.text, MotionKind.shape, MotionKind.draw]);
    expect(m.layers[0].c3, 0xFF00ACC1);
    expect((m.layers[1].text, m.layers[1].size, m.layers[1].c1, m.layers[1].start, m.layers[1].span, m.layers[1].moveName), ('Do zero', 40.0, 0xFFC62828, 500, 1000, 'Quicar'));
    expect(m.layers[2].moveName, 'Flutuar');
    expect(m.layers[3].strokes, hasLength(1));
    expect((s.components.single.height, s.components.single.children.single.id), (-1.0, 'velho'));
    expect(CodeGen.problems(p), isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('cada botão de cada aba, em cada tipo de camada, abre e fecha sem erro', (t) async {
    final p = AppProject(id: 'b', name: 'B', packageName: 'com.b.b')..images['foto'] = _png;
    var at = '';
    addTearDown(() => printOnFailure('parou em $at'));
    for (final k in MotionKind.values) {
      final l = MotionLayer(kind: k, name: k.label, text: 'abc', image: 'foto', w: 100, h: 60, strokes: [MotionStroke([0, 0, 20, 10])])
        ..applyMove('Zoom', 3000)
        ..c1 = 0xFFFF0000;
      p.motions['a'] = Motion(layers: [l]);
      await pump(t, MotionStudioPage(key: ValueKey(k), project: p, name: 'a'));
      for (var i = 0; i < 5; i++) {
        await tab(t, i);
        final list = find.byWidgetPredicate((w) => w is ListView && '${w.key}'.contains('animProps'));
        final labels = [
          for (final w in (t.widget<ListView>(list).childrenDelegate as SliverChildListDelegate).children)
            if (w is PropCard) w.label,
        ];
        for (final x in labels.toSet()) {
          final f = find.byKey(ValueKey('anim_$x'));
          // o botão pode ter saído (ex.: sem movimento não há "Dura")
          final now = (t.widget<ListView>(list).childrenDelegate as SliverChildListDelegate).children.whereType<PropCard>().map((w) => w.label);
          if (!now.contains(x)) continue;
          at = '${k.label}/$i/$x';
          await t.scrollUntilVisible(f, 60, scrollable: find.descendant(of: list, matching: find.byType(Scrollable)));
          await t.ensureVisible(f.first);
          await t.pump();
          await t.tap(f.first);
          await settle(t);
          expect(t.takeException(), isNull, reason: '${k.label}: $x');
          if (i == 0 && x == 'Mudar a cor') await tab(t, 0);
          // fecha o que abriu
          final nav = t.state<NavigatorState>(find.byType(Navigator).first);
          for (var n = 0; n < 3 && !(ModalRoute.of(t.element(find.byKey(const ValueKey('animStage'), skipOffstage: false)))?.isCurrent ?? true); n++) {
            nav.pop();
            await settle(t);
          }
          t.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable))).position.jumpTo(0);
          await t.pump();
        }
      }
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('camadas: lista, esconder, excluir; celular deitado e pequeno não estoura', (t) async {
    final p = AppProject(id: 'c', name: 'C', packageName: 'com.c.c')..motions['a'] = Motion.templates['Letreiro']!('Loja', 0xFF00796B);
    await pump(t, MotionStudioPage(project: p, name: 'a'));
    await t.tap(find.byKey(const ValueKey('pickLayer')));
    await settle(t);
    await t.tap(find.byTooltip('Esconder').first);
    await settle(t);
    await t.tap(find.text('Loja'));
    await settle(t);
    await t.tap(find.byTooltip('Excluir camada'));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('animHelp')));
    await settle(t);
    await t.tap(find.text('Entendi'));
    await settle(t);
    expect(t.takeException(), isNull);
    for (final s in const [Size(320, 480), Size(740, 340)]) {
      t.view.physicalSize = s * 2;
      await settle(t);
      expect(t.takeException(), isNull, reason: '$s');
    }
  });

  testWidgets('dois dedos aumentam a camada escolhida mesmo fora dela; no meio, encaixa', (t) async {
    final p = AppProject(id: 'g', name: 'G', packageName: 'com.g.g')..motions['a'] = oneShape();
    await pump(t, MotionStudioPage(project: p, name: 'a'));
    final c = t.getCenter(find.byKey(const ValueKey('animStage')));
    await t.tapAt(c); // escolhe a pequena
    await settle(t);
    final a = await t.startGesture(c - const Offset(60, 0)), b = await t.startGesture(c + const Offset(60, 0), pointer: 9);
    for (var i = 0; i < 10; i++) {
      await a.moveBy(const Offset(-6, 0));
      await b.moveBy(const Offset(6, 0));
      await t.pump();
    }
    await a.up();
    await b.up();
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('animSave')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    expect(p.motions['a']!.layers[1].scale, greaterThan(1.3));
    expect((p.motions['a']!.layers[1].x, p.motions['a']!.layers[0].scale), (0.0, 1.0));
  });

  test('tempo do movimento: atraso, duração e troca de movimento', () {
    final l = MotionLayer(kind: MotionKind.text, name: 'a')..applyMove('Zoom', 3000);
    l.retime(start: 1000, duration: 3000);
    expect((l.start, l.span, l.moveName), (1000, 840, 'Zoom'));
    l.retime(span: 5000, duration: 3000);
    expect((l.start, l.span), (0, 3000));
    l
      ..retime(start: 9000, span: 500, duration: 3000)
      ..applyMove('Aparecer', 3000);
    expect(l.keys.last.t, lessThanOrEqualTo(3000));
    expect(l.moveName, 'Aparecer');
    l.applyMove('Parado', 3000);
    expect((l.keys.length, l.moveName), (0, 'Parado'));
  });

  test('animação num layout vazio ganha altura (antes ficava com zero e não aparecia)', () {
    final p = AppProject(id: 'v', name: 'V', packageName: 'com.v.v');
    p.addMotion('capa', Motion(height: 120));
    final c = AppComponent(id: 'x', type: CompType.linearV);
    MotionFolder.setBackground(p, c, 'capa');
    expect(c.height, 120);
  });

  testWidgets('ícone pronto vira PNG do projeto', (t) async {
    await t.runAsync(() async {
      final b = await iconPng(motionIcons['estrela']!);
      expect(b.take(4), [137, 80, 78, 71]);
    });
  });

  testWidgets('na prévia a cor da peça não cobre a animação', (t) async {
    final p = AppProject(id: 'k', name: 'K', packageName: 'com.k.k');
    p.motions['vermelho'] = Motion(height: 60, layers: [MotionLayer(kind: MotionKind.background, name: 'Fundo', w: 360, h: 60, c1: 0xFFFF0000, c3: 0xFFFF0000)]);
    for (final type in [CompType.text, CompType.button, CompType.materialButton, CompType.linearV, CompType.card]) {
      p.screens.first.components
        ..clear()
        ..add(AppComponent(id: 'x', type: type, height: 60, background: 0xFF00FF00, bgImage: 'vermelho'));
      final key = GlobalKey();
      await pump(t, RepaintBoundary(key: key, child: PhonePreview(project: p, screen: p.screens.first)));
      final (red, green) = (await t.runAsync(() async {
        final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
        final d = (await img.toByteData())!.buffer.asUint8List();
        var r = 0, g = 0;
        for (var i = 0; i < d.length; i += 4) {
          if (d[i] > 240 && d[i + 1] < 20 && d[i + 2] < 20) r++;
          if (d[i] < 20 && d[i + 1] > 240 && d[i + 2] < 20) g++;
        }
        return (r, g);
      }))!;
      expect(red, greaterThan(2000), reason: type.name);
      expect(green, 0, reason: type.name);
      await t.pumpWidget(const SizedBox());
    }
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
    await t.ensureVisible(find.byKey(const ValueKey('animTab1')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('animTab1')));
    await shot('cores');
    await t.ensureVisible(find.byKey(const ValueKey('animTab3')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('animTab3')));
    await shot('movimento');
    await t.ensureVisible(find.byKey(const ValueKey('animTab4')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('animTab4')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('anim_Curva')));
    await shot('curva');
    await t.pumpWidget(const SizedBox());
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
