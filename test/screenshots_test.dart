// Gera fotos das telas: SHOTS=/pasta flutter test test/screenshots_test.dart
import 'dart:io';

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

const fonts = '/tmp/claude-0/s/711247630191/scratchpad/flutter/bin/cache/artifacts/material_fonts';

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

    await t.tap(find.text('Minhas Tarefas'));
    await settle();
    await shot('2_projeto');

    await t.tap(find.text('main · tela inicial'));
    await shot('3_editor_tela');

    await t.ensureVisible(find.text('adicionar').last);
    await settle();
    await t.tap(find.text('adicionar').last);
    await shot('4_componente');

    await t.tap(find.textContaining('Se "'));
    await shot('5_acao_se');
    await t.pageBack();
    await settle();
    await t.pageBack();
    await settle();
    await t.pageBack();
    await settle();

    await t.tap(find.byIcon(Icons.android).first);
    await shot('6_gerar_apk');
    await t.pageBack();
    await settle();
    await t.pageBack();
    await settle();

    await t.tap(find.text('Criar app com IA'));
    await settle();
    await t.enterText(find.byType(TextField).first, 'Um app de receitas com lista de pratos e uma tela de detalhes');
    await shot('7_criar_com_ia');
    await t.pageBack();
    await settle();

    await t.tap(find.text('Novo app'));
    await shot('8_novo_app');
    await t.tapAt(const Offset(200, 60));
    await settle();

    await shot('9_inicio_logo');
    await t.tap(find.text('Placar com Blocos'));
    await shot('10_projeto_logo');
    await t.tap(find.text('main · tela inicial'));
    await settle();
    await t.ensureVisible(find.text('mais').last);
    await settle();
    await t.tap(find.text('mais').last);
    await settle();
    await t.ensureVisible(find.text('Ao tocar'));
    await shot('11_blocos');
    await t.ensureVisible(find.text('Adicionar ação ou bloco').first);
    await settle();
    await t.tap(find.text('Adicionar ação ou bloco').first);
    await settle();
    await t.tap(find.text('Blocos (peças de encaixar)'));
    await shot('12_paleta_blocos');
    await t.tap(find.byKey(const ValueKey('cat:Views')));
    await shot('13_paleta_views');
    await t.tap(find.text('definir texto').first);
    await shot('14_editar_bloco');
    for (var i = 0; i < 4; i++) {
      await t.pageBack();
      await settle();
    }
    await t.tap(find.text('Projetos do Sketchware'));
    await shot('15_sketchware');
  });
}
