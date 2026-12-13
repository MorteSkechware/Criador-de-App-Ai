import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/widget_collection.dart';
import 'package:criador_apps_ia/screens/collection_manager_page.dart';
import 'package:criador_apps_ia/services/asset_collection.dart';
import 'package:criador_apps_ia/widgets/res_files_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// PNG 1x1
const _png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Collection Manager: guarda imagem e More Block e usa em outro projeto', (t) async {
    final p = AppProject(id: 'c', name: 'Col', packageName: 'com.teste.col');
    p.images['logo'] = _png;
    final s = p.screens.first;
    s.funcs.add(ScreenFunc(name: 'atualizar', spec: 'atualizar'));
    await t.runAsync(() => AssetCollection.instance.load());
    await t.runAsync(() => WidgetCollection.instance.load());
    await t.pumpWidget(MaterialApp(home: CollectionManagerPage(project: p, screen: s)));
    await t.pumpAndSettle();
    // imagem
    await t.tap(find.byKey(const ValueKey('collAdd')));
    await t.pumpAndSettle();
    await t.tap(find.text('logo'));
    await t.pumpAndSettle();
    expect(AssetCollection.instance.assets['images']!['logo'], _png);
    expect(find.byKey(const ValueKey('collImage:logo')), findsOneWidget);
    // More Block
    await t.tap(find.text('More Block').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('collAdd')));
    await t.pumpAndSettle();
    await t.tap(find.text('atualizar').last);
    await t.pumpAndSettle();
    expect(AssetCollection.instance.moreBlocks, hasLength(1));
    // outro projeto recebe os dois
    final q = AppProject(id: 'd', name: 'Outro', packageName: 'com.teste.outro');
    expect(AssetCollection.instance.copyToProject(q, 'images', 'logo'), 'logo');
    expect(q.images['logo'], _png);
    expect(AssetCollection.instance.moreBlockToScreen(q.screens.first, 0)!.name, 'atualizar');
    expect(AssetCollection.instance.moreBlockToScreen(q.screens.first, 0)!.name, 'atualizar_2');
  });

  test('Resource Manager: XML com erro é recusado', () {
    expect(validateResXml('<resources><string name="a">x</string></resources>'), isNull);
    expect(validateResXml('<resources><string name="a">x</resources>'), isNotNull);
  });
}
