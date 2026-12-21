import 'dart:convert';
import 'dart:io';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/missing_blocks.dart';
import 'package:criador_apps_ia/services/sketchware_blocks.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:flutter_test/flutter_test.dart';

// Formato do Gerenciador de blocos do Sketchware Pro (resources/block/My Block).
const _palettes = '[{"name":"Meus Toasts","color":"#FF5722"},{"name":"Vazia","color":"#123456"}]';
final _blocks = jsonEncode([
  {
    'name': 'toastLongo',
    'type': ' ',
    'typeName': '',
    'spec': 'toast longo %s',
    'color': '',
    'palette': '9',
    'code': 'Toast.makeText(getApplicationContext(), %s, Toast.LENGTH_LONG).show();',
  },
  {'name': 'somaTres', 'type': 'd', 'typeName': '', 'spec': 'soma %d %d %d', 'palette': '9', 'code': '(%1\$s + %2\$s + %3\$s)'},
  {'name': 'seAtivo', 'type': 'c', 'typeName': '', 'spec': 'se ativo %b', 'color': '#4CAF50', 'palette': '9', 'code': 'if (%s) {\n%s\n}'},
  {'name': 'cabecalho', 'type': 'h', 'spec': 'Título', 'palette': '9'},
  {'name': 'semPaleta', 'type': ' ', 'spec': 'outro', 'palette': '42', 'code': 'int a = 1;'},
]);

