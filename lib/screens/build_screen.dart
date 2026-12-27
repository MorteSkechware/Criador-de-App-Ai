import 'dart:async';

import '../services/ai_blueprint.dart';
import '../services/missing_blocks.dart';
import '../widgets/my_blocks.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../models/app_project.dart';
import '../services/ai_service.dart';
import '../services/apk_builder.dart';
import '../services/build_job.dart';
import '../services/codegen.dart';
import '../services/storage.dart';
import '../widgets/ai_assistant.dart';
import '../widgets/install_report_card.dart';
import 'cloud_build_page.dart';

class BuildScreen extends StatefulWidget {
  /// Último erro de compilação de cada projeto (enquanto o app está aberto).
  static Map<String, String> get lastErrors => BuildJob.lastErrors;

  const BuildScreen({super.key, required this.project, this.autoStart = false});
  final AppProject project;

  /// Já começa a gerar ao abrir (ex.: "Aplicar e testar" do assistente).
  final bool autoStart;

  @override
  State<BuildScreen> createState() => _BuildScreenState();
}

class _BuildScreenState extends State<BuildScreen> {
  AppProject get p => widget.project;
  late final BuildJob _job;
  final _scroll = ScrollController();
  String? _aiAnswer;
  bool _aiBusy = false;

  /// O Android abriu a tela da permissão de instalar: o aviso fica no cartão, para ser lido na volta.
  bool _needsPermission = false;

