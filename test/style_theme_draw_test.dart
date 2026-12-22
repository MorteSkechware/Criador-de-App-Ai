import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/models/button_look.dart';
import 'package:criador_apps_ia/screens/button_look_page.dart';
import 'package:criador_apps_ia/services/cloud_build.dart';
import 'package:criador_apps_ia/services/code_check.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:criador_apps_ia/services/storage.dart';
import 'package:criador_apps_ia/services/style_engine.dart';
import 'package:criador_apps_ia/services/theme_palette.dart';
import 'package:criador_apps_ia/services/xml_layout.dart';
import 'package:criador_apps_ia/widgets/code_text.dart';
import 'package:criador_apps_ia/widgets/phone_preview.dart';
import 'package:criador_apps_ia/widgets/theme_palette_editor.dart';

const _look = ButtonLook(radius: 24, elevation: 8, borderWidth: 1.5, borderColor: 0xFF112233, gradient: 0xFFEC4899, glow: true, pressScale: 0.94);

AppAction _b(String op, List<Object?> params) => AppAction.ofBlock(Block(op: op, params: params));

/// Botões com estilo e a Área de desenho com todos os blocos dela.
AppProject _project({bool m3 = false, bool dynamicColors = false, bool androidx = false}) {
  final p = AppProject(id: 'e', name: 'Estilo', packageName: 'com.teste.estilo', color: 0xFF6366F1)..useAndroidx = androidx;
  if (m3) p.setMaterial3(true);
  p.dynamicColors = dynamicColors;
  p.screens.first.components.addAll([
    AppComponent(id: 'comprar', type: CompType.button, text: 'Comprar', background: 0xFF6366F1, color: 0xFFFFFFFF)..buttonLook = _look,
    AppComponent(id: 'segue', type: CompType.button, text: 'Segue o tema')..buttonLook = const ButtonLook(radius: 12, elevation: 2),
    AppComponent(id: 'contorno', type: CompType.materialButton, text: 'Contorno', background: 0x00FFFFFF, color: 0xFF6366F1)
      ..buttonLook = buttonStylePresets.last.$3,
    AppComponent(id: 'comum', type: CompType.button, text: 'Comum'),
    AppComponent(id: 'quadro', type: CompType.drawPad, color: 0xFFD32F2F, hint: 'espessura=6; grade; simetria', height: 220),
  ]);
  p.screens.first.components.firstWhere((c) => c.id == 'comprar').events[EventType.click] = [
    _b('drawPadColor', ['quadro', '0xFF00FF00']),
    _b('drawPadWidth', ['quadro', '12']),
    for (final op in ['drawPadEraser', 'drawPadMirror', 'drawPadGrid', 'drawPadGlow']) _b(op, ['quadro', 'true']),
    for (final op in ['drawPadUndo', 'drawPadRedo', 'drawPadClear']) _b(op, ['quadro']),
    _b('drawPadSave', ['quadro', '/sdcard/a.png']),
    _b('doToast', [Block(op: 'drawPadEmpty', params: ['quadro'], type: 'b')]),
  ];
  return p;
}

