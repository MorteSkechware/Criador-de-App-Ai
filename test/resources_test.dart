import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:archive/archive.dart';

/// Qualquer .ttf serve; usa o que vem com o Flutter instalado.
final _font = '${File(Platform.resolvedExecutable).parent.parent.parent.parent.path}/artifacts/material_fonts/Roboto-Regular.ttf';

AppProject recursos() {
  final p = AppProject(id: 'r1', name: 'Recursos', packageName: 'com.teste.recursos');
  p.fonts['roboto'] = base64Encode(File(_font).readAsBytesSync());
  p.assets['dados/lista.json'] = base64Encode(utf8.encode('["a","b"]'));
  p.javaFiles['Util.java'] = 'public class Util {\n    public static String ola(String n) { return "Olá, " + n; }\n}\n';
  p.javaFiles['Calc.java'] = 'package com.teste.recursos.extra;\n\npublic class Calc {\n    public static int dobro(int x) { return x * 2; }\n}\n';
  p.permissions.addAll(['android.permission.CAMERA', 'android.permission.INTERNET']);
  p.manifestTop = '<uses-feature android:name="android.hardware.camera" android:required="false" />';
  p.manifestApp = '<meta-data android:name="teste" android:value="1" />';
  final s = p.screens.first;
  s.components.add(AppComponent(id: 'texto', type: CompType.text, text: 'Oi'));
  final tf = Block.of(blockDefByOp['setTypeface']!)..params = ['texto', 'roboto', 'bold'];
  s.onOpen
    ..add(AppAction.ofBlock(tf))
    ..add(AppAction(type: ActionType.java, code: 'texto.setText(Util.ola("Ana") + com.teste.recursos.extra.Calc.dobro(2));\n'
        'try { java.io.InputStream in = getAssets().open("dados/lista.json"); in.close(); } catch (Exception e) {}'));
  return p;
}

void main() {
  test('fontes, assets, java, permissões e manifesto', () {
    final p = recursos();
    useProjectBlocks(p.customBlocks);
    expect(CodeGen.problems(p), isEmpty);
    final g = CodeGen.generate(p);
    expect(g.containsKey('assets/fonts/roboto.ttf'), isTrue);
    expect(g.containsKey('assets/dados/lista.json'), isTrue);
    expect(g['src/com/teste/recursos/Util.java'], startsWith('package com.teste.recursos;'));
    expect(g.containsKey('src/com/teste/recursos/extra/Calc.java'), isTrue);
    final m = g['AndroidManifest.xml'] as String;
    expect(m, contains('android.permission.CAMERA'));
    expect(m, contains('uses-feature'));
    expect(m, contains('<meta-data android:name="teste"'));
    expect(g['src/com/teste/recursos/MainActivity.java'], contains('texto.setTypeface(_fonte("roboto"), Typeface.BOLD);'));
    final out = Platform.environment['GEN_OUT'];
    if (out != null) {
      for (final e in g.entries) {
        final f = File('$out/${p.packageName}/${e.key}')..createSync(recursive: true);
        final v = e.value;
        v is String ? f.writeAsStringSync(v) : f.writeAsBytesSync(v as Uint8List);
      }
    }
    // problemas detectados
    final bad = recursos()
      ..manifestApp = '<service android:name=".X">'
      ..javaFiles['Outro.java'] = 'public class Errado {}';
    final probs = CodeGen.problems(bad);
    expect(probs.any((x) => x.contains('XML inválido')), isTrue);
    expect(probs.any((x) => x.contains('Outro.java')), isTrue);
  });

  test('ida e volta pelo .swb do Sketchware Pro', () {
    final p = recursos();
    final e = SketchwareExport.export(p);
    final zip = Archive();
    for (final f in e.files.entries) {
      zip.addFile(ArchiveFile(f.key, f.value.length, f.value));
    }
    final bytes = Uint8List.fromList(ZipEncoder().encode(zip));
    final q = SketchwareImport.convert(SketchwareImport.fromSwb(bytes, 'x.swb')).project;
    expect(q.fonts.keys, ['roboto']);
    expect(q.assets.keys, ['dados/lista.json']);
    expect(q.javaFiles.keys.toSet(), {'Util.java', 'Calc.java'});
    expect(q.permissions, containsAll(['android.permission.CAMERA', 'android.permission.INTERNET']));
    expect(q.manifestApp, contains('meta-data'));
  });

  test('salva e lê do JSON', () {
    final p = recursos();
    final q = AppProject.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>);
    expect(q.fonts.keys, ['roboto']);
    expect(q.javaFiles.length, 2);
    expect(q.permissions.length, 2);
    expect(q.manifestTop, contains('uses-feature'));
  });
}
