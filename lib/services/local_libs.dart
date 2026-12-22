import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Biblioteca local (como o local_libs do Sketchware Pro): uma pasta com classes.jar, classes.dex,
/// res/ e o nome do pacote (package.txt ou config).
class LocalLib {
  LocalLib(this.dir);
  final Directory dir;

  String get name => p.basename(dir.path);

  String get package {
    for (final n in const ['package.txt', 'config']) {
      final f = File(p.join(dir.path, n));
      if (f.existsSync()) return f.readAsStringSync().trim();
    }
    return '';
  }

  bool get hasDex => dir.listSync().any((e) => RegExp(r'^classes\d*\.dex$').hasMatch(p.basename(e.path)));
  bool get hasJar => dir.listSync().any((e) => e.path.endsWith('.jar'));
  bool get hasRes => Directory(p.join(dir.path, 'res')).existsSync();
}

/// Gerenciador de bibliotecas locais: importar .jar/.aar/.zip, baixar do Maven e copiar as do Sketchware Pro.
class LocalLibs {
  LocalLibs._();

  static const _ch = MethodChannel('criadorapps/builder');

  /// Pasta das bibliotecas (nos testes dá para trocar).
  static Directory? rootOverride;

  /// Onde o Sketchware Pro guarda as bibliotecas locais.
  static const proFolder = '/storage/emulated/0/.sketchware/libs/local_libs';

