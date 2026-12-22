import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:criador_apps_ia/main.dart';
import 'package:criador_apps_ia/core/sketchware/sketchware_diagnosis.dart';
import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/models/button_look.dart';
import 'package:criador_apps_ia/screens/screen_editor.dart';
import 'package:criador_apps_ia/services/ai_assistant.dart';
import 'package:criador_apps_ia/services/ai_project_check.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/cloud_build.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:criador_apps_ia/services/storage.dart';
import 'package:criador_apps_ia/widgets/phone_preview.dart';

// Diagnóstico antes de lançar: o app "Caderno de desenhos" usa o que é novo (estilo do botão, tema completo,
// Área de desenho e telas Fragment) e é feito dos dois jeitos: à mão, sem IA, e pela resposta da IA.

Map<String, dynamic> _c(String id, String type, String text, [Map<String, dynamic> more = const {}]) =>
    {'id': id, 'type': type, 'text': text, 'children': [], 'events': [], ...more};
Map<String, dynamic> _bl(String op, List<Object> args, {List<Object> inside = const [], List<Object> otherwise = const []}) =>
    {'op': op, 'args': args, 'inside': inside, 'otherwise': otherwise};
Map<String, dynamic> _on(String id, List<Object> blocks) => {'target': id, 'event': 'click', 'blocks': blocks};
Map<String, dynamic> _screen(String name, String title, List<Object> comps, List<Object> logic, {List<Object> vars = const []}) => {
      'name': name,
      'title': title,
      'components': comps,
      'onOpen': [],
      'vars': vars,
      'onOpenBlocks': [],
      'logic': logic,
      'funcs': [],
      'activityEvents': [],
      'imports': [],
    };

/// Resposta como a IA manda, com os deslizes comuns (unidade no número, estilo em texto, cor com #).
Map<String, dynamic> aiAnswer() => {
      'summary': 'Caderno de desenhos.',
      'name': 'Caderno IA',
      'color': '#6366F1',
      'darkTheme': false,
      'useAndroidx': false,
      'permissions': [],
      'manifestApp': '',
      'javaFiles': [],
      'screens': [
        _screen('main', 'Caderno', [
          _c('titulo', 'text', 'Desenhe o que quiser', {'buttonStyle': 'cornerRadius=9'}),
          _c('abrir', 'button', 'Novo desenho',
              {'background': '#6366F1', 'color': '#FFFFFF', 'buttonStyle': 'cornerRadius=24dp; elevation=8; gradient=#EC4899; scaleOnPress=0.94; cor=azul'}),
          _c('sobre', 'materialButton', 'Sobre', {'buttonStyle': 'muito bonito'}),
        ], [
          _on('abrir', [
            _bl('intentSetScreen', ['intent', 'desenho']),
            _bl('startActivity', ['intent']),
          ]),
          _on('sobre', [_bl('doToast', ['Feito no Criador'])]),
        ], vars: [
          {'kind': 'intent', 'name': 'intent', 'extra': ''},
        ]),
        _screen('desenho', 'Desenho', [
          _c('quadro', 'drawPad', '', {'color': '#D32F2F', 'hint': 'espessura=10; grade', 'height': 300}),
          _c('vermelho', 'button', 'Rosa', {'buttonStyle': 'cornerRadius=16'}),
          _c('desfazer', 'button', 'Desfazer', {'buttonStyle': ''}),
          _c('refazer', 'button', 'Refazer', {'buttonStyle': ''}),
          _c('limpar', 'button', 'Limpar', {'buttonStyle': ''}),
          _c('salvar', 'button', 'Salvar', {'buttonStyle': 'cornerRadius=30; elevation=4'}),
        ], [
          _on('vermelho', [
            _bl('drawPadColor', ['quadro', '#EC4899']),
            _bl('drawPadWidth', ['quadro', '14']),
          ]),
          _on('desfazer', [_bl('drawPadUndo', ['quadro'])]),
          _on('refazer', [_bl('drawPadRedo', ['quadro'])]),
          _on('limpar', [_bl('drawPadClear', ['quadro'])]),
          _on('salvar', [
            _bl('ifElse', ['=drawPadEmpty(quadro)'], inside: [
              _bl('doToast', ['Desenhe primeiro']),
            ], otherwise: [
              _bl('drawPadSave', ['quadro', '=stringJoin(=getPackageDataDir(), /desenho.png)']),
              _bl('doToast', ['Salvo']),
            ]),
          ]),
        ]),
      ],
      'customViews': [],
      'images': [],
      'newBlocks': [],
      'resFiles': [],
      'materials': [],
    };

