import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../models/blocks.dart';
import '../services/sketchware_blocks.dart';
import '../services/storage.dart';

/// Traz os blocos do Gerenciador de blocos do Sketchware Pro (pasta resources/block) para "Meus blocos".
class SketchwareBlocksPage extends StatefulWidget {
  const SketchwareBlocksPage({super.key, required this.project, this.initial});
  final AppProject project;

  /// Para testes: paletas já lidas (não procura no aparelho).
  final List<SwPalette>? initial;

  @override
  State<SketchwareBlocksPage> createState() => _SketchwareBlocksPageState();
}

class _SketchwareBlocksPageState extends State<SketchwareBlocksPage> {
  List<SwPalette>? _palettes;
  final _chosen = <SwPalette>{};
  String _from = 'Sketchware Pro deste aparelho';

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      _set(widget.initial!);
    } else {
      SketchwareBlocks.fromDevice().then((l) {
        if (mounted) setState(() => _set(l));
      });
    }
  }

  void _set(List<SwPalette> l) {
    _palettes = l;
    _chosen
      ..clear()
      ..addAll(l);
  }

  Future<void> _pickFile() async {
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: false);
      final path = r?.files.singleOrNull?.path;
      if (path == null) return;
      final l = await SketchwareBlocks.fromFile(path);
      if (!mounted) return;
      setState(() {
        _from = path.split('/').last;
        _set(l);
      });
      if (l.isEmpty) _msg('Nenhum bloco nesse arquivo. Escolha o block.json ou um .json exportado pelo Sketchware Pro.');
    } catch (e) {
      _msg('Não foi possível ler: $e');
    }
  }

  bool _isNew(CustomBlock b) => !blockDefByOp.containsKey(b.name) && !widget.project.customBlocks.any((c) => c.name == b.name);

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _add() async {
    final p = widget.project;
    final n = SketchwareBlocks.addTo(p.customBlocks, [
      for (final pal in _palettes ?? const <SwPalette>[])
        if (_chosen.contains(pal)) ...pal.blocks,
    ]);
    useProjectBlocks(p.customBlocks);
    if (n > 0) await Storage.instance.changed(p);
    if (!mounted) return;
    Navigator.pop(context, n);
  }

  @override
  Widget build(BuildContext context) {
    final l = _palettes;
    final total = [
      for (final p in l ?? const <SwPalette>[])
        if (_chosen.contains(p)) ...p.blocks.where(_isNew),
    ].length;
    return Scaffold(
      appBar: AppBar(title: const Text('Blocos do Sketchware Pro')),
      body: l == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
              children: [
                Text(
                  l.isEmpty
                      ? 'Não achei blocos do Sketchware Pro neste aparelho (.sketchware/resources/block/My Block/block.json). '
                            'Você pode escolher o arquivo: o block.json ou um .json exportado pelo Gerenciador de blocos.'
                      : 'Paletas de $_from. As marcadas entram em "Meus blocos" deste projeto com o mesmo nome, '
                            'texto, cor e código. Blocos que já existem ficam como estão.',
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _pickFile,
                    icon: const Icon(Icons.file_open_outlined),
                    label: const Text('Escolher arquivo .json'),
                  ),
                ),
                const SizedBox(height: 8),
                for (final pal in l)
                  Card(
                    child: ExpansionTile(
                      leading: Checkbox(
                        value: _chosen.contains(pal),
                        onChanged: (v) => setState(() => v == true ? _chosen.add(pal) : _chosen.remove(pal)),
                      ),
                      title: Text(pal.name),
                      subtitle: Text('${pal.blocks.length} bloco(s)'),
                      trailing: CircleAvatar(radius: 10, backgroundColor: Color(pal.color)),
                      children: [
                        for (final b in pal.blocks)
                          ListTile(
                            dense: true,
                            leading: Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(color: Color(b.color), borderRadius: BorderRadius.circular(3)),
                            ),
                            title: Text(b.spec),
                            subtitle: Text('${b.name} · ${CustomBlock.types[b.type] ?? ''}${_isNew(b) ? '' : ' · já existe no Criador'}'),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
      floatingActionButton: l == null || l.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: total == 0 ? null : _add,
              icon: const Icon(Icons.download_done),
              label: Text('Adicionar $total bloco(s)'),
            ),
    );
  }
}
