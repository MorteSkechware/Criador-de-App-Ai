import 'dart:io';
import 'dart:typed_data';

import 'package:criador_apps_ia/core/sketchware/sketchware_diagnosis.dart';
import 'package:criador_apps_ia/models/blocks.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/missing_blocks.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:flutter_test/flutter_test.dart';

/// SWB_FILES=a.swb:b.swb GEN_OUT=pasta flutter test test/sketchware_import_test.dart
void main() {
  final files = (Platform.environment['SWB_FILES'] ?? '').split(':').where((f) => f.isNotEmpty && File(f).existsSync());
  test('importa .swb reais', () {
    for (final f in files) {
      final SwSource src;
      try {
        src = SketchwareImport.fromSwb(File(f).readAsBytesSync(), f);
      } on FormatException catch (e) {
        // ignore: avoid_print
        print('== $f: não importado (${e.message})');
        continue;
      }
      final d = SketchwareDiagnosis.of(src);
      // ignore: avoid_print
      print('-- diagnóstico: ${d.summary}\n${d.issues.map((i) => '   $i').join('\n')}');
      final r = SketchwareImport.convert(src);
      final p = r.project;
      // ignore: avoid_print
      print('== ${p.name} (${p.packageName}) telas=${p.screens.map((s) => '${s.name}:${s.components.length}c/${s.vars.length}v').join(', ')} icon=${p.icon.isNotEmpty}');
      for (final n in r.notes) {
        // ignore: avoid_print
        print('   nota: $n');
      }
      useProjectBlocks(p.customBlocks);
      for (final m in MissingBlocks.of(p)) {
        // ignore: avoid_print
        print('   falta: ${m.op} "${m.spec}" (${m.count}x)');
      }
      for (final x in CodeGen.problems(p)) {
        // ignore: avoid_print
        print('   aviso: $x');
      }
      final out = Platform.environment['GEN_OUT'];
      if (out != null) {
        for (final e in CodeGen.generate(p).entries) {
          final file = File('$out/${p.packageName}/${e.key}')..createSync(recursive: true);
          final v = e.value;
          v is String ? file.writeAsStringSync(v) : file.writeAsBytesSync(v as Uint8List);
        }
      }
      expect(p.screens, isNotEmpty);
    }
  });
}
