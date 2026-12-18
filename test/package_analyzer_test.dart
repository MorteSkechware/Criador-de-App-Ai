import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:criador_apps_ia/models/app_project.dart';
import 'package:criador_apps_ia/services/package_analyzer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Certificado de teste (gerado com keytool, sem uso real).
const _pem = '''
-----BEGIN CERTIFICATE-----
MIIC+TCCAeGgAwIBAgIIbNhbeqBodmQwDQYJKoZIhvcNAQEMBQAwKjEQMA4GA1UE
ChMHQ3JpYWRvcjEWMBQGA1UEAxMNVGVzdGUgQ3JpYWRvcjAgFw0yNjEyMTgyMTI4
NTRaGA8yMDU0MDUwNTIxMjg1NFowKjEQMA4GA1UEChMHQ3JpYWRvcjEWMBQGA1UE
AxMNVGVzdGUgQ3JpYWRvcjCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEB
AOhdMHgGjpSbYn81uN2jei4OE60mvod+abGaka7AgP17NzFC5JMaHKTuHICBtmK9
awSwAhJ4rPqerrLqqih3+YgR4hxDVSbkyXeo3habmW17pfBVQPCcsaPpN2RixqZA
5SCwG6kR55mztK1ywcBFmCsGRy0QXA8HnGJ8oe3ALmMXB7sIDup42w0nQlND9QY8
4Wv8RY27zKDOwIT36u+YYxm1VcG7GLQVTYeWM7fzOpbYNyyptnu8BTdfqqTOIEch
duTS7YLTaCYo8lE+RJO0lWaWBWXBsgeRHc28O20yyOFxt4HKQ+IsLEgjQYwXa6hO
Cpmnzd13NIDr1Odv7PWRPysCAwEAAaMhMB8wHQYDVR0OBBYEFCpvZQKjJXSboCA+
KvjoyH8zFHkjMA0GCSqGSIb3DQEBDAUAA4IBAQA6cunUO7WIPsDqOD23/tbWN0CU
1Po4TG7c3h4GBHIzP1VK7irfRescwO1jJCsFFFQ8R9NXXvX0kVCYLfi8ImdbrUNx
0drywtrOMAOMgjgcEr8m+AG+5a1qSr6b4gslGpb8Q5Eg5YKppsSWHo6YCzdH90Lz
Q1DitrnBI9Gg3K72oaMQJRCrlE6aCVSQ0UEyzrUh4tUzy9+VPhCuqRsSTd4imENx
1dZwNMqOmYxb9QPUI30MP/Gw8YswQxKGXBVa8/CzUIpxXYXmhAaCAzc9xE/k3daT
lrXgVZtadJBpQKOFXQlYfOFv9ZVFVEn3y3yQ3MtyKWwjONf1Bux7Z8031I0Z
-----END CERTIFICATE-----
''';

Uint8List _zip(Map<String, List<int>> files) {
  final a = Archive();
  for (final e in files.entries) {
    a.addFile(ArchiveFile(e.key, e.value.length, e.value));
  }
  return Uint8List.fromList(ZipEncoder().encode(a));
}

