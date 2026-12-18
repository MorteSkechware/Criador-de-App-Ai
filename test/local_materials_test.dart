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

  test('zip de código aberto: acha recursos e Java, a IA sugere com o porquê e só entra o que foi marcado', () async {
    final root = Directory.systemTemp.createTempSync('matzip');
    addTearDown(() => root.deleteSync(recursive: true));
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, 4]);
    final shape = utf8.encode('<shape xmlns:android="http://schemas.android.com/apk/res/android"><corners android:radius="8dp"/></shape>');
    final java = utf8.encode('package com.lib;\npublic class LojaUtil { public static String preco(double v) { return "R\$ " + v; } }\n');
    final manifest = utf8.encode('<manifest/>');
    final z = Archive()
      ..addFile(ArchiveFile('loja-main/app/src/main/res/drawable/fundo_loja.xml', shape.length, shape))
      ..addFile(ArchiveFile('loja-main/app/src/main/res/drawable-hdpi/carrinho_loja.png', png.length, png))
      ..addFile(ArchiveFile('loja-main/app/src/main/java/com/lib/LojaUtil.java', java.length, java))
      ..addFile(ArchiveFile('loja-main/app/src/main/AndroidManifest.xml', manifest.length, manifest))
      ..addFile(ArchiveFile('loja-main/.git/config', manifest.length, manifest));
    File('${root.path}/loja-main.zip').writeAsBytesSync(ZipEncoder().encode(z));

    final all = await LocalMaterials.scan(dirs: [root.path]);
    expect(all.map((m) => m.name).toSet(), {'fundo_loja', 'carrinho_loja', 'lojautil'});
    expect(all.firstWhere((m) => m.name == 'fundo_loja').resFolder, 'drawable');
    final rel = LocalMaterials.relevant(all, LocalMaterials.wantedForCreate('Crie uma loja de roupas com carrinho'));
    expect(rel.length, 3);
    final text = await LocalMaterials.describe(rel);
    expect(text, contains('why'));
    final xml = rel.firstWhere((m) => m.name == 'fundo_loja');
    final img = rel.firstWhere((m) => m.name == 'carrinho_loja');
    final sug = LocalMaterials.suggestions(rel, [
      {'ref': xml.ref, 'as': 'fundo_loja', 'why': 'Cantos arredondados prontos para os cartões.'},
      {'ref': img.ref, 'as': 'carrinho', 'why': 'Ícone do carrinho.'},
      {'ref': 'inventado', 'as': 'x', 'why': 'não existe'},
    ]);
    expect(sug.length, 2);
    expect(sug.first.why, contains('Cantos'));
    // o criador marcou só o XML
    final p = AppProject(id: 'z', name: 'Z', packageName: 'com.z.app');
    final got = await LocalMaterials.bringChosen(p, [sug.first]);
    expect(got.single, contains('drawable/fundo_loja.xml'));
    expect(p.resFiles['drawable/fundo_loja.xml'], contains('corners'));
    expect(p.images, isEmpty);
  });

  test('.swb: a IA vê telas e More Blocks e a tela escolhida vem inteira', () async {
    final swbs = Directory('/mnt/project-files/uploads/hearth').existsSync()
        ? Directory('/mnt/project-files/uploads/hearth').listSync().whereType<File>().where((f) {
            try {
              final z = ZipDecoder().decodeBytes(f.readAsBytesSync());
              return z.files.any((e) => e.name == 'data/view' || e.name.startsWith('data/logic'));
            } catch (_) {
              return false;
            }
          }).toList()
        : <File>[];
    if (swbs.isEmpty) return; // sem .swb de exemplo nesta máquina
    final root = Directory.systemTemp.createTempSync('matswb');
    addTearDown(() => root.deleteSync(recursive: true));
    final f = swbs.first.copySync('${root.path}/projeto.swb');
    final all = await LocalMaterials.scan(dirs: [root.path]);
    final proj = all.firstWhere((m) => m.kind == 'project');
    final rel = LocalMaterials.relevant(all, const {}, projects: 3);
    expect(rel, contains(proj));
    final text = await LocalMaterials.describe(rel);
    expect(text, contains('${f.path}!screen:'));
    final src = (await LocalMaterials.swbProject(f.path))!;
    final s = src.screens.first;
    final sug = LocalMaterials.suggestions(rel, [
      {'ref': '${f.path}!screen:${s.name}', 'as': s.name, 'why': 'Tela pronta.'},
    ]);
    expect(sug.single.material.kind, 'screen');
    final q = AppProject(id: 'q', name: 'Q', packageName: 'com.q.app');
    final got = await LocalMaterials.bringChosen(q, sug);
    expect(got.single, contains('tela'));
    expect(q.screens.length, 2);
    expect(q.screens.last.all.length, s.all.length);
  });
}
