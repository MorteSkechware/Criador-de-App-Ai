import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/screens/app_ideas_page.dart';
import 'package:criador_apps_ia/screens/screen_settings_page.dart';
import 'package:criador_apps_ia/services/ai_project_check.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/cloud_build.dart';
import 'package:criador_apps_ia/services/app_ideas.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/storage.dart';
import 'package:criador_apps_ia/widgets/new_screen_dialog.dart';
import 'package:criador_apps_ia/widgets/phone_preview.dart';

/// Resposta no formato que a IA devolve para AiTask.appIdea.
Map<String, dynamic> _resposta() => {
      'name': 'PataDia',
      'tagline': 'Saúde do seu pet em dia',
      'niche': 'Cuidados com pets',
      'description': 'Vacinas, remédios e passeios.',
      'audience': 'Donos de cães e gatos',
      'style': 'Amigável',
      'monetization': 'Grátis + plano família',
      'monetizationDetail': 'R\$ 9,90/mês',
      'features': ['Carteira de vacinas', 'Lembrete de remédio', 'Peso do pet'],
      'screens': [
        {'title': 'Meu pet', 'subtitle': 'Tudo em dia', 'kind': 'dashboard', 'action': 'Registrar', 'highlights': ['Próxima vacina: 18 dias', 'Peso: 8,4 kg', 'Passeios: 11']},
        {'title': 'Agenda', 'subtitle': 'Lembretes', 'kind': 'LIST_FEED', 'action': 'Adicionar', 'highlights': ['Antipulgas', 'Banho', 'Veterinário']},
        {'title': 'Carteira', 'subtitle': 'Histórico', 'kind': 'detail', 'action': 'Exportar', 'highlights': ['V10 em maio', 'Raiva até 2027']},
        {'title': 'Família', 'subtitle': 'Quem cuida', 'kind': 'profile', 'action': 'Convidar', 'highlights': ['Thor', 'Luna']},
      ],
      'paletteId': 'ambar',
      'darkTheme': true,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('criador_ideias');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp.path,
    );
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Storage.instance.init();
    await AiService.instance.load();
  });

  tearDownAll(() => tmp.deleteSync(recursive: true));

  test('sem internet: a ideia usa o pedido (no AppGen o pedido era ignorado)', () {
    final i = AppIdeas.offline('controle de vacinas do meu cachorro com lembretes de remédio');
    expect(i.niche, 'Cuidados com pets');
    expect(i.offline, isTrue);
    expect(i.description.toLowerCase(), contains('vacinas'));
    expect(i.features.join(' ').toLowerCase(), contains('lembretes de remédio'));
    expect(i.name.toLowerCase(), contains('controle'));
    expect(i.screens.map((s) => s.kind), [ScreenKind.dashboard, ScreenKind.feed, ScreenKind.detail, ScreenKind.profile]);
    expect(AppIdeas.offline('"Grana Certa" para meus gastos').name, 'Grana Certa');
    expect(AppIdeas.offline('meus gastos do mês').niche, 'Finanças pessoais');
    // pedidos diferentes, ideias diferentes
    expect(AppIdeas.offline('receitas com o que tem na geladeira').niche, 'Receitas e despensa');
  });

  test('resposta da IA vira ideia (tipos com outros nomes, paleta desconhecida)', () {
    final i = AppIdea.fromJson(_resposta());
    expect(i.name, 'PataDia');
    expect(i.screens[1].kind, ScreenKind.feed);
    expect(i.palette.name, 'Âmbar');
    expect(i.darkTheme, isTrue);
    expect(AppIdea.fromJson({..._resposta(), 'paletteId': 'roxo-neon'}).paletteId, 'indigo');
    expect(AppIdea.fromJson({}).name, 'Meu app');
    // vai e volta igual (ideias salvas)
    final back = AppIdeas.decodeSaved(AppIdeas.encodeSaved([i]));
    expect(jsonEncode(back.single.toJson()), jsonEncode(i.toJson()));
    expect(AppIdeas.decodeSaved('lixo'), isEmpty);
    final prompt = i.toPrompt();
    expect(prompt, contains('Agenda (lista)'));
    expect(prompt, contains('Tema escuro'));
    expect(i.toText(), contains('Como ganha dinheiro: Grátis + plano família. R\$ 9,90/mês'));
  });

  test('IA: tarefa de ideia tem regras e esquema próprios', () {
    expect(AiService.debugRules(AiTask.appIdea), contains('dashboard'));
    final schema = jsonEncode(AiService.debugSchema(AiTask.appIdea));
    for (final k in ['tagline', 'audience', 'monetization', 'highlights', 'ambar', 'darkTheme']) {
      expect(schema, contains(k));
    }
  });

  test('ideia vira projeto: telas ligadas, paleta escura, sem erro no diagnóstico e código Java gerado', () {
    final idea = AppIdea.fromJson(_resposta());
    final p = AppIdeas.buildProject(idea);
    expect(p.screens.map((s) => s.name), ['main', 'agenda', 'carteira', 'familia']);
    expect(p.darkTheme, isTrue);
    expect(p.color, AppPalette.byId('ambar').dark);
    // o botão principal abre a próxima tela
    final main = p.screen('main')!;
    final btn = main.components.firstWhere((c) => c.id == 'principal');
    expect(btn.events[EventType.click]!.single.type, ActionType.goTo);
    expect(btn.events[EventType.click]!.single.screen, 'agenda');
    expect(p.screen('agenda')!.components.any((c) => c.type == CompType.list && c.items.contains('Banho')), isTrue);
    expect(AiProjectCheck.run(p), isEmpty);
    final files = CodeGen.generate(p);
    final java = files.entries.where((e) => e.key.endsWith('.java')).map((e) => '${e.value}').join('\n');
    expect(java, contains('FamiliaActivity'));
    final out = Platform.environment['GEN_OUT']; // GEN_OUT=pasta para testar com javac/aapt2
    if (out != null) {
      for (final kind in ScreenKind.values) {
        final one = AppProject(id: 'k', name: 'Modelo ${kind.label}', packageName: 'com.teste.modelo${kind.name}');
        one.screens
          ..clear()
          ..add(AppIdeas.buildScreen(kind, name: 'main', title: kind.label, subtitle: 'Sub', highlights: ['A: 1', 'B: 2', 'C']));
        one.link();
        for (final e in CodeGen.generate(one).entries) {
          if (e.value is String) (File('$out/${one.packageName}/${e.key}')..createSync(recursive: true)).writeAsStringSync('${e.value}');
        }
      }
      for (final e in files.entries) {
        if (e.value is String) (File('$out/${p.packageName}/${e.key}')..createSync(recursive: true)).writeAsStringSync('${e.value}');
      }
    }
  });

  test('seguir o tema do celular: values-night com o tema escuro e a cor da noite (do AppGen v2)', () {
    final idea = AppIdea.fromJson({..._resposta(), 'followSystem': true, 'darkTheme': false});
    final p = AppIdeas.buildProject(idea);
    final pal = AppPalette.byId('ambar');
    expect(p.followSystemTheme, isTrue);
    expect((p.color, p.nightColor), (pal.light, pal.dark));
    String hex(int c) => CodeGen.hex(c);
    for (final (m3, ax, dayParent, nightParent) in [
      (false, false, 'Theme.Material.Light.DarkActionBar', 'android:style/Theme.Material"'),
      (false, true, 'Theme.MaterialComponents.Light.DarkActionBar', 'parent="Theme.MaterialComponents"'),
      (true, false, 'Theme.Material3.Light', 'Theme.Material3.Dark'),
    ]) {
      p
        ..material3 = m3
        ..useAndroidx = ax;
      final f = CodeGen.generate(p);
      final day = f['res/values/styles.xml'] as String, night = f['res/values-night/styles.xml'] as String;
      expect(day, contains(dayParent));
      expect(night, contains(nightParent));
      expect(day, contains(hex(pal.light)));
      expect(night, contains(hex(pal.dark)));
    }
    // vai e volta no JSON do projeto; desligado não gera values-night
    final back = AppProject.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>);
    expect((back.followSystemTheme, back.nightColor), (true, pal.dark));
    back.followSystemTheme = false;
    expect(CodeGen.generate(back).containsKey('res/values-night/styles.xml'), isFalse);
    // projeto Gradle (.zip) leva os dois e a lista mostra tudo
    p.material3 = false;
    final g = GradleExport.files(p);
    expect(g.containsKey('app/src/main/res/values-night/styles.xml'), isTrue);
    final list = GradleExport.listing(g);
    expect(list.first, isNot(contains('/')));
    expect(list.any((x) => x.startsWith('app/src/main/res/mipmap') && x.endsWith('KB)')), isTrue);
    final out = Platform.environment['GEN_OUT'];
    if (out != null) {
      p.packageName = 'com.teste.seguetema';
      for (final e in CodeGen.generate(p).entries) {
        if (e.value is String) (File('$out/${p.packageName}/${e.key}')..createSync(recursive: true)).writeAsStringSync('${e.value}');
      }
    }
  });

  test('modelos de tela: cada um tem os componentes certos e ids sem repetir', () {
    for (final k in ScreenKind.values) {
      final s = AppIdeas.buildScreen(k, name: 'tela', title: 'Título', highlights: ['Água: 1 L', 'Passos: 3000', 'Sono']);
      final ids = <String>[];
      void walk(List<AppComponent> l) {
        for (final c in l) {
          ids.add(c.id);
          walk(c.children);
        }
      }

      walk(s.components);
      expect(ids.toSet().length, ids.length, reason: k.name);
      if (k == ScreenKind.blank) expect(ids, isEmpty);
    }
    final dash = AppIdeas.buildScreen(ScreenKind.dashboard, name: 'd', title: 'Painel', highlights: ['Água: 1 L']);
    final card = dash.components.firstWhere((c) => c.id == 'numeros').children.single;
    expect(card.children.map((c) => c.text), ['Água', '1 L']);
  });

  testWidgets('tela de ideias: nicho, sem internet, troca paleta, salva e cria o projeto', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.5;
    addTearDown(t.view.reset);
    AppProject? created;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: TextButton(
            onPressed: () async => created = await Navigator.push<AppProject>(ctx, MaterialPageRoute(builder: (_) => const AppIdeasPage())),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('abrir'));
    await t.pumpAndSettle();
    // filtro por categoria: só os nichos de Saúde
    await t.tap(find.widgetWithText(ChoiceChip, 'Saúde'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('niche:financas')), findsNothing);
    await t.tap(find.byKey(const ValueKey('niche:treino')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('ideaAsk')), 'treino de 15 minutos com timer');
    await t.tap(find.byKey(const ValueKey('ideaOffline')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('ideaName')), findsOneWidget);
    await t.scrollUntilVisible(find.byType(PhonePreview), 200, scrollable: find.byType(Scrollable).first);
    expect(find.byType(PhonePreview), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const ValueKey('pal:oceano')), 200, scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const ValueKey('pal:oceano')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ideaDark')));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const ValueKey('ideaFollow')), 200, scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const ValueKey('ideaFollow')));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const ValueKey('ideaSave')), 200, scrollable: find.byType(Scrollable).first);
    await t.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await t.pumpAndSettle();
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('ideaSave')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    expect(AppIdeas.decodeSaved(Storage.instance.settings['appIdeasSaved']), hasLength(1));
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('ideaCreate')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await t.pumpAndSettle();
    expect(created, isNotNull);
    expect(created!.screens, hasLength(4));
    expect(created!.darkTheme, isTrue);
    expect(created!.followSystemTheme, isTrue);
    expect(created!.color, AppPalette.byId('oceano').light);
    expect(created!.nightColor, AppPalette.byId('oceano').dark);
    expect(t.takeException(), isNull);
  });

  testWidgets('prévia: Card e Linear (V) dentro de Linear (H) não quebram (largura infinita) e todos os modelos aparecem', (t) async {
    final cases = <AppComponent>[
      AppComponent(id: 'r1', type: CompType.linearH, children: [AppComponent(id: 'a', type: CompType.card, children: [AppComponent(id: 'x', type: CompType.text, text: 'x')])]),
      AppComponent(id: 'r2', type: CompType.linearH, children: [AppComponent(id: 'b', type: CompType.linearV, weight: 1, children: [AppComponent(id: 'y', type: CompType.text, text: 'y')])]),
    ];
    final screens = [
      for (final k in ScreenKind.values) AppIdeas.buildScreen(k, name: 'main', title: k.label, subtitle: 's', highlights: ['A: 1', 'B: 2', 'C']),
      AppScreen(name: 'main', components: cases),
    ];
    for (final s in screens) {
      final p = AppProject(id: 'x', name: 'x');
      p.screens
        ..clear()
        ..add(s);
      p.link();
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 260, child: PhonePreview(project: p, screen: s))))));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: s.title);
    }
  });

  testWidgets('Nova tela: escolher o modelo Lista e o Drawer, como no Sketchware Pro', (t) async {
    ({String title, ScreenKind kind, ScreenType type, ScreenFeatures features, CustomPreset preset})? r;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: TextButton(onPressed: () async => r = await askNewScreen(ctx), child: const Text('nova')),
        ),
      ),
    ));
    await t.tap(find.text('nova'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('newScreenTitle')), 'Produtos');
    await t.tap(find.byKey(const ValueKey('newScreenFeature:drawer')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('newScreenKind:feed')));
    await t.tap(find.byKey(const ValueKey('newScreenKind:feed')));
    await t.pumpAndSettle();
    await t.tap(find.text('Criar'));
    await t.pumpAndSettle();
    expect(r?.title, 'Produtos');
    expect(r?.kind, ScreenKind.feed);
    expect(r?.features, (statusBar: true, toolbar: true, drawer: true, fab: false));
    // a tela ganha o menu lateral com a Custom View dele, e o Java/XML saem com o DrawerLayout
    final p = AppProject(id: 'd', name: 'D', packageName: 'com.teste.drawer');
    final s = AppIdeas.buildScreen(r!.kind, name: 'produtos', title: r!.title);
    applyScreenFeatures(p, s, r!.features);
    p.screens.add(s);
    p.link();
    expect(s.drawer, 'drawer_produtos');
    expect(p.customView('drawer_produtos'), isNotNull);
    expect(CodeGen.problems(p), isEmpty);
    expect('${CodeGen.generate(p)['res/layout/produtos.xml']}', contains('DrawerLayout'));
  });

  testWidgets('Editar tela igual ao Pro: prévia anima Drawer/FAB/teclado, Drawer liga a Toolbar e aparece o aviso', (t) async {
    final p = AppProject(id: 'e', name: 'E', packageName: 'com.teste.editar');
    final main = AppScreen(name: 'main', title: 'E');
    p.screens.add(main);
    await t.pumpWidget(MaterialApp(home: ScreenSettingsPage(project: p, screen: main)));
    await t.pumpAndSettle();
    double left(String k) => t.getTopLeft(find.byKey(ValueKey(k))).dx - t.getTopLeft(find.byKey(const ValueKey('screenSettingsPreview'))).dx;
    double top(String k) => t.getTopLeft(find.byKey(ValueKey(k))).dy - t.getTopLeft(find.byKey(const ValueKey('screenSettingsPreview'))).dy;
    expect(left('previewDrawer'), lessThan(-50)); // Drawer fora
    expect(find.byKey(const ValueKey('screenSettingsTip')), findsNothing);
    expect(top('previewKeyboard'), lessThan(ScreenFeaturePreview.h)); // teclado "Padrão" aparece
    // tira a Toolbar e liga o Drawer: como no Pro, a Toolbar volta
    await t.tap(find.byKey(const ValueKey('optToolbar')));
    await t.pumpAndSettle();
    expect(top('previewToolbar'), lessThan(0));
    await t.tap(find.byKey(const ValueKey('optDrawer')));
    await t.pumpAndSettle();
    expect(left('previewDrawer'), closeTo(1, 1.5));
    expect(top('previewToolbar'), greaterThan(0));
    expect(find.byKey(const ValueKey('screenSettingsTip')), findsOneWidget);
    // tirar a Toolbar desliga o Drawer
    await t.tap(find.byKey(const ValueKey('optToolbar')));
    await t.pumpAndSettle();
    expect(left('previewDrawer'), lessThan(-50));
    // teclado escondido: some por baixo
    await t.scrollUntilVisible(find.text('Escondido'), 150, scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Escondido'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const ValueKey('screenSettingsPreview')), -150, scrollable: find.byType(Scrollable).first);
    expect(top('previewKeyboard'), greaterThan(ScreenFeaturePreview.h - 2));
    await t.tap(find.byKey(const ValueKey('screenSettingsSave')));
    await t.pumpAndSettle();
    expect(main.drawer, isEmpty);
    expect(main.toolbar, isFalse);
    expect(main.keyboard, 2);
  });

  testWidgets('Nova Custom View: explicação e modelo "Item de lista básico" do Pro (7 TextViews)', (t) async {
    ({String title, ScreenKind kind, ScreenType type, ScreenFeatures features, CustomPreset preset})? r;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: TextButton(onPressed: () async => r = await askNewScreen(ctx, custom: true), child: const Text('nova')),
        ),
      ),
    ));
    await t.tap(find.text('nova'));
    await t.pumpAndSettle();
    expect(find.textContaining('item de lista'), findsWidgets);
    await t.enterText(find.byKey(const ValueKey('newScreenTitle')), 'item_contato');
    await t.tap(find.byKey(const ValueKey('newCustomPreset:listItem')));
    await t.pumpAndSettle();
    await t.tap(find.text('Criar'));
    await t.pumpAndSettle();
    expect(r?.preset, CustomPreset.listItem);
    final c = r!.preset.build();
    expect(c.map((x) => x.id), ['textview1', 'textview2', 'textview3', 'textview4', 'textview5', 'textview6', 'textview7']);
    expect(c.every((x) => x.padding == 8 && x.text == 'TextView'), isTrue);
  });
}
