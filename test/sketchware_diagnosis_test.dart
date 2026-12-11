import 'package:criador_apps_ia/core/compiler/compiler_modules.dart';
import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:flutter_test/flutter_test.dart';

AppProject _app() {
  final p = AppProject(id: 'd', name: 'Diag', packageName: 'com.teste.diag');
  p.screens.first.components.add(AppComponent(id: 'texto', type: CompType.text, text: 'oi'));
  p.screens.first.onOpen.add(AppAction.ofBlock(Block(op: 'setText', params: ['texto', 'olá'])));
  return p;
}

void main() {
  const bridge = SketchwareBridge();

  test('projeto simples: deve compilar', () {
    final r = bridge.diagnoseBackup(SketchwareExport.export(_app()).swb, sourcePath: 'a.swb');
    expect(r.isSuccess, isTrue);
    expect(r.value!.canCompile, isTrue, reason: '${r.value!.issues}');
    expect(r.value!.project.screens.first.components.single.id, 'texto');
  });

  test('biblioteca externa e recurso que falta impedem compilar', () {
    final p = _app();
    p.screens.first.onOpen.add(AppAction(type: ActionType.java, code: 'io.github.exemplo.Biblioteca.iniciar(this);'));
    p.screens.first.onOpen.add(AppAction(type: ActionType.java, code: 'android.view.animation.AnimationUtils.loadAnimation(this, R.anim.pulo);'));
    // exemplo em comentário não conta
    p.screens.first.onOpen.add(AppAction(type: ActionType.java, code: '// use R.drawable.exemplo ou io.exemplo.lib.Classe'));
    final d = bridge.diagnose(SketchwareImport.fromSwb(SketchwareExport.export(p).swb, 'b.swb')).value!;
    expect(d.canCompile, isFalse);
    final text = d.blockers.join('\n');
    expect(text, contains('io.github.exemplo'));
    expect(text, contains('R.anim.pulo'));
    expect(text, isNot(contains('R.drawable.exemplo')));
    expect(text, isNot(contains('io.exemplo')));
  });

  test('backup inválido vira erro, sem exceção', () {
    final r = bridge.diagnoseBackup(SketchwareExport.export(_app()).swb.sublist(0, 10), sourcePath: 'c.swb');
    expect(r.isSuccess, isFalse);
    expect(r.error, contains('backup'));
  });
}
