import 'dart:io';
import 'dart:isolate';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as pth;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/app_project.dart';
import '../services/package_analyzer.dart';
import '../services/package_splitter.dart';
import '../services/storage.dart';

/// "Dividir e juntar arquivos": corta um APK, ZIP, .swb ou backup em partes de até N MB
/// (para mandar no WhatsApp, Telegram, Drive ou anexar na IA) e junta as partes de volta,
/// conferindo o SHA-256. Com [project], dá para dividir o backup do próprio projeto.
class PackageSplitterPage extends StatefulWidget {
  const PackageSplitterPage({super.key, this.project});
  final AppProject? project;

  @override
  State<PackageSplitterPage> createState() => _PackageSplitterPageState();
}

class _PackageSplitterPageState extends State<PackageSplitterPage> {
  // dividir
  File? _src;
  int _srcSize = 0;
  bool _isZip = false;
  int _partMb = PackageSplitter.defaultMb;
  SplitMode _mode = SplitMode.raw;
  final _groups = PackCategory.values.where((c) => c != PackCategory.all).toSet();
  SplitResult? _split;

  // juntar
  List<File> _joinParts = [];
  JoinResult? _join;

  bool _busy = false;
  double? _progress;

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  String _err(Object e) => '$e'.replaceFirst(RegExp(r'^(Exception|FormatException|Invalid argument\(s\)): '), '');

  Future<Directory> _work(String sub) async {
    final d = Directory(pth.join((await getTemporaryDirectory()).path, 'partes', sub));
    if (await d.exists()) await d.delete(recursive: true);
    return d..createSync(recursive: true);
  }

  Future<void> _setSource(File f) async {
    final head = await f.openRead(0, 4).fold<List<int>>([], (a, b) => a..addAll(b));
    final zip = head.length == 4 && head[0] == 0x50 && head[1] == 0x4B && head[2] == 0x03 && head[3] == 0x04;
    final size = await f.length();
    setState(() {
      _src = f;
      _srcSize = size;
      _isZip = zip;
      if (!zip) _mode = SplitMode.raw;
      _split = null;
    });
  }

