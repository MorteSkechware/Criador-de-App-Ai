import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/app_project.dart';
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

  Future<Directory> writeProject(AppProject pr, Directory dir) async {
    if (await dir.exists()) await dir.delete(recursive: true);
    for (final e in CodeGen.generate(pr).entries) {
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

  Future<File> build(AppProject pr) async {
    if (!Platform.isAndroid) throw PlatformException(code: 'platform', message: 'Gerar APK funciona no Android.');
    final support = await getApplicationSupportDirectory();
    final dir = await writeProject(pr, Directory(p.join(support.path, 'gen', pr.id)));
    final out = File(p.join(support.path, 'apks', apkName(pr)));
    await out.parent.create(recursive: true);
    final path = await _ch.invokeMethod<String>('build', {
      'projectDir': dir.path,
      'outApk': out.path,
      'versionCode': pr.versionCode,
      'versionName': pr.versionName,
      'androidx': CodeGen.usesAndroidx(pr), // AppCompat/Material vão junto no APK
      'libs': await LocalLibs.dirsFor(pr.localLibs), // bibliotecas locais ligadas no projeto
    });
    return File(path ?? out.path);
  }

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