void main() {
  test('lê palette.json e block.json do Sketchware Pro', () {
    final l = SketchwareBlocks.parse(_blocks, _palettes);
    expect(l.map((p) => p.name), ['Meus Toasts', 'Outros blocos']);
    final t = l.first;
    expect(t.color, 0xFFFF5722);
    expect(t.blocks.map((b) => b.name), ['toastLongo', 'somaTres', 'seAtivo']);
    expect(t.blocks[0].java, 'Toast.makeText(getApplicationContext(), {0}, Toast.LENGTH_LONG).show();');
    expect(t.blocks[0].color, 0xFFFF5722, reason: 'sem cor própria usa a da paleta');
    expect(t.blocks[1].java, '({0} + {1} + {2})');
    expect(t.blocks[2].java, 'if ({0}) {\n{s1}\n}');
    expect(t.blocks[2].color, 0xFF4CAF50);
    expect(t.blocks.every((b) => b.problem == null), isTrue);
  });

  test('acha os blocos na pasta do Sketchware Pro e junta em Meus blocos sem repetir', () async {
    final root = await Directory.systemTemp.createTemp('swroot');
    final dir = Directory('${root.path}/resources/block/My Block');
    await dir.create(recursive: true);
    await File('${dir.path}/block.json').writeAsString(_blocks);
    await File('${dir.path}/palette.json').writeAsString(_palettes);
    final l = await SketchwareBlocks.fromDevice(roots: [root.path]);
    expect(l.first.blocks, hasLength(3));
    final p = AppProject(id: 'b', name: 'B', packageName: 'com.teste.b');
    expect(SketchwareBlocks.addTo(p.customBlocks, l.first.blocks), 3);
    expect(SketchwareBlocks.addTo(p.customBlocks, l.first.blocks), 0);
    // arquivo exportado (lista de blocos) com palette.json ao lado
    final f = await SketchwareBlocks.fromFile('${dir.path}/block.json');
    expect(f.first.name, 'Meus Toasts');
    await root.delete(recursive: true);
  });

  test('projeto importado que usa bloco do Gerenciador de blocos pega o bloco do aparelho', () {
    final logic = [
      '@MainActivity.java_onCreate_initializeLogic',
      jsonEncode({
        'color': -1,
        'id': '10',
        'nextBlock': -1,
        'opCode': 'toastLongo',
        'parameters': ['oi'],
        'spec': 'toast longo %s',
        'subStack1': -1,
        'subStack2': -1,
        'type': ' ',
        'typeName': '',
      }),
    ].join('\n');
    final src = SwSource(
      name: 'x',
      origin: 'x',
      texts: {
        'project': jsonEncode({'my_app_name': 'Teste', 'my_sc_pkg_name': 'com.teste.blocos'}),
        'file':
            '@activity\n${jsonEncode({'fileName': 'main', 'fileType': 0, 'keyboardSetting': 0, 'options': 0, 'orientation': 0, 'theme': -1})}',
        'view': '@main.xml\n',
        'logic': logic,
      },
    );
    SketchwareImport.deviceBlocks = SketchwareBlocks.parse(_blocks, _palettes).expand((p) => p.blocks).toList();
    try {
      final r = SketchwareImport.convert(src);
      final p = r.project;
      expect(p.customBlocks.map((c) => c.name), ['toastLongo']);
      expect(r.notes.join(' '), contains('Sketchware Pro deste aparelho'));
      useProjectBlocks(p.customBlocks);
      expect(MissingBlocks.of(p), isEmpty);
      final java = '${CodeGen.generate(p)['src/com/teste/blocos/MainActivity.java']}';
      expect(java, contains('Toast.makeText(getApplicationContext(), "oi", Toast.LENGTH_LONG).show();'));
    } finally {
      SketchwareImport.deviceBlocks = const [];
    }
  });

  test('bloco verde "adicionar código direto" fica nos Operadores, como no Sketchware Pro', () {
    for (final op in ['addSourceDirectly', 'asdString', 'asdNumber', 'asdBoolean']) {
      expect(blockDefByOp[op]!.category, 'Operadores');
    }
    expect(blockColor(blockDefByOp['addSourceDirectly']), 0xFF5CB722);
    final p = AppProject(id: 'a', name: 'A', packageName: 'com.teste.asd');
    p.screens.first.onOpen.add(AppAction.ofBlock(Block(op: 'addSourceDirectly', params: ['int x = 3;'])));
    final java = '${CodeGen.generate(p)['src/com/teste/asd/MainActivity.java']}';
    expect(java, contains('int x = 3;'));
    final logic = SketchwareImport.fromSwb(SketchwareExport.export(p).swb, 'a.swb').texts['logic']!;
    expect(logic, contains('"opCode":"addSourceDirectly"'));
  });

  test('código direto no lugar do componente (tipo v do Pro) vira só o nome, como no Sketchware', () {
    Map<String, dynamic> b(String id, String op, List<Object> params, String type, {int next = -1}) => {
          'color': -1, 'id': id, 'nextBlock': next, 'opCode': op, 'parameters': params,
          'spec': op == 'setText' ? '%m.textview setText %s' : 'add source directly %s.inputOnly',
          'subStack1': -1, 'subStack2': -1, 'type': type, 'typeName': '',
        };
    final logic = [
      '@MainActivity.java_onCreate_initializeLogic',
      jsonEncode(b('1', 'addSourceDirectly', ['final TextView c_txt = new TextView(this);'], ' ', next: 2)),
      jsonEncode(b('2', 'setText', ['@3', 'oi'], ' ')),
      jsonEncode(b('3', 'addSourceDirectly', ['c_txt'], 'v')),
    ].join('\n');
    final src = SwSource(name: 'x', origin: 'x', texts: {
      'project': jsonEncode({'my_app_name': 'T', 'my_sc_pkg_name': 'com.teste.asdv'}),
      'file': '@activity\n${jsonEncode({'fileName': 'main', 'fileType': 0, 'keyboardSetting': 0, 'options': 0, 'orientation': 0, 'theme': -1})}',
      'view': '@main.xml\n',
      'logic': logic,
    });
    final p = SketchwareImport.convert(src).project;
    final set = p.screens.first.onOpen[1].block!;
    final v = set.params.first as Block;
    expect(v.op, 'asdView');
    expect(v.def!.spec, '%s.inputOnly', reason: 'sem o texto "adicionar código direto" na frente');
    final java = '${CodeGen.generate(p)['src/com/teste/asdv/MainActivity.java']}';
    expect(java, contains('c_txt.setText("oi");'));
    final back = SketchwareImport.fromSwb(SketchwareExport.export(p).swb, 'a.swb').texts['logic']!;
    expect(back, contains('"parameters":["c_txt"]'));
    expect(back, contains('"type":"v"'));
  });

  test('segurar item da lista, onPostCreate e onActivityResult', () {
    final p = AppProject(id: 'l', name: 'L', packageName: 'com.teste.lista');
    final s = p.screens.first;
    final lv = AppComponent(id: 'lista', type: CompType.list);
    s.components.add(lv);
    lv.events[EventType.itemLongClick] = [AppAction(type: ActionType.java, code: 'showMessage("segurou " + _position);')];
    s.activityEvents['onPostCreate'] = [AppAction(type: ActionType.java, code: 'android.util.Log.d("t", "post");')];
    s.activityEvents['onActivityResult'] = [AppAction(type: ActionType.java, code: 'if (_resultCode == RESULT_OK) showMessage("ok");')];
    final java = '${CodeGen.generate(p)['src/com/teste/lista/MainActivity.java']}';
    expect(java, contains('setOnItemLongClickListener'));
    expect(java, contains('public boolean onItemLongClick(AdapterView<?> _p, View _v, int _pos, long _id)'));
    expect(java, contains('protected void onPostCreate(Bundle _savedInstanceState)'));
    expect(java, contains('super.onPostCreate(_savedInstanceState);'));
    expect(java, contains('protected void onActivityResult(int _requestCode, int _resultCode, Intent _data)'));
    expect(java, contains('if (_resultCode == RESULT_OK) showMessage("ok");'));
    final back = AppComponent.fromJson(jsonDecode(jsonEncode(lv.toJson())) as Map<String, dynamic>);
    expect(back.events[EventType.itemLongClick], hasLength(1));
    // vai e volta pelo .swb com o nome do Sketchware (onItemLongClicked)
    final qr = SketchwareImport.convert(SketchwareImport.fromSwb(SketchwareExport.export(p).swb, 'l.swb'));
    final q = qr.project;
    expect(q.screens.first.all.firstWhere((c) => c.id == 'lista').events[EventType.itemLongClick], hasLength(1));
    expect(q.screens.first.activityEvents['onActivityResult'], hasLength(1));
  });
}
