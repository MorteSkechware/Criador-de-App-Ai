import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../services/storage.dart';
import 'action_list.dart';
import 'blocks_ui.dart';

/// "Minha coleção de blocos": grupos de blocos guardados com os comandos,
/// que o usuário abre, edita à mão, renomeia ou apaga. Vale para todos os projetos.
class BlockCollectionPage extends StatefulWidget {
  const BlockCollectionPage({super.key, required this.project, required this.screen, this.showAppBar = true});
  final bool showAppBar;
  final AppProject project;
  final AppScreen screen;

  @override
  State<BlockCollectionPage> createState() => _BlockCollectionPageState();
}

class _BlockCollectionPageState extends State<BlockCollectionPage> {
  final _st = Storage.instance;

  Future<String?> _askName(String title, String initial) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(labelText: 'Nome')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<void> _open(int i) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _CollectionItemPage(project: widget.project, screen: widget.screen, index: i)),
    );
    if (mounted) setState(() {});
  }

  Future<void> _new() async {
    final n = await _askName('Novo grupo de blocos', 'meus blocos');
    if (n == null || n.isEmpty) return;
    await _st.addToCollection(n, []);
    if (mounted) await _open(0);
  }

  @override
  Widget build(BuildContext context) {
    final coll = _st.collection;
    return Scaffold(
      appBar: widget.showAppBar ? AppBar(title: const Text('Minha coleção de blocos')) : null,
      floatingActionButton: FloatingActionButton.extended(onPressed: _new, icon: const Icon(Icons.add), label: const Text('Novo grupo')),
      body: coll.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Coleção vazia.\n\nNo editor de blocos, segure uma peça e toque em "Salvar na coleção" '
                  '(só ela, com os blocos de dentro) ou "Salvar daqui para baixo na coleção" (a pilha toda).'),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
              itemCount: coll.length,
              separatorBuilder: (_, _) => const Divider(),
              itemBuilder: (ctx, i) => InkWell(
                key: ValueKey('coll:$i'),
                onTap: () => _open(i),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.bookmark, size: 18),
                    const SizedBox(width: 6),
                    Expanded(child: Text('${coll[i]['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w600))),
                    PopupMenuButton<String>(
                      onSelected: (v) async {
                        if (v == 'edit') return _open(i);
                        if (v == 'ren') {
                          final n = await _askName('Renomear', '${coll[i]['name'] ?? ''}');
                          if (n != null && n.isNotEmpty) await _st.updateCollection(i, name: n);
                        } else if (v == 'del') {
                          await _st.removeFromCollection(i);
                        }
                        if (mounted) setState(() {});
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'edit', child: Text('Editar comandos')),
                        PopupMenuItem(value: 'ren', child: Text('Renomear')),
                        PopupMenuItem(value: 'del', child: Text('Excluir')),
                      ],
                    ),
                  ]),
                  SingleChildScrollView(scrollDirection: Axis.horizontal, child: CollectionPreview(block: collectionGroup(i))),
                ]),
              ),
            ),
    );
  }
}

/// Edita à mão os comandos de um item da coleção (salva a cada mudança).
class _CollectionItemPage extends StatefulWidget {
  const _CollectionItemPage({required this.project, required this.screen, required this.index});
  final AppProject project;
  final AppScreen screen;
  final int index;

  @override
  State<_CollectionItemPage> createState() => _CollectionItemPageState();
}

class _CollectionItemPageState extends State<_CollectionItemPage> {
  late final List<AppAction> _acts = Storage.instance.collectionActions(widget.index);
  bool _palette = false;

  void _save() {
    setState(() {});
    Storage.instance.updateCollection(widget.index, actions: _acts);
  }

  @override
  Widget build(BuildContext context) {
    final name = '${Storage.instance.collection[widget.index]['name'] ?? ''}';
    return Scaffold(
      appBar: AppBar(title: Text(name), bottom: const PreferredSize(preferredSize: Size.fromHeight(18), child: Text('Item da coleção · salva sozinho', style: TextStyle(fontSize: 12)))),
      body: Column(children: [
        Expanded(
          child: Stack(children: [
            ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 96), children: [
              ActionListEditor(project: widget.project, screen: widget.screen, actions: _acts, onChanged: _save, eventName: name),
            ]),
            Positioned(
              right: 16,
              bottom: 16,
              child: FloatingActionButton(
                heroTag: 'collPalette',
                tooltip: 'Blocos',
                onPressed: () => setState(() => _palette = !_palette),
                child: Icon(_palette ? Icons.close : Icons.extension),
              ),
            ),
          ]),
        ),
        if (_palette)
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.4,
            child: BlockPalette(
              screen: widget.screen,
              project: widget.project,
              docked: true,
              onPick: (b) => setState(() => addPicked(context, widget.project, widget.screen, _acts, b, _save)),
            ),
          ),
      ]),
    );
  }
}
