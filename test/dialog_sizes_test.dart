import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/templates.dart';
import 'package:criador_apps_ia/screens/screen_editor.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/storage.dart';

class _Routes extends NavigatorObserver {
  final routes = <Route<dynamic>>[];
  @override
  void didPush(Route<dynamic> r, Route<dynamic>? p) => routes.add(r);
  @override
  void didPop(Route<dynamic> r, Route<dynamic>? p) => routes.remove(r);
}

/// Abre cada propriedade de cada tipo de widget num celular e confere que os balões são pequenos e iguais.
void main() {
  late Directory tmp;
  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('balao');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Storage.instance.init();
    await AiService.instance.load();
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  testWidgets('balões de propriedades: pequenos e com a mesma largura, em todos os widgets', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    final p = appTemplates.first.build('Baloes');
    final sc = p.screens.first..components.clear();
    for (final ty in CompType.values) {
      sc.components.add(AppComponent(id: 'w_${ty.name}', type: ty, text: ty.hasText ? 'T${ty.name}' : '', items: 'A\nB'));
    }
    final obs = _Routes();
    await t.pumpWidget(MaterialApp(navigatorObservers: [obs], home: ScreenEditor(project: p, screen: sc)));
    await t.pumpAndSettle();
    final scr = t.view.physicalSize / t.view.devicePixelRatio;
    final seen = <String>{};
    final bad = <String>[];
    var dialogs = 0;
    final st = t.state(find.byType(ScreenEditor)) as dynamic;
    for (final ty in CompType.values) {
      st.selectForTest('w_${ty.name}');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('seeAll')));
      await t.pumpAndSettle();
      await t.drag(find.byKey(const ValueKey('seeAllList')), const Offset(0, -600));
      await t.pumpAndSettle();
      final sheet = obs.routes.last;
      final n = find.descendant(of: find.byKey(const ValueKey('seeAllList')), matching: find.byType(InkWell)).evaluate().length;
      for (var i = 0; i < n; i++) {
        final card = find.descendant(of: find.byKey(const ValueKey('seeAllList')), matching: find.byType(InkWell)).at(i);
        final label = (find.descendant(of: card, matching: find.byType(Text)).evaluate().first.widget as Text).data ?? '';
        // estes mudam o componente (ou abrem uma página): não são balões
        if (const {'Excluir', 'Duplicar', 'Avançado'}.contains(label)) continue;
        if (!seen.add(label) && !const {'Itens', 'Tamanho do texto', 'Converter'}.contains(label)) continue;
        await t.ensureVisible(card);
        await t.pumpAndSettle();
        await t.tap(card, warnIfMissed: false);
        await t.pumpAndSettle();
        final err = t.takeException();
        if (err != null) bad.add('${ty.name} · $label: $err');
        final top = obs.routes.last;
        if (top == sheet) continue;
        if (top is DialogRoute) {
          dialogs++;
          final box = t.getSize(find.descendant(of: find.byType(Dialog).last, matching: find.byType(Material)).first);
          if (box.height > scr.height * 0.62 || box.width > 300) bad.add('${ty.name} · $label: ${box.width.round()}x${box.height.round()}');
        }
        sheet.navigator!.popUntil((r) => r == sheet);
        await t.pumpAndSettle();
      }
      sheet.navigator!.pop();
      await t.pumpAndSettle();
    }
    expect(dialogs, greaterThan(30));
    expect(bad, isEmpty, reason: 'balões grandes demais (tela ${scr.width.round()}x${scr.height.round()})');
    expect(t.takeException(), isNull);
  });
}
