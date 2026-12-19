import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/services/codegen.dart';
import 'package:criador_apps_ia/services/sketchware_export.dart';
import 'package:criador_apps_ia/services/sketchware_import.dart';
import 'package:flutter_test/flutter_test.dart';

/// Bibliotecas nativas (.so), como o Native Library Manager do Sketchware Pro.
void main() {
  final elf = base64Encode([0x7F, 0x45, 0x4C, 0x46, 2, 1, 1, 0, ...List.filled(40, 0)]);

  AppProject proj() => AppProject(id: 'n1', name: 'Nativo', packageName: 'com.teste.nativo')
    ..nativeLibs['arm64-v8a/libmotor.so'] = elf
    ..nativeLibs['x86/libmotor.so'] = elf;

  test('vão para jniLibs/<abi> no projeto gerado', () {
    final files = CodeGen.generate(proj());
    expect(files.keys, containsAll(['jniLibs/arm64-v8a/libmotor.so', 'jniLibs/x86/libmotor.so']));
  });

  test('salva e lê do JSON; nomes inválidos ficam de fora', () {
    final j = proj().toJson();
    (j['nativeLibs'] as Map)['../x/libmal.so'] = elf;
    (j['nativeLibs'] as Map)['mips/liba.so'] = elf;
    final q = AppProject.fromJson(jsonDecode(jsonEncode(j)) as Map<String, dynamic>);
    expect(q.nativeLibs.keys.toSet(), {'arm64-v8a/libmotor.so', 'x86/libmotor.so'});
  });

  test('ida e volta pelo .swb (data/files/native_libs)', () {
    final e = SketchwareExport.export(proj());
    expect(e.files.keys, contains('data/files/native_libs/arm64-v8a/libmotor.so'));
    final zip = Archive();
    for (final f in e.files.entries) {
      zip.addFile(ArchiveFile(f.key, f.value.length, f.value));
    }
    final bytes = Uint8List.fromList(ZipEncoder().encode(zip));
    final q = SketchwareImport.convert(SketchwareImport.fromSwb(bytes, 'x.swb')).project;
    expect(q.nativeLibs.keys.toSet(), {'arm64-v8a/libmotor.so', 'x86/libmotor.so'});
  });
}
