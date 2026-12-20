import 'dart:io';
import 'dart:isolate';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../services/package_analyzer.dart';
import '../services/package_splitter.dart';
import '../services/storage.dart';

/// "Analisar pacote": abre um ZIP, APK ou .swb, separa os arquivos por grupo e nota,
/// mostra links de API (com teste real), cores, permissões e o certificado,
/// e leva para o projeto as imagens, fontes, sons e recursos escolhidos.
class PackageAnalyzerPage extends StatefulWidget {
  const PackageAnalyzerPage({super.key, required this.project});
  final AppProject project;

  @override
  State<PackageAnalyzerPage> createState() => _PackageAnalyzerPageState();
}

class _PackageAnalyzerPageState extends State<PackageAnalyzerPage> {
  Uint8List? _zip;
  PackageAnalysis? _a;
  bool _busy = false;
  String _search = '';
  PackCategory _cat = PackCategory.all;
  final _picked = <String>{};
  final _probes = <String, ApiProbe>{};
  final _probing = <String>{};
  final _apiCtrl = TextEditingController();

  AppProject get p => widget.project;

  @override
  void dispose() {
    _apiCtrl.dispose();
    super.dispose();
  }

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _open() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final f = r?.files.single;
    if (f == null) return;
    setState(() => _busy = true);
    try {
      final bytes = f.bytes ?? (f.path == null ? null : await File(f.path!).readAsBytes());
      if (bytes == null) throw const FormatException('Não consegui abrir o arquivo.');
      final name = f.name;
      final a = await Isolate.run(() => PackageAnalyzer.analyze(bytes, name));
      if (!mounted) return;
      setState(() {
        _zip = bytes;
        _a = a;
        _picked.clear();
        _probes.clear();
        _cat = PackCategory.all;
        _search = '';
      });
    } catch (e) {
      if (mounted) _msg('$e'.replaceFirst(RegExp(r'^(Exception|FormatException): '), ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<PackEntry> get _filtered {
    final a = _a;
    if (a == null) return const [];
    final q = _search.trim().toLowerCase();
    return a.entries
        .where((e) => _cat == PackCategory.all || e.category == _cat)
        .where((e) => q.isEmpty || e.path.toLowerCase().contains(q))
        .toList();
  }

  Future<void> _bring() async {
    final a = _a, zip = _zip;
    if (a == null || zip == null || _picked.isEmpty) return;
    final chosen = a.entries.where((e) => _picked.contains(e.path));
    final got = PackageAnalyzer.bring(p, zip, chosen);
    if (got.isNotEmpty) await Storage.instance.changed(p);
    if (!mounted) return;
    setState(_picked.clear);
    _msg(got.isEmpty
        ? 'Nada novo para levar (já existe no projeto ou não serve).'
        : '${got.length} item(ns) no projeto: ${got.take(4).join(', ')}${got.length > 4 ? '…' : ''}');
  }

  void _pickBest() {
    final a = _a;
    if (a == null) return;
    setState(() {
      _picked
        ..clear()
        ..addAll(a.best().map((e) => e.path));
    });
    _msg(_picked.isEmpty ? 'Nenhum material bom para levar neste pacote.' : '${_picked.length} melhores selecionados.');
  }

  Future<void> _probe(String url) async {
    setState(() => _probing.add(url));
    final r = await PackageAnalyzer.probe(url);
    if (!mounted) return;
    setState(() {
      _probing.remove(url);
      _probes[url] = r;
    });
  }

  Future<void> _useColor(int c) async {
    setState(() => p.color = c);
    await Storage.instance.changed(p);
    if (mounted) _msg('Cor do app trocada para ${PackageAnalyzer.colorHex(c)}.');
  }

  Future<void> _bringPerms() async {
    final a = _a;
    if (a == null) return;
    final got = PackageAnalyzer.bringPermissions(p, a.permissions);
    if (got.isNotEmpty) await Storage.instance.changed(p);
    if (mounted) _msg(got.isEmpty ? 'O projeto já tem essas permissões.' : '${got.length} permissão(ões) adicionada(s).');
  }

  Future<void> _preview(PackEntry e) async {
    final data = PackageAnalyzer.read(_zip!, e.path);
    if (!mounted) return;
    final text = data == null || e.isImage ? null : PackageAnalyzer.previewText(data);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.75,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.name, style: Theme.of(ctx).textTheme.titleMedium),
                Text('${e.path}\n${e.category.label} • nota ${e.score} • ${_size(e.size)}',
                    style: Theme.of(ctx).textTheme.bodySmall),
                const SizedBox(height: 12),
                Expanded(
                  child: data == null
                      ? const Center(child: Text('Não consegui ler este arquivo.'))
                      : e.isImage
                          ? InteractiveViewer(
                              child: Center(
                                child: Image.memory(data, errorBuilder: (_, _, _) => const Text('Imagem que o Android não mostra.')),
                              ),
                            )
                          : text == null
                              ? SingleChildScrollView(
                                  child: SelectableText(
                                    'Arquivo binário (prévia em hexadecimal):\n\n${PackageSplitter.hexDump(data)}',
                                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                                  ),
                                )
                              : SingleChildScrollView(
                                  child: SelectableText(text, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                                ),
                ),
                if (e.bringAs != null) ...[
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: () {
                      setState(() => _picked.contains(e.path) ? _picked.remove(e.path) : _picked.add(e.path));
                      Navigator.pop(ctx);
                    },
                    icon: Icon(_picked.contains(e.path) ? Icons.remove_done : Icons.done),
                    label: Text(_picked.contains(e.path) ? 'Tirar da seleção' : 'Selecionar para levar'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _size(int b) => b < 1024
      ? '$b B'
      : b < 1024 * 1024
          ? '${(b / 1024).toStringAsFixed(1)} KB'
          : '${(b / 1024 / 1024).toStringAsFixed(1)} MB';

  static IconData _icon(PackCategory c) => switch (c) {
        PackCategory.api => Icons.cloud_outlined,
        PackCategory.ui => Icons.palette_outlined,
        PackCategory.code => Icons.code,
        PackCategory.config => Icons.settings_outlined,
        PackCategory.signing => Icons.verified_user_outlined,
        PackCategory.resource => Icons.folder_outlined,
        PackCategory.binary => Icons.memory,
        PackCategory.all => Icons.all_inclusive,
      };

  @override
  Widget build(BuildContext context) {
    final a = _a;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Analisar pacote'),
          actions: [
            IconButton(tooltip: 'Abrir ZIP / APK / .swb', icon: const Icon(Icons.folder_open), onPressed: _busy ? null : _open),
          ],
          bottom: a == null ? null : const TabBar(tabs: [Tab(text: 'Resumo'), Tab(text: 'Arquivos')]),
        ),
        floatingActionButton: _picked.isEmpty
            ? null
            : FloatingActionButton.extended(
                onPressed: _bring,
                icon: const Icon(Icons.download_done),
                label: Text('Levar ${_picked.length} para o projeto'),
              ),
        body: _busy
            ? const Center(child: CircularProgressIndicator())
            : a == null
                ? _empty()
                : TabBarView(children: [_summary(a), _files(a)]),
      ),
    );
  }

  Widget _empty() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.inventory_2_outlined, size: 64),
              const SizedBox(height: 12),
              const Text(
                'Abra um ZIP, APK ou .swb para ver o que tem dentro: código, APIs, cores, imagens, fontes e assinatura. '
                'Depois leve o que for bom para este projeto.\n\nSó leitura: nada do pacote é executado.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(onPressed: _open, icon: const Icon(Icons.folder_open), label: const Text('Abrir pacote')),
            ],
          ),
        ),
      );

  Widget _summary(PackageAnalysis a) {
    final t = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        Card(
          child: ListTile(
            leading: CircleAvatar(child: Text('${a.score}')),
            title: Text(a.name),
            subtitle: Text([
              a.kind.label,
              '${a.entries.length} arquivos${a.truncated ? ' (só os primeiros)' : ''}',
              '${a.urls.length} APIs',
              '${a.colors.length} cores',
              if (a.packageId != null) 'pacote ${a.packageId}',
            ].join(' • ')),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.tonalIcon(onPressed: _pickBest, icon: const Icon(Icons.auto_awesome), label: const Text('Selecionar os melhores')),
          if (a.permissions.isNotEmpty)
            OutlinedButton.icon(onPressed: _bringPerms, icon: const Icon(Icons.lock_open), label: const Text('Levar permissões')),
        ]),
        const SizedBox(height: 16),
        Text('Cores (toque para usar como cor do app)', style: t.titleSmall),
        const SizedBox(height: 8),
        if (a.colors.isEmpty) const Text('Nenhuma cor #RRGGBB nos textos deste pacote.'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in a.colors)
            Tooltip(
              message: PackageAnalyzer.colorHex(c),
              child: InkWell(
                onTap: () => _useColor(c),
                onLongPress: () {
                  Clipboard.setData(ClipboardData(text: PackageAnalyzer.colorHex(c)));
                  _msg('${PackageAnalyzer.colorHex(c)} copiada.');
                },
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Color(c | 0xFF000000),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.color == c ? Colors.amber : Colors.black26, width: p.color == c ? 3 : 1),
                  ),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 16),
        Text('Testar API', style: t.titleSmall),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _apiCtrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(hintText: 'https://api.exemplo.com/...', isDense: true, border: OutlineInputBorder()),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(onPressed: () => _probe(_apiCtrl.text), child: const Text('Testar')),
        ]),
        if (_probes[_apiCtrl.text] != null && !a.urls.contains(_apiCtrl.text)) _probeCard(_probes[_apiCtrl.text]!),
        const SizedBox(height: 8),
        if (a.urls.isEmpty) const Text('Nenhum link de API nos textos deste pacote.'),
        for (final u in a.urls) ...[
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.link),
            title: Text(u, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
            onLongPress: () {
              Clipboard.setData(ClipboardData(text: u));
              _msg('Link copiado.');
            },
            trailing: _probing.contains(u)
                ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                : IconButton(tooltip: 'Testar', icon: const Icon(Icons.network_check), onPressed: () => _probe(u)),
          ),
          if (_probes[u] != null) _probeCard(_probes[u]!),
        ],
        const SizedBox(height: 16),
        Text('Permissões', style: t.titleSmall),
        const SizedBox(height: 4),
        if (a.permissions.isEmpty) const Text('Nenhuma permissão achada.'),
        for (final x in a.permissions)
          Text('• ${x.replaceFirst('android.permission.', '')}${p.permissions.contains(x) ? '  (já no projeto)' : ''}'),
        const SizedBox(height: 16),
        Text('Assinatura', style: t.titleSmall),
        const SizedBox(height: 4),
        if (a.certificates.isEmpty) const Text('Sem certificado em META-INF.'),
        for (final c in a.certificates)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.owner.isEmpty ? c.file : '${c.owner}  (${c.file})', style: t.bodyMedium),
                if (c.validFrom.isNotEmpty) Text('Válido de ${c.validFrom} até ${c.validTo}', style: t.bodySmall),
                const SizedBox(height: 6),
                const Text('SHA-256:', style: TextStyle(fontSize: 12)),
                SelectableText(c.sha256, style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
                const SizedBox(height: 4),
                const Text('SHA-1:', style: TextStyle(fontSize: 12)),
                SelectableText(c.sha1, style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
              ]),
            ),
          ),
      ],
    );
  }

  Widget _probeCard(ApiProbe r) => Card(
        color: r.ok ? Colors.green.withValues(alpha: 0.12) : Colors.red.withValues(alpha: 0.12),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.error.isNotEmpty
                ? r.error
                : 'HTTP ${r.status} • ${r.ms} ms${r.type.isEmpty ? '' : ' • ${r.type}'}'),
            if (r.preview.trim().isNotEmpty)
              Text(r.preview, maxLines: 6, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
          ]),
        ),
      );

  Widget _files(PackageAnalysis a) {
    final list = _filtered;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Buscar arquivo, pasta ou extensão…',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => setState(() => _search = v),
        ),
      ),
      SizedBox(
        height: 48,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          children: [
            for (final c in PackCategory.values)
              if (a.count(c) > 0)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text('${c.label} (${a.count(c)})'),
                    selected: _cat == c,
                    onSelected: (_) => setState(() => _cat = c),
                  ),
                ),
          ],
        ),
      ),
      Expanded(
        child: ListView.builder(
          padding: const EdgeInsets.only(bottom: 96),
          itemCount: list.length,
          itemBuilder: (_, i) {
            final e = list[i];
            final can = e.bringAs != null;
            return ListTile(
              dense: true,
              leading: Icon(_icon(e.category)),
              title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${e.folder.isEmpty ? '/' : e.folder} • ${_size(e.size)} • nota ${e.score}',
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => _preview(e),
              trailing: can
                  ? Checkbox(
                      value: _picked.contains(e.path),
                      onChanged: (v) => setState(() => v == true ? _picked.add(e.path) : _picked.remove(e.path)),
                    )
                  : null,
            );
          },
        ),
      ),
    ]);
  }
}
