import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/app_project.dart';
import 'ai_blueprint.dart';
import 'ai_memory.dart';
import 'apk_builder.dart';
import 'build_doctor.dart';
import 'codegen.dart';
import 'storage.dart';

/// Uma geração de APK. Vive fora da tela: dá para sair da página, voltar e ver o andamento ou o resultado.
class BuildJob extends ChangeNotifier {
  BuildJob._(this.project);

  /// Último erro de compilação de cada projeto (enquanto o app está aberto).
  static final lastErrors = <String, String>{};

  static final _jobs = <String, BuildJob>{};

  /// A geração em andamento (o celular compila um APK por vez).
  static BuildJob? get running => _jobs.values.where((j) => j.busy).firstOrNull;

  /// Quem compila; os testes trocam.
  @visibleForTesting
  static Future<File> Function(AppProject p, Map<String, Object> files, bool force) compile =
      (p, files, force) => ApkBuilder.instance.build(p, files: files, force: force);

  /// Abre a geração do projeto para uma tela: a que está rodando, a que terminou com a tela fechada ou uma nova.
  static BuildJob open(AppProject p) {
    final job = _jobs.putIfAbsent(p.id, () => BuildJob._(p));
    job
      ..project = p
      .._viewers += 1;
    return job;
  }

  /// A tela fechou. Sem nada rodando, a próxima visita começa do zero.
  void close() {
    _viewers -= 1;
    if (!busy) _drop();
  }

  void _drop() {
    if (_viewers <= 0 && identical(_jobs[project.id], this)) _jobs.remove(project.id);
  }

  /// O projeto da última tela que abriu esta geração (a lista relê os projetos do disco a cada visita).
  AppProject project;
  int _viewers = 0;

  final log = <String>[];
  bool busy = false;
  File? apk;
  bool reused = false;
  String? error;
  InstallReport? report;
  List<PermissionInfo> perms = const [];
  List<BuildIssue> precheck = const [];

  void _add(String l) {
    log.add(l);
    notifyListeners();
  }

  /// Guarda o erro (e o fim do log) para "Último erro de compilação".
  void _keepError() {
    final tail = log.length > 60 ? log.sublist(log.length - 60) : log;
    lastErrors[project.id] = '${error ?? ''}\n\n${tail.join('\n')}'.trim();
  }

  /// Gera o APK. true = deu certo.
  Future<bool> run({bool force = false, bool skipCheck = false}) async {
    if (running != null) return false;
    busy = true;
    apk = null;
    reused = false;
    report = null;
    error = null;
    precheck = const [];
    log.clear();
    notifyListeners();
    ApkBuilder.instance.onLog = _add;
    final sw = Stopwatch()..start();
    try {
      final p = project;
      // gabarito antes do aapt2 → ECJ → D8 → assinatura: corrige (se a chave estiver ligada) e trava o que quebra
      final rep = AiBlueprint.validate(p);
      if (rep.fixed.isNotEmpty) {
        _add('Gabarito: ${rep.fixed.length} correção(ões) automática(s)');
        for (final i in rep.fixed) {
          _add('  • ${i.note}');
        }
        await Storage.instance.save(p);
      }
      if (!rep.isValid) {
        error = 'A build parou antes de compilar: ${rep.blockers.length} erro(s) do gabarito.\n'
            '${rep.blockers.map((i) => '• ${i.note}').join('\n')}\n'
            'Ligue "Correção automática da IA" em Configurações ou arrume no editor.';
        return false;
      }
      _add('Gerando código de ${p.screens.length} tela(s)…');
      final files = CodeGen.generate(p);
      // checagem rápida (XML, manifesto, chaves do Java): acha em segundos o que faria a compilação falhar
      final issues = SourceCheck.check(files).where((i) => i.isError).toList();
      if (issues.isNotEmpty && !skipCheck) {
        for (final i in issues) {
          _add('  ✗ $i');
        }
        precheck = issues;
        error = 'Checagem rápida: ${issues.length} erro(s) no código gerado. A compilação ia falhar.\n'
            '${issues.take(8).map((i) => '• ${i.title}${i.where.isEmpty ? '' : ' (${i.where})'}${i.detail.isEmpty ? '' : ': ${i.detail}'}').join('\n')}';
        _keepError();
        return false;
      }
      _add('Checagem rápida: ok (${files.length} arquivos)');
      final f = await compile(p, files, force);
      reused = ApkBuilder.instance.lastReused;
      _add('${reused ? 'Reaproveitado' : 'Pronto'} em ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s · ${(f.lengthSync() / 1024).round()} KB');
      apk = f;
      unawaited(_checkInstall(f));
      // com a tela fechada, o projeto pode ter sido mudado ou apagado enquanto compilava: não grava por cima
      if (_viewers > 0) {
        if (project.versionCode < 1) project.versionCode = 1;
        await Storage.instance.save(project);
      }
      lastErrors.remove(p.id);
      unawaited(AiMemory.instance.learnSuccess(p)); // a IA aprende como foi montado um app que compila
      return true;
    } on PlatformException catch (e) {
      error = '${e.message ?? e.code}${e.details == null ? '' : '\n${e.details}'}';
      _keepError();
      return false;
    } catch (e) {
      error = '$e';
      _keepError();
      return false;
    } finally {
      ApkBuilder.instance.onLog = null;
      busy = false;
      notifyListeners();
    }
  }

  /// Nota "vai instalar?" do APK gerado.
  Future<void> _checkInstall(File f) async {
    try {
      final (rep, o) = await checkApkFile(f);
      if (!identical(apk, f)) return;
      report = rep;
      perms = PermissionInfo.fromManifest(o.manifest);
      notifyListeners();
    } catch (_) {}
  }
}
