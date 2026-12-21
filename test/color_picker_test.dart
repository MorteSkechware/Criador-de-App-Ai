import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/services/storage.dart';
import 'package:criador_apps_ia/widgets/color_picker_pro.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('cor');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Storage.instance.init();
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  test('grupos iguais aos do Pro e hex como o Pro', () {
    expect(proColorGroups.map((g) => g.$1).take(3), ['RED', 'PINK', 'PURPLE']);
    expect(proColorGroups.length, 21);
    expect(proColorGroups.first.$2.length, 15);
    expect(parseHexColor('ff5722'), 0xFFFF5722);
    expect(parseHexColor('#80FF5722'), 0x80FF5722);
    expect(parseHexColor('xyz'), isNull);
    final p = AppProject(id: 'c1', name: 'Cores')..resFiles['values/colors.xml'] = '<resources><color name="minha">#FF112233</color></resources>';
    expect(projectXmlColors(p).map((e) => e.$1), contains('minha'));
  });

  testWidgets('Nova cor salva na coleção (CUSTOM) e tocar escolhe a cor', (t) async {
    await t.binding.setSurfaceSize(const Size(420, 900));
    int? got = -1;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => TextButton(
          onPressed: () async => got = await showProColorPicker(ctx, value: 0xFFF44336, project: AppProject(id: 'c2', name: 'X')),
          child: const Text('abrir'),
        ),
      ),
    ));
    await t.tap(find.text('abrir'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('proColorPicker')), findsOneWidget);
    expect(find.byKey(const ValueKey('colorGroup:colors.xml')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('newColor')));
    await t.pumpAndSettle();
    expect(find.text('Salvar na coleção'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('newColorHex')), '123456');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('newColorSave')));
    await t.pumpAndSettle();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    expect(proCustomColors(), [0xFF123456]);
    expect(find.text('#FF123456'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('colorRow:0')));
    await t.pumpAndSettle();
    expect(got, 0xFF123456);
  });
}