AppAction _b(String op, List<Object?> params, {List<AppAction>? a, List<AppAction>? b}) =>
    AppAction.ofBlock(Block(op: op, params: params, sub1: a, sub2: b));
Block _v(String op, List<Object?> params, String type) => Block(op: op, params: params, type: type);

/// O mesmo app montado sem IA, com componentes e blocos do Criador, mais as telas Fragment.
AppProject offlineProject({bool m3 = true}) {
  final p = AppProject(id: 'cad', name: 'Caderno', packageName: 'com.teste.caderno', color: 0xFF6366F1);
  if (m3) {
    p
      ..setMaterial3(true)
      ..followSystemTheme = true;
  }
  AppComponent botao(String id, String text, ButtonLook? look, List<AppAction> click, {int background = 0}) =>
      AppComponent(id: id, type: CompType.button, text: text, background: background, color: background == 0 ? 0 : 0xFFFFFFFF, events: {EventType.click: click})
        ..buttonLook = look;
  p.screens.first.components.addAll([
    for (final (i, (name, color, look)) in buttonStylePresets.indexed)
      botao('estilo$i', name, look, [_b('doToast', [name])], background: color)..color = color == 0x00FFFFFF ? look.borderColor : 0xFFFFFFFF,
    botao('abrir', 'Novo desenho', const ButtonLook(radius: 24, elevation: 8, pressScale: 0.94), [AppAction(type: ActionType.goTo, screen: 'desenho')]),
    botao('sobre', 'Sobre', null, [_b('drawPadClear', ['rabisco'])]),
    AppComponent(id: 'rabisco', type: CompType.drawPad, hint: 'espessura=6; simetria', height: 160),
  ]);
  p.screens.add(AppScreen(name: 'desenho', title: 'Desenho', components: [
    AppComponent(id: 'quadro', type: CompType.drawPad, color: 0xFFD32F2F, hint: 'espessura=10; grade', height: 300),
    botao('rosa', 'Rosa', const ButtonLook(radius: 16), [_b('drawPadColor', ['quadro', '0xFFEC4899']), _b('drawPadWidth', ['quadro', '14'])]),
    botao('borracha', 'Borracha', null, [_b('drawPadEraser', ['quadro', 'true'])]),
    botao('desfazer', 'Desfazer', null, [_b('drawPadUndo', ['quadro'])]),
    botao('refazer', 'Refazer', null, [_b('drawPadRedo', ['quadro'])]),
    botao('limpar', 'Limpar', null, [_b('drawPadClear', ['quadro'])]),
    botao('salvar', 'Salvar', const ButtonLook(radius: 30, elevation: 4), [
      _b('ifElse', [_v('drawPadEmpty', ['quadro'], 'b')], a: [
        _b('doToast', ['Desenhe primeiro']),
      ], b: [
        _b('drawPadSave', ['quadro', _v('stringJoin', [_v('getPackageDataDir', [], 's'), '/desenho.png'], 's')]),
        _b('doToast', ['Salvo']),
      ]),
    ]),
  ]));
  p.screens.add(AppScreen(name: 'pagina_fragment', title: 'Página', components: [
    AppComponent(id: 'quadro_f', type: CompType.drawPad),
    botao('limpar_f', 'Limpar', const ButtonLook(radius: 12, elevation: 2), [_b('drawPadClear', ['quadro_f'])]),
  ]));
  return p;
}