AppProject _swb(AppProject p) => SketchwareImport.convert(SketchwareImport.fromSwb(SketchwareExport.export(p).swb, 'x.swb')).project;
AppComponent _find(AppProject p, String id) => p.screens.first.all.firstWhere((c) => c.id == id);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('estilo');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Storage.instance.init();
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  group('estilo do botão', () {
    test('texto do estilo vai e volta; valor torto da IA é ignorado', () {
      expect(ButtonLook.decode(_look.encode()), _look);
      expect(ButtonLook.decode(''), isNull);
      expect(ButtonLook.decode('bonito'), isNull);
      expect(ButtonLook.decode(null), isNull);
      expect(ButtonLook.decode({'cornerRadius': 3}), isNull);
      final t = ButtonLook.decode('cornerRadius: 999dp; elevation=abc; scaleOnPress=0.1; gradient=#ec4899')!;
      expect((t.radius, t.elevation, t.pressScale, t.gradient), (40, 0, 0.8, 0xFFEC4899));
    });

    test('projeto antigo não muda e o novo guarda tudo', () {
      final old = AppProject(id: 'a', name: 'A', packageName: 'com.a.a', material3: true);
      final j = old.toJson()..removeWhere((k, _) => ['themePalette', 'secondaryColor', 'tertiaryColor', 'highContrast', 'dynamicColors'].contains(k));
      final back = AppProject.fromJson(jsonDecode(jsonEncode(j)) as Map<String, dynamic>);
      expect((back.themePalette, back.dynamicColors), (false, false));
      expect(CodeGen.generate(back)['res/values/styles.xml'], CodeGen.generate(old)['res/values/styles.xml']);
      final p = _project(m3: true, dynamicColors: true)..highContrast = true;
      final q = AppProject.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>);
      expect(q.toJson(), p.toJson());
      expect(_find(q, 'comprar').buttonLook, _look);
      expect(_find(q, 'comum').buttonLook, isNull);
    });

    test('motor lê Kotlin, XML e CSS', () {
      final k = StyleEngine.read('Style(\n accentHex = "#06B6D4", cornerRadius = 28.dp, elevation = 12.dp, borderWidth = 1.5.dp, '
          'useGradient = true, glowIntensity = 0.6f, scaleOnPress = 0.91f, label = "Ir")');
      expect((k.look.radius, k.look.elevation, k.look.borderWidth, k.look.glow, k.look.pressScale), (28, 12, 1.5, true, 0.91));
      expect((k.color, k.label), (0xFF06B6D4, 'Ir'));
      expect(k.look.gradient, isNot(0));
      final x = StyleEngine.read('<shape xmlns:android="x"><corners android:radius="16dp"/><stroke android:width="2dp" android:color="#FF0000"/>'
          '<gradient android:startColor="#112233" android:endColor="#445566"/></shape>');
      expect((x.look.radius, x.look.borderWidth, x.look.borderColor, x.color, x.look.gradient), (16, 2, 0xFFFF0000, 0xFF112233, 0xFF445566));
      final c = StyleEngine.read('.b { background: #6366f1; border-radius: 12px; box-shadow: 0 4px 10px #0003; border: 2px solid #fff; font-size: 18px; }');
      expect((c.look.radius, c.look.elevation, c.look.borderWidth, c.color, c.textSize), (12, 4, 2, 0xFF6366F1, 18));
      // nada de estilo: não mexe no botão
      final b = AppComponent(id: 'b', type: CompType.button, text: 'x');
      StyleEngine.read('val x = 1').applyTo(b);
      expect(b.buttonLook, isNull);
      expect(StyleEngine.read('cornerRadius = (24.dp').warnings, isNotEmpty);
    });

    test('vira só recurso XML; botão comum sai como antes', () {
      final f = CodeGen.generate(_project());
      final xml = '${f['res/layout/main.xml']}';
      final d = RegExp(r'@drawable/(estilo_\w+)').firstMatch(xml)!.group(1);
      expect('${f['res/drawable/$d.xml']}', allOf(contains('android:radius="24.0dp"'), contains('#FFEC4899'), contains('android:width="1.5dp"')));
      expect(f.keys.where((k) => k.startsWith('res/animator/estilo_toque_')), isNotEmpty);
      final limpo = AppProject(id: 'l', name: 'L', packageName: 'com.a.l')
        ..screens.first.components.add(AppComponent(id: 'comum', type: CompType.button, text: 'Comum'));
      expect(CodeGen.generate(limpo).keys.any((k) => k.contains('estilo_') || k.contains('DesenhoView')), isFalse);
    });

    test('volta igual pelo editor XML', () {
      final p = _project();
      final xml = '${CodeGen.generate(p)['res/layout/main.xml']}';
      final r = XmlLayout(p, p.screens.first).parse(xml);
      final all = {for (final c in r.components) c.id: c};
      expect(all['comprar']!.buttonLook, _look);
      expect(all['comprar']!.background, 0xFF6366F1);
      expect(all['quadro']!.type, CompType.drawPad);
      expect((all['quadro']!.color, all['quadro']!.hint, all['quadro']!.height), (0xFFD32F2F, 'espessura=6; grade; simetria', 220));
    });
  });

  test('.swb: estilo, paleta e Área de desenho vão e voltam, sem arquivo sobrando', () {
    for (final m3 in [false, true]) {
      final p = _project(m3: m3, dynamicColors: m3);
      final q = _swb(p);
      expect(_find(q, 'comprar').buttonLook, _look);
      expect(_find(q, 'comprar').background, 0xFF6366F1);
      expect(_find(q, 'segue').buttonLook, const ButtonLook(radius: 12, elevation: 2));
      expect(_find(q, 'contorno').buttonLook, buttonStylePresets.last.$3);
      expect(_find(q, 'comum').buttonLook, isNull);
      final d = _find(q, 'quadro');
      expect((d.type, d.color, d.hint), (CompType.drawPad, 0xFFD32F2F, 'espessura=6; grade; simetria'));
      expect(q.javaFiles.keys, isNot(contains('DesenhoView.java')));
      expect(q.resFiles.keys.where((k) => k.contains('estilo_')), isEmpty);
      expect(q.dynamicColors, m3);
      expect(CodeGen.problems(q), isEmpty);
      // a segunda volta não acumula nada
      final twice = _swb(q);
      expect(twice.screens.first.onOpen.length, q.screens.first.onOpen.length);
      final j = CodeGen.activity(q, q.screens.first);
      for (final call in ['setCor(', 'setEspessura(', 'setBorracha(', 'desfazer()', 'refazer()', 'limpar()', 'salvarPng(', 'vazio()']) {
        expect(j, contains(call));
      }
    }
  });

  group('tema', () {
    test('todas as paletas dão para ler, claro e escuro', () {
      for (final (name, a, b, c) in ThemePalette.presets) {
        for (final hc in [false, true]) {
          for (final dark in [false, true]) {
            final p = AppProject(id: 't', name: 'T', color: a)
              ..secondaryColor = b
              ..tertiaryColor = c
              ..highContrast = hc
              ..setMaterial3(true);
            final r = ThemePalette.roles(p, dark: dark);
            for (final k in ['Primary', 'Secondary', 'Tertiary', 'Surface', 'PrimaryContainer']) {
              expect(ThemePalette.contrast(r['color$k']!, r['colorOn$k']!), greaterThanOrEqualTo(hc ? 7 : 4.5), reason: '$name $k dark=$dark hc=$hc');
            }
          }
        }
      }
    });

    test('cores do papel de parede só no Android 12+', () {
      final f = CodeGen.generate(_project(m3: true, dynamicColors: true));
      expect('${f['res/values-v31/styles.xml']}', contains('DynamicColors'));
      expect('${f['res/values/styles.xml']}', isNot(contains('DynamicColors')));
      expect(CodeGen.generate(_project(m3: true)).keys.any((k) => k.contains('v31')), isFalse);
    });
  });

  test('aviso de código: linha certa, e código certo passa', () {
    expect(CodeCheck.check('void a() {\n  b("}");\n  // {\n}'), isNull);
    expect(CodeCheck.check('void a() {\n  b(1;\n}')!.line, 2);
    expect(CodeCheck.check('String a = "x;\n'), isNotNull);
    expect(CodeCheck.check('<A><B/></A>'), isNull);
    expect(CodeCheck.check('<A>\n<B>\n</A>'), isNotNull);
    // o que o próprio Criador gera não pode dar aviso
    for (final e in CodeGen.generate(_project(m3: true)).entries) {
      if (e.key.endsWith('.java') || e.key.endsWith('.xml')) expect(CodeCheck.check('${e.value}'), isNull, reason: e.key);
    }
  });

  test('cores do código não mudam o texto; arquivo enorme fica sem cor', () {
    for (final s in ['class A { int x = 1; /* aberto', "char c = '\\'';", '<A b="c">oi</A><!-- x', '', '@Override "sem fim']) {
      expect(CodeHighlight.spans(s, CodeColors.light).map((x) => x.text).join(), s);
    }
    expect(CodeHighlight.spans('int x; ' * 20000, CodeColors.dark), hasLength(1));
  });

  testWidgets('tela do estilo: preset, colar código e salvar', (t) async {
    t.view
      ..physicalSize = const Size(400, 1400)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final p = _project();
    final c = _find(p, 'comum');
    AppComponent? out;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (x) => TextButton(
          onPressed: () async =>
              out = await Navigator.push<AppComponent>(x, MaterialPageRoute(builder: (_) => ButtonLookPage(project: p, component: c))),
          child: const Text('abrir'),
        ),
      ),
    ));
    await t.tap(find.text('abrir'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('look_Pílula neon')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('pasteStyle')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('styleCode')), 'cornerRadius = 10.dp\nelevation = 5.dp');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('styleApply')));
    await t.pumpAndSettle();
    expect(c.buttonLook, isNull, reason: 'só muda depois do Salvar');
    await t.tap(find.byKey(const ValueKey('lookSave')));
    await t.pumpAndSettle();
    expect((out!.buttonLook!.radius, out!.buttonLook!.elevation, out!.buttonLook!.glow), (10, 5, true));
    expect(t.takeException(), isNull);
  });

  testWidgets('editor da paleta e barra de símbolos do código', (t) async {
    final p = AppProject(id: 'm', name: 'M')..setMaterial3(true);
    final code = CodeController(text: 'int a = (1;');
    addTearDown(code.dispose);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: ThemePaletteEditor(project: p))),
    ));
    await t.tap(find.byKey(const ValueKey('palette_Cobre')));
    await t.pumpAndSettle();
    expect((p.color, p.secondaryColor), (0xFFEA580C, 0xFF0EA5E9));
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: TextField(controller: code), bottomNavigationBar: CodeBar(controller: code)),
    ));
    expect(find.byKey(const ValueKey('codeProblem')), findsOneWidget);
    code.selection = const TextSelection.collapsed(offset: 10);
    await t.tap(find.byKey(const ValueKey('sym_)')));
    await t.pump();
    expect(code.text, 'int a = (1);');
    expect(find.byKey(const ValueKey('codeProblem')), findsNothing);
  });

  testWidgets('prévia mostra o botão com estilo e a Área de desenho', (t) async {
    final p = _project(m3: true);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: PhonePreview(project: p, screen: p.screens.first)))));
    await t.pumpAndSettle();
    expect(find.text('COMPRAR'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('projetos para compilar de verdade', () {
    final out = Platform.environment['GRADLE_OUT']; // GRADLE_OUT=pasta para compilar com o Gradle
    if (out == null) return;
    final all = {
      'simples': _project(),
      'androidx': _project(androidx: true),
      'm3': _project(m3: true)..followSystemTheme = true,
      'dinamico': _project(m3: true, dynamicColors: true),
      'volta': _swb(_project(m3: true, dynamicColors: true)),
    };
    for (final e in all.entries) {
      GradleExport.files(e.value).forEach((k, v) {
        final f = File('$out/${e.key}/$k')..parent.createSync(recursive: true);
        v is String ? f.writeAsStringSync(v) : f.writeAsBytesSync(v as List<int>);
      });
    }
  });
}
