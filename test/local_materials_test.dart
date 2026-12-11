import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/services/local_materials.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('materiais do aparelho: acha o que falta, deixa chaves de fora e traz para o projeto', () async {
    final root = Directory.systemTemp.createTempSync('mat');
    addTearDown(() => root.deleteSync(recursive: true));
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, 4]);
    Directory('${root.path}/Download/icones').createSync(recursive: true);
    File('${root.path}/Download/icones/ic_verified.png').writeAsBytesSync(png);
    File('${root.path}/Download/release_key.jks').writeAsBytesSync(png);
    File('${root.path}/Download/secret_token.xml').writeAsStringSync('<resources/>');
    File('${root.path}/Download/Ajuda.java').writeAsStringSync('package x;\npublic class Ajuda { public static int dobro(int a) { return a * 2; } }\n');
    // backup .swb com uma imagem e uma fonte dentro
    final z = Archive()
      ..addFile(ArchiveFile('resources/images/logo_app.png', png.length, png))
      ..addFile(ArchiveFile('resources/fonts/titulo.ttf', png.length, png))
      ..addFile(ArchiveFile('keys/keystore.ks', png.length, png));
    File('${root.path}/Download/proj.swb').writeAsBytesSync(ZipEncoder().encode(z));

    final all = await LocalMaterials.scan(dirs: ['${root.path}/Download']);
    final names = all.map((m) => m.name).toSet();
    expect(names, containsAll(['ic_verified', 'ajuda', 'logo_app', 'titulo']));
    expect(names.any((n) => n.contains('key') || n.contains('secret')), isFalse);

    final want = LocalMaterials.wanted('use o logo_app no topo',
        'res/layout/main.xml:12: error: resource drawable/ic_verified (aka x:drawable/ic_verified) not found.\nAjuda cannot be resolved', const []);
    expect(want, containsAll(['ic_verified', 'logo_app', 'ajuda']));
    final rel = LocalMaterials.relevant(all, want);
    expect(rel.first.name, isIn(['ic_verified', 'logo_app', 'ajuda']));
    final text = await LocalMaterials.describe(rel);
    expect(text, contains('public static int dobro'));

    final p = AppProject(id: 't', name: 'T', packageName: 'com.t.app');
    final got = await LocalMaterials.bring(p, rel, [
      {'ref': rel.firstWhere((m) => m.name == 'ic_verified').ref, 'as': 'ic_verified'},
      {'ref': rel.firstWhere((m) => m.name == 'logo_app').ref, 'as': 'logo'},
      {'ref': rel.firstWhere((m) => m.name == 'ajuda').ref, 'as': 'Ajuda.java'},
      {'ref': '/etc/passwd', 'as': 'x'}, // não oferecido: ignorado
    ]);
    expect(got, hasLength(3));
    expect(base64Decode(p.images['ic_verified']!), png);
    expect(p.images.containsKey('logo'), isTrue);
    expect(p.javaFiles['Ajuda.java'], contains('class Ajuda'));
  });
}
