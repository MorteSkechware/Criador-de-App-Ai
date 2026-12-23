import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as pth;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/app_project.dart';
import '../services/apk_builder.dart';
import '../services/build_doctor.dart';
import '../services/cloud_build.dart';
import '../services/codegen.dart';
import '../services/local_libs.dart';
import '../services/storage.dart';
import '../widgets/install_report_card.dart';

/// "Compilar na nuvem": manda o projeto (como projeto Gradle) para um repositório do GitHub do
/// usuário, o GitHub Actions compila e o Criador baixa o APK e assina com a chave dele.
/// Serve para apps pesados demais para o celular e para usar as bibliotecas do catálogo.
class CloudBuildPage extends StatefulWidget {
  const CloudBuildPage({super.key, required this.project});
  final AppProject project;

  static const _tokenKey = 'github_cloud_build_token';

  @override
  State<CloudBuildPage> createState() => _CloudBuildPageState();
}

class _CloudBuildPageState extends State<CloudBuildPage> {
  AppProject get p => widget.project;
  final _secure = const FlutterSecureStorage();
  final _repo = TextEditingController();
  final _token = TextEditingController();
  late final Set<String> _mods;
  bool _hideToken = true;
  bool _busy = false;
  double? _progress;
  String _status = '';
  String? _sha;
  CloudRun? _run;
  Timer? _poll;
  File? _apk;
  InstallReport? _report;

  String get _modsKey => 'cloudModules.${p.id}';

