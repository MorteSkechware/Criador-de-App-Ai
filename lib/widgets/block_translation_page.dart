import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../models/blocks.dart';
import '../services/storage.dart';
import 'blocks_ui.dart';

/// Tradução dos blocos: muda o texto que aparece em cada peça (ex.: blocos importados em inglês → português).
/// Só muda o que se vê: o código gerado continua o mesmo.
class BlockTranslationPage extends StatefulWidget {
  const BlockTranslationPage({super.key, this.project});
  final AppProject? project;

  @override
  State<BlockTranslationPage> createState() => _BlockTranslationPageState();
}

class _BlockTranslationPageState extends State<BlockTranslationPage> {
  final _q = TextEditingController();
  bool _onlyEnglish = false;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  List<BlockDef> get _defs {
    final pr = widget.project;
    if (pr != null) useProjectBlocks(pr.customBlocks);
    return [...blockDefs, ...customBlockDefs.values];
  }

  Future<void> _save() async {
    await Storage.instance.saveBlockLabels();
    if (mounted) setState(() {});
  }

  Future<void> _edit(BlockDef d) async {
    final c = TextEditingController(text: blockLabels[d.op] ?? (looksEnglish(d.spec) ? autoTranslateSpec(d.spec) : d.spec));
    String? err;
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Traduzir bloco'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Original:', style: TextStyle(fontSize: 12)),
              SelectableText(d.spec, style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
              const SizedBox(height: 12),
              TextField(
                controller: c,
                autofocus: true,
                maxLines: null,
                onChanged: (_) => set(() => err = null),
                decoration: InputDecoration(
                  labelText: 'Texto em português',
                  helperText: specTokens(d.spec).isEmpty ? null : 'Mantenha os encaixes na ordem: ${specTokens(d.spec).join(' ')}',
                  helperMaxLines: 3,
                  errorText: err,
                  errorMaxLines: 3,
                ),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                icon: const Icon(Icons.auto_fix_high, size: 18),
                label: const Text('Sugestão automática'),
                onPressed: () => set(() => c.text = autoTranslateSpec(d.spec)),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('Voltar ao original')),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () {
                final e = checkBlockLabel(d.spec, c.text.trim());
                if (e != null) return set(() => err = e);
                Navigator.pop(ctx, c.text.trim());
              },
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    if (r == null) return;
    if (r.isEmpty || r == d.spec) {
      blockLabels.remove(d.op);
    } else {
      blockLabels[d.op] = r;
    }
    await _save();
  }

  Future<void> _autoAll() async {
    final todo = [for (final d in _defs) if (!blockLabels.containsKey(d.op) && looksEnglish(d.spec)) d];
    if (todo.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nenhum bloco em inglês sem tradução.')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Traduzir para português'),
        content: Text('${todo.length} bloco(s) parecem estar em inglês. Traduzir palavra por palavra agora? '
            'Depois você pode tocar em cada um para corrigir.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Traduzir')),
        ],
      ),
    );
    if (ok != true) return;
    for (final d in todo) {
      final t = autoTranslateSpec(d.spec);
      if (t != d.spec && checkBlockLabel(d.spec, t) == null) blockLabels[d.op] = t;
    }
    await _save();
  }

  Future<void> _resetAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Apagar todas as traduções?'),
        content: const Text('Os blocos voltam a mostrar o texto original.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apagar')),
        ],
      ),
    );
    if (ok != true) return;
    blockLabels.clear();
    await _save();
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim().toLowerCase();
    final list = [
      for (final d in _defs)
        if ((!_onlyEnglish || looksEnglish(d.spec)) &&
            (q.isEmpty || d.spec.toLowerCase().contains(q) || (blockLabels[d.op] ?? '').toLowerCase().contains(q) || d.category.toLowerCase().contains(q)))
          d,
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Tradução dos blocos'), actions: [
        IconButton(tooltip: 'Traduzir os que estão em inglês', icon: const Icon(Icons.translate), onPressed: _autoAll),
        PopupMenuButton<String>(
          onSelected: (_) => _resetAll(),
          itemBuilder: (_) => const [PopupMenuItem(value: 'reset', child: Text('Apagar todas as traduções'))],
        ),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: TextField(
            controller: _q,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar bloco', isDense: true),
          ),
        ),
        SwitchListTile(
          dense: true,
          title: const Text('Só os que estão em inglês'),
          value: _onlyEnglish,
          onChanged: (v) => setState(() => _onlyEnglish = v),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text('Toque num bloco para mudar o texto que aparece nele. O código gerado não muda.', style: TextStyle(fontSize: 12)),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            itemCount: list.length,
            itemBuilder: (ctx, i) {
              final d = list[i];
              final tr = blockLabels[d.op];
              return InkWell(
                key: ValueKey('tr:${d.op}'),
                onTap: () => _edit(d),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SingleChildScrollView(scrollDirection: Axis.horizontal, child: BlockView(block: Block.of(d))),
                    Text(
                      tr == null ? d.category : '${d.category} · original: ${d.spec}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                    ),
                  ]),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}