void main() {
  final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
  final bigPng = [...png, ...List.filled(2000, 0)];

  Uint8List sample() => _zip({
        'app/build.gradle.kts': utf8.encode('android { namespace = "com.loja.nova" }'),
        'app/src/main/AndroidManifest.xml': utf8.encode(
            '<manifest><uses-permission android:name="android.permission.INTERNET"/><uses-permission android:name="android.permission.CAMERA"/></manifest>'),
        'app/src/main/java/com/loja/api/ApiService.kt':
            utf8.encode('const val BASE = "https://api.loja.com/v1/produtos"\n// xmlns http://schemas.android.com/apk/res/android'),
        'app/src/main/res/values/colors.xml': utf8.encode('<resources><color name="p">#FF6200EE</color><color name="s">#03DAC5</color>'
            '<color name="x">#03DAC5</color></resources>'),
        'app/src/main/res/drawable/fundo.xml': utf8.encode('<shape xmlns:android="x"><solid android:color="#112233"/></shape>'),
        'app/src/main/res/drawable/Logo Loja.png': bigPng,
        'app/src/main/assets/fonts/Inter.ttf': List.filled(3000, 1),
        'app/src/main/assets/dados/lista.json': utf8.encode('[1,2,3]'),
        'app/src/main/java/com/loja/Util.java': utf8.encode('public class Util {}'),
        'META-INF/CERT.pem': utf8.encode(_pem),
        'lib/arm64-v8a/libx.so': [0, 1, 2],
        '../fora.txt': utf8.encode('zip slip'),
      });

  test('analisa projeto: tipo, pacote, APIs, cores, permissões, certificado e grupos', () {
    final a = PackageAnalyzer.analyze(sample(), 'loja.zip');
    expect(a.kind, PackageKind.android);
    expect(a.packageId, 'com.loja.nova');
    expect(a.urls, ['https://api.loja.com/v1/produtos']);
    expect(a.colors.first, 0xFF03DAC5); // a mais usada primeiro
    expect(a.colors, containsAll([0xFF6200EE, 0xFF112233]));
    expect(a.permissions, ['android.permission.CAMERA', 'android.permission.INTERNET']);
    expect(a.entries.any((e) => e.path.contains('..')), isFalse);
    expect(a.certificates.single.sha256,
        'C1:7A:9E:78:D4:FE:69:45:19:10:4C:9F:28:2F:DD:59:1E:96:25:5A:8B:3A:44:96:CD:98:1F:CA:0D:B5:BB:08');
    expect(a.certificates.single.sha1, 'D8:5C:62:88:AE:7A:BE:B0:7B:5A:E2:3B:B0:FF:CB:30:90:6E:FF:A5');
    expect(a.certificates.single.owner, 'Teste Criador, Criador');
    expect(a.certificates.single.validTo, '05/05/2054');
    PackEntry e(String end) => a.entries.firstWhere((x) => x.path.endsWith(end));
    expect(e('ApiService.kt').category, PackCategory.api);
    expect(e('colors.xml').category, PackCategory.ui);
    expect(e('libx.so').category, PackCategory.binary);
    expect(e('AndroidManifest.xml').score, greaterThanOrEqualTo(96));
    expect(e('libx.so').bringAs, isNull);
    expect(a.best().map((x) => x.name), containsAll(['Logo Loja.png', 'Inter.ttf', 'fundo.xml']));
  });

  test('leva imagens, fontes, recursos XML, Java, assets e permissões sem trocar o que existe', () {
    final zip = sample();
    final a = PackageAnalyzer.analyze(zip, 'loja.zip');
    final p = AppProject(id: 't', name: 'T')..images['logo_loja'] = 'antiga';
    final got = PackageAnalyzer.bring(p, zip, a.entries);
    expect(p.images['logo_loja'], 'antiga');
    expect(p.fonts.containsKey('inter'), isTrue);
    expect(p.resFiles['drawable/fundo.xml'], contains('<shape'));
    expect(p.resFiles.containsKey('values/colors.xml'), isTrue);
    expect(p.javaFiles['Util.java'], 'public class Util {}');
    expect(p.assets.containsKey('dados/lista.json'), isTrue);
    expect(got, isNot(contains('imagem logo_loja')));
    expect(PackageAnalyzer.bringPermissions(p, a.permissions), hasLength(2));
    expect(PackageAnalyzer.bringPermissions(p, a.permissions), isEmpty);
  });

  test('manifesto binário do APK: pacote e permissões pelo string pool', () {
    // string pool UTF-16 mínimo com 4 textos
    final strs = ['manifest', 'com.app.teste', 'com.app.teste.fileprovider', 'android.permission.INTERNET'];
    final body = BytesBuilder();
    final offs = <int>[];
    for (final s in strs) {
      offs.add(body.length);
      final b = ByteData(2 + s.length * 2 + 2)..setUint16(0, s.length, Endian.little);
      for (var i = 0; i < s.length; i++) {
        b.setUint16(2 + i * 2, s.codeUnitAt(i), Endian.little);
      }
      body.add(b.buffer.asUint8List());
    }
    final hdr = ByteData(8 + 28 + offs.length * 4);
    hdr.setUint16(0, 0x0003, Endian.little);
    hdr.setUint16(8, 0x0001, Endian.little);
    hdr.setUint32(16, strs.length, Endian.little);
    hdr.setUint32(24, 0, Endian.little);
    hdr.setUint32(28, 28 + offs.length * 4, Endian.little);
    for (var i = 0; i < offs.length; i++) {
      hdr.setUint32(36 + i * 4, offs[i], Endian.little);
    }
    final axml = Uint8List.fromList([...hdr.buffer.asUint8List(), ...body.toBytes()]);
    expect(PackageAnalyzer.axmlStrings(axml), strs);
    final a = PackageAnalyzer.analyze(_zip({'AndroidManifest.xml': axml, 'classes.dex': [1, 2, 3]}), 'app.apk');
    expect(a.kind, PackageKind.apk);
    expect(a.packageId, 'com.app.teste');
    expect(a.permissions, ['android.permission.INTERNET']);
  });

  test('ZIP inválido dá erro claro', () {
    expect(() => PackageAnalyzer.analyze(Uint8List.fromList([1, 2, 3]), 'x.zip'), throwsFormatException);
  });

  test('testar API: status, tempo e prévia; link inválido não chama a rede', () async {
    final c = MockClient((r) async => http.Response('{"ok":true}', 200, headers: {'content-type': 'application/json; charset=utf-8'}));
    final r = await PackageAnalyzer.probe('https://api.loja.com/v1', client: c);
    expect(r.ok, isTrue);
    expect(r.status, 200);
    expect(r.type, 'application/json');
    expect(r.preview, '{"ok":true}');
    final bad = await PackageAnalyzer.probe('ftp://x', client: c);
    expect(bad.ok, isFalse);
    expect(bad.error, isNotEmpty);
    final c404 = MockClient((r) async => http.Response('nada', 404));
    expect((await PackageAnalyzer.probe('https://x.com/a', client: c404)).ok, isFalse);
  });
}
