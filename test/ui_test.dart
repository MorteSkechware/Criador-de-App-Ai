import 'blank_with_title.dart';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:criador_apps_ia/main.dart';
import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/widgets/action_list.dart';
import 'package:criador_apps_ia/widgets/block_translation_page.dart';
import 'package:criador_apps_ia/widgets/blocks_ui.dart';
import 'package:criador_apps_ia/models/templates.dart';
import 'package:criador_apps_ia/screens/build_screen.dart';
import 'package:criador_apps_ia/screens/screen_editor.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/storage.dart';
import 'package:criador_apps_ia/widgets/phone_preview.dart';
import 'package:criador_apps_ia/widgets/save_action.dart';
import 'package:criador_apps_ia/widgets/more_block_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('criador_test');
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

  /// Deixa IO real (arquivos) terminar entre frames.
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pumpAndSettle();
  }

  /// Arrasta um item da paleta (não há mais "tocar para adicionar").
  Future<void> paletteDrop(WidgetTester t, Finder from, Offset to) async {
    if (from.evaluate().isEmpty) {
      // a paleta é uma lista preguiçosa: rola até o item aparecer
      await t.scrollUntilVisible(from, 60,
          scrollable: find.byWidget(t.widget(find.ancestor(of: find.text('Layouts'), matching: find.byType(Scrollable)).first)));
      await t.pumpAndSettle();
    }
    await t.ensureVisible(from);
    await t.pumpAndSettle();
    final g = await t.startGesture(t.getCenter(from));
    await t.pump(const Duration(milliseconds: 300)); // segurar 200 ms, como no Pro
    await g.moveBy(const Offset(30, 0));
    await t.pump();
    await g.moveTo(to);
    await t.pump();
    await g.moveTo(to + const Offset(0, 1));
    await t.pump();
    await g.up();
    await settle(t);
  }

  /// Toca numa propriedade do painel (a lista é horizontal e preguiçosa).
  Future<void> propTap(WidgetTester t, String label) async {
    final f = find.text(label);
    // a lista de propriedades é a única que rola na horizontal
    final row = find.descendant(of: find.byKey(const ValueKey('propList')), matching: find.byType(Scrollable)).first;
    if (f.evaluate().isEmpty) {
      await t.drag(row, const Offset(4000, 0)); // volta ao começo
      await t.pumpAndSettle();
    }
    if (f.evaluate().isEmpty) await t.scrollUntilVisible(f, 80, scrollable: row);
    await t.ensureVisible(f.first);
    await t.pumpAndSettle();
    await t.tap(f.first);
    await settle(t);
  }

  Future<void> big(WidgetTester t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.5;
    addTearDown(t.view.reset);
  }

  testWidgets('preview de todos os modelos sem erro', (t) async {
    await big(t);
    for (final tpl in appTemplates) {
      final p = tpl.build('Teste');
      for (final s in p.screens) {
        await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 240, child: PhonePreview(project: p, screen: s))))));
        expect(t.takeException(), isNull, reason: '${tpl.id}/${s.name}');
      }
    }
  });

  testWidgets('criar app, abrir tela, adicionar componente e ação', (t) async {
    await big(t);
    await big(t);
    await t.runAsync(() async {
      await t.pumpWidget(const CriadorApp());
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    expect(find.byTooltip('Criar app com IA'), findsOneWidget);

    await t.tap(find.text('Novo projeto'));
    await t.pumpAndSettle();
    // sem apps prontos na hora de criar: só o projeto em branco
    expect(find.text('Começar com:'), findsNothing);
    await t.tap(find.text('Criar'));
    await settle(t);
    // como no Sketchware Pro: o projeto novo abre direto no editor (View / Evento / Componente)
    expect(find.byType(ScreenEditor), findsOneWidget);
    expect(find.text('Layouts'), findsOneWidget);

    // arrasta o Botão da paleta para a tela: entra e fica selecionado
    await paletteDrop(t, find.descendant(of: find.byType(LongPressDraggable<Object>), matching: find.text('Button')),
        t.getCenter(find.byType(PhonePreview)));
    final bar = find.textContaining('  ·  Button');
    expect(bar, findsOneWidget);
    final id = (t.widget<Text>(bar).data ?? '').split('  ·  ').first;

    // propriedade "texto" pela barra
    await propTap(t, 'Texto');
    await t.enterText(find.byType(TextField).last, 'Enviar');
    await t.tap(find.byKey(const ValueKey('textOk')));
    await settle(t);
    expect(find.text('ENVIAR'), findsOneWidget);

    // aba Eventos -> evento do botão novo
    await t.tap(find.widgetWithText(Tab, 'Evento'));
    await settle(t);
    await t.tap(find.descendant(of: find.byKey(const ValueKey('eventRail')), matching: find.text('View')));
    await settle(t);
    await t.scrollUntilVisible(find.text(id), 200, scrollable: find.byType(Scrollable).last);
    await t.tap(find.text(id));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('blocksMenu')));
    await t.pumpAndSettle();
    expect(find.text('Gerar blocos com IA'), findsOneWidget);
    await t.tap(find.text('Adicionar ação ou bloco'));
    await t.pumpAndSettle();
    await t.tap(find.text('Mostrar mensagem rápida'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Olá!');
    await t.tap(find.text('Salvar ação'));
    await t.pumpAndSettle();
    expect(find.text('Mensagem: "Olá!"'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('tela inicial: busca e opções do projeto (como Sketchware Pro)', (t) async {
    await big(t);
    await t.runAsync(() async {
      await Storage.instance.save(appTemplates.first.build('Zebra Busca'));
      await Storage.instance.save(appTemplates.first.build('Abelha Busca'));
    });
    await t.runAsync(() async {
      await t.pumpWidget(const CriadorApp());
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    expect(find.byTooltip('Restaurar projetos do Sketchware'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'zebra');
    await t.pumpAndSettle();
    expect(find.text('Zebra Busca'), findsOneWidget);
    expect(find.text('Abelha Busca'), findsNothing);
    await t.tap(find.byTooltip('Opções do projeto').first);
    await t.pumpAndSettle();
    expect(find.text('Configurações do projeto'), findsOneWidget);
    expect(find.text('Assistente IA (arrumar, ajustar, testar)'), findsOneWidget);
    expect(find.text('Excluir projeto'), findsOneWidget);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Menu'));
    await t.pumpAndSettle();
    expect(find.text('Criar app com IA'), findsOneWidget);
    expect(find.text('GitHub'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('Configurações: app settings, aparência e ícone de salvar sem salvamento automático', (t) async {
    await big(t);
    final pr = appTemplates.first.build('Salvar Manual');
    await t.runAsync(() => Storage.instance.save(pr));
    await t.runAsync(() async {
      await t.pumpWidget(const CriadorApp());
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Menu'));
    await t.pumpAndSettle();
    await t.tap(find.text('Configurações'));
    await t.pumpAndSettle();
    expect(find.text('Gerenciadores'), findsOneWidget);
    expect(find.text('Bibliotecas locais'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('set:app')));
    await t.pumpAndSettle();
    expect(find.text('Formato do nome do backup'), findsOneWidget);
    // desliga o salvamento automático
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('opt:autoSave')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    expect(Storage.instance.autoSave, isFalse);
    // formato do backup
    await t.ensureVisible(find.byKey(const ValueKey('opt:backupName')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('opt:backupName')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('backupField')), r'$projectName-$versionCode');
    await t.pumpAndSettle();
    expect(find.textContaining('Meu App-1.criadorapp.json'), findsOneWidget);
    await t.runAsync(() async {
      await t.tap(find.text('Salvar'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    expect(Storage.instance.backupFileName(pr), 'Salvar Manual-${pr.versionCode}');
    // aparência
    await t.ensureVisible(find.byKey(const ValueKey('opt:theme')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('opt:theme')));
    await t.pumpAndSettle();
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('theme:dark')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    expect(Theme.of(t.element(find.text('Configurações do app'))).brightness, Brightness.dark);

    // mudança sem salvar: ponto no ícone; salvar grava
    await t.runAsync(() => Storage.instance.changed(pr));
    await t.pump();
    expect(Storage.instance.isUnsaved(pr), isTrue);
    await t.runAsync(() async {
      await t.pumpWidget(MaterialApp(home: Scaffold(appBar: AppBar(actions: [SaveAction(project: pr)]))));
    });
    await t.pumpAndSettle();
    expect(find.byTooltip('Salvar (há mudanças não salvas)'), findsOneWidget);
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('saveProject')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    expect(Storage.instance.isUnsaved(pr), isFalse);
    expect(find.text('Projeto salvo.'), findsOneWidget);
    // volta ao padrão para os outros testes
    await t.runAsync(() async {
      await Storage.instance.setSetting('autoSave', null);
      await Storage.instance.setSetting('theme', null);
      await Storage.instance.setSetting('backupName', null);
    });
    expect(t.takeException(), isNull);
  });

  testWidgets('tela de build mostra avisos', (t) async {
    await big(t);
    final p = appTemplates.first.build('X');
    p.packageName = 'invalido';
    await t.pumpWidget(MaterialApp(home: BuildScreen(project: p)));
    await t.pumpAndSettle();
    expect(find.textContaining('Pacote inválido'), findsOneWidget);
    expect(find.text('Gerar APK'), findsOneWidget);
  });

  testWidgets('voltar do celular desmarca a peça antes de sair, e a sombra some ao soltar fora (como no Pro)', (t) async {
    await big(t);
    final p = appTemplates.firstWhere((x) => x.id == 'contador').build('Voltar');
    final sc = p.screens.first;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (ctx) => TextButton(
      onPressed: () => Navigator.push(ctx, MaterialPageRoute(builder: (_) => ScreenEditor(project: p, screen: sc))),
      child: const Text('abrir'),
    )))));
    await t.tap(find.text('abrir'));
    await settle(t);
    final st = t.state(find.byType(ScreenEditor)) as dynamic;
    st.selectForTest(sc.components.first.id);
    await t.pump();
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.byType(ScreenEditor), findsOneWidget, reason: 'o 1º voltar só desmarca');
    expect(st.selectedForTest, isNull);
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.byType(ScreenEditor), findsNothing, reason: 'sem nada selecionado, sai');

    // sombra: arrasta Button da paleta até a tela e solta em cima da barra (fora): a sombra some
    await t.tap(find.text('abrir'));
    await settle(t);
    final st2 = t.state(find.byType(ScreenEditor)) as dynamic;
    st2.selectForTest(sc.components.first.id);
    await t.pump();
    final from = find.descendant(of: find.byType(LongPressDraggable<Object>), matching: find.text('TextView'));
    await t.ensureVisible(from);
    await t.pumpAndSettle();
    final g = await t.startGesture(t.getCenter(from));
    await t.pump(const Duration(milliseconds: 300));
    expect(st2.selectedForTest, isNull, reason: 'pegar da paleta desmarca a peça selecionada');
    await g.moveBy(const Offset(30, 0));
    await t.pump();
    final first = find.descendant(
      of: find.byType(PhonePreview),
      matching: find.byWidgetPredicate((w) => w is DragTarget<Object> && w.key != const ValueKey('screenDrop')),
    ).first;
    final to = t.getRect(first).topCenter + const Offset(0, 2);
    await g.moveTo(to);
    await t.pump();
    await g.moveTo(to + const Offset(0, 1));
    await t.pump();
    expect(find.byKey(const ValueKey('dropShadow')), findsOneWidget);
    await g.moveTo(const Offset(200, 10));
    await t.pump();
    await g.up();
    await settle(t);
    expect(find.byKey(const ValueKey('dropShadow')), findsNothing);
  });

  testWidgets('sombra de soltar tem o formato da peça: Linear(V) alta, Linear(H) larga (como no Pro)', (t) async {
    await big(t);
    final p = appTemplates.firstWhere((x) => x.id == 'contador').build('Sombra');
    final sc = p.screens.first;
    await t.pumpWidget(MaterialApp(home: ScreenEditor(project: p, screen: sc)));
    await settle(t);
    final preview = find.byType(PhonePreview);
    final first = find.descendant(
      of: preview,
      matching: find.byWidgetPredicate((w) => w is DragTarget<Object> && w.key != const ValueKey('screenDrop')),
    ).first;
    Future<Size> shadowOf(String palette) async {
      final from = find.descendant(of: find.byType(LongPressDraggable<Object>), matching: find.text(palette));
      if (from.evaluate().isEmpty) {
        await t.scrollUntilVisible(from, palette == 'Button' ? 60 : -60, scrollable: find.ancestor(of: find.byType(LongPressDraggable<Object>).first, matching: find.byType(Scrollable)).first);
        await t.pumpAndSettle();
      }
      await t.ensureVisible(from);
      await t.pumpAndSettle();
      final g = await t.startGesture(t.getCenter(from));
      await t.pump(const Duration(milliseconds: 300));
      await g.moveBy(const Offset(30, 0));
      await t.pump();
      final to = t.getRect(first).topCenter + const Offset(0, 2);
      await g.moveTo(to);
      await t.pump();
      await g.moveTo(to + const Offset(0, 1));
      await t.pump();
      final size = t.getSize(find.byKey(const ValueKey('dropShadow')));
      await g.moveTo(const Offset(200, 10)); // solta na barra de cima: não cria nada
      await t.pump();
      await g.up();
      await settle(t);
      return size;
    }

    final v = await shadowOf('Linear(V)');
    expect(v.height, greaterThan(v.width), reason: 'Linear(V): $v');
    expect(v.height, greaterThan(150), reason: 'Linear(V) vai até o fim da tela (MATCH_PARENT do Pro): $v');
    final h = await shadowOf('Linear(H)');
    expect(h.width, greaterThan(h.height * 3), reason: 'Linear(H): $h');
    final b = await shadowOf('Button');
    expect(b, const Size(50, 30));
  });

  // Daniel (23/12): a lixeira ficava por cima do rodapé da tela e não dava para soltar o botão na linha da mensagem
  testWidgets('arrastar para o rodapé: a lixeira e a IA não tampam, e a sombra não cresce', (t) async {
    await big(t);
    final p = AppProject(id: 'r', name: 'Chat', packageName: 'com.a.chat', freeLayout: true);
    final sc = p.screens.first;
    final row = AppComponent(id: 'linha', type: CompType.linearH, width: 'match', children: [AppComponent(id: 'msg', type: CompType.input, hint: 'Digite', width: '120')]);
    final send = AppComponent(id: 'btn_enviar', type: CompType.button, text: 'Enviar');
    sc.components
      ..clear()
      ..addAll([AppComponent(id: 'corpo', type: CompType.linearV, width: 'match', height: -1), send, row]);
    await t.pumpWidget(MaterialApp(home: ScreenEditor(project: p, screen: sc)));
    await settle(t);
    final area = t.getRect(find.byType(PhonePreview));
    Rect of(AppComponent c) => t.getRect(find.byWidgetPredicate((w) => w is Draggable<Object> && w.data == c).first);
    final button = of(send), line = of(row);
    expect(find.byKey(const ValueKey('aiFloatingButton')), findsOneWidget);
    final g = await t.startGesture(button.centerLeft + const Offset(20, 0));
    await t.pump(const Duration(milliseconds: 700));
    await g.moveBy(const Offset(0, 6));
    await t.pump();
    // passando várias vezes por cima da própria peça a sombra continua do tamanho dela
    for (var i = 0; i < 12; i++) {
      await g.moveTo(button.centerLeft + Offset(20, i.isEven ? 8 : -8));
      await t.pump();
    }
    final shadow = t.getSize(find.byKey(const ValueKey('dropShadow')));
    expect(shadow.height, lessThan(70));
    expect(shadow.width, lessThan(160));
    final trash = t.getRect(find.byKey(const ValueKey('trash')));
    expect(trash.height, lessThan(40));
    expect(t.getRect(find.byType(PhonePreview)), area, reason: 'a tela não pula ao arrastar');
    expect(trash.overlaps(area.deflate(1)), isFalse, reason: 'lixeira $trash, tela $area');
    expect(find.byKey(const ValueKey('aiFloatingButton')), findsNothing);
    final to = Offset(line.right - 40, area.bottom - line.height / 2);
    await g.moveTo(to);
    await t.pump();
    await g.moveTo(to + const Offset(1, 0));
    await t.pump();
    await g.up();
    await settle(t);
    expect(row.children.map((c) => c.id), ['msg', 'btn_enviar']);
    expect(find.text('Excluir'), findsNothing);
    expect(find.byKey(const ValueKey('aiFloatingButton')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('arrastar na tela: mover, trazer novo e excluir', (t) async {
    await big(t);
    final p = appTemplates.firstWhere((x) => x.id == 'contador').build('Arrastar');
    final sc = p.screens.first;
    await t.pumpWidget(MaterialApp(home: ScreenEditor(project: p, screen: sc)));
    await settle(t);
    final ids0 = sc.components.map((c) => c.id).toList();
    final preview = find.byType(PhonePreview);
    Finder targets() => find.descendant(
          of: preview,
          matching: find.byWidgetPredicate((w) => w is DragTarget<Object> && w.key != const ValueKey('screenDrop')),
        );

    Future<void> drag(Finder from, Offset to, {bool longPress = true}) async {
      if (from.evaluate().isEmpty) {
        await t.scrollUntilVisible(from, 60,
            scrollable: find.byWidget(t.widget(find.ancestor(of: find.text('Layouts'), matching: find.byType(Scrollable)).first)));
        await t.pumpAndSettle();
      }
      if (!longPress) {
        await t.ensureVisible(from);
        await t.pumpAndSettle();
      }
      final g = await t.startGesture(t.getCenter(from));
      await t.pump(const Duration(milliseconds: 700)); // segurar, como no Pro (paleta e tela)
      await g.moveBy(const Offset(30, 0)); // começa o arraste
      await t.pump();
      await g.moveTo(to);
      await t.pump();
      await g.moveTo(to + const Offset(0, 1));
      await t.pump();
      await g.up();
      await settle(t);
    }

    // move o último componente para o topo da tela
    final last = ids0.last;
    final firstBox = t.getRect(targets().first);
    await drag(targets().at(ids0.length - 1), firstBox.topCenter + const Offset(0, 2));
    expect(sc.components.first.id, last, reason: sc.components.map((c) => c.id).join(','));

    // arrasta "Campo de texto" da paleta lateral para o topo
    final n = sc.components.length;
    await drag(find.descendant(of: find.byType(LongPressDraggable<Object>), matching: find.text('EditText')),
        t.getRect(targets().first).topCenter + const Offset(0, 2),
        longPress: false);
    expect(sc.components.length, n + 1);
    expect(sc.components.first.type, CompType.input);
    final novo = sc.components.first.id;

    // segura e arrasta para a lixeira (aparece embaixo)
    // segura no próprio campo (ele tem a largura do texto; ao lado dele não é ele)
    final g = await t.startGesture(t.getRect(targets().first).centerLeft + const Offset(20, 0));
    await t.pump(const Duration(milliseconds: 700));
    await g.moveBy(const Offset(0, 5));
    await t.pump();
    final trash = t.getCenter(find.byKey(const ValueKey('trash')));
    await g.moveTo(trash);
    await t.pump();
    await g.moveTo(trash + const Offset(1, 0));
    await t.pump();
    await g.up();
    await settle(t);
    expect(sc.components.length, n);
    expect(sc.components.any((c) => c.id == novo), isFalse);
  });

  testWidgets('layouts: Linear (H) com componente dentro e aviso de excluir some', (t) async {
    await big(t);
    final p = appTemplates.firstWhere((x) => x.id == 'contador').build('Linear');
    final sc = p.screens.first;
    final n = sc.components.length;
    await t.pumpWidget(MaterialApp(home: ScreenEditor(project: p, screen: sc)));
    await settle(t);
    Finder pal(String s) => find.descendant(of: find.byType(LongPressDraggable<Object>), matching: find.text(s));
    // Linear (H) entra no fim e fica selecionado; o Button tocado depois vai para dentro dele
    Finder tgts() => find.descendant(of: find.byType(PhonePreview), matching: find.byWidgetPredicate((w) => w is DragTarget<Object> && w.key != const ValueKey('screenDrop')));
    final lastBox = t.getRect(tgts().last);
    await paletteDrop(t, pal('Linear(H)'), lastBox.bottomCenter - const Offset(0, 3));
    expect(sc.components.length, n + 1);
    final row = sc.components.last;
    expect(row.type, CompType.linearH);
    // alvo vazio dentro do Linear(H): DragTarget mais interno dentro do componente "row"
    final inner = find.descendant(
        of: find.ancestor(of: find.byWidgetPredicate((w) => w is Draggable && w.data == row), matching: find.byType(DragTarget<Object>)).first,
        matching: find.byType(DragTarget<Object>));
    await paletteDrop(t, pal('Button'), t.getCenter(inner.last));
    expect(sc.components.length, n + 1);
    expect(row.children.map((c) => c.type), [CompType.button]);
    expect(sc.find(row.children.first.id), isNotNull);

    // excluir pela lixeira e conferir que o aviso some sozinho
    final s0 = sc.components.length;
    final rowBox = find.descendant(of: find.byType(PhonePreview), matching: find.byWidgetPredicate((w) => w is DragTarget<Object> && w.key != const ValueKey('screenDrop')));
    final g = await t.startGesture(t.getCenter(rowBox.first));
    await t.pump(const Duration(milliseconds: 700));
    await g.moveBy(const Offset(0, 5));
    await t.pump();
    final trash = t.getCenter(find.byKey(const ValueKey('trash')));
    await g.moveTo(trash);
    await t.pump();
    await g.moveTo(trash + const Offset(1, 0));
    await t.pump();
    await g.up();
    await settle(t);
    expect(sc.components.length, s0 - 1);
    expect(find.text('Desfazer'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(find.text('Desfazer'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('vibra ao SEGURAR (200 ms, parado) um widget da paleta e da tela, como no Pro', (t) async {
    await big(t);
    final vib = <int>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('criadorapps/builder'), (c) async {
      if (c.method == 'vibrate') vib.add((c.arguments as Map)['ms'] as int);
      return true;
    });
    final p = appTemplates.firstWhere((x) => x.id == 'contador').build('Vibra');
    final sc = p.screens.first;
    await t.pumpWidget(MaterialApp(home: ScreenEditor(project: p, screen: sc)));
    await settle(t);
    Future<void> hold(Finder f) async {
      final g = await t.startGesture(t.getCenter(f));
      await t.pump(const Duration(milliseconds: 100));
      expect(vib, isEmpty, reason: 'antes de 200 ms ainda não pegou');
      await t.pump(const Duration(milliseconds: 150));
      expect(vib, [100], reason: 'vibra parado, sem precisar mexer o dedo');
      await g.up();
      await settle(t);
      vib.clear();
    }

    await hold(find.descendant(of: find.byType(LongPressDraggable<Object>), matching: find.text('Button')).first);
    final tela = find.descendant(of: find.byType(PhonePreview), matching: find.byType(LongPressDraggable<Object>));
    await hold(tela.first);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('criadorapps/builder'), null);
  });

  testWidgets('paleta: criar um widget, coleção e arrastar para a tela', (t) async {
    await big(t);
    final p = appTemplates.firstWhere((x) => x.id == 'contador').build('Colecao');
    final sc = p.screens.first;
    final n = sc.components.length;
    await t.pumpWidget(MaterialApp(home: ScreenEditor(project: p, screen: sc)));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('createWidget')));
    await settle(t);
    await t.enterText(find.widgetWithText(TextField, 'Nome na coleção'), 'Botão azul');
    await t.tap(find.text('Criar'));
    await settle(t);
    // abriu a aba Coleção com o widget salvo
    final item = find.descendant(of: find.byType(LongPressDraggable<Object>), matching: find.text('Botão azul'));
    expect(item, findsOneWidget);
    // tocar não adiciona nada (só arrastar): pergunta se quer tirar da coleção (segurar agora arrasta, como no Pro)
    await t.tap(item);
    await settle(t);
    expect(find.text('Remover "Botão azul" da coleção?'), findsOneWidget);
    await t.tap(find.text('Cancelar'));
    await settle(t);
    expect(sc.components.length, n);
    final tgts = find.descendant(of: find.byType(PhonePreview), matching: find.byWidgetPredicate((w) => w is DragTarget<Object> && w.key != const ValueKey('screenDrop')));
    await paletteDrop(t, item, t.getRect(tgts.first).topCenter + const Offset(0, 2));
    expect(sc.components.length, n + 1);
    expect(sc.components.first.type, CompType.button);
    // colocar outra cópia: id novo, sem repetir
    await paletteDrop(t, item, t.getRect(tgts.first).topCenter + const Offset(0, 2));
    expect(sc.components.length, n + 2);
    expect(sc.components[0].id == sc.components[1].id, isFalse);
    // volta para os widgets
    await t.tap(find.byKey(const ValueKey('paletteTab0')));
    await settle(t);
    expect(find.text('Layouts'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('painel de propriedades: Básico, Recentes, Eventos, Ver tudo e Converter', (t) async {
    await big(t);
    final p = appTemplates.firstWhere((x) => x.id == 'contador').build('Props');
    final sc = p.screens.first;
    final c = sc.all.firstWhere((x) => x.type == CompType.text);
    await t.pumpWidget(MaterialApp(home: ScreenEditor(project: p, screen: sc)));
    await settle(t);
    await t.tap(find.descendant(of: find.byType(PhonePreview), matching: find.text(c.text)).first);
    await settle(t);
    expect(find.text('Básico'), findsOneWidget);
    // Ver tudo → Rotação
    await t.tap(find.byKey(const ValueKey('seeAll')));
    await settle(t);
    await t.ensureVisible(find.text('Rotação').last);
    await settle(t);
    await t.tap(find.text('Rotação').last);
    await settle(t);
    await t.enterText(find.byKey(const ValueKey('numField')), '15');
    await t.tap(find.byKey(const ValueKey('numOk')));
    await settle(t);
    expect(c.rotation, 15);
    Navigator.of(t.element(find.text('Rotação').last)).pop();
    await settle(t);
    // aparece em Recentes
    await t.tap(find.byKey(const ValueKey('propTab1')));
    await settle(t);
    expect(find.text('Rotação'), findsOneWidget);
    expect(find.text('Largura'), findsNothing);
    // Tamanho do texto: janela compacta (não ocupa a tela toda) e atalhos
    await t.tap(find.byKey(const ValueKey('propTab0')));
    await settle(t);
    await propTap(t, 'Tamanho do texto');
    // balão pequeno: largura fixa, menos de 40% da altura, com exemplo do texto
    final box = t.getSize(find.descendant(of: find.byKey(const ValueKey('propDialog')), matching: find.byType(Material)).first);
    expect(box.height, lessThan(t.view.physicalSize.height / t.view.devicePixelRatio * 0.4));
    expect(find.descendant(of: find.byKey(const ValueKey('numPreview')), matching: find.text(c.text)), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('numField')), '19');
    await t.tap(find.byKey(const ValueKey('numPlus')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('numOk')));
    await settle(t);
    expect(c.textSize, 20);
    // Converter TextView → Button
    await propTap(t, 'Converter');
    await t.tap(find.textContaining('(Button)').first);
    await settle(t);
    expect(c.type, CompType.button);
    // Margem com um valor por lado (como no Sketchware): desmarca "todos os lados"
    await propTap(t, 'Margem');
    await t.tap(find.byKey(const ValueKey('sidesAll')));
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('side:1')), '20');
    await t.tap(find.byKey(const ValueKey('sidesOk')));
    await settle(t);
    expect(c.marginSides, [8, 20, 8, 8]);
    expect(CodeGen.layout(p, sc), contains('android:layout_marginTop="20dp"'));
    // Gravidade com caixas: fim + centro vertical
    await propTap(t, 'Gravidade');
    await t.tap(find.byKey(const ValueKey('grav:end')));
    await t.tap(find.byKey(const ValueKey('grav:center_vertical')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('gravOk')));
    await settle(t);
    expect(c.align, 'end|center_vertical');
    expect(CodeGen.layout(p, sc), contains('android:gravity="end|center_vertical"'));
    // Altura: match_parent
    await propTap(t, 'Altura');
    await t.tap(find.byKey(const ValueKey('choice:match')));
    await settle(t);
    expect(c.height, -1);
    expect(CodeGen.layout(p, sc), contains('android:layout_height="match_parent"'));
    // Eventos do botão
    await t.tap(find.byKey(const ValueKey('propTab2')));
    await settle(t);
    expect(find.text(EventType.click.label), findsOneWidget);
    expect(CodeGen.layout(p, sc), contains('android:rotation="15"'));
    expect(t.takeException(), isNull);
  });

  testWidgets('blocos: adicionar pela paleta e editar valor', (t) async {
    await big(t);
    final p = appTemplates.first.build('Blocos');
    final sc = p.screens.first;
    sc.vars.add(ScreenVar(kind: VarKind.number, name: 'pontos'));
    await t.pumpWidget(MaterialApp(home: ScreenEditor(project: p, screen: sc)));
    await settle(t);
    await t.tap(find.text('Evento'));
    await settle(t);
    await t.tap(find.textContaining('onCreate').first);
    await settle(t);
    await t.tap(find.byKey(const ValueKey('blocksMenu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Adicionar ação ou bloco'));
    await settle(t);
    await t.tap(find.text('Blocos (peças de encaixar)'));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('cat:Componentes')).last);
    await settle(t);
    await t.tap(find.text('mensagem rápida'));
    await settle(t);
    await t.enterText(find.byType(TextField).first, 'Olá blocos');
    await t.tap(find.text('Pronto'));
    await settle(t);
    expect(sc.onOpen.single.block!.op, 'doToast');
    expect(sc.onOpen.single.block!.params.first, 'Olá blocos');
    expect(find.byType(BlockView), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('meus blocos: criar bloco novo à mão e usar', (t) async {
    await big(t);
    final p = appTemplates.first.build('Meus');
    final sc = p.screens.first;
    await t.pumpWidget(MaterialApp(home: ScreenEditor(project: p, screen: sc)));
    await settle(t);
    await t.tap(find.text('Evento'));
    await settle(t);
    await t.tap(find.textContaining('onCreate').first);
    await settle(t);
    await t.tap(find.byKey(const ValueKey('blocksMenu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Adicionar ação ou bloco'));
    await settle(t);
    await t.tap(find.text('Blocos (peças de encaixar)'));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('cat:Meus blocos')).last);
    await settle(t);
    await t.tap(find.text('Novo bloco'));
    await settle(t);
    Finder field(String label) => find.widgetWithText(TextField, label);
    await t.enterText(field('Nome (no código)'), 'avisar');
    await t.enterText(field('Texto do bloco'), 'avisar %s');
    await t.ensureVisible(field('Código Java'));
    await t.pumpAndSettle();
    await t.enterText(field('Código Java'), 'Toast.makeText(getApplicationContext(), {0}, Toast.LENGTH_LONG).show();');
    await t.pump();
    await t.ensureVisible(find.text('Salvar bloco'));
    await t.tap(find.text('Salvar bloco'));
    await settle(t);
    expect(p.customBlocks.single.name, 'avisar');
    await t.tap(find.text('avisar'));
    await settle(t);
    await t.enterText(find.byType(TextField).first, 'Oi');
    await t.tap(find.text('Pronto'));
    await settle(t);
    expect(sc.onOpen.single.block!.op, 'avisar');
    expect(CodeGen.activity(p, sc), contains('Toast.makeText(getApplicationContext(), "Oi", Toast.LENGTH_LONG).show();'));
    expect(t.takeException(), isNull);
  });

  testWidgets('seletor de telas: View / Custom View e criar Custom View', (t) async {
    await big(t);
    final p = appTemplates.first.build('Telas');
    final sc = p.screens.first;
    await t.pumpWidget(MaterialApp(home: ScreenEditor(project: p, screen: sc)));
    await settle(t);
    await t.tap(find.text('${sc.name}.xml').last);
    await settle(t);
    expect(find.text('${sc.activity}.java'), findsOneWidget);
    await t.tap(find.text('Custom View'));
    await settle(t);
    await t.tap(find.text('Nova Custom View'));
    await settle(t);
    await t.enterText(find.byType(TextField).last, 'item contato');
    await t.tap(find.text('Criar'));
    await settle(t);
    expect(p.customViews.single.name, 'itemcontato');
    expect(find.textContaining('Custom View'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('More Block: criar com variáveis e usar na paleta', (t) async {
    await big(t);
    final p = appTemplates.first.build('Mais');
    final sc = p.screens.first;
    await t.pumpWidget(MaterialApp(home: ScreenEditor(project: p, screen: sc)));
    await settle(t);
    await t.tap(find.text('Evento'));
    await settle(t);
    await t.tap(find.descendant(of: find.byKey(const ValueKey('eventRail')), matching: find.text('More Block')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('addEvent')));
    await settle(t);
    await t.enterText(find.byKey(const ValueKey('mbName')), 'saudar');
    await settle(t);
    Future<void> addPart(String key, String name) async {
      await t.ensureVisible(find.byKey(ValueKey(key)));
      await t.tap(find.byKey(ValueKey(key)));
      await settle(t);
      await t.enterText(find.descendant(of: find.byKey(const ValueKey('propDialog')), matching: find.byType(TextField)), name);
      await t.tap(find.byKey(const ValueKey('textOk')));
      await settle(t);
    }

    await addPart('mbAdd:b', 'nome');
    await addPart('mbAdd:label', 'com');
    await addPart('mbAdd:s', 'texto');
    Future<void> top() async {
      await t.drag(find.byType(ListView).first, const Offset(0, 3000));
      await settle(t);
    }

    await top();
    // mover o texto "com" para o fim e trazer de volta
    await t.tap(find.byKey(const ValueKey('mbPart1')));
    await settle(t);
    await t.tap(find.text('Mover para a direita'));
    await settle(t);
    await top();
    await t.tap(find.byKey(const ValueKey('mbPart2')));
    await settle(t);
    await t.tap(find.text('Mover para a esquerda'));
    await settle(t);
    await top();
    // renomear o parâmetro
    await t.tap(find.byKey(const ValueKey('mbPart0')));
    await settle(t);
    await t.tap(find.text('Renomear'));
    await settle(t);
    await t.enterText(find.descendant(of: find.byKey(const ValueKey('propDialog')), matching: find.byType(TextField)), 'ligado');
    await t.tap(find.byKey(const ValueKey('textOk')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('mbSave')));
    await settle(t);
    expect(sc.funcs.single.spec, 'saudar %b.ligado com %s.texto');
    expect(sc.funcs.single.returns, '');
    expect(CodeGen.problems(p), isEmpty);
    // abriu o corpo do More Block: usa o bloco na paleta (categoria More Blocks)
    await t.tap(find.byKey(const ValueKey('blocksMenu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Adicionar ação ou bloco'));
    await settle(t);
    await t.tap(find.text('Blocos (peças de encaixar)'));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('cat:More Blocks')).last);
    await settle(t);
    expect(find.byType(BlockView), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('More Block que devolve valor: paleta de valores e "devolver"', (t) async {
    await big(t);
    final p = appTemplates.first.build('Devolve');
    final sc = p.screens.first;
    final f = ScreenFunc(name: 'dobro', spec: 'dobro %d.x', returns: 'd');
    sc.funcs.add(f);
    // na paleta de valores aparece o More Block; na de peças do corpo aparece o "devolver" de número
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: BlockPalette(screen: sc, project: p, reporter: true, args: moreBlockArgs(f), onPick: (_) {}))));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('cat:More Blocks')).last);
    await settle(t);
    expect(find.text('dobro'), findsOneWidget);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: BlockPalette(screen: sc, project: p, args: moreBlockArgs(f), onPick: (_) {}))));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('cat:More Blocks')).last);
    await settle(t);
    expect(find.text('devolver'), findsOneWidget);
    // corpo: devolver x * 2; uso: mensagem com dobro de 21
    f.actions.add(AppAction.ofBlock(Block(op: 'funcReturnNum', params: [
      Block(op: '*', params: [Block(op: 'getArg', spec: 'x', type: 'd'), '2'])
    ])));
    sc.onOpen.add(AppAction.ofBlock(Block(op: 'doToast', params: [Block.func('dobro %d.x', returns: 'd')..params[0] = '21'])));
    expect(CodeGen.problems(p), isEmpty);
    final j = CodeGen.activity(p, sc);
    expect(j, contains('public double _dobro(final double _x) {'));
    expect(j, contains('if (true) return (_x * 2);'));
    expect(j, contains('_fmt(_dobro(21))'));
    // "devolver" fora de More Block é avisado
    sc.onOpen.add(AppAction.ofBlock(Block(op: 'funcReturnNum', params: ['1'])));
    expect(CodeGen.problems(p).join(), contains('só funciona dentro de um More Block'));
    expect(t.takeException(), isNull);
  });

  testWidgets('paleta: busca e coleção de blocos', (t) async {
    await big(t);
    final p = appTemplates.first.build('Coleção');
    final sc = p.screens.first;
    sc.onOpen.add(AppAction.ofBlock(Block(op: 'doToast', params: ['guardado'])));
    await t.pumpWidget(MaterialApp(home: ScreenEditor(project: p, screen: sc)));
    await settle(t);
    await t.tap(find.text('Evento'));
    await settle(t);
    await t.tap(find.textContaining('onCreate').first);
    await settle(t);
    // arrastar a peça até "Coleção" no menu de cima (como no Sketchware Pro)
    final g = await t.startGesture(t.getCenter(find.byType(BlockView).first));
    await t.pump(const Duration(milliseconds: 400));
    await g.moveBy(const Offset(0, 30));
    await t.pump();
    await g.moveTo(t.getCenter(find.byKey(const ValueKey('topMenu:collection'))));
    await t.pump();
    await g.moveBy(const Offset(1, 1));
    await t.pump();
    await g.up();
    await settle(t);
    await t.enterText(find.byType(TextField).last, 'meu aviso');
    await t.pump(); // o botão Salvar liga quando há um nome
    await t.tap(find.text('Salvar'));
    await settle(t);
    expect(Storage.instance.collection.first['name'], 'meu aviso');
    // usa da coleção
    await t.tap(find.byKey(const ValueKey('blocksMenu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Adicionar ação ou bloco'));
    await settle(t);
    await t.tap(find.text('Blocos (peças de encaixar)'));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('cat:Coleção')).last);
    await settle(t);
    expect(find.text('meu aviso'), findsOneWidget);
    await t.tap(find.byType(BlockView).last);
    await settle(t);
    if (find.text('Pronto').evaluate().isNotEmpty) {
      await t.tap(find.text('Pronto'));
      await settle(t);
    }
    expect(sc.onOpen.length, 2);
    expect(sc.onOpen.last.block!.params.first, 'guardado');
    // busca
    await t.tap(find.byKey(const ValueKey('blocksMenu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Adicionar ação ou bloco'));
    await settle(t);
    await t.tap(find.text('Blocos (peças de encaixar)'));
    await settle(t);
    await t.enterText(find.widgetWithText(TextField, 'Buscar…').last, 'arquivo');
    await settle(t);
    expect(find.byType(BlockView), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('editor de blocos: paleta embaixo, arrastar, código, desfazer e coleção editável', (t) async {
    await big(t);
    final p = appTemplates.first.build('Arrastar');
    final sc = p.screens.first;
    sc.onOpen
      ..clear()
      ..add(AppAction.ofBlock(Block(op: 'doToast', params: ['oi'])));
    await t.pumpWidget(MaterialApp(home: ScreenEditor(project: p, screen: sc)));
    await settle(t);
    await t.tap(find.text('Evento'));
    await settle(t);
    await t.tap(find.textContaining('onCreate').first);
    await settle(t);
    // a paleta já vem aberta à direita; o botão fecha e abre de novo
    expect(find.byType(BlockPalette), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('paletteFab')));
    await settle(t);
    expect(find.byType(BlockPalette), findsNothing);
    await t.tap(find.byKey(const ValueKey('paletteFab')));
    await settle(t);
    expect(find.byType(BlockPalette), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('cat:Controle')).last);
    await settle(t);
    // segura e arrasta um bloco da paleta até o fim da pilha
    final from = find.descendant(of: find.byType(BlockPalette), matching: find.byType(BlockView)).first;
    // encaixe por proximidade (como no Sketchware Pro): solta com o canto da peça logo abaixo da última da pilha
    final last = find.descendant(of: find.byType(ActionListEditor).first, matching: find.byType(BlockView)).last;
    final to = t.getBottomLeft(last) + const Offset(25, 24);
    final g = await t.startGesture(t.getCenter(from));
    await t.pump(const Duration(milliseconds: 300));
    await g.moveTo(to + const Offset(0, 4));
    await t.pump();
    await g.moveTo(to);
    await t.pump();
    await g.up();
    await settle(t);
    expect(sc.onOpen.length, 2);
    // código dos blocos
    await t.tap(find.byTooltip('Ver código dos blocos'));
    await settle(t);
    expect(find.text('Code Viewer'), findsOneWidget);
    expect(find.textContaining('Toast'), findsWidgets);
    await t.pageBack();
    await settle(t);
    // desfazer / refazer
    await t.tap(find.byTooltip('Desfazer'));
    await settle(t);
    expect(sc.onOpen.length, 1);
    await t.tap(find.byTooltip('Refazer'));
    await settle(t);
    expect(sc.onOpen.length, 2);
    // salvar a pilha toda na coleção e editar os comandos lá
    final g2 = await t.startGesture(t.getCenter(find.descendant(of: find.byType(ActionListEditor).first, matching: find.byType(BlockView)).first));
    await t.pump(const Duration(milliseconds: 400));
    await g2.moveBy(const Offset(0, 30));
    await t.pump();
    await g2.moveTo(t.getCenter(find.byKey(const ValueKey('topMenu:collection'))));
    await t.pump();
    await g2.moveBy(const Offset(1, 1));
    await t.pump();
    await g2.up();
    await settle(t);
    await t.enterText(find.byType(TextField).last, 'pilha');
    await t.pump(); // o botão Salvar liga quando há um nome
    await t.tap(find.text('Salvar'));
    await settle(t);
    expect(Storage.instance.collectionActions(0).length, 2);
    // 🔖 abre o painel "Minha coleção" à direita (como o Pro); Configurações abre a página
    await t.tap(find.byTooltip('Minha coleção de blocos'));
    await settle(t);
    expect(find.byKey(const ValueKey('sidePanel')), findsOneWidget);
    expect(find.byKey(const ValueKey('sideItem:0')), findsOneWidget);
    await t.tap(find.text('Configurações'));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('coll:0')));
    await settle(t);
    await t.longPress(find.descendant(of: find.byType(ActionListEditor).first, matching: find.byType(BlockView)).first);
    await settle(t);
    await t.tap(find.text('Excluir'));
    await settle(t);
    expect(Storage.instance.collectionActions(0).length, 1);
    // adicionar variável pela paleta
    await t.pageBack();
    await settle(t);
    await t.pageBack();
    await settle(t);
    await t.tap(find.byKey(const ValueKey('cat:Variáveis')).last);
    await settle(t);
    final before = sc.vars.length;
    await t.tap(find.byKey(const ValueKey('addVar')).last);
    await settle(t);
    await t.enterText(find.byType(TextField).last, 'pontos');
    await t.tap(find.text('Adicionar'));
    await settle(t);
    expect(sc.vars.length, before + 1);
    expect(sc.vars.last.kind, VarKind.number);
    await t.tap(find.text('Personalizada')); // paleta lateral (nome curto)
    await settle(t);
    final dlg = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
    await t.enterText(dlg.at(1), 'File');
    await t.enterText(dlg.at(2), 'arquivo');
    await t.enterText(dlg.at(3), 'new File("a.txt")');
    await t.tap(find.text('Adicionar'));
    await settle(t);
    expect(sc.vars.last.declaration, 'private File arquivo = new File("a.txt");');
    expect(t.takeException(), isNull);
  });

  test('tradução dos blocos: automática e validação dos encaixes', () {
    expect(autoTranslateSpec('copy dir path %s to path %s'), 'copiar pasta caminho %s para caminho %s');
    expect(autoTranslateSpec('rename file path %s to %s'), 'renomear arquivo caminho %s para %s');
    expect(looksEnglish('copy dir path %s to path %s'), isTrue);
    expect(looksEnglish('repetir %d'), isFalse);
    expect(checkBlockLabel('a %s b %d', 'x %s y %d'), isNull);
    expect(checkBlockLabel('a %s b %d', 'x %d y %s'), isNotNull);
    expect(checkBlockLabel('a %s', 'x'), isNotNull);
  });

  testWidgets('tradução dos blocos: muda o texto da peça, não o código', (t) async {
    await big(t);
    final p = appTemplates.first.build('Tradução');
    blockLabels.clear();
    await t.pumpWidget(MaterialApp(home: BlockTranslationPage(project: p)));
    await settle(t);
    await t.enterText(find.byType(TextField).first, 'mensagem rápida');
    await settle(t);
    await t.tap(find.byKey(const ValueKey('tr:doToast')));
    await settle(t);
    final f = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
    await t.enterText(f, 'mensagem curta');
    await t.tap(find.text('Salvar'));
    await settle(t);
    expect(find.text('Mantenha os encaixes na ordem: %s'), findsNothing);
    expect(find.textContaining('encaixe'), findsWidgets); // erro: falta o %s
    await t.enterText(f, 'aviso rápido %s');
    await t.tap(find.text('Salvar'));
    await settle(t);
    expect(blockLabels['doToast'], 'aviso rápido %s');
    expect(Block(op: 'doToast', params: ['oi']).render(), 'aviso rápido [oi]');
    blockLabels.clear();
    expect(t.takeException(), isNull);
  });

  testWidgets('menu da tela: código-fonte e editor XML direto', (t) async {
    await big(t);
    final p = blankWithTitle('Xml');
    final sc = p.screens.first;
    await t.pumpWidget(MaterialApp(home: ScreenEditor(project: p, screen: sc)));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('openDesignDrawer')));
    await settle(t);
    await t.scrollUntilVisible(find.text('Mostrar código-fonte'), 120,
        scrollable: find.descendant(of: find.byKey(const ValueKey('designDrawer')), matching: find.byType(Scrollable)));
    await Scrollable.ensureVisible(t.element(find.text('Mostrar código-fonte')), alignment: 0.5);
    await settle(t);
    await t.tap(find.text('Mostrar código-fonte'));
    await settle(t);
    expect(find.text('Code Viewer'), findsOneWidget);
    expect(find.text('${sc.activity}.java'), findsOneWidget);
    await t.pageBack();
    await settle(t);
    await t.tap(find.byKey(const ValueKey('openDesignDrawer')));
    await settle(t);
    await t.scrollUntilVisible(find.text('Editor XML direto'), 120,
        scrollable: find.descendant(of: find.byKey(const ValueKey('designDrawer')), matching: find.byType(Scrollable)));
    await Scrollable.ensureVisible(t.element(find.text('Editor XML direto')), alignment: 0.5);
    await settle(t);
    await t.tap(find.text('Editor XML direto'));
    await settle(t);
    final f = find.byKey(const ValueKey('xmlField'));
    final xml = (t.widget(f) as TextField).controller!.text;
    final first = sc.components.first;
    expect(xml, contains('@+id/${first.id}'));
    // layout livre: a raiz não tem padding; insere logo depois da tag da raiz
    await t.enterText(f, xml.replaceFirst(
        '    android:orientation="vertical">', '    android:orientation="vertical">\n<TextView android:id="@+id/novo_texto" android:text="Feito no XML" />'));
    await settle(t);
    await t.tap(find.byTooltip('Desfazer'));
    await settle(t);
    expect((t.widget(f) as TextField).controller!.text, xml);
    await t.tap(find.byTooltip('Refazer'));
    await settle(t);
    await t.tap(find.byTooltip('Salvar'));
    await settle(t);
    expect(sc.components.first.id, 'novo_texto');
    expect(sc.components.first.text, 'Feito no XML');
    expect(sc.components[1].id, first.id);
    await t.pageBack();
    await settle(t);
    expect(find.text('Sair sem salvar?'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('editor igual ao Sketchware Pro: arrastar para o lado troca View / Evento / Componente', (t) async {
    await big(t);
    final p = appTemplates.firstWhere((x) => x.id == 'contador').build('Abas');
    final sc = p.screens.first;
    await t.pumpWidget(MaterialApp(home: ScreenEditor(project: p, screen: sc, root: true)));
    await settle(t);
    // arrasta o celular para a esquerda: vai para Evento
    await t.fling(find.byType(PhonePreview), const Offset(-400, 0), 1500);
    await settle(t);
    expect(find.byKey(const ValueKey('eventRail')), findsOneWidget);
    expect(find.textContaining('onCreate'), findsOneWidget);
    // categoria View mostra o evento principal dos botões
    await t.tap(find.descendant(of: find.byKey(const ValueKey('eventRail')), matching: find.text('View')));
    await settle(t);
    expect(find.text('mais'), findsOneWidget);
    // mais um arraste: Componente, com o botão + que abre "Adicionar componente"
    await t.fling(find.text('mais'), const Offset(-400, 0), 1500);
    await settle(t);
    await t.tap(find.byKey(const ValueKey('addComponent')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('kind:timer')));
    await settle(t);
    await t.tap(find.text('Adicionar'));
    await settle(t);
    expect(sc.vars.single.kind, VarKind.timer);
    expect(find.text('Timer'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