  @override
  void initState() {
    super.initState();
    _repo.text = '${Storage.instance.settings['cloudRepo'] ?? ''}';
    _mods = {...(Storage.instance.settings[_modsKey] as List? ?? const []).map((e) => '$e')};
    _secure
        .read(key: CloudBuildPage._tokenKey)
        .then((t) {
          if (mounted && t != null) setState(() => _token.text = t);
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _poll?.cancel();
    _repo.dispose();
    _token.dispose();
    super.dispose();
  }

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  CloudBuild get _client => CloudBuild(token: _token.text, repo: _repo.text.trim());

  Future<void> _saveSettings() async {
    await Storage.instance.setSetting('cloudRepo', _repo.text.trim());
    await Storage.instance.setSetting(_modsKey, _mods.toList()..sort());
    try {
      await _secure.write(key: CloudBuildPage._tokenKey, value: _token.text.trim());
    } catch (_) {}
  }

  /// Bibliotecas locais ligadas no projeto: vão como .jar para app/libs.
  Future<(Map<String, Uint8List>, List<String>)> _jars() async {
    final jars = <String, Uint8List>{};
    final withRes = <String>[];
    for (final d in await LocalLibs.dirsFor(p.localLibs)) {
      final lib = LocalLib(Directory(d));
      for (final f in Directory(d).listSync().whereType<File>().where((f) => f.path.endsWith('.jar'))) {
        jars['${lib.name}_${pth.basenameWithoutExtension(f.path)}'] = await f.readAsBytes();
      }
      if (lib.hasRes) withRes.add(lib.name);
    }
    return (jars, withRes);
  }

  Future<Map<String, Object>?> _project() async {
    final issues = SourceCheck.check(CodeGen.generate(p)).where((i) => i.isError).toList();
    if (issues.isNotEmpty) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Erros no código gerado'),
          content: Text('${issues.take(6).map((i) => '• $i').join('\n')}\n\nA compilação na nuvem vai falhar com eles.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Voltar')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Enviar mesmo assim')),
          ],
        ),
      );
      if (go != true) return null;
    }
    final (jars, withRes) = await _jars();
    if (withRes.isNotEmpty && mounted) {
      _msg('Os recursos (res/) de ${withRes.join(', ')} não vão para a nuvem; prefira a mesma biblioteca no catálogo.');
    }
    return GradleExport.files(p, modules: _mods, jars: jars);
  }

  Future<void> _send() async {
    FocusScope.of(context).unfocus();
    await _saveSettings();
    final files = await _project();
    if (files == null || !mounted) return;
    _poll?.cancel();
    setState(() {
      _busy = true;
      _progress = 0;
      _status = 'Enviando ${files.length} arquivos num commit só…';
      _run = null;
      _sha = null;
      _apk = null;
      _report = null;
    });
    try {
      final client = _client;
      final sha = await client.push(
        files,
        message: 'Criador: ${p.name} v${p.versionName} (${p.versionCode})',
        onProgress: (v) => mounted ? setState(() => _progress = v) : null,
      );
      if (!mounted) return;
      if (_repo.text.trim() != client.repo) {
        _repo.text = client.repo; // com o dono completo: a consulta da compilação usa este campo
        await Storage.instance.setSetting('cloudRepo', client.repo);
        if (!mounted) return;
      }
      setState(() {
        _sha = sha;
        _progress = null;
        _status = 'Enviado. Esperando o GitHub começar…';
      });
      _poll = Timer.periodic(const Duration(seconds: 8), (_) => _check());
      unawaited(_check());
    } catch (e) {
      if (mounted) setState(() => _status = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check() async {
    final sha = _sha;
    if (sha == null) return;
    try {
      final r = await _client.runFor(sha);
      if (!mounted || r == null) return;
      setState(() {
        _run = r;
        _status = r.label;
      });
      if (r.done) {
        _poll?.cancel();
        if (r.ok) unawaited(_download());
      }
    } catch (e) {
      if (mounted) setState(() => _status = '$e');
    }
  }

  Future<void> _download() async {
    final run = _run;
    if (run == null) return;
    setState(() {
      _busy = true;
      _status = 'Baixando o APK e assinando com a sua chave…';
    });
    try {
      final (name, bytes) = await _client.downloadApk(run.id);
      File apk;
      if (Platform.isAndroid) {
        apk = await ApkBuilder.instance.resign(bytes, ApkBuilder.apkName(p).replaceFirst('.apk', '_nuvem.apk'));
      } else {
        apk = File(pth.join(Directory.systemTemp.path, name));
        await apk.writeAsBytes(bytes);
      }
      final (rep, _) = await checkApkFile(apk);
      if (!mounted) return;
      setState(() {
        _apk = apk;
        _report = rep;
        _status = 'APK da nuvem pronto (${(bytes.length / 1024).round()} KB).';
      });
    } catch (e) {
      if (mounted) setState(() => _status = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Arquivos do último .zip exportado (lista que aparece embaixo dos botões).
  List<String> _zipFiles = const [];

  /// Projeto Gradle (.zip) para o Android Studio: salva no aparelho ou manda pelo menu de compartilhar.
  Future<void> _exportZip({bool share = false}) async {
    final files = await _project();
    if (files == null) return;
    final slug = AppProject.slug(p.name);
    final bytes = GradleExport.zip(files, root: '$slug/');
    if (mounted) setState(() => _zipFiles = GradleExport.listing(files));
    final name = '${slug}_gradle.zip';
    if (share) {
      final dir = Directory(pth.join((await getTemporaryDirectory()).path, 'gradle'))..createSync(recursive: true);
      final f = File(pth.join(dir.path, name));
      await f.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'application/zip')]));
    } else {
      await FilePicker.platform.saveFile(fileName: name, bytes: bytes);
    }
  }

  Future<void> _open(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Compilar na nuvem')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          const Text(
            'O Criador monta um projeto Gradle, envia para um repositório seu do GitHub num commit só, '
            'o GitHub Actions compila e o APK volta assinado com a sua chave (instala por cima das builds do celular).',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _repo,
            decoration: const InputDecoration(
              labelText: 'Repositório',
              hintText: 'seuusuario/meu-app',
              helperText: 'Use um repositório só para isso (o branch criador-build é trocado a cada envio)',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _token,
            obscureText: _hideToken,
            decoration: InputDecoration(
              labelText: 'Token do GitHub',
              helperText: 'Precisa de Contents, Actions e Workflows (ou "repo" + "workflow"). Fica guardado só neste aparelho.',
              helperMaxLines: 2,
              suffixIcon: IconButton(
                icon: Icon(_hideToken ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _hideToken = !_hideToken),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _open('https://github.com/settings/tokens/new?scopes=repo,workflow&description=Criador%20de%20Apps%20IA'),
              icon: const Icon(Icons.key, size: 18),
              label: const Text('Criar token no GitHub'),
            ),
          ),
          const SizedBox(height: 8),
          Text('Bibliotecas (catálogo)', style: t.titleSmall),
          const Text('Entram no Gradle com as permissões certas. Use pelo código Java (blocos de código).', style: TextStyle(fontSize: 12)),
          for (final m in LibraryCatalog.all)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _mods.contains(m.id),
              title: Text(m.name),
              subtitle: Text('${m.about}${m.perms.isEmpty ? '' : '\n${m.perms.map((x) => PermissionInfo.describe(x).label).join(', ')}'}'),
              isThreeLine: m.perms.isNotEmpty,
              onChanged: _busy ? null : (v) => setState(() => v == true ? _mods.add(m.id) : _mods.remove(m.id)),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _busy ? null : _send,
                icon: const Icon(Icons.cloud_upload_outlined),
                label: const Text('Enviar e compilar'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('zipSave'),
                onPressed: _busy ? null : _exportZip,
                icon: const Icon(Icons.folder_zip_outlined),
                label: const Text('Salvar projeto Gradle (.zip)'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('zipShare'),
                onPressed: _busy ? null : () => _exportZip(share: true),
                icon: const Icon(Icons.share),
                label: const Text('Enviar .zip'),
              ),
            ],
          ),
          if (_zipFiles.isNotEmpty)
            ExpansionTile(
              key: const ValueKey('zipList'),
              tilePadding: EdgeInsets.zero,
              title: Text('${_zipFiles.length} arquivo(s) no .zip (abre no Android Studio)', style: const TextStyle(fontSize: 13)),
              children: [for (final f in _zipFiles) ListTile(dense: true, visualDensity: VisualDensity.compact, title: Text(f, style: const TextStyle(fontSize: 12)))],
            ),
          if (_status.isNotEmpty) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (_busy || (_sha != null && !(_run?.done ?? false)))
                          const Padding(
                            padding: EdgeInsets.only(right: 10),
                            child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                          ),
                        Expanded(child: Text(_status)),
                      ],
                    ),
                    if (_progress != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: LinearProgressIndicator(value: _progress),
                      ),
                    if (_run != null)
                      TextButton.icon(
                        onPressed: () => _open(_run!.url),
                        icon: const Icon(Icons.open_in_new, size: 18),
                        label: const Text('Ver no GitHub'),
                      ),
                    if (_run != null && _run!.done && _run!.ok && _apk == null && !_busy)
                      TextButton.icon(onPressed: _download, icon: const Icon(Icons.download), label: const Text('Baixar APK')),
                  ],
                ),
              ),
            ),
          ],
          if (_apk != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () => ApkBuilder.instance.install(_apk!),
                  icon: const Icon(Icons.install_mobile),
                  label: const Text('Instalar'),
                ),
                OutlinedButton.icon(
                  onPressed: () => SharePlus.instance.share(ShareParams(files: [XFile(_apk!.path)])),
                  icon: const Icon(Icons.share),
                  label: const Text('Compartilhar'),
                ),
              ],
            ),
          ],
          if (_report != null) ...[const SizedBox(height: 8), InstallReportCard(report: _report!)],
        ],
      ),
    );
  }
}
