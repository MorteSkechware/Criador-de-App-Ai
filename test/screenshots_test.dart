// Gera fotos das telas: SHOTS=/pasta flutter test test/screenshots_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:image/image.dart' as img;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:criador_apps_ia/main.dart';
import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/models/templates.dart';
import 'package:criador_apps_ia/services/logo.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/storage.dart';
import 'package:criador_apps_ia/screens/home_screen.dart';
import 'package:criador_apps_ia/screens/screen_editor.dart';
import 'package:criador_apps_ia/screens/project_screen.dart';
import 'package:criador_apps_ia/screens/build_screen.dart';
import 'package:criador_apps_ia/screens/ai_create_screen.dart';
import 'package:criador_apps_ia/screens/sketchware_screen.dart';
import 'package:criador_apps_ia/screens/team_screen.dart';
import 'package:criador_apps_ia/screens/settings_screen.dart';
import 'package:criador_apps_ia/screens/local_libs_page.dart';
import 'package:criador_apps_ia/services/local_libs.dart';
import 'package:criador_apps_ia/services/github_service.dart';

final fonts = '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}/bin/cache/artifacts/material_fonts';

Future<void> font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

void main() {
  final out = Platform.environment['SHOTS'];
  final key = GlobalKey();
  late Directory tmp;
  late AppProject placar;

  setUpAll(() async {
    if (out == null) return;
    tmp = Directory.systemTemp.createTempSync('shots');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'claude_api_key': 'x'});
    await font('Roboto', ['$fonts/Roboto-Regular.ttf', '$fonts/Roboto-Medium.ttf', '$fonts/Roboto-Bold.ttf']);
    await font('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']);
    await font('monospace', ['/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf']);
    await Storage.instance.init();
    await AiService.instance.load();
    for (final id in ['site', 'notas', 'contador', 'cadastro', 'tarefas']) {
      final t = appTemplates.firstWhere((x) => x.id == id);
      await Storage.instance.save(t.build(switch (id) {
        'tarefas' => 'Minhas Tarefas',
        'cadastro' => 'Cadastro de Clientes',
        'contador' => 'Contador de Água',
        'notas' => 'Bloco de Notas',
        _ => 'Meu Site',
      }));
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    // projeto com blocos e logo
    final p = appTemplates.firstWhere((x) => x.id == 'contador').build('Placar com Blocos');
    final sc = p.screens.first;
    sc.vars.addAll([ScreenVar(kind: VarKind.number, name: 'pontos'), ScreenVar(kind: VarKind.file, name: 'dados', extra: 'placar')]);
    final btn = sc.components.firstWhere((c) => c.id == 'mais');
    btn.events[EventType.click] = [
      AppAction.ofBlock(Block(op: 'increaseInt', params: ['pontos'])),
      AppAction.ofBlock(Block(op: 'ifElse', params: [
        Block(op: '>', params: [Block.variable('pontos', 'd'), '9'])
      ], sub1: [
        AppAction.ofBlock(Block(op: 'doToast', params: ['Você venceu!'])),
        AppAction.ofBlock(Block(op: 'setVarInt', params: ['pontos', '0'])),
      ], sub2: [
        AppAction.ofBlock(Block(op: 'setText', params: ['valor', Block(op: 'toString', params: [Block.variable('pontos', 'd')])])),
      ])),
      AppAction.ofBlock(Block(op: 'fileSetData', params: ['dados', 'pontos', Block(op: 'toString', params: [Block.variable('pontos', 'd')])])),
    ];
    final ic = img.Image(width: 64, height: 64);
    img.fill(ic, color: img.ColorRgb8(124, 77, 255));
    img.fillCircle(ic, x: 32, y: 32, radius: 20, color: img.ColorRgb8(0, 230, 118));
    p.icon = Logo.fromBytes(img.encodePng(ic))!;
    sc.looseBlocks['Ao tocar em mais'] = [
      LooseStack(x: 30, y: 690, actions: [AppAction.ofBlock(Block(op: 'doToast', params: ['Peça solta']))]),
    ];
    placar = p;
    await Storage.instance.save(p);
  });

  testWidgets('fotos', (t) async {
    if (out == null) return;
    t.view.physicalSize = const Size(412 * 2.5, 915 * 2.5);
    t.view.devicePixelRatio = 2.5;
    addTearDown(t.view.reset);
    Directory(out).createSync(recursive: true);
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);

    Future<void> settle() async {
      for (var i = 0; i < 25; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> shot(String name) async {
      await settle();
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await t.runAsync(() async {
        final img = await b.toImage(pixelRatio: 2.5);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    await t.pumpWidget(RepaintBoundary(key: key, child: const CriadorApp()));
    await shot('1_inicio');
    t.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await shot('1b_menu');
    t.state<ScaffoldState>(find.byType(Scaffold).first).closeDrawer();
    await settle();

    final nav = Navigator.of(t.element(find.byType(HomeScreen)));
    Future<void> page(String name, Widget w) async {
      nav.push(MaterialPageRoute<void>(builder: (_) => w));
      await shot(name);
      nav.pop();
      await settle();
    }

    final all = (await t.runAsync(() => Storage.instance.list()))!;
    final tarefas = all.firstWhere((x) => x.name == 'Minhas Tarefas');
    await page('2_editor_tela', ScreenEditor(project: tarefas, screen: tarefas.screens.first));
    // abas do editor como no Sketchware Pro: View / Evento (categorias na lateral) / Componente
    nav.push(MaterialPageRoute<void>(builder: (_) => ScreenEditor(project: placar, screen: placar.screens.first, root: true)));
    await settle();
    await t.tap(find.text('Evento'));
    await shot('2b_editor_evento');
    await t.tap(find.descendant(of: find.byKey(const ValueKey('eventRail')), matching: find.text('View')));
    await shot('2c_editor_evento_view');
    await t.tap(find.text('Componente').last);
    await shot('2d_editor_componente');
    await t.tap(find.byKey(const ValueKey('addComponent')));
    await shot('2e_adicionar_componente');
    await t.tap(find.byKey(const ValueKey('kind:requestNetwork')));
    await shot('2f_adicionar_componente_nome');
    Navigator.of(t.element(find.byKey(const ValueKey('compName')))).pop();
    await settle();
    // componentes novos (Firebase Storage, giroscópio, Bluetooth, localização) na folha de adicionar
    await t.tap(find.byKey(const ValueKey('addComponent')));
    await settle();
    await t.drag(find.byKey(const ValueKey('kind:requestNetwork')), const Offset(0, -500));
    await shot('2e2_adicionar_componente_novos');
    Navigator.of(t.element(find.byKey(const ValueKey('kind:requestNetwork')))).pop();
    await settle();
    // painel de propriedades igual ao do Pro (widget escolhido)
    await t.tap(find.text('View').first);
    await settle();
    (t.state(find.byType(ScreenEditor)) as dynamic).selectForTest('mais');
    await shot('2h_propriedades');
    await t.tap(find.byKey(const ValueKey('seeAll')));
    await shot('2i_propriedades_ver_tudo');
    Navigator.of(t.element(find.byKey(const ValueKey('seeAllList')))).pop();
    await settle();
    // seletor de telas e "Editar tela" (Edit main do Pro)
    await t.tap(find.byKey(const ValueKey('fileName')));
    await shot('2k_seletor_telas');
    await t.tap(find.byKey(const ValueKey('editScreen:main')));
    await shot('2l_editar_tela');
    await t.tap(find.byKey(const ValueKey('optFab')));
    await t.tap(find.byKey(const ValueKey('optStatusBar')));
    await shot('2m_editar_tela_opcoes');
    await t.tap(find.text('Cancelar'));
    await settle();
    await t.tap(find.byKey(const ValueKey('openDesignDrawer')));
    await shot('2g_editor_menu');
    Navigator.of(t.element(find.byKey(const ValueKey('designDrawer')))).pop();
    await settle();
    nav.pop();
    await settle();
    final sc = placar.screens.first;
    final btn = sc.components.firstWhere((c) => c.id == 'mais');
    // bibliotecas locais (pasta de teste com uma biblioteca do Sketchware Pro e uma do Maven)
    final libsDir = Directory.systemTemp.createTempSync('libs_shot');
    LocalLibs.rootOverride = libsDir;
    for (final (n, pkg) in const [('lottie-6.4.0', 'com.airbnb.lottie'), ('circleimageview', 'de.hdodenhof.circleimageview')]) {
      Directory('${libsDir.path}/$n').createSync();
      File('${libsDir.path}/$n/classes.dex').writeAsStringSync('dex');
      File('${libsDir.path}/$n/package.txt').writeAsStringSync(pkg);
    }
    placar.localLibs = ['lottie-6.4.0'];
    await page('2j_bibliotecas_locais', LocalLibsPage(project: placar));
    await page('3_blocos', EventBlocksPage(
        project: placar, screen: sc, title: 'Ao tocar em mais', actions: btn.events[EventType.click]!, onChanged: () {}));
    await page('4_projeto', ProjectScreen(project: placar));
    await page('5_gerar_apk', BuildScreen(project: placar));
    nav.push(MaterialPageRoute<void>(builder: (_) => const AiCreateScreen()));
    await settle();
    await t.enterText(find.byType(TextField).first, 'Um app de receitas com lista de pratos e uma tela de detalhes');
    await shot('6_criar_com_ia');
    nav.pop();
    await settle();
    await page('7_sketchware', const SketchwareScreen());
    await page('7b_configuracoes', const SettingsScreen());
    await page('7c_config_app', const AppSettingsPage());
    final demo = MockClient((r) async {
      final p = r.url.path;
      Object body;
      if (p.endsWith('/contributors')) {
        body = [
          {'login': 'MorteSkechware', 'avatar_url': '', 'contributions': 128, 'html_url': '', 'type': 'User'},
          {'login': 'github-actions[bot]', 'avatar_url': '', 'contributions': 4, 'html_url': '', 'type': 'Bot'},
        ];
      } else if (p.endsWith('/commits')) {
        Map<String, Object> c(String sha, String msg, String date) => {
              'sha': sha, 'html_url': '', 'author': {'login': 'MorteSkechware', 'avatar_url': ''},
              'commit': {'message': msg, 'author': {'name': 'Daniel', 'date': date}},
            };
        body = [
          c('e443158aa', 'README: como funciona e como testar a assinatura dos APKs', '2026-12-11T23:25:00Z'),
          c('ff21ef3aa', 'README: descrição do app com fotos das telas', '2026-12-11T23:19:00Z'),
          c('061c4c7aa', 'Licença: código aberto sob GNU GPL v3.0', '2026-12-11T23:11:00Z'),
          c('1a7734baa', 'v10: área de blocos livre, include, diagnóstico e licença', '2026-12-11T21:50:00Z'),
        ];
      } else {
        body = {'workflow_runs': []};
      }
      return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    });
    nav.push(MaterialPageRoute<void>(builder: (_) => TeamScreen(service: GithubService(client: demo))));
    await shot('8_equipe');
    await t.tap(find.text('Changelog'));
    await shot('9_changelog');
    nav.pop();
    await settle();
  });
}