  @override
  void initState() {
    super.initState();
    _job = BuildJob.open(p)..addListener(_changed);
    if (_job.busy) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _toEnd();
        if (widget.autoStart) _msg('Este app já está sendo gerado. O que você mudou agora entra na próxima vez.');
      });
    } else if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _build());
    }
  }

  /// Pede à IA para corrigir o projeto com o log do erro. Só muda se o criador aprovar.
  Future<void> _aiFix() async {
    final log = _job.log.length > 120 ? _job.log.sublist(_job.log.length - 120) : _job.log;
    final r = await openAiAssistant(context, p, buildLog: '${log.join('\n')}\n${_job.error ?? ''}');
    if (!mounted || r == null) return;
    setState(() {});
    if (r == AiAssistantResult.appliedAndTest) {
      _build();
    } else {
      _msg('Mudanças da IA aplicadas. Toque em Gerar APK para testar.');
    }
  }

  /// Manda à IA os problemas da nota "vai instalar?".
  Future<void> _aiFixInstall() async {
    final r = await openAiAssistant(context, p, buildLog: _job.report!.aiPrompt());
    if (!mounted || r == null) return;
    setState(() {});
    if (r == AiAssistantResult.appliedAndTest) _build();
  }

  @override
  void dispose() {
    _job
      ..removeListener(_changed)
      ..close();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _toEnd();
  }

  /// Mostra a última linha do log.
  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });

  void _msg(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t)));

  Future<void> _build({bool force = false, bool skipCheck = false}) async {
    final other = BuildJob.running;
    if (other != null) {
      _msg('O app "${other.project.name}" ainda está sendo gerado. Espere terminar para gerar este.');
      return;
    }
    setState(() {
      _aiAnswer = null;
      _needsPermission = false;
    });
    final ok = await _job.run(force: force, skipCheck: skipCheck);
    if (ok && mounted && Storage.instance.installAfterBuild) unawaited(_install());
  }

  Future<void> _install() async {
    try {
      final r = await ApkBuilder.instance.install(_job.apk!);
      if (mounted) setState(() => _needsPermission = r == ApkBuilder.needsPermission);
    } on PlatformException catch (e) {
      _msg(e.message ?? e.code);
    }
  }

  Future<void> _saveAs() async {
    try {
      final bytes = await _job.apk!.readAsBytes();
      final out = await FilePicker.platform.saveFile(fileName: ApkBuilder.apkName(p), bytes: bytes);
      if (out != null) _msg('Salvo.');
    } catch (e) {
      _msg('Não foi possível salvar: $e');
    }
  }

  Future<void> _explain() async {
    if (!AiService.instance.isReady) {
      _msg('Configure a IA primeiro (ícone ✦ na tela inicial).');
      return;
    }
    setState(() => _aiBusy = true);
    try {
      final code = CodeGen.generate(p)
          .entries
          .where((e) => e.value is String && e.key.endsWith('.java'))
          .map((e) => '// ${e.key}\n${e.value}')
          .join('\n\n');
      final log = _job.log.length > 80 ? _job.log.sublist(_job.log.length - 80) : _job.log;
      final r = await AiService.instance.run(
        AiTask.explainError,
        'Explique o erro do build e como corrigir no editor visual.',
        context: 'Erro:\n${_job.error}\n\nLog:\n${log.join('\n')}\n\nCódigo gerado:\n$code',
      );
      final issues = (r['issues'] as List? ?? const [])
          .whereType<Map>()
          .map((i) => '• ${i['where']}: ${i['message']}\n  → ${i['fix']}')
          .join('\n');
      setState(() => _aiAnswer = '${r['summary']}\n\n$issues'.trim());
    } catch (e) {
      _msg('$e');
    } finally {
      if (mounted) setState(() => _aiBusy = false);
    }
  }

  void _showCode() {
    final files = CodeGen.generate(p).entries.where((e) => e.value is String).toList();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DefaultTabController(
          length: files.length,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Código gerado'),
              bottom: TabBar(isScrollable: true, tabs: [for (final f in files) Tab(text: f.key.split('/').last)]),
            ),
            body: TabBarView(children: [
              for (final f in files)
                SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: SelectableText('${f.value}', style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final probs = [
      ...CodeGen.problems(p),
      // o que o gabarito trava (com a correção automática ligada, é corrigido ao gerar)
      for (final i in AiBlueprint.validate(p, fix: false).blockers)
        '${i.note}${AiBlueprint.autoFix ? ' (corrigido ao gerar)' : ''}',
    ];
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('APK · ${p.name}'),
        actions: [IconButton(tooltip: 'Ver código gerado', icon: const Icon(Icons.code), onPressed: _showCode)],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('${p.packageName} · versão ${p.versionName} (${p.versionCode})'),
        const SizedBox(height: 12),
        if (probs.isNotEmpty)
          Card(
            color: Colors.orange.withValues(alpha: 0.15),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Avisos (ações com problema viram comentário no código):',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                for (final x in probs) Text('• $x'),
                if (MissingBlocks.of(p).isNotEmpty)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _job.busy
                          ? null
                          : () async {
                              await aiFillMissing(context, p);
                              if (mounted) setState(() {});
                            },
                      icon: const Icon(Icons.auto_fix_high, size: 18),
                      label: const Text('Criar com IA os blocos que faltam'),
                    ),
                  ),
              ]),
            ),
          ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _job.busy ? null : _build,
          icon: _job.busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.build),
          label: Text(_job.busy ? 'Gerando APK…' : 'Gerar APK'),
        ),
        const SizedBox(height: 4),
        Wrap(spacing: 8, runSpacing: 4, children: [
          OutlinedButton.icon(
            onPressed: _job.busy
                ? null
                : () => Navigator.push(context, MaterialPageRoute(builder: (_) => CloudBuildPage(project: p))),
            icon: const Icon(Icons.cloud_outlined),
            label: const Text('Compilar na nuvem'),
          ),
          if (_job.apk != null && _job.reused)
            TextButton.icon(
              onPressed: _job.busy ? null : () => _build(force: true),
              icon: const Icon(Icons.refresh),
              label: const Text('Gerar do zero'),
            ),
        ]),
        const SizedBox(height: 4),
        const Text('Tudo acontece no celular: aapt2, Java (ECJ), D8 e assinatura. O primeiro build demora mais.',
            style: TextStyle(fontSize: 12)),
        if (_job.apk != null) ...[
          const SizedBox(height: 16),
          Card(
            color: cs.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('✓ ${ApkBuilder.apkName(p)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton.icon(onPressed: _install, icon: const Icon(Icons.install_mobile), label: const Text('Instalar')),
                  OutlinedButton.icon(
                    onPressed: () => SharePlus.instance.share(ShareParams(files: [XFile(_job.apk!.path)])),
                    icon: const Icon(Icons.share),
                    label: const Text('Compartilhar'),
                  ),
                  OutlinedButton.icon(onPressed: _saveAs, icon: const Icon(Icons.save_alt), label: const Text('Salvar em…')),
                ]),
                if (_needsPermission)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(ApkBuilder.permissionMessage, style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                if (_job.reused)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('Nada mudou desde a última build: o mesmo APK foi reaproveitado na hora.', style: TextStyle(fontSize: 12)),
                  ),
              ]),
            ),
          ),
          if (_job.report != null) InstallReportCard(report: _job.report!, permissions: _job.perms, onAskAi: _job.busy ? null : _aiFixInstall),
        ],
        if (_job.error != null) ...[
          const SizedBox(height: 16),
          Card(
            color: cs.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Falhou', style: TextStyle(fontWeight: FontWeight.bold, color: cs.onErrorContainer)),
                SelectableText(_job.error!, style: TextStyle(color: cs.onErrorContainer, fontSize: 12)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton.icon(
                    onPressed: _aiBusy || _job.busy ? null : _aiFix,
                    icon: const Icon(Icons.auto_fix_high),
                    label: const Text('Pedir à IA para corrigir'),
                  ),
                  if (_job.precheck.isNotEmpty)
                    OutlinedButton(
                      onPressed: _job.busy ? null : () => _build(skipCheck: true),
                      child: const Text('Compilar mesmo assim'),
                    ),
                  FilledButton.tonalIcon(
                    onPressed: _aiBusy ? null : _explain,
                    icon: _aiBusy
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.auto_awesome),
                    label: const Text('Só explicar o erro'),
                  ),
                ]),
              ]),
            ),
          ),
        ],
        if (_aiAnswer != null)
          Card(child: Padding(padding: const EdgeInsets.all(12), child: SelectableText(_aiAnswer!))),
        if (_job.log.isNotEmpty) ...[
          const SizedBox(height: 16),
          Row(children: [
            const Expanded(child: Text('Detalhes técnicos', style: TextStyle(fontWeight: FontWeight.bold))),
            IconButton(
              tooltip: 'Copiar log',
              icon: const Icon(Icons.copy),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: [..._job.log, ?_job.error].join('\n')));
                _msg('Log copiado.');
              },
            ),
          ]),
          Container(
            height: 260,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(8)),
            child: ListView.builder(
              controller: _scroll,
              itemCount: _job.log.length,
              itemBuilder: (_, i) => Text(_job.log[i],
                  style: const TextStyle(color: Colors.greenAccent, fontFamily: 'monospace', fontSize: 11)),
            ),
          ),
        ],
      ]),
    );
  }
}
