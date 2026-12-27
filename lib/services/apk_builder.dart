import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/app_project.dart';
import 'build_doctor.dart';
import 'cloud_build.dart';
import 'codegen.dart';
import 'local_libs.dart';

/// Gera o projeto Android e chama o compilador do aparelho (aapt2 → ECJ → D8 → apksig).
class ApkBuilder {
  ApkBuilder._() {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'log') onLog?.call('${call.arguments}');
    });
  }
  static final ApkBuilder instance = ApkBuilder._();

  static const _ch = MethodChannel('criadorapps/builder');
  void Function(String line)? onLog;

  static String apkName(AppProject pr) => '${AppProject.slug(pr.name)}_v${pr.versionName.replaceAll(RegExp(r'[^0-9A-Za-z.]'), '')}.apk';

  Future<Directory> writeProject(AppProject pr, Directory dir, {Map<String, Object>? files}) async {
    if (await dir.exists()) await dir.delete(recursive: true);
    for (final e in (files ?? CodeGen.generate(pr)).entries) {
      final f = File(p.join(dir.path, e.key));
      await f.parent.create(recursive: true);
      final v = e.value;
      if (v is String) {
        await f.writeAsString(v);
      } else {
        await f.writeAsBytes(v as Uint8List);
      }
    }
    return dir;
  }

  /// A última build reaproveitou o APK anterior (nada tinha mudado).
  bool lastReused = false;

  /// Gera o APK. [files] = o código já gerado (CodeGen.generate), para não gerar duas vezes.
  /// Quando nada mudou desde a última build que deu certo, devolve o mesmo APK na hora
  /// (a não ser com [force]).
  Future<File> build(AppProject pr, {Map<String, Object>? files, bool force = false}) async {
    if (!Platform.isAndroid) throw PlatformException(code: 'platform', message: 'Gerar APK funciona no Android.');
    // antes de mexer nos arquivos: outra build pode estar lendo a mesma pasta
    if (_building) throw PlatformException(code: 'busy', message: 'Já existe um build em andamento.');
    _building = true;
    try {
      return await _build(pr, files: files, force: force);
    } finally {
      _building = false;
    }
  }

  bool _building = false;

  Future<File> _build(AppProject pr, {Map<String, Object>? files, bool force = false}) async {
    lastReused = false;
    final need = CodeGen.libModules(pr);
    if (need.isNotEmpty) {
      throw PlatformException(code: 'libs', message: needsCloudMessage(need));
    }
    if (pr.kotlinFiles.isNotEmpty) throw PlatformException(code: 'kotlin', message: kotlinMessage);
    final support = await getApplicationSupportDirectory();
    final gen = files ?? CodeGen.generate(pr);
    // bibliotecas locais ligadas no projeto + os .jar guardados dentro dele
    final libs = [...await LocalLibs.dirsFor(pr.localLibs), ...await LocalLibs.dirsForJars(pr.jars)];
    final androidx = CodeGen.usesAndroidx(pr); // AppCompat/Material vão junto no APK
    final out = File(p.join(support.path, 'apks', apkName(pr)));
    final fpFile = File(p.join(support.path, 'apks', '.${pr.id}.fp'));
    var fp = '';
    try {
      final key = await keyInfo(); // trocar a chave também pede build nova
      fp = BuildFingerprint.of(gen, {
        'versionCode': pr.versionCode,
        'versionName': pr.versionName,
        'androidx': androidx,
        'libs': [for (final l in libs) '$l:${_stamp(l)}'],
        'key': '${key['sha256'] ?? key['alias'] ?? key}',
        'out': out.path,
      });
      if (!force && out.existsSync() && fpFile.existsSync() && fpFile.readAsStringSync() == fp) {
        lastReused = true;
        onLog?.call('Nada mudou desde a última build: APK reaproveitado.');
        return out;
      }
    } catch (_) {
      fp = '';
    }
    if (fpFile.existsSync()) await fpFile.delete();
    final dir = await writeProject(pr, Directory(p.join(support.path, 'gen', pr.id)), files: gen);
    await out.parent.create(recursive: true);
    final path = await _ch.invokeMethod<String>('build', {
      'projectDir': dir.path,
      'outApk': out.path,
      'versionCode': pr.versionCode,
      'versionName': pr.versionName,
      'androidx': androidx,
      'libs': libs,
    });
    final apk = File(path ?? out.path);
    if (fp.isNotEmpty && apk.path == out.path) {
      try {
        await fpFile.writeAsString(fp);
      } catch (_) {}
    }
    return apk;
  }

  /// Componentes da paleta Library/Google que só compilam na nuvem (o celular não tem as bibliotecas).
  static String needsCloudMessage(Set<String> modules) =>
      'Este projeto usa ${LibraryCatalog.pick(modules).map((m) => m.name).join(', ')}. '
      'Essas bibliotecas não vêm no Criador: use "Compilar na nuvem" (elas entram sozinhas).';

  static const kotlinMessage = 'Este projeto tem classes em Kotlin, e o celular não tem o compilador Kotlin: use "Compilar na nuvem".';

  /// Data de mudança de uma pasta de biblioteca (para notar quando ela é trocada).
  static String _stamp(String dir) {
    try {
      return Directory(dir).statSync().modified.millisecondsSinceEpoch.toString();
    } catch (_) {
      return '';
    }
  }

  /// Resposta de [install] quando o Android ainda não deixa o Criador instalar apps (a tela da permissão já abriu).
  static const needsPermission = 'permission';
  static const permissionMessage = 'Permita "instalar apps" para o Criador e toque em Instalar de novo.';

  Future<String?> install(File apk) => _ch.invokeMethod<String>('install', {'apk': apk.path});

  /// Oficina de APK: assina de novo um APK editado (v1+v2, realinhado) com a chave do Criador.
  Future<File> resign(Uint8List unsigned, String fileName) async {
    final dir = Directory(p.join((await getTemporaryDirectory()).path, 'oficina'));
    await dir.create(recursive: true);
    final input = File(p.join(dir.path, 'sem_assinatura.apk'));
    await input.writeAsBytes(unsigned, flush: true);
    final out = File(p.join(dir.path, fileName));
    if (await out.exists()) await out.delete();
    final r = await _ch.invokeMethod<String>('resignApk', {'input': input.path, 'output': out.path});
    try {
      await input.delete();
    } catch (_) {}
    return File(r ?? out.path);
  }

  /// Acesso às pastas do armazenamento (para ler projetos do Sketchware).
  Future<bool> storageStatus() async {
    if (!Platform.isAndroid) return false;
    return await _ch.invokeMethod<bool>('storageStatus') ?? false;
  }

  Future<bool> requestStorage() async => await _ch.invokeMethod<bool>('requestStorage') ?? false;

  Future<Map<String, dynamic>> keyInfo() async =>
      Map<String, dynamic>.from(await _ch.invokeMethod<Map>('keyInfo') ?? const {});

  /// Cria uma chave nova (a atual é guardada como "antiga_…" no aparelho).
  Future<void> newKey(String name) => _ch.invokeMethod<String>('newKey', {'name': name});

  /// Backup da chave em .p12 (PKCS12) protegido por [password].
  Future<Uint8List> exportKey(String password) async =>
      await _ch.invokeMethod<Uint8List>('exportKey', {'password': password}) ?? Uint8List(0);

  /// Passa a assinar com a chave de um arquivo .p12/.pfx/.jks/.bks. Retorna o alias usado.
  Future<String?> importKey(Uint8List bytes, String password, {String? keyPassword}) =>
      _ch.invokeMethod<String>('importKey', {'bytes': bytes, 'password': password, 'keyPassword': keyPassword});
}
