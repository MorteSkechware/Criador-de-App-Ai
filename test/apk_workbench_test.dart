import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:criador_apps_ia/screens/apk_workbench_page.dart';
import 'package:criador_apps_ia/services/ai_service.dart';
import 'package:criador_apps_ia/services/apk_workbench.dart';
import 'package:criador_apps_ia/services/build_doctor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pointycastle/export.dart';

// ---------------------------------------------------------------------------
// Monta arquivos de teste: XML compilado (AXML), DEX mínimo e APK (ZIP).
// ---------------------------------------------------------------------------

class _W {
  final b = BytesBuilder();
  void u16(int v) => b.add((ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List());
  void u32(int v) => b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void bytes(List<int> v) => b.add(v);
  int get length => b.length;
  Uint8List take() => b.toBytes();
}

const _androidNs = 'http://schemas.android.com/apk/res/android';

/// AXML com <manifest package=...> <uses-sdk minSdk/> <application label/> </manifest>.
Uint8List _axml({String pkg = 'com.teste.app', bool hideAttrNames = false}) {
  final strings = [
    'android', _androidNs, 'manifest', 'package', pkg, 'versionName', '2.5', 'uses-sdk',
    hideAttrNames ? '' : 'minSdkVersion', 'application', 'label', 'Meu App', 'debuggable', 'textSize',
  ];
  int s(String v) => strings.indexOf(v);
  // string pool UTF-16
  final data = _W();
  final offs = <int>[];
  for (final str in strings) {
    offs.add(data.length);
    data.u16(str.length);
    for (final c in str.codeUnits) {
      data.u16(c);
    }
    data.u16(0);
  }
  while (data.length % 4 != 0) {
    data.bytes([0]);
  }
  final poolBody = data.take();
  final pool = _W()
    ..u16(0x0001)
    ..u16(28)
    ..u32(28 + offs.length * 4 + poolBody.length)
    ..u32(strings.length)
    ..u32(0)
    ..u32(0) // flags: UTF-16
    ..u32(28 + offs.length * 4)
    ..u32(0);
  for (final o in offs) {
    pool.u32(o);
  }
  pool.bytes(poolBody);

  // mapa de recursos: índice 8 (minSdkVersion) = 0x0101020c
  final resMap = _W()
    ..u16(0x0180)
    ..u16(8)
    ..u32(8 + 9 * 4);
  for (var i = 0; i < 9; i++) {
    resMap.u32(i == 8 ? 0x0101020c : 0);
  }

  final tree = _W();
  void node(int type, int size) => tree
    ..u16(type)
    ..u16(16)
    ..u32(size)
    ..u32(1)
    ..u32(0xFFFFFFFF);
  void attr(int ns, int name, int raw, int type, int value) => tree
    ..u32(ns)
    ..u32(name)
    ..u32(raw)
    ..u16(8)
    ..bytes([0, type])
    ..u32(value);
  void start(String name, List<void Function()> attrs) {
    node(0x0102, 16 + 20 + attrs.length * 20);
    tree
      ..u32(0xFFFFFFFF)
      ..u32(s(name))
      ..u16(20)
      ..u16(20)
      ..u16(attrs.length)
      ..u16(0)
      ..u16(0)
      ..u16(0);
    for (final a in attrs) {
      a();
    }
  }

  void end(String name) {
    node(0x0103, 24);
    tree
      ..u32(0xFFFFFFFF)
      ..u32(s(name));
  }

  node(0x0100, 24);
  tree
    ..u32(s('android'))
    ..u32(s(_androidNs));
  start('manifest', [
    () => attr(0xFFFFFFFF, s('package'), s(pkg), 0x03, s(pkg)),
    () => attr(s(_androidNs), s('versionName'), s('2.5'), 0x03, s('2.5')),
  ]);
  start('uses-sdk', [() => attr(s(_androidNs), 8, 0xFFFFFFFF, 0x10, 21)]);
  end('uses-sdk');
  start('application', [
    () => attr(s(_androidNs), s('label'), s('Meu App'), 0x03, s('Meu App')),
    () => attr(s(_androidNs), s('debuggable'), 0xFFFFFFFF, 0x12, 0xFFFFFFFF),
    () => attr(s(_androidNs), s('textSize'), 0xFFFFFFFF, 0x05, (16 << 8) | 2), // 16sp
  ]);
  end('application');
  end('manifest');
  node(0x0101, 24);
  tree
    ..u32(s('android'))
    ..u32(s(_androidNs));

  final body = [...pool.take(), ...resMap.take(), ...tree.take()];
  final out = _W()
    ..u16(0x0003)
    ..u16(8)
    ..u32(8 + body.length)
    ..bytes(body);
  return out.take();
}

/// DEX mínimo com as classes dadas (só o que o leitor usa: strings, tipos e class_defs).
Uint8List _dex(List<String> classes, {bool breakChecksum = false}) {
  final descs = [for (final c in classes) 'L${c.replaceAll('.', '/')};'];
  const header = 0x70;
  final stringIdsOff = header;
  final typeIdsOff = stringIdsOff + descs.length * 4;
  final classDefsOff = typeIdsOff + descs.length * 4;
  final dataOff = classDefsOff + descs.length * 32;
  final data = _W();
  final strOffs = <int>[];
  for (final d in descs) {
    strOffs.add(dataOff + data.length);
    data
      ..bytes([d.length])
      ..bytes(utf8.encode(d))
      ..bytes([0]);
  }
  final body = _W();
  for (final o in strOffs) {
    body.u32(o);
  }
  for (var i = 0; i < descs.length; i++) {
    body.u32(i);
  }
  for (var i = 0; i < descs.length; i++) {
    body
      ..u32(i)
      ..u32(1)
      ..u32(0xFFFFFFFF)
      ..u32(0)
      ..u32(0xFFFFFFFF)
      ..u32(0)
      ..u32(0)
      ..u32(0);
  }
  final rest = [...body.take(), ...data.take()];
  final total = header + rest.length;
  final h = ByteData(header);
  final magic = utf8.encode('dex\n035\x00');
  for (var i = 0; i < 8; i++) {
    h.setUint8(i, magic[i]);
  }
  h
    ..setUint32(32, total, Endian.little)
    ..setUint32(36, header, Endian.little)
    ..setUint32(40, 0x12345678, Endian.little)
    ..setUint32(56, descs.length, Endian.little)
    ..setUint32(60, stringIdsOff, Endian.little)
    ..setUint32(64, descs.length, Endian.little)
    ..setUint32(68, typeIdsOff, Endian.little)
    ..setUint32(88, 7, Endian.little)
    ..setUint32(96, descs.length, Endian.little)
    ..setUint32(100, classDefsOff, Endian.little);
  final out = Uint8List.fromList([...h.buffer.asUint8List(), ...rest]);
  final sum = DexReader.adler32(out, 12) ^ (breakChecksum ? 1 : 0);
  ByteData.sublistView(out).setUint32(8, sum, Endian.little);
  return out;
}

Uint8List _zip(Map<String, List<int>> files, {Set<String> stored = const {}}) {
  final a = Archive();
  for (final e in files.entries) {
    a.addFile(stored.contains(e.key)
        ? ArchiveFile.noCompress(e.key, e.value.length, e.value)
        : ArchiveFile.bytes(e.key, e.value));
  }
  return Uint8List.fromList(ZipEncoder().encodeBytes(a));
}

String _sha256(List<int> d) => base64Encode(SHA256Digest().process(Uint8List.fromList(d)));

/// Põe um APK Signing Block (com os ids dados) antes do diretório central.
Uint8List _withSigningBlock(Uint8List zip, List<int> ids) {
  final bd = ByteData.sublistView(zip);
  var eocd = zip.length - 22;
  while (bd.getUint32(eocd, Endian.little) != 0x06054b50) {
    eocd--;
  }
  final cd = bd.getUint32(eocd + 16, Endian.little);
  final pairs = _W();
  for (final id in ids) {
    pairs
      ..u32(12)
      ..u32(0) // tamanho uint64 (12 = id + 8 bytes)
      ..u32(id)
      ..u32(0)
      ..u32(0);
  }
  final p = pairs.take();
  final size = p.length + 8 + 16;
  final blk = _W()
    ..u32(size)
    ..u32(0)
    ..bytes(p)
    ..u32(size)
    ..u32(0)
    ..bytes(utf8.encode('APK Sig Block 42'));
  final b = blk.take();
  final out = Uint8List.fromList([...zip.sublist(0, cd), ...b, ...zip.sublist(cd)]);
  ByteData.sublistView(out).setUint32(eocd + b.length + 16, cd + b.length, Endian.little);
  return out;
}

void main() {
  group('Manifesto legível (AXML)', () {
    test('decodifica tags, namespace, textos, números, booleanos e dimensões', () {
      final x = AxmlText.decode(_axml());
      expect(x, contains('<manifest'));
      expect(x, contains('xmlns:android="$_androidNs"'));
      expect(x, contains('package="com.teste.app"'));
      expect(x, contains('android:versionName="2.5"'));
      expect(x, contains('android:minSdkVersion="21"'));
      expect(x, contains('android:label="Meu App"'));
      expect(x, contains('android:debuggable="true"'));
      expect(x, contains('android:textSize="16sp"'));
      expect(x, contains('<uses-sdk'));
      expect(x, contains('</manifest>'));
    });

    test('nome de atributo escondido vem do mapa de recursos', () {
      expect(AxmlText.decode(_axml(hideAttrNames: true)), contains('android:minSdkVersion="21"'));
    });

    test('valores formatados', () {
      expect(AxmlText.formatValue(0x01, 0x7F0B0012, null), '@0x7F0B0012');
      expect(AxmlText.formatValue(0x1c, 0xFF2196F3, null), '#FF2196F3');
      expect(AxmlText.formatValue(0x05, (8 << 8) | 1, null), '8dp');
      expect(AxmlText.formatValue(0x10, 0xFFFFFFFF, null), '-1');
    });

    test('texto comum não é AXML', () {
      expect(AxmlText.isBinary(Uint8List.fromList(utf8.encode('<manifest/>'))), isFalse);
      expect(() => AxmlText.decode(Uint8List.fromList(utf8.encode('<a/>'))), throwsFormatException);
    });
  });

  group('DEX', () {
    test('lê classes, contagens e confere a soma', () {
      final d = DexReader.read('classes.dex', _dex(['com.teste.app.MainActivity', 'io.flutter.Main', 'okhttp3.Call']));
      expect(d.version, '035');
      expect(d.classes, 3);
      expect(d.methods, 7);
      expect(d.checksumOk, isTrue);
      expect(d.classNames, contains('com.teste.app.MainActivity'));
      expect(DexReader.madeWith(d.classNames), containsAll(['Flutter', 'OkHttp']));
      expect(d.topPackages().first.key, isNotEmpty);
    });

    test('soma que não bate é avisada', () {
      expect(DexReader.read('classes.dex', _dex(['a.B'], breakChecksum: true)).checksumOk, isFalse);
    });
  });

  group('Assinaturas', () {
    test('v1: confere os resumos do MANIFEST.MF e acha arquivos mexidos', () {
      final good = utf8.encode('{"ok":true}');
      final mf = 'Manifest-Version: 1.0\r\n\r\n'
          'Name: assets/a.json\r\nSHA-256-Digest: ${_sha256(good)}\r\n\r\n'
          'Name: assets/b.json\r\nSHA-256-Digest: ${_sha256(utf8.encode('original'))}\r\n\r\n';
      final apk = _zip({
        'AndroidManifest.xml': _axml(),
        'assets/a.json': good,
        'assets/b.json': utf8.encode('mexido'),
        'assets/novo.txt': utf8.encode('x'),
        'META-INF/MANIFEST.MF': utf8.encode(mf),
        'META-INF/CERT.SF': utf8.encode('x'),
        'META-INF/CERT.RSA': [1, 2, 3],
      });
      final o = ApkOverview.read(apk);
      expect(o.signature.hasV1, isTrue);
      expect(o.signature.checked, 1);
      expect(o.signature.broken, ['assets/b.json']);
      expect(o.signature.notListed, containsAll(['AndroidManifest.xml', 'assets/novo.txt']));
      expect(o.signature.intact, isFalse);
    });

    test('MANIFEST.MF com linha quebrada (nome longo)', () {
      final m = SignatureCheck.parseManifest('Name: res/drawable/um_nome_muito_l\r\n ongo.png\r\nSHA1-Digest: abc=\r\n');
      expect(m['res/drawable/um_nome_muito_longo.png'], ('SHA1', 'abc='));
    });

    test('v2/v3: acha o APK Signing Block', () {
      final apk = _withSigningBlock(_zip({'AndroidManifest.xml': _axml()}), [0x7109871a, 0xf05368c0]);
      final o = ApkOverview.read(apk);
      expect(o.signature.v2, isTrue);
      expect(o.signature.v3, isTrue);
      expect(o.signature.schemes, 'v2 + v3');
      expect(o.packageId, 'com.teste.app');
      expect(o.versionName, '2.5');
      expect(o.minSdk, '21');
    });

    test('sem assinatura', () {
      final o = ApkOverview.read(_zip({'AndroidManifest.xml': _axml()}));
      expect(o.signature.signed, isFalse);
    });
  });

  group('Edição do APK', () {
    Uint8List apk() => _zip({
          'AndroidManifest.xml': _axml(),
          'classes.dex': _dex(['com.teste.app.MainActivity']),
          'resources.arsc': List.filled(64, 7),
          'lib/arm64-v8a/libx.so': List.filled(32, 1),
          'assets/config.json': utf8.encode('{"titulo":"Oi"}'),
          'res/drawable/logo.png': [0x89, 0x50, 0x4E, 0x47],
          'META-INF/MANIFEST.MF': utf8.encode('Manifest-Version: 1.0\r\n'),
          'META-INF/CERT.RSA': [1, 2, 3],
        }, stored: {'resources.arsc', 'lib/arm64-v8a/libx.so'});

    test('trocar, criar, apagar, desfazer e voltar ao original', () {
      final s = ApkEditSession('app.apk', apk());
      expect(s.readText('assets/config.json'), '{"titulo":"Oi"}');
      s.putText('assets/config.json', '{"titulo":"Olá"}');
      s.putText('assets/novo.txt', 'novo');
      s.delete('res/drawable/logo.png');
      expect(s.changes, {
        'assets/config.json': EditKind.changed,
        'assets/novo.txt': EditKind.added,
        'res/drawable/logo.png': EditKind.deleted,
      });
      expect(s.paths, isNot(contains('res/drawable/logo.png')));
      expect(s.undo(), 'apagar res/drawable/logo.png');
      expect(s.exists('res/drawable/logo.png'), isTrue);
      s.revert('assets/config.json');
      expect(s.readText('assets/config.json'), '{"titulo":"Oi"}');
      // voltar ao mesmo conteúdo não conta como mudança
      s.putText('assets/config.json', '{"titulo":"Oi"}');
      expect(s.kindOf('assets/config.json'), isNull);
    });

    test('não aceita caminhos perigosos nem mexer na assinatura', () {
      final s = ApkEditSession('app.apk', apk());
      expect(() => s.putText('../fora.txt', 'x'), throwsFormatException);
      expect(() => s.putText('META-INF/CERT.SF', 'x'), throwsFormatException);
      expect(ApkEditSession.cleanPath('/assets//a.txt'), 'assets/a.txt');
      expect(ApkEditSession.cleanPath('C:/a'), isNull);
    });

    test('XML compilado e DEX não são editáveis como texto', () {
      final s = ApkEditSession('app.apk', apk());
      expect(ApkEditSession.isEditableText('AndroidManifest.xml', s.read('AndroidManifest.xml')!), isFalse);
      expect(ApkEditSession.isEditableText('classes.dex', s.read('classes.dex')!), isFalse);
      expect(s.readText('AndroidManifest.xml'), contains('package="com.teste.app"')); // só leitura
    });

    test('APK novo: sem assinatura antiga, com as mudanças e compressão mantida', () {
      final s = ApkEditSession('app.apk', apk());
      s.putText('assets/config.json', '{"titulo":"Novo"}');
      s.put('lib/x86/liby.so', Uint8List.fromList(List.filled(16, 2)));
      final out = ApkEditSession.buildFrom(s.original, s.rawChanges);
      final z = ZipDecoder().decodeBytes(out);
      final names = z.files.map((f) => f.name).toSet();
      expect(names, isNot(contains('META-INF/MANIFEST.MF')));
      expect(names, isNot(contains('META-INF/CERT.RSA')));
      expect(names, containsAll(['AndroidManifest.xml', 'classes.dex', 'lib/x86/liby.so']));
      expect(utf8.decode(z.findFile('assets/config.json')!.content as List<int>), '{"titulo":"Novo"}');
      expect(z.findFile('resources.arsc')!.compression, CompressionType.none);
      expect(z.findFile('lib/arm64-v8a/libx.so')!.compression, CompressionType.none);
      expect(z.findFile('lib/x86/liby.so')!.compression, CompressionType.none);
      // e continua abrindo na oficina
      expect(ApkOverview.read(out).packageId, 'com.teste.app');
    });

    test('contexto da IA lista os arquivos e o manifesto', () {
      final s = ApkEditSession('app.apk', apk());
      final c = s.aiContext(openPath: 'assets/config.json');
      expect(c, contains('assets/config.json'));
      expect(c, contains('xml compilado'));
      expect(c, contains('[AndroidManifest.xml, só leitura]'));
      expect(c, contains('{"titulo":"Oi"}'));
    });
  });

  group('Plano da IA', () {
    Uint8List apk() => _zip({
          'AndroidManifest.xml': _axml(),
          'assets/config.json': utf8.encode('{\n  "titulo": "Oi",\n  "cor": "#000000"\n}'),
          'assets/index.html': utf8.encode('<h1>Oi</h1>'),
        });

    test('lê os passos e ignora caminhos/ações inválidos', () {
      final plan = PatchPlan.fromJson({
        'summary': 'Troca o título',
        'steps': [
          {'action': 'replace_text', 'path': 'assets/config.json', 'find': '"Oi"', 'content': '"Olá"', 'reason': 'título'},
          {'action': 'create', 'path': '/assets/novo.txt', 'content': 'x'},
          {'action': 'overwrite', 'path': '../../etc/passwd', 'content': 'x'},
          {'action': 'explodir', 'path': 'assets/a.txt'},
          {'action': 'overwrite', 'path': 'META-INF/CERT.SF', 'content': 'x'},
        ],
      });
      expect(plan.steps.length, 2);
      expect(plan.dropped, 3);
      expect(plan.steps[1].path, 'assets/novo.txt');
    });

    test('aplicar, antes/depois e erros claros', () {
      final s = ApkEditSession('app.apk', apk());
      final plan = PatchPlan.fromJson({
        'steps': [
          {'action': 'replace_text', 'path': 'assets/config.json', 'find': '"Oi"', 'content': '"Olá"'},
          {'action': 'overwrite', 'path': 'AndroidManifest.xml', 'content': '<manifest/>'},
          {'action': 'replace_text', 'path': 'assets/index.html', 'find': 'não existe', 'content': 'x'},
          {'action': 'delete', 'path': 'assets/index.html'},
        ],
      });
      final (before, after) = plan.steps[0].preview(s)!;
      expect(before, contains('"Oi"'));
      expect(after, contains('"Olá"'));
      expect(plan.steps[0].apply(s), isNull);
      expect(s.readText('assets/config.json'), contains('"Olá"'));
      expect(plan.steps[1].apply(s), contains('XML compilado'));
      expect(plan.steps[2].preview(s), isNull);
      expect(plan.steps[2].apply(s), contains('não foi achado'));
      expect(plan.steps[3].apply(s), isNull);
      expect(s.exists('assets/index.html'), isFalse);
      expect(s.undo(), 'IA: apagar arquivo assets/index.html');
      expect(s.exists('assets/index.html'), isTrue);
    });

    test('tarefa da IA tem regras e formato próprios', () {
      final schema = jsonEncode(AiService.debugSchema(AiTask.apkPatch));
      expect(schema, contains('replace_text'));
      expect(schema, contains('steps'));
      expect(AiService.debugRules(AiTask.apkPatch), contains('classes*.dex'));
    });
  });

  group('Diferença de linhas', () {
    test('mostra o que entrou e saiu, escondendo o que é igual longe', () {
      final a = List.generate(30, (i) => 'linha $i').join('\n');
      final b = a.replaceFirst('linha 15', 'linha QUINZE');
      final d = LineDiff.diff(a, b);
      expect(LineDiff.counts(d), (1, 1));
      expect(d.where((l) => l.kind == '-').single.text, 'linha 15');
      expect(d.where((l) => l.kind == '+').single.text, 'linha QUINZE');
      expect(d.first.kind, '…');
      expect(d.length, lessThan(12));
    });

    test('arquivo novo e arquivo apagado', () {
      expect(LineDiff.counts(LineDiff.diff('', 'a\nb')), (2, 0));
      expect(LineDiff.counts(LineDiff.diff('a\nb', '')), (0, 2));
      expect(LineDiff.diff('igual', 'igual'), isEmpty);
    });
  });

  testWidgets('tela da Oficina de APK abre vazia com o botão de abrir', (t) async {
    await t.pumpWidget(const MaterialApp(home: ApkWorkbenchPage()));
    expect(find.text('Oficina de APK'), findsOneWidget);
    expect(find.text('Abrir APK'), findsOneWidget);
  });

  group('Vai instalar? (ideias do ApkCraft)', () {
    InstallReport check(Uint8List apk) => InstallDoctor.analyze(apk, ApkOverview.read(apk));
    List<String> titles(InstallReport r, CheckLevel l) => [for (final c in r.checks) if (c.level == l) c.title];

    test('lê o diretório central: compressão e onde começam os dados', () {
      final arsc = List<int>.generate(64, (i) => i);
      final apk = _zip({'AndroidManifest.xml': _axml(), 'resources.arsc': arsc, 'a.txt': utf8.encode('x' * 500)}, stored: {'resources.arsc'});
      final e = {for (final x in InstallDoctor.zipEntries(apk)) x.name: x};
      expect(e.keys, containsAll(['AndroidManifest.xml', 'resources.arsc', 'a.txt']));
      expect(e['resources.arsc']!.stored, isTrue);
      expect(e['a.txt']!.stored, isFalse);
      final off = e['resources.arsc']!.dataOffset;
      expect(apk.sublist(off, off + 64), arsc);
    });

    test('sem assinatura e sem DEX: não instala, com o motivo', () {
      final r = check(_zip({'AndroidManifest.xml': _axml(), 'resources.arsc': [1, 2, 3, 4]}));
      expect(r.canInstall, isFalse);
      expect(titles(r, CheckLevel.error), containsAll(['Nenhum classes.dex', 'Sem assinatura']));
      expect(titles(r, CheckLevel.ok), contains('Manifesto compilado'));
      expect(r.score, lessThan(60));
      expect(r.aiPrompt(), contains('Sem assinatura'));
    });

    test('manifesto em texto puro é erro', () {
      final r = check(_zip({'AndroidManifest.xml': utf8.encode('<manifest package="com.a.b"><application/></manifest>'), 'classes.dex': _dex(['a.B'])}));
      expect(titles(r, CheckLevel.error), contains('Manifesto em texto puro'));
    });

    test('assinado (v2) com DEX válido: instala', () {
      final apk = _withSigningBlock(_zip({'AndroidManifest.xml': _axml(), 'classes.dex': _dex(['com.teste.app.Main'])}), [0x7109871a]);
      final r = check(apk);
      expect(titles(r, CheckLevel.error), isEmpty);
      expect(r.canInstall, isTrue);
      expect(titles(r, CheckLevel.ok), containsAll(['1 DEX válido(s)', 'Assinado com v2']));
      expect(r.summary, startsWith('Instala'));
    });

    test('passo da IA que quebra o XML é recusado; arquivo que já vinha quebrado passa', () {
      final s = ApkEditSession('app.apk', _zip({
        'AndroidManifest.xml': _axml(),
        'res/xml/ok.xml': utf8.encode('<a><b/></a>'),
        'res/xml/ruim.xml': utf8.encode('<a><b></a>'),
      }));
      final bad = PatchStep(action: PatchStepAction.replaceText, path: 'res/xml/ok.xml', find: '<b/>', content: '<b>');
      expect(bad.apply(s), contains('A checagem recusou'));
      expect(s.changes, isEmpty);
      final good = PatchStep(action: PatchStepAction.replaceText, path: 'res/xml/ok.xml', find: '<b/>', content: '<c/>');
      expect(good.apply(s), isNull);
      final old = PatchStep(action: PatchStepAction.replaceText, path: 'res/xml/ruim.xml', find: '<a>', content: '<x>');
      expect(old.apply(s), isNull);
      final json = PatchStep(action: PatchStepAction.create, path: 'assets/c.json', content: '{"a": }');
      expect(json.apply(s), contains('JSON'));
    });
  });
}
