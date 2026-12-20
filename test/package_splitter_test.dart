import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:criador_apps_ia/services/package_analyzer.dart';
import 'package:criador_apps_ia/screens/package_splitter_page.dart';
import 'package:criador_apps_ia/services/package_splitter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as pth;

Uint8List _rand(int n, [int seed = 1]) {
  final r = Random(seed);
  return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
}

Uint8List _zip(Map<String, Uint8List> files) {
  final a = Archive();
  files.forEach((k, v) => a.addFile(ArchiveFile.bytes(k, v)));
  return Uint8List.fromList(ZipEncoder().encode(a));
}

void main() {
  const mb = PackageSplitter.mb;

  test('Zip Slip: caminhos perigosos viram null, nomes normais passam', () {
    expect(PackageSplitter.safeZipPath('../x'), isNull);
    expect(PackageSplitter.safeZipPath('a/../../x'), isNull);
    expect(PackageSplitter.safeZipPath('..\\..\\x'), isNull);
    expect(PackageSplitter.safeZipPath('/etc/passwd'), isNull);
    expect(PackageSplitter.safeZipPath('C:/Windows/x'), isNull);
    expect(PackageSplitter.safeZipPath('a\u0000b'), isNull);
    expect(PackageSplitter.safeZipPath('./res//drawable/a..b.png'), 'res/drawable/a..b.png');
    expect(PackageSplitter.safeZipPath('res\\raw\\'), 'res/raw/');
    expect(PackageAnalyzer.safePath('res/a..b.png'), isTrue);
    expect(PackageAnalyzer.safePath('res/../x'), isFalse);
    expect(PackageAnalyzer.safePath('..\\x'), isFalse);
  });

  test('ordem natural e nome final', () {
    expect(PackageSplitter.naturalOrder(['app.apk.010', 'app.apk.002', 'app.apk.001']), ['app.apk.001', 'app.apk.002', 'app.apk.010']);
    expect(PackageSplitter.naturalOrder(['x_parte_10.zip', 'x_parte_2.zip']), ['x_parte_2.zip', 'x_parte_10.zip']);
    expect(PackageSplitter.joinedName('meu app.swb.001'), 'meu app.swb');
    expect(PackageSplitter.joinedName('app_parte_01.zip'), 'app.zip');
    expect(PackageSplitter.checkNumbers(['a.001', 'a.003']), ['Falta a parte 2.']);
    expect(PackageSplitter.checkNumbers(['a.002']), isNotEmpty);
    expect(PackageSplitter.checkNumbers(['a.001', 'a.002']), isEmpty);
  });

  test('pedaços .001 em memória: dividir e juntar dá o mesmo arquivo', () {
    final data = _rand(2 * mb + 123);
    final r = PackageSplitter.splitRawBytes(data, 'app.apk', mb);
    expect(r.parts.map((p) => p.name), ['app.apk.001', 'app.apk.002', 'app.apk.003']);
    expect(r.parts.every((p) => p.size <= mb), isTrue);
    expect(r.manifest, contains(PackageSplitter.sha256(data)));
    final j = PackageSplitter.joinRawBytes({for (final p in r.parts.reversed) p.name: p.bytes!});
    expect(j.name, 'app.apk');
    expect(j.bytes, data);
    expect(j.sha256, PackageSplitter.sha256(data));
    expect(j.warnings, isEmpty);
  });

  test('pedaços .001 em arquivo (sem encher a memória)', () async {
    final tmp = await Directory.systemTemp.createTemp('split');
    addTearDown(() => tmp.delete(recursive: true));
    final data = _rand(3 * mb + 7, 2);
    final src = File(pth.join(tmp.path, 'grande.swb'))..writeAsBytesSync(data);
    final r = await PackageSplitter.splitRawFile(src, Directory(pth.join(tmp.path, 'out')), mb);
    expect(r.parts.length, 4);
    expect(r.parts.last.size, 7);
    final j = await PackageSplitter.joinRawFiles([for (final p in r.parts.reversed) p.file!], Directory(pth.join(tmp.path, 'junto')));
    expect(j.name, 'grande.swb');
    expect(j.file!.readAsBytesSync(), data);
    expect(r.manifest, contains(j.sha256));
  });

  test('ZIPs menores: cada parte abre sozinha, respeita o limite e volta igual', () {
    final files = {
      'AndroidManifest.xml': Uint8List.fromList('<manifest/>'.codeUnits),
      'classes.dex': _rand((2.5 * mb).round(), 3), // maior que a parte: vira .part001…
      'res/drawable/a.png': _rand(400 * 1024, 4),
      'res/drawable/b.png': _rand(400 * 1024, 5),
      'assets/x.txt': Uint8List.fromList('oi'.codeUnits),
    };
    final zip = _zip(files);
    final r = PackageSplitter.splitZip(zip, 'app.apk', mb);
    expect(r.bigFilesSplit, 1);
    expect(r.parts.length, greaterThanOrEqualTo(3));
    for (final p in r.parts) {
      expect(p.size, lessThanOrEqualTo(mb));
      expect(ZipDecoder().decodeBytes(p.bytes!).files, isNotEmpty);
    }
    final j = PackageSplitter.joinZipParts({for (final p in r.parts) p.name: p.bytes!});
    expect(j.name, 'app.zip');
    expect(j.warnings, isEmpty);
    final back = {for (final f in ZipDecoder().decodeBytes(j.bytes!).files) f.name: f.readBytes()};
    expect(back.keys.toSet(), files.keys.toSet());
    files.forEach((k, v) => expect(back[k], v, reason: k));
  });

  test('ZIPs menores: só os grupos escolhidos e caminhos perigosos ignorados', () {
    final zip = _zip({
      'res/drawable/a.png': _rand(1000),
      'src/Main.java': Uint8List.fromList('class Main {}'.codeUnits),
      '../fora.txt': Uint8List.fromList('x'.codeUnits),
    });
    final r = PackageSplitter.splitZip(zip, 'p.zip', mb, only: {PackCategory.code});
    final names = [for (final p in r.parts) ...ZipDecoder().decodeBytes(p.bytes!).files.map((f) => f.name)];
    expect(names, ['src/Main.java']);
    expect(r.skipped, 1);
    expect(r.manifest, contains('Grupos: Código'));
    expect(() => PackageSplitter.splitZip(Uint8List.fromList([1, 2, 3]), 'x', mb), throwsFormatException);
  });

  test('ZIPs menores contam o tamanho comprimido: texto grande cabe em poucas partes', () {
    final texto = Uint8List.fromList(List.generate(3 * mb, (i) => 'abcdefgh\n'.codeUnitAt(i % 9)));
    final zip = _zip({'a.txt': texto, 'b.txt': texto, 'c.bin': _rand(300 * 1024, 9)});
    final r = PackageSplitter.splitZip(zip, 'x.zip', mb);
    expect(r.parts.length, 1); // 6 MB de texto comprimem para poucos KB
    expect(r.bigFilesSplit, 0);
    expect(r.parts.single.entries, 3);
  });

  test('prévia em hexadecimal', () {
    final h = PackageSplitter.hexDump(Uint8List.fromList([0x64, 0x65, 0x78, 0x0A, 0x30, 0x33, 0x35, 0x00, 0xFF]));
    expect(h.split('\n').first, '0000  64 65 78 0A 30 33 35 00  dex.035.');
    expect(h, contains('0008  FF'));
    expect(PackageSplitter.hexDump(_rand(2000), maxBytes: 16), contains('no total'));
  });

  testWidgets('tela abre com as abas Dividir e Juntar', (t) async {
    await t.pumpWidget(const MaterialApp(home: PackageSplitterPage()));
    expect(find.text('Dividir e juntar arquivos'), findsOneWidget);
    expect(find.text('Escolher arquivo'), findsOneWidget);
    await t.tap(find.text('Juntar'));
    await t.pumpAndSettle();
    expect(find.text('Escolher partes'), findsOneWidget);
  });
}
