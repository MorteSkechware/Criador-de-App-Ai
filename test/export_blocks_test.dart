import 'dart:convert';
import 'dart:io';

import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/sketchware_blocks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final blocos = [
    CustomBlock(name: 'alertaBonito', spec: 'alerta título %s mensagem %s', type: ' ', java: 'showMessage({0} + ": " + {1});'),
    CustomBlock(name: 'dobro', spec: 'dobro de %d', type: 'd', java: '({0} * 2)'),
    CustomBlock(name: 'repetir3', spec: 'repetir 3 vezes', type: 'c', java: 'for (int _i = 0; _i < 3; _i++) {\n{s1}\n}'),
  ];

  test('blocos (inclusive os da IA) exportam no formato do Sketchware Pro e voltam iguais', () async {
    final j = jsonDecode(SketchwareBlocks.exportJson(blocos)) as List;
    expect(j.first, containsPair('code', 'showMessage(%s + ": " + %s);'));
    expect(j.first, containsPair('palette', '9'));
    expect(j[2]['code'], 'for (int _i = 0; _i < 3; _i++) {\n%s\n}');

    final root = Directory.systemTemp.createTempSync('sw').path;
    // já existe uma paleta do usuário: a do Criador entra depois dela
    File(SketchwareBlocks.paletteFile(root)).createSync(recursive: true);
    File(SketchwareBlocks.paletteFile(root)).writeAsStringSync(jsonEncode([{'name': 'Minha', 'color': '#FF0000'}]));
    File(SketchwareBlocks.blockFile(root)).writeAsStringSync(jsonEncode([{'name': 'meu', 'type': ' ', 'spec': 'meu', 'code': 'x();', 'palette': '9'}]));
    expect(await SketchwareBlocks.exportToDevice(blocos, root: root), 3);
    expect(await SketchwareBlocks.exportToDevice(blocos, root: root), 3); // de novo: troca, não duplica
    final pal = await SketchwareBlocks.fromDevice(roots: [root]);
    expect(pal.map((p) => p.name), ['Minha', 'Criador de Apps IA']);
    final back = pal.last.blocks;
    expect(back.map((b) => b.name), ['alertaBonito', 'dobro', 'repetir3']);
    expect(back.first.java, blocos.first.java);
    expect(back.last.java, blocos.last.java);
    expect(back[1].type, 'd');
  });
}
