import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('opções da tela (Edit main do Pro): barras, orientação e teclado', () {
    final p = AppProject(id: 'o', name: 'Opcoes', packageName: 'com.teste.opcoes');
    final s = p.screens.first
      ..toolbar = false
      ..statusBar = false
      ..orientation = 0
      ..keyboard = 2
      ..fab = true;
    final back = AppScreen.fromJson(s.toJson());
    expect([back.toolbar, back.statusBar, back.orientation, back.keyboard, back.fab], [false, false, 0, 2, true]);
    final manifest = CodeGen.manifest(p);
    expect(manifest, contains('android:screenOrientation="portrait"'));
    expect(manifest, contains('android:windowSoftInputMode="stateHidden"'));
    final java = CodeGen.activity(p, s);
    expect(java, contains('FLAG_FULLSCREEN'));
    expect(java, contains('getActionBar().hide()'));
    // ida e volta pelo .swb
    final imp = SketchwareImport.convert(SketchwareImport.fromSwb(SketchwareExport.export(p).swb, 'o.swb')).project.screens.first;
    expect([imp.toolbar, imp.statusBar, imp.orientation, imp.keyboard, imp.fab], [false, false, 0, 2, true]);
    // padrão: nada muda no APK
    final q = AppProject(id: 'q', name: 'Padrao', packageName: 'com.teste.padrao');
    expect(CodeGen.manifest(q), isNot(contains('screenOrientation')));
    expect(CodeGen.activity(q, q.screens.first), isNot(contains('FLAG_FULLSCREEN')));
  });
}