  static Future<Directory> root() async {
    final d = rootOverride ?? Directory(p.join((await getApplicationSupportDirectory()).path, 'local_libs'));
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  static Future<List<LocalLib>> list() async {
    final r = await root();
    final out = [
      for (final e in r.listSync())
        if (e is Directory) LocalLib(e),
    ];
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  /// Pastas das bibliotecas ligadas no projeto (as que existem e têm dex).
  static Future<List<String>> dirsFor(List<String> names) async {
    if (names.isEmpty) return const [];
    final r = await root();
    return [
      for (final n in names)
        if (Directory(p.join(r.path, n)).existsSync() && LocalLib(Directory(p.join(r.path, n))).hasDex) p.join(r.path, n),
    ];
  }

  /// Pastas dos .jar guardados no projeto (nome.jar -> base64). Cada um é convertido (dex) uma vez só;
  /// o final do nome da pasta muda com o conteúdo, então trocar o .jar gera de novo.
  static Future<List<String>> dirsForJars(Map<String, String> jars) async {
    final out = <String>[];
    for (final e in jars.entries) {
      final bytes = base64Decode(e.value);
      final d = Directory(p.join((await root()).path, 'jar_${safeName(p.basenameWithoutExtension(e.key))}_${getCrc32(bytes).toRadixString(16)}'));
      if (!d.existsSync()) await d.create(recursive: true);
      final lib = LocalLib(d);
      if (!lib.hasDex) {
        await File(p.join(d.path, 'classes.jar')).writeAsBytes(bytes);
        final problem = await dex(lib);
        if (problem != null) {
          await d.delete(recursive: true);
          throw PlatformException(code: 'jar', message: '${e.key}: $problem');
        }
      }
      out.add(d.path);
    }
    return out;
  }

  /// Bibliotecas locais que vieram dentro do backup .swb (local_libs/nome/…). As que já existem ficam como estão.
  /// Devolve as que não deu para converter (nome: motivo).
  static Future<List<String>> installBackup(Map<String, Map<String, Uint8List>> libs) async {
    final problems = <String>[];
    for (final l in libs.entries) {
      final d = Directory(p.join((await root()).path, l.key));
      if (safeName(l.key) != l.key || d.existsSync()) continue;
      for (final f in l.value.entries) {
        final to = p.normalize(p.join(d.path, f.key));
        if (!p.isWithin(d.path, to)) continue;
        await File(to).create(recursive: true);
        await File(to).writeAsBytes(f.value);
      }
      if (!d.existsSync()) continue;
      final lib = LocalLib(d);
      if (!lib.hasDex) {
        final problem = lib.hasJar ? await dex(lib) : 'sem classes.jar';
        if (problem != null) problems.add('${l.key}: $problem');
      }
    }
    return problems;
  }

  static Future<void> delete(String name) async {
    final d = Directory(p.join((await root()).path, name));
    if (d.existsSync()) await d.delete(recursive: true);
  }

  static String safeName(String n) {
    final s = n.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return s.isEmpty ? 'biblioteca' : s;
  }

  static Future<Directory> _fresh(String name) async {
    final r = await root();
    final n = safeName(name);
    var d = Directory(p.join(r.path, n));
    var i = 2;
    while (d.existsSync()) {
      d = Directory(p.join(r.path, '${n}_$i'));
      i++;
    }
    await d.create(recursive: true);
    return d;
  }

  /// Importa .jar, .aar ou .zip (pasta do Sketchware Pro compactada). Devolve a biblioteca e um aviso, se houver.
  static Future<(LocalLib, String?)> importBytes(String fileName, List<int> bytes) async {
    final base = p.basenameWithoutExtension(fileName);
    final ext = p.extension(fileName).toLowerCase();
    final d = await _fresh(base);
    try {
      if (ext == '.jar') {
        await File(p.join(d.path, 'classes.jar')).writeAsBytes(bytes);
      } else if (ext == '.aar' || ext == '.zip') {
        final z = ZipDecoder().decodeBytes(bytes);
        // .zip com uma pasta só dentro (ex.: minhalib/classes.jar): tira a pasta
        final names = z.files.where((f) => f.isFile).map((f) => f.name).toList();
        final top = names.isNotEmpty && names.every((n) => n.contains('/')) && names.map((n) => n.split('/').first).toSet().length == 1
            ? '${names.first.split('/').first}/'
            : '';
        var jars = 0;
        for (final f in z.files) {
          if (!f.isFile) continue;
          final n = top.isNotEmpty && f.name.startsWith(top) ? f.name.substring(top.length) : f.name;
          String? to;
          if (n == 'classes.jar' ||
              RegExp(r'^classes\d*\.dex$').hasMatch(n) ||
              n == 'AndroidManifest.xml' ||
              n == 'config' ||
              n == 'package.txt') {
            to = n;
          } else if (n.startsWith('libs/') && n.endsWith('.jar')) {
            to = 'lib_${++jars}_${p.basename(n)}';
          } else if (n.startsWith('res/') || n.startsWith('assets/') || n.startsWith('jni/') || n.startsWith('jniLibs/')) {
            to = n;
          }
          if (to == null) continue;
          final out = File(p.join(d.path, to));
          await out.parent.create(recursive: true);
          await out.writeAsBytes(f.content as List<int>);
        }
        final man = File(p.join(d.path, 'AndroidManifest.xml'));
        final pkg = File(p.join(d.path, 'package.txt'));
        if (!pkg.existsSync() && !File(p.join(d.path, 'config')).existsSync() && man.existsSync()) {
          final m = RegExp(r'package\s*=\s*"([^"]+)"').firstMatch(await man.readAsString());
          if (m != null) await pkg.writeAsString(m.group(1)!);
        }
        // res vazio atrapalha o aapt2
        final res = Directory(p.join(d.path, 'res'));
        if (res.existsSync() && res.listSync(recursive: true).whereType<File>().isEmpty) await res.delete(recursive: true);
      } else {
        throw const FormatException('Use um arquivo .jar, .aar ou .zip');
      }
      final lib = LocalLib(d);
      if (!lib.hasJar && !lib.hasDex) throw const FormatException('O arquivo não tem classes.jar nem classes.dex');
      String? warn;
      if (!lib.hasDex) warn = await dex(lib);
      return (lib, warn);
    } catch (e) {
      if (d.existsSync()) await d.delete(recursive: true);
      rethrow;
    }
  }

  /// Gera o classes.dex no aparelho (D8). Devolve o problema, ou null se deu certo.
  static Future<String?> dex(LocalLib lib) async {
    if (!Platform.isAndroid) return 'O classes.dex é gerado no Android (abra o app no celular para terminar).';
    try {
      await _ch.invokeMethod<String>('dexLib', {'dir': lib.dir.path});
      return null;
    } on PlatformException catch (e) {
      return 'Não consegui gerar o classes.dex: ${e.message}';
    }
  }

  /// Copia as bibliotecas locais do Sketchware Pro (pasta .sketchware/libs/local_libs). Devolve quantas vieram.
  static Future<int> importFromPro({String from = proFolder}) async {
    final src = Directory(from);
    if (!src.existsSync()) return 0;
    final r = await root();
    var n = 0;
    for (final e in src.listSync()) {
      if (e is! Directory) continue;
      final to = Directory(p.join(r.path, safeName(p.basename(e.path))));
      if (to.existsSync()) continue;
      await _copyDir(e, to);
      n++;
    }
    return n;
  }

  static Future<void> _copyDir(Directory from, Directory to) async {
    await to.create(recursive: true);
    for (final e in from.listSync(recursive: true)) {
      final rel = p.relative(e.path, from: from.path);
      if (e is Directory) {
        await Directory(p.join(to.path, rel)).create(recursive: true);
      } else if (e is File) {
        final f = File(p.join(to.path, rel));
        await f.parent.create(recursive: true);
        await e.copy(f.path);
      }
    }
  }

  /// Repositórios onde procurar (como o "Baixar biblioteca" do Sketchware Pro).
  static const repos = ['https://repo1.maven.org/maven2', 'https://dl.google.com/dl/android/maven2', 'https://jitpack.io'];

  /// "grupo:artefato:versão" -> partes, ou null se o texto não tiver esse formato.
  static (String, String, String)? parseCoordinate(String s) {
    final t = s.trim().replaceAll(RegExp(r'''^(implementation|api)\s*\(?\s*['"]?|['"]?\s*\)?$'''), '');
    final m = RegExp(r'^([A-Za-z0-9_.\-]+):([A-Za-z0-9_.\-]+):([A-Za-z0-9_.\-+]+)$').firstMatch(t);
    return m == null ? null : (m.group(1)!, m.group(2)!, m.group(3)!);
  }

  /// Baixa um .aar (ou .jar) do Maven e importa. Só o artefato pedido (sem as dependências dele).
  static Future<(LocalLib, String?)> download(String coordinate, {http.Client? client}) async {
    final c = parseCoordinate(coordinate);
    if (c == null) throw const FormatException('Use o formato grupo:artefato:versão (ex.: com.airbnb.android:lottie:6.4.0)');
    final (g, a, v) = c;
    final cl = client ?? http.Client();
    var answered = false; // algum servidor respondeu (senão é falta de internet)
    try {
      for (final repo in repos) {
        for (final ext in const ['aar', 'jar']) {
          final url = '$repo/${g.replaceAll('.', '/')}/$a/$v/$a-$v.$ext';
          http.Response? r;
          try {
            r = await cl.get(Uri.parse(url)).timeout(const Duration(seconds: 60));
          } catch (_) {
            continue;
          }
          answered = true;
          if (r.statusCode == 200 && r.bodyBytes.length > 4 && r.bodyBytes[0] == 0x50 && r.bodyBytes[1] == 0x4B) {
            return await importBytes('$a-$v.$ext', r.bodyBytes);
          }
        }
      }
    } finally {
      if (client == null) cl.close();
    }
    if (!answered) {
      throw Exception('Sem internet: baixar do Maven precisa de rede. Sem internet, importe o .aar/.jar que já está no celular.');
    }
    throw Exception('Não achei $a $v no Maven Central, Google Maven ou JitPack.');
  }
}