/// Projeto simples do tipo Sketchware: só peças que o Sketchware Pro também tem.
AppProject simpleProject() {
  final p = AppProject(id: 'sim', name: 'Lista simples', packageName: 'com.teste.simples', color: 0xFF008DCD)..target = AppTarget.sketchware;
  p.screens.first
    ..vars.addAll([
      ScreenVar(kind: VarKind.number, name: 'total'),
      ScreenVar(kind: VarKind.intent, name: 'abrir'),
    ])
    ..components.addAll([
      AppComponent(id: 'titulo', type: CompType.text, text: 'Minha lista', textSize: 20, bold: true),
      AppComponent(id: 'nome', type: CompType.input, hint: 'Digite um nome'),
      AppComponent(id: 'linha', type: CompType.linearH, children: [
        AppComponent(id: 'contar', type: CompType.button, text: 'Contar', weight: 1, events: {
          EventType.click: [
            _b('increaseInt', ['total']),
            _b('setText', ['titulo', _v('toString', [Block(op: 'getVar', spec: 'total', type: 'd')], 's')]),
          ],
        }),
        AppComponent(id: 'ajuda', type: CompType.button, text: 'Ajuda', weight: 1, events: {
          EventType.click: [_b('intentSetScreen', ['abrir', 'ajuda']), _b('startActivity', ['abrir'])],
        }),
      ]),
      AppComponent(id: 'aceito', type: CompType.checkbox, text: 'Aceito'),
      AppComponent(id: 'lista', type: CompType.list, items: 'Um\nDois\nTrês'),
    ]);
  p.screens.add(AppScreen(name: 'ajuda', title: 'Ajuda', components: [
    AppComponent(id: 'texto', type: CompType.text, text: 'Tela de ajuda'),
    AppComponent(id: 'voltar', type: CompType.button, text: 'Voltar', events: {EventType.click: [_b('finishActivity', [])]}),
  ]));
  return p;
}