  Future<void> _pickSource() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any);
    final path = r?.files.singleOrNull?.path;
    if (path == null) return;
    await _setSource(File(path));
  }

  Future<void> _useProject() async {
    final p = widget.project;
    if (p == null) return;
    try {
      await _setSource(await Storage.instance.exportFile(p));
    } catch (e) {
      _msg(_err(e));
    }
  }

  Future<void> _doSplit() async {
    final src = _src;
    if (src == null) return;
    setState(() {
      _busy = true;
      _progress = null;
    });
    try {
      final out = await _work('dividir');
      final partBytes = _partMb * PackageSplitter.mb;
      SplitResult r;
      if (_mode == SplitMode.raw) {
        r = await PackageSplitter.splitRawFile(src, out, partBytes, onProgress: (d, t) {
          if (mounted) setState(() => _progress = t == 0 ? null : d / t);
        });
      } else {
        if (_srcSize > PackageAnalyzer.maxBytes) {
          throw FormatException('Arquivo grande demais para o modo ZIP (${PackageSplitter.sizeLabel(_srcSize)}). Use "Pedaços .001".');
        }
        final bytes = await src.readAsBytes();
        final name = pth.basename(src.path);
        final groups = _groups.length == PackCategory.values.length - 1 ? null : {..._groups};
        final mem = await Isolate.run(() => PackageSplitter.splitZip(bytes, name, partBytes, only: groups));
        final saved = <SplitPart>[];
        for (final p in mem.parts) {
          final f = File(pth.join(out.path, p.name));
          await f.writeAsBytes(p.bytes!);
          saved.add(SplitPart(name: p.name, size: p.size, sha256: p.sha256, entries: p.entries, file: f));
        }
        r = SplitResult(parts: saved, manifest: mem.manifest, bigFilesSplit: mem.bigFilesSplit, skipped: mem.skipped);
      }
      await File(pth.join(out.path, 'manifest_partes.txt')).writeAsString(r.manifest);
      if (!mounted) return;
      setState(() => _split = r);
      _msg('${r.parts.length} parte(s) prontas.${r.skipped > 0 ? ' ${r.skipped} arquivo(s) com caminho perigoso ignorado(s).' : ''}');
    } catch (e) {
      if (mounted) _msg(_err(e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _shareAll(List<File> files) async {
    await SharePlus.instance.share(ShareParams(files: [for (final f in files) XFile(f.path)]));
  }

  Future<void> _saveOne(File f) async {
    final out = await FilePicker.platform.saveFile(fileName: pth.basename(f.path), bytes: await f.readAsBytes());
    if (out != null && mounted) _msg('Salvo: ${pth.basename(out)}');
  }

  Future<void> _pickParts() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, allowMultiple: true);
    final files = [for (final f in r?.files ?? <PlatformFile>[]) if (f.path != null) File(f.path!)];
    if (files.isEmpty) return;
    final order = PackageSplitter.naturalOrder(files.map((f) => pth.basename(f.path)));
    final byName = {for (final f in files) pth.basename(f.path): f};
    setState(() {
      _joinParts = [for (final n in order) byName[n]!];
      _join = null;
    });
  }

  Future<void> _doJoin() async {
    if (_joinParts.isEmpty) return;
    setState(() {
      _busy = true;
      _progress = null;
    });
    try {
      final out = await _work('juntar');
      final heads = <Uint8List>[];
      for (final f in _joinParts) {
        heads.add(Uint8List.fromList(await f.openRead(0, 4).fold<List<int>>([], (a, b) => a..addAll(b))));
      }
      final zipParts = PackageSplitter.looksLikeZipParts(heads) &&
          _joinParts.every((f) => RegExp(r'_parte_\d+\.zip$', caseSensitive: false).hasMatch(f.path));
      JoinResult r;
      if (zipParts) {
        final map = {for (final f in _joinParts) pth.basename(f.path): await f.readAsBytes()};
        final mem = await Isolate.run(() => PackageSplitter.joinZipParts(map));
        final f = File(pth.join(out.path, mem.name));
        await f.writeAsBytes(mem.bytes!);
        r = JoinResult(name: mem.name, size: mem.size, sha256: mem.sha256, order: mem.order, warnings: mem.warnings, file: f);
      } else {
        r = await PackageSplitter.joinRawFiles(_joinParts, out, onProgress: (d, t) {
          if (mounted) setState(() => _progress = t == 0 ? null : d / t);
        });
      }
      if (mounted) setState(() => _join = r);
    } catch (e) {
      if (mounted) _msg(_err(e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  // ---------------------------------------------------------------- telas

  Widget _partTile(SplitPart p) => ListTile(
        dense: true,
        leading: const Icon(Icons.description_outlined),
        title: Text(p.name),
        subtitle: Text('${PackageSplitter.sizeLabel(p.size)}${p.entries > 0 ? ' • ${p.entries} arquivos' : ''}\nSHA-256 ${p.sha256.substring(0, 16)}…'),
        isThreeLine: true,
        trailing: IconButton(tooltip: 'Salvar', icon: const Icon(Icons.save_alt), onPressed: p.file == null ? null : () => _saveOne(p.file!)),
        onLongPress: () {
          Clipboard.setData(ClipboardData(text: p.sha256));
          _msg('SHA-256 copiado.');
        },
      );

  Widget _splitTab() {
    final src = _src;
    final r = _split;
    final cs = Theme.of(context).colorScheme;
    final est = PackageSplitter.estimateParts(_srcSize, _partMb * PackageSplitter.mb);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Corta um arquivo grande em partes menores para mandar no WhatsApp, Telegram, Drive ou anexar na IA.',
            style: TextStyle(color: cs.onSurfaceVariant)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.tonalIcon(onPressed: _busy ? null : _pickSource, icon: const Icon(Icons.file_open_outlined), label: const Text('Escolher arquivo')),
          if (widget.project != null)
            OutlinedButton.icon(onPressed: _busy ? null : _useProject, icon: const Icon(Icons.inventory_2_outlined), label: const Text('Backup deste projeto')),
        ]),
        if (src != null) ...[
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: Icon(_isZip ? Icons.folder_zip_outlined : Icons.insert_drive_file_outlined),
              title: Text(pth.basename(src.path)),
              subtitle: Text('${PackageSplitter.sizeLabel(_srcSize)}${_isZip ? ' • ZIP/APK/.swb' : ''}'),
            ),
          ),
          const SizedBox(height: 12),
          Text('Tamanho de cada parte', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            for (final m in PackageSplitter.presetsMb)
              ChoiceChip(label: Text('$m MB'), selected: _partMb == m, onSelected: _busy ? null : (_) => setState(() => _partMb = m)),
          ]),
          const SizedBox(height: 12),
          SegmentedButton<SplitMode>(
            segments: [
              const ButtonSegment(value: SplitMode.raw, label: Text('Pedaços .001'), icon: Icon(Icons.content_cut)),
              ButtonSegment(value: SplitMode.zip, label: const Text('ZIPs menores'), icon: const Icon(Icons.folder_zip_outlined), enabled: _isZip),
            ],
            selected: {_mode},
            onSelectionChanged: _busy ? null : (s) => setState(() => _mode = s.first),
          ),
          const SizedBox(height: 6),
          Text(
            _mode == SplitMode.raw
                ? 'Serve para qualquer arquivo. As partes só abrem depois de juntar (aqui no Criador ou no 7-Zip).'
                : 'Cada parte é um ZIP que abre sozinho. Dá para mandar só alguns grupos.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_mode == SplitMode.zip) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final c in PackCategory.values.where((c) => c != PackCategory.all))
                FilterChip(
                  label: Text(c.label),
                  selected: _groups.contains(c),
                  onSelected: _busy ? null : (v) => setState(() => v ? _groups.add(c) : _groups.remove(c)),
                ),
            ]),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy || (_mode == SplitMode.zip && _groups.isEmpty) ? null : _doSplit,
            icon: const Icon(Icons.call_split),
            label: Text(_mode == SplitMode.raw ? 'Dividir em $est parte(s)' : 'Dividir'),
          ),
        ],
        if (_busy) ...[const SizedBox(height: 12), LinearProgressIndicator(value: _progress)],
        if (r != null) ...[
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: Text('${r.parts.length} parte(s)', style: Theme.of(context).textTheme.titleMedium)),
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: r.manifest));
                _msg('Lista das partes copiada.');
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copiar lista'),
            ),
          ]),
          if (r.bigFilesSplit > 0) Text('${r.bigFilesSplit} arquivo(s) maiores que a parte foram cortados em .part001, .part002…'),
          FilledButton.icon(
            onPressed: () => _shareAll([for (final p in r.parts) p.file!]),
            icon: const Icon(Icons.share),
            label: const Text('Compartilhar todas'),
          ),
          for (final p in r.parts) _partTile(p),
        ],
      ],
    );
  }

  Widget _joinTab() {
    final r = _join;
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Escolha todas as partes (.001, .002… ou _parte_01.zip, _parte_02.zip…). A ordem é arrumada sozinha.',
            style: TextStyle(color: cs.onSurfaceVariant)),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(onPressed: _busy ? null : _pickParts, icon: const Icon(Icons.library_add_outlined), label: const Text('Escolher partes')),
        if (_joinParts.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final f in _joinParts)
            ListTile(dense: true, leading: const Icon(Icons.description_outlined), title: Text(pth.basename(f.path))),
          for (final w in PackageSplitter.checkNumbers(_joinParts.map((f) => pth.basename(f.path)).toList()))
            ListTile(dense: true, leading: Icon(Icons.warning_amber, color: cs.error), title: Text(w)),
          const SizedBox(height: 8),
          FilledButton.icon(onPressed: _busy ? null : _doJoin, icon: const Icon(Icons.merge), label: Text('Juntar ${_joinParts.length} parte(s)')),
        ],
        if (_busy) ...[const SizedBox(height: 12), LinearProgressIndicator(value: _progress)],
        if (r != null) ...[
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.name, style: Theme.of(context).textTheme.titleMedium),
                Text(PackageSplitter.sizeLabel(r.size)),
                const SizedBox(height: 4),
                SelectableText('SHA-256: ${r.sha256}', style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
                Text('Compare com o "SHA-256 do arquivo inteiro" da lista das partes: se for igual, está perfeito.',
                    style: Theme.of(context).textTheme.bodySmall),
                for (final w in r.warnings) Text('⚠ $w', style: TextStyle(color: cs.error)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  FilledButton.icon(onPressed: () => _saveOne(r.file!), icon: const Icon(Icons.save_alt), label: const Text('Salvar')),
                  OutlinedButton.icon(onPressed: () => _shareAll([r.file!]), icon: const Icon(Icons.share), label: const Text('Compartilhar')),
                ]),
              ]),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Dividir e juntar arquivos'),
          bottom: const TabBar(tabs: [Tab(text: 'Dividir'), Tab(text: 'Juntar')]),
        ),
        body: TabBarView(children: [_splitTab(), _joinTab()]),
      ),
    );
  }
}
