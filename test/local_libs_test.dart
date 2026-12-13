import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/services/local_libs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

List<int> _aar() {
  final a = Archive()
    ..addFile(ArchiveFile.bytes('classes.jar', utf8.encode('PK-fake-jar')))
    ..addFile(ArchiveFile.bytes('AndroidManifest.xml', utf8.encode('<manifest package="com.exemplo.lib"/>')))
    ..addFile(ArchiveFile.bytes('res/values/values.xml', utf8.encode('<resources/>')))
    ..addFile(ArchiveFile.bytes('libs/extra.jar', utf8.encode('jar2')))
    ..addFile(ArchiveFile.bytes('proguard.txt', utf8.encode('x')));
  return ZipEncoder().encode(a);
}

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('libs');
    LocalLibs.rootOverride = Directory('${tmp.path}/local_libs');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('bibliotecas locais: importar .aar, pasta do Sketchware Pro, Maven e ligar no projeto', () async {
    final (lib, warn) = await LocalLibs.importBytes('minha-lib.aar', _aar());
    expect(lib.name, 'minha-lib');
    expect(lib.package, 'com.exemplo.lib');
    expect(lib.hasRes, isTrue);
    expect(File('${lib.dir.path}/proguard.txt').existsSync(), isFalse);
    expect(lib.dir.listSync().where((e) => e.path.endsWith('.jar')).length, 2);
    expect(warn, contains('Android')); // o dex é feito no celular

    // pasta do Sketchware Pro (já com classes.dex e config)
    final pro = Directory('${tmp.path}/pro/lottie')..createSync(recursive: true);
    File('${pro.path}/classes.dex').writeAsStringSync('dex');
    File('${pro.path}/config').writeAsStringSync('com.airbnb.lottie');
    expect(await LocalLibs.importFromPro(from: '${tmp.path}/pro'), 1);
    expect(await LocalLibs.importFromPro(from: '${tmp.path}/pro'), 0);
    final libs = await LocalLibs.list();
    expect(libs.map((l) => l.name), ['lottie', 'minha-lib']);
    expect(libs.first.package, 'com.airbnb.lottie');

    // só entram no APK as ligadas e com dex
    final p = AppProject(id: 'l1', name: 'Libs', packageName: 'com.teste.libs', localLibs: ['lottie', 'minha-lib', 'sumiu']);
    final dirs = await LocalLibs.dirsFor(p.localLibs);
    expect(dirs.map((d) => d.split('/').last), ['lottie']);
    expect(AppProject.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>).localLibs, p.localLibs);

    // Maven: procura .aar e depois .jar nos repositórios
    expect(LocalLibs.parseCoordinate("implementation 'com.squareup.okio:okio:3.9.0'"), ('com.squareup.okio', 'okio', '3.9.0'));
    expect(LocalLibs.parseCoordinate('qualquer coisa'), isNull);
    final asked = <String>[];
    final client = MockClient((r) async {
      asked.add(r.url.toString());
      return r.url.path.endsWith('.aar') && r.url.host == 'dl.google.com' ? http.Response.bytes(_aar(), 200) : http.Response('', 404);
    });
    final (got, _) = await LocalLibs.download('androidx.cardview:cardview:1.0.0', client: client);
    expect(got.name, 'cardview-1.0.0');
    expect(asked.first, 'https://repo1.maven.org/maven2/androidx/cardview/cardview/1.0.0/cardview-1.0.0.aar');
    await LocalLibs.delete('cardview-1.0.0');
    expect((await LocalLibs.list()).length, 2);
  });
}
