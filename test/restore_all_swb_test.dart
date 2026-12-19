import 'dart:io';

import 'package:archive/archive.dart';
import 'package:criador_apps_ia/core/compiler/compiler_modules.dart';
import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:flutter_test/flutter_test.dart';

AppProject _app({bool androidx = true}) =>
    AppProject(id: 'r', name: 'Restaurar', packageName: 'com.teste.restaurar', useAndroidx: androidx);

void main() {
  test('app:civ_*/ticker_* de biblioteca que o Criador não tem saem do XML; atributos do Material ficam', () {
    final p = _app();
    p.screens.first.components.add(AppComponent(id: 'foto', type: CompType.image)
      ..customAttrs.addAll({'app:civ_border_width': '2dp', 'app:ticker_animationDuration': '300', 'app:tint': '#FF0000'}));
    final xml = CodeGen.generate(p)['res/layout/main.xml'] as String;
    expect(xml, isNot(contains('civ_border_width')));
    expect(xml, isNot(contains('ticker_animationDuration')));
    expect(xml, contains('app:tint="#FF0000"'));
  });

  test('More Blocks vêm depois dos eventos da tela, como no Sketchware Pro', () {
    final p = _app();
    final s = p.screens.first;
    s.activityEvents['onBackPressed'] = [AppAction(type: ActionType.java, code: 'finish();')];
    s.funcs.add(ScreenFunc(name: 'teste', spec: 'teste', actions: [AppAction(type: ActionType.java, code: 'int x = 1;')]));
    final java = CodeGen.activity(p, s);
    expect(java.indexOf('// More Block: teste'), greaterThan(java.indexOf('void onBackPressed()')));
  });

  test('Glide.with(...) no código colado leva o Glide leve do Criador', () {
    final p = _app();
    p.screens.first.onOpen.add(AppAction(type: ActionType.java, code: 'Glide.with(this).load("https://x/y.png").circleCrop().into(new ImageView(this));'));
    final files = CodeGen.generate(p);
    expect(files['src/com/teste/restaurar/Glide.java'], contains('public final class Glide'));
  });

  test('classes do Android usadas pelo nome curto ganham import (MediaRecorder, ClipboardManager)', () {
    final p = _app(androidx: false);
    p.screens.first.onOpen.add(AppAction(
        type: ActionType.java,
        code: 'MediaRecorder r = new MediaRecorder(); ClipboardManager c = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);'));
    final java = CodeGen.activity(p, p.screens.first);
    expect(java, contains('import android.media.MediaRecorder;'));
    expect(java, contains('import android.content.ClipboardManager;'));
  });

  test('FirebaseLite tem consultas (orderByChild/equalTo/limitToLast)', () {
    final p = _app();
    p.screens.first.vars.add(ScreenVar(name: 'banco', kind: VarKind.firebase, extra: 'users'));
    final lite = CodeGen.generate(p)['src/com/teste/restaurar/FirebaseLite.java'] as String;
    for (final m in ['public Query orderByChild(String c)', 'public Query equalTo(String v)', 'public Query limitToLast(int n)', 'class Query extends DatabaseReference']) {
      expect(lite, contains(m));
    }
  });

  test('nome de layout com mais de 31 letras continua valendo (R.layout.<nome inteiro>)', () {
    expect(AppScreen.validName.hasMatch('chat_api_key_menu_bottomsheet_layout'), isTrue);
  });

  // Com os .swb do Daniel nesta máquina: todos importam e o diagnóstico roda sem exceção.
  test('todos os .swb da pasta de envios importam e geram código', () {
    final dir = Directory('/mnt/project-files/uploads/hearth');
    if (!dir.existsSync()) return;
    var n = 0;
    for (final f in dir.listSync().whereType<File>()) {
      final bytes = f.readAsBytesSync();
      Archive z;
      try {
        z = ZipDecoder().decodeBytes(bytes);
      } catch (_) {
        continue;
      }
      if (!z.files.any((e) => SketchwareImport.backupEntryName(e.name) == 'data/view')) continue;
      final d = const SketchwareBridge().diagnoseBackup(bytes, sourcePath: f.path);
      expect(d.isSuccess, isTrue, reason: '${f.path}: ${d.error}');
      expect(() => CodeGen.generate(d.value!.project), returnsNormally, reason: f.path);
      n++;
    }
    expect(n, greaterThan(0));
  });
}
