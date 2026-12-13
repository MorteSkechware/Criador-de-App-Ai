import 'dart:io';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/ai_memory.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('mem');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Storage.instance.init();
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  test('a IA aprende com enganos, consertos e builds, sem guardar chaves', () async {
    final m = AiMemory.instance;
    await m.clear();
    expect(m.forPrompt, isEmpty);
    await m.learnFromNotes([
      'editar: "definir input_rota" virou "mudar texto de input_rota" (input_rota é um widget, não variável).',
      'outra: "definir campo" virou "mudar texto de campo" (campo é um widget, não variável).',
      'main: Imagens de exemplo: capa (troque em Imagens quando quiser).', // não é engano
    ]);
    expect(m.lessons, hasLength(1));
    expect(m.lessons.single.count, 2, reason: 'o mesmo engano em widgets diferentes conta junto');
    await m.learnFix('MainActivity.java:12: error: cannot find symbol AIzaSyA1234567890abcdef\nmais', 'Troquei o bloco pelo certo.');
    final p = AppProject(id: 'm', name: 'Mem', packageName: 'com.teste.mem');
    p.screens.first.components.add(AppComponent(id: 'b', type: CompType.button));
    p.screens.first.onOpen.add(AppAction.ofBlock(Block(op: 'doToast', params: ['oi'])));
    await m.learnSuccess(p);
    final txt = m.forPrompt;
    expect(txt, contains('NÃO repita'));
    expect(txt, contains('mudar texto'));
    expect(txt, contains('Troquei o bloco'));
    expect(txt, contains('doToast'));
    expect(txt, isNot(contains('AIza')));
    expect(AiService.debugRules(AiTask.createApp), contains('APRENDEU NESTE APARELHO'));
    await m.clear();
    expect(m.lessons, isEmpty);
  });
}
