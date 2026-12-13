import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/ai_app_builder.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('conserta "definir variável" em widget e lista/posição trocadas', () {
    final p = AppProject(id: 'r', name: 'Rep', packageName: 'com.teste.rep');
    final s = p.screens.first;
    s.components.add(AppComponent(id: 'input_rota', type: CompType.input));
    s.vars.add(ScreenVar(name: 'lista', kind: VarKind.listMap));
    s.vars.add(ScreenVar(name: 'pos', kind: VarKind.number));
    s.onOpen.add(AppAction.ofBlock(Block(op: 'setVarString', params: ['input_rota', 'oi'])));
    s.onOpen.add(AppAction.ofBlock(Block(op: 'deleteList', params: ['lista', Block(op: 'getVar', spec: 'pos', type: 'd')])));
    final notes = AiAppBuilder.repairBlocks(p);
    expect(notes, hasLength(2));
    expect(s.onOpen[0].block!.op, 'setText');
    expect(s.onOpen[1].block!.params[1], 'lista');
    expect(CodeGen.problems(p), isEmpty);
    final java = CodeGen.activity(p, s);
    expect(java, contains('input_rota.setText("oi")'));
    expect(java, contains('lista.remove((int)(pos))'));
    expect(AiAppBuilder.repairBlocks(p), isEmpty, reason: 'já consertado, nada muda');
  });
}
