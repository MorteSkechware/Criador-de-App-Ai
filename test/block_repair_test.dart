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

  test('método do RequestNetwork pode vir de uma variável de texto', () {
    final p = AppProject(id: 'm', name: 'Met', packageName: 'com.teste.met');
    final s = p.screens.first;
    s.vars.add(ScreenVar(name: 'api', kind: VarKind.requestNetwork));
    s.vars.add(ScreenVar(name: 'metodo', kind: VarKind.string));
    s.onOpen.add(AppAction.ofBlock(Block(op: 'requestnetworkStartRequestNetwork', params: ['api', 'metodo', 'https://x', 't'])));
    s.onOpen.add(AppAction.ofBlock(Block(op: 'requestnetworkStartRequestNetwork', params: ['api', 'POST', 'https://x', 't'])));
    expect(CodeGen.problems(p), isEmpty);
    final java = CodeGen.activity(p, s);
    expect(java, contains('api.startRequestNetwork(metodo, "https://x"'));
    expect(java, contains('api.startRequestNetwork(RequestNetworkController.POST, "https://x"'));
  });

  test('botão que só confere o campo e não faz nada vira aviso', () {
    final p = AppProject(id: 'h', name: 'Oco', packageName: 'com.teste.oco');
    final s = p.screens.first;
    s.components.add(AppComponent(id: 'btn', type: CompType.button, text: 'Decodificar', events: {
      EventType.click: [
        AppAction.ofBlock(Block(op: 'ifElse', params: [true], sub2: [AppAction.ofBlock(Block(op: 'doToast', params: ['vazio']))])),
      ],
    }));
    expect(AiAppBuilder.complete(p).join('\n'), contains('só confere o campo'));
  });

  test('ação do Intent aceita a ação completa do Sketchware Pro e texto', () {
    final p = AppProject(id: 'i', name: 'Int', packageName: 'com.teste.int');
    final s = p.screens.first;
    s.vars.add(ScreenVar(name: 'it', kind: VarKind.intent));
    s.vars.add(ScreenVar(name: 'acao', kind: VarKind.string));
    s.onOpen.add(AppAction.ofBlock(Block(op: 'intentSetAction', params: ['it', 'ACTION_VIEW'])));
    s.onOpen.add(AppAction.ofBlock(Block(op: 'intentSetAction', params: ['it', 'android.settings.WIFI_SETTINGS'])));
    s.onOpen.add(AppAction.ofBlock(Block(op: 'intentSetAction', params: ['it', Block(op: 'getVar', spec: 'acao', type: 's')])));
    expect(CodeGen.problems(p), isEmpty);
    final java = CodeGen.activity(p, s);
    expect(java, contains('it.setAction(Intent.ACTION_VIEW)'));
    expect(java, contains('it.setAction("android.settings.WIFI_SETTINGS")'));
    expect(java, contains('it.setAction(acao)'));
  });

  test('código direto que chama More Block sem "_" é arrumado', () {
    final p = AppProject(id: 'f', name: 'Fun', packageName: 'com.teste.fun');
    final s = p.screens.first;
    s.funcs.add(ScreenFunc(name: 'refresh_list', spec: 'refresh_list'));
    s.onOpen.add(AppAction.ofBlock(Block(op: 'addSourceDirectly', params: ['refresh_list();\nx.refresh_list();\n_refresh_list();'])));
    final notes = AiAppBuilder.repairBlocks(p);
    expect(notes, hasLength(1));
    expect(s.onOpen.first.block!.params.first, '_refresh_list();\nx.refresh_list();\n_refresh_list();');
    expect(AiAppBuilder.repairBlocks(p), isEmpty);
  });
}
