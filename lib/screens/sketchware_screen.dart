import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../services/apk_builder.dart';
import '../core/compiler/compiler_modules.dart';
import '../services/local_libs.dart';
import '../services/sketchware_import.dart';
import '../services/sketchware_blocks.dart';
import '../services/storage.dart';
import '../widgets/phone_preview.dart';

/// Reconhece e restaura projetos do Sketchware / Sketchware Pro (pastas internas ou .swb).
class SketchwareScreen extends StatefulWidget {
  const SketchwareScreen({super.key});

  @override
  State<SketchwareScreen> createState() => _SketchwareScreenState();
}

class _SketchwareScreenState extends State<SketchwareScreen> with WidgetsBindingObserver {
  bool? _access;
  bool _scanning = false;
  List<SwFound>? _found;
  String? _busyPath;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    bool ok = false;
    try {
      ok = await ApkBuilder.instance.storageStatus();
    } catch (_) {}
    if (!mounted) return;
    final changed = ok != _access;
    setState(() => _access = ok);
    if (ok && (changed || _found == null)) _scan();
  }

  Future<void> _scan() async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      _found = [];
    });
    try {
      final r = await SketchwareImport.scan(onFound: (f) {
        if (mounted) setState(() => _found = [...?_found, f]);
      });
      if (mounted) setState(() => _found = r);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _pickFile() async {
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: false);
      final path = r?.files.singleOrNull?.path;
      if (path == null) return;
      await _restore(() async => SketchwareImport.fromSwb(await File(path).readAsBytes(), path), path);
    } catch (e) {
      _msg('$e');
    }
  }

  Future<void> _restore(Future<SwSource> Function() load, String key) async {
    setState(() => _busyPath = key);
    try {
      // blocos do Gerenciador de blocos do Sketchware Pro, para projetos que usam bloco que não veio no backup
      await SketchwareBlocks.loadForImport();
      final src = await load();
      final diag = const CompilerFacade().sketchware.diagnose(src);
      if (!diag.isSuccess) throw diag.error!;
      final d = diag.value!;
      final r = (project: d.project, notes: d.notes);
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Restaurar "${r.project.name}"?'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('${r.project.packageName} · ${r.project.screens.length} tela(s) · '
                    '${r.project.screens.fold<int>(0, (n, s) => n + s.all.length)} componente(s)'),
                const SizedBox(height: 12),
                Center(child: SizedBox(width: 200, child: PhonePreview(project: r.project, screen: r.project.screens.first))),
                const SizedBox(height: 12),
                _DiagnosisView(d),
                if (r.notes.isNotEmpty)
                  ExpansionTile(
                    key: const ValueKey('importNotes'),
                    tilePadding: EdgeInsets.zero,
                    title: Text('Detalhes da importação (${r.notes.length})', style: const TextStyle(fontSize: 13)),
                    children: [
                      for (final n in r.notes)
                        Align(alignment: Alignment.centerLeft, child: Text('• $n', style: const TextStyle(fontSize: 12))),
                    ],
                  ),
                const SizedBox(height: 8),
                const Text('O projeto original do Sketchware não é alterado: o Criador faz uma cópia.',
                    style: TextStyle(fontSize: 12)),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Restaurar')),
          ],
        ),
      );
      if (ok != true) return;
      await Storage.instance.save(r.project);
      if (src.localLibs.isNotEmpty) {
        final problems = await LocalLibs.installBackup(src.localLibs);
        if (problems.isNotEmpty) _msg('Biblioteca que não deu para preparar: ${problems.join('; ')}');
      }
      if (mounted) Navigator.pop<AppProject>(context, r.project);
    } catch (e) {
      _msg('Não foi possível ler: $e');
    } finally {
      if (mounted) setState(() => _busyPath = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final found = _found;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Projetos do Sketchware'),
        actions: [if (_access == true) IconButton(tooltip: 'Procurar de novo', icon: const Icon(Icons.refresh), onPressed: _scan)],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('O Criador reconhece projetos do Sketchware / Sketchware Pro: telas, componentes, variáveis e blocos. '
            'Eles viram projetos do Criador que você edita com blocos e gera o APK.'),
        const SizedBox(height: 12),
        if (_access != true)
          Card(
            color: cs.tertiaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Liberar pastas do aparelho', style: TextStyle(fontWeight: FontWeight.bold, color: cs.onTertiaryContainer)),
                const SizedBox(height: 4),
                Text('Para achar sozinho os projetos (.sketchware) e backups (.swb), ative "Permitir acesso a todos os arquivos" '
                    'para o Criador de Apps IA Prime. O Criador só lê; nada do Sketchware é alterado.',
                    style: TextStyle(color: cs.onTertiaryContainer)),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: () async {
                    try {
                      await ApkBuilder.instance.requestStorage();
                    } catch (_) {
                      _msg('Disponível no Android.');
                    }
                  },
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Liberar acesso'),
                ),
              ]),
            ),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busyPath == null ? _pickFile : null,
          icon: const Icon(Icons.file_open),
          label: const Text('Escolher um arquivo .swb'),
        ),
        const SizedBox(height: 16),
        if (_scanning)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 12),
              Expanded(child: Text('Procurando no aparelho… (os projetos aparecem aqui enquanto procura)')),
            ]),
          ),
        if (found != null && (found.isNotEmpty || !_scanning)) ...[
          Text(found.isEmpty ? 'Nenhum projeto do Sketchware encontrado no aparelho. Use "Escolher um arquivo .swb".' : 'Encontrados (${found.length})',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          for (final f in found)
            Card(
              child: ListTile(
                leading: Icon(f.isBackup ? Icons.archive_outlined : Icons.folder_special_outlined),
                title: Text(f.title),
                subtitle: Text(f.isBackup ? 'Backup .swb · ${f.path}' : 'Projeto do Sketchware · ${f.path}',
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                trailing: _busyPath == f.path
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.restore),
                onTap: _busyPath == null ? () => _restore(() => SketchwareImport.open(f), f.path) : null,
              ),
            ),
        ],
      ]),
    );
  }
}

/// Diagnóstico antes de restaurar: o que impede compilar, o que muda e o que é só aviso.
class _DiagnosisView extends StatelessWidget {
  const _DiagnosisView(this.d);
  final SketchwareDiagnosis d;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    (IconData, Color) look(CompatLevel l) => switch (l) {
          CompatLevel.blocker => (Icons.error_outline, cs.error),
          CompatLevel.warning => (Icons.warning_amber_rounded, Colors.orange.shade800),
          CompatLevel.info => (Icons.info_outline, cs.onSurfaceVariant),
        };
    final ok = d.canCompile;
    return Column(key: const ValueKey('diagnosis'), crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Icon(ok ? Icons.check_circle_outline : Icons.build_circle_outlined, color: ok ? Colors.green.shade700 : cs.error),
        const SizedBox(width: 8),
        Expanded(child: Text(d.summary, style: const TextStyle(fontWeight: FontWeight.bold))),
      ]),
      for (final i in d.issues)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(look(i.level).$1, size: 18, color: look(i.level).$2),
            const SizedBox(width: 6),
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(text: i.title, style: const TextStyle(fontSize: 12.5)),
                if (i.details.isNotEmpty)
                  TextSpan(text: '\n${i.details.join(' · ')}', style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
              ])),
            ),
          ]),
        ),
    ]);
  }
}