AppProject viaSwb(AppProject p) => SketchwareImport.convert(SketchwareImport.fromSwb(SketchwareExport.export(p).swb, 'x.swb')).project;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null; // só o servidor local que faz o papel da IA
  late Directory tmp;
  late HttpServer server;
  Object? answer;
  final bodies = <Map>[];

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('diag');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Storage.instance.init();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      bodies.add(jsonDecode(await utf8.decoder.bind(req).join()) as Map);
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({
        'choices': [
          {'finish_reason': 'stop', 'message': {'role': 'assistant', 'content': jsonEncode(answer)}},
        ],
      }));
      await req.response.close();
    });
    final ai = AiService.instance;
    await ai.load();
    await ai.setProvider(AiProvider.local);
    await ai.saveSettings(baseUrl: 'http://127.0.0.1:${server.port}/v1', model: 'teste');
  });
  tearDownAll(() async {
    await server.close(force: true);
    tmp.deleteSync(recursive: true);
  });

  test('sem IA: projeto com tudo que é novo não tem erro e volta igual do arquivo e do .swb', () {
    for (final m3 in [true, false]) {
      final p = offlineProject(m3: m3);
      expect(CodeGen.problems(p), isEmpty);
      expect(AiProjectCheck.run(p), isEmpty);
      final q = AppProject.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>);
      expect(CodeGen.generate(q), CodeGen.generate(p));
      final s = viaSwb(p);
      expect(CodeGen.problems(s), isEmpty);
      for (final sc in p.screens) {
        final back = {for (final c in s.screen(sc.name)!.all) c.id: c};
        for (final c in sc.all) {
          expect(back[c.id]?.type, c.type, reason: '${sc.name}.${c.id}');
          expect(back[c.id]!.buttonLook, c.buttonLook, reason: '${sc.name}.${c.id}');
          // sem cor própria o .swb leva a cor do app
          if (c.type.isButton && c.background != 0) expect((back[c.id]!.background, back[c.id]!.color), (c.background, c.color), reason: '${sc.name}.${c.id}');
        }
      }
    }
  });

  test('a margem e a rolagem da tela vão no .swb e voltam', () {
    final p = offlineProject();
    final view = SketchwareImport.decrypt(SketchwareExport.export(p).files['data/view']!);
    expect(view, allOf(contains('"id":"rolagem_raiz"'), contains('fillViewport')));
    final q = viaSwb(p);
    expect(q.screens.first.rootScroll, isTrue);
    expect(q.screens.first.rootPadding, [16, 16, 16, 16]);
    expect(q.screens.first.find('rolagem_raiz'), isNull);
    final xml = CodeGen.layoutBody(q, q.screens.first);
    expect(xml, allOf(contains('<ScrollView'), contains('android:paddingLeft="16dp"')));
    final again = viaSwb(AppProject.fromJson(jsonDecode(jsonEncode(q.toJson())) as Map<String, dynamic>));
    expect(CodeGen.layoutBody(again, again.screens.first), xml);
  });

  test('com IA: a resposta vira projeto pronto, com deslizes e tudo', () async {
    answer = aiAnswer();
    final r = await AiService.instance.run(AiTask.createApp, 'um caderno de desenhos');
    expect('${bodies.last}', allOf(contains('drawPad'), contains('buttonStyle')));
    final notes = <String>[];
    final p = AiService.projectFrom(r, notes: notes)..setMaterial3(true);
    expect(CodeGen.problems(p), isEmpty);
    expect(AiProjectCheck.run(p), isEmpty);
    AppComponent c(String s, String id) => p.screen(s)!.all.firstWhere((x) => x.id == id);
    expect(c('main', 'titulo').buttonLook, isNull);
    expect(c('main', 'sobre').buttonLook, isNull);
    expect(c('main', 'abrir').buttonLook, const ButtonLook(radius: 24, elevation: 8, gradient: 0xFFEC4899, pressScale: 0.94));
    expect(c('desenho', 'quadro').type, CompType.drawPad);
    final j = CodeGen.activity(p, p.screen('desenho')!);
    expect(j, contains('setCor(0xFFEC4899)'));
    expect(j, allOf(contains('salvarPng('), contains('/desenho.png')));
    expect(CodeGen.problems(viaSwb(p)), isEmpty);
  });

  test('Assistente IA põe estilo num projeto pronto sem perder o resto; sem licença de layout nada muda', () async {
    final p = offlineProject();
    final s = p.screen('desenho')!.toJson();
    (s['components'] as List).cast<Map>().firstWhere((c) => c['id'] == 'limpar')['buttonStyle'] = 'cornerRadius=30; elevation=6';
    answer = {
      'summary': 'Botão arredondado.',
      'diagnosis': [],
      'changes': ['Limpar com cantos redondos'],
      'parts': [
        {'name': 'desenho', 'json': jsonEncode(s)},
      ],
      'projectJson': '',
    };
    final r = await AiAssistant.ask(p, 'deixe o botão limpar redondo', AiPermissions());
    final q = r.project;
    expect(q.screen('desenho')!.all.firstWhere((c) => c.id == 'limpar').buttonLook, const ButtonLook(radius: 30, elevation: 6));
    expect(q.screen('desenho')!.all.firstWhere((c) => c.id == 'salvar').buttonLook, isNotNull);
    expect((q.themePalette, q.material3), (true, true));
    expect(CodeGen.problems(q), isEmpty);
    expect(AiAssistant.diff(p, q).join(), contains('limpar'), reason: 'a mudança aparece na lista para revisar');
    final locked = await AiAssistant.ask(p, 'deixe o botão limpar redondo', AiPermissions()..layout = false);
    expect(locked.project.screen('desenho')!.all.firstWhere((c) => c.id == 'limpar').buttonLook, isNull);
  });

  testWidgets('sem IA, na tela: arrastar botão e Área de desenho, dar estilo e salvar', (t) async {
    t.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.5;
    addTearDown(t.view.reset);
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.pumpAndSettle();
    }

    Future<void> drop(String name) async {
      final f = find.descendant(of: find.byType(LongPressDraggable<Object>), matching: find.text(name));
      if (f.evaluate().isEmpty) {
        await t.scrollUntilVisible(f, 60,
            scrollable: find.ancestor(of: find.byType(LongPressDraggable<Object>).first, matching: find.byType(Scrollable)).first);
      }
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      final to = t.getCenter(find.byType(PhonePreview));
      final g = await t.startGesture(t.getCenter(f));
      await t.pump(const Duration(milliseconds: 300));
      await g.moveBy(const Offset(30, 0));
      await t.pump();
      await g.moveTo(to);
      await t.pump();
      await g.moveTo(to + const Offset(0, 1));
      await t.pump();
      await g.up();
      await settle();
    }

    Future<void> prop(String label) async {
      final f = find.text(label);
      final row = find.descendant(of: find.byKey(const ValueKey('propList')), matching: find.byType(Scrollable)).first;
      if (f.evaluate().isEmpty) await t.scrollUntilVisible(f, 80, scrollable: row);
      await t.ensureVisible(f.first);
      await t.pumpAndSettle();
      await t.tap(f.first);
      await settle();
    }

    await t.runAsync(() async {
      await t.pumpWidget(const CriadorApp());
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    await t.tap(find.text('Novo projeto'));
    await t.pumpAndSettle();
    await t.tap(find.text('Criar'));
    await settle();
    expect(find.byType(ScreenEditor), findsOneWidget);
    final p = t.widget<ScreenEditor>(find.byType(ScreenEditor)).project;

    await drop('Button');
    await prop('Estilo do botão');
    await t.ensureVisible(find.byKey(const ValueKey('look_Aurora')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('look_Aurora')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('lookSave')));
    await settle();
    await drop('Área de desenho');
    await prop('Espessura');
    await t.tapAt(const Offset(5, 5));
    await settle();
    await prop('Simetria');
    expect(t.takeException(), isNull);

    final all = p.screens.first.all.toList();
    expect(all.firstWhere((c) => c.type == CompType.button).buttonLook, buttonStylePresets[2].$3);
    expect(all.firstWhere((c) => c.type == CompType.drawPad).hint, contains('simetria'));
    expect(CodeGen.problems(p), isEmpty);
    // o que ficou guardado no aparelho é a mesma coisa
    await t.runAsync(() => Storage.instance.save(p));
    final saved = (await t.runAsync(Storage.instance.list))!.firstWhere((x) => x.id == p.id);
    expect(CodeGen.generate(saved), CodeGen.generate(p));
  });

  test('os dois tipos de projeto salvam, exportam em .swb e abrem de novo sem nada que impeça o Sketchware', () async {
    final full = offlineProject()
      ..secondaryColor = 0xFF06B6D4
      ..highContrast = true
      ..nightColor = 0xFF93C5FD;
    final back = viaSwb(full);
    expect(CodeGen.generate(back)['res/values/styles.xml'], CodeGen.generate(full)['res/values/styles.xml']);
    expect(CodeGen.generate(back)['res/values-night/styles.xml'], CodeGen.generate(full)['res/values-night/styles.xml']);
    expect(back.resFiles.keys, isNot(contains('values/criador_tema.xml')));
    for (final p in [simpleProject(), offlineProject(), offlineProject(m3: false)]) {
      expect(CodeGen.problems(p), isEmpty);
      final before = jsonEncode(p.toJson());
      final ex = SketchwareExport.export(p);
      expect(jsonEncode(p.toJson()), before, reason: 'exportar não muda o projeto');
      // só o tema completo não cabe no Sketchware Pro: avisa, e volta inteiro no Criador
      expect(ex.notes, p.material3 ? [contains('só a cor principal')] : isEmpty);
      final d = SketchwareDiagnosis.of(SketchwareImport.fromSwb(ex.swb, 'x.swb'));
      expect([for (final i in d.issues) if (i.level != CompatLevel.info) '$i'], isEmpty);
      await Storage.instance.save(d.project..id = '${p.id}_swb');
      final saved = (await Storage.instance.list()).firstWhere((x) => x.id == '${p.id}_swb');
      // exportar o que voltou dá o mesmo projeto outra vez
      final again = SketchwareExport.export(saved).files, first = SketchwareExport.export(d.project).files;
      expect(again.keys.toSet(), first.keys.toSet());
      expect(SketchwareImport.decrypt(again['data/view']!), SketchwareImport.decrypt(first['data/view']!));
      expect(SketchwareImport.decrypt(again['data/logic']!), SketchwareImport.decrypt(first['data/logic']!));
      final out = Platform.environment['GEN_OUT'];
      if (out != null) (File('$out/swb/${p.id}_${p.material3}.swb')..createSync(recursive: true)).writeAsBytesSync(ex.swb);
    }
  });

  test('projetos para compilar e abrir de verdade', () async {
    final out = Platform.environment['GEN_OUT']; // GEN_OUT=pasta (celular/ = como no aparelho, nuvem/ = Gradle)
    if (out == null) return;
    void write(String dir, Map<String, Object> files) => files.forEach((k, v) {
          final f = File('$out/$dir/$k')..createSync(recursive: true);
          v is String ? f.writeAsStringSync(v) : f.writeAsBytesSync(v as List<int>);
        });
    final all = {
      'offline_m3': offlineProject(),
      'offline_simples': offlineProject(m3: false),
      'ia': AiService.projectFrom(aiAnswer())..setMaterial3(true),
      'swb': viaSwb(offlineProject()),
      'simples_swb': viaSwb(simpleProject()),
      'dinamico': offlineProject()..dynamicColors = true,
    };
    for (final e in all.entries) {
      write('celular/${e.key}', CodeGen.generate(e.value).cast<String, Object>());
      write('nuvem/${e.key}', GradleExport.files(e.value).cast<String, Object>());
    }
  });
}
