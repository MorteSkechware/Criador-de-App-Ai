import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Gson dos projetos do Sketchware: vai junto o Gson simplificado e os imports', () {
    final p = AppProject(id: 'g', name: 'Gson', packageName: 'com.teste.gson');
    final s = p.screens.first;
    s.vars.add(ScreenVar(kind: VarKind.listMap, name: 'lista'));
    s.activityEvents['onStart'] = [
      AppAction(type: ActionType.java, code: 'lista = new Gson().fromJson("[{\\"a\\":1}]", new TypeToken<ArrayList<HashMap<String, Object>>>(){}.getType());\n'
          'String j = new Gson().toJson(lista);'),
    ];
    final files = CodeGen.generate(p);
    final out = Platform.environment['GEN_OUT']; // GEN_OUT=pasta para testar com javac
    if (out != null) {
      for (final e in files.entries) {
        if (e.value is String) (File('$out/${p.packageName}/${e.key}')..createSync(recursive: true)).writeAsStringSync('${e.value}');
      }
    }
    final java = '${files['src/com/teste/gson/MainActivity.java']}';
    expect(java, contains('import com.google.gson.Gson;'));
    expect(java, contains('import com.google.gson.reflect.TypeToken;'));
    expect(files.keys, containsAll(['src/com/google/gson/Gson.java', 'src/com/google/gson/reflect/TypeToken.java']));
    // sem Gson, nada extra
    final q = AppProject(id: 'h', name: 'Sem', packageName: 'com.teste.sem');
    expect(CodeGen.generate(q).keys.where((k) => k.contains('gson')), isEmpty);
  });

  test('"position" no lugar da lista vira aviso claro, não erro do javac (_pos.get)', () {
    final p = AppProject(id: 'l', name: 'Lista', packageName: 'com.teste.lista');
    final s = p.screens.first;
    s.vars.add(ScreenVar(kind: VarKind.listMap, name: 'dados'));
    s.components.add(AppComponent(id: 'lista', type: CompType.list, events: {
      EventType.itemClick: [
        AppAction.ofBlock(Block(op: 'doToast', params: [
          Block(op: 'getAtListMap', params: [Block(op: 'getArg', spec: 'position', type: 'd'), 'nome', Block(op: 'getArg', spec: 'position', type: 'd')]),
        ])),
        AppAction.ofBlock(Block(op: 'doToast', params: [
          Block(op: 'getAtListMap', params: [Block(op: 'getArg', spec: 'position', type: 'd'), 'nome', 'dados']),
        ])),
      ],
    }));
    expect(CodeGen.problems(p).join(' '), contains('"position" é um número'));
    final java = '${CodeGen.generate(p)['src/com/teste/lista/MainActivity.java']}';
    expect(java, isNot(contains('_pos.get(')));
    expect(java, contains('dados.get((int)(_pos))'));
  });
}
