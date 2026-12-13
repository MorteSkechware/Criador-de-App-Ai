import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../models/widget_collection.dart';
import '../services/asset_collection.dart';
import '../services/storage.dart';
import '../widgets/block_collection_page.dart';

/// Collection Manager do Sketchware Pro: o que fica guardado para usar em qualquer projeto,
/// com as abas na lateral (Image, Sound, Font, Widget, Block, Moreblock).
class CollectionManagerPage extends StatefulWidget {
  const CollectionManagerPage({super.key, required this.project, required this.screen});
  final AppProject project;
  final AppScreen screen;

  @override
  State<CollectionManagerPage> createState() => _CollectionManagerPageState();
}

class _CollectionManagerPageState extends State<CollectionManagerPage> {
  int _tab = 0;
  final _ac = AssetCollection.instance;
  bool _ready = false;

  static const _tabs = [
    (Icons.image_outlined, 'Imagem'),
    (Icons.music_note, 'Som'),
    (Icons.text_fields, 'Fonte'),
    (Icons.widgets_outlined, 'Widget'),
    (Icons.extension_outlined, 'Bloco'),
    (Icons.crop_7_5, 'More Block'),
  ];

  AppProject get p => widget.project;

  @override
  void initState() {
    super.initState();
    Future.wait([_ac.load(), WidgetCollection.instance.load()]).then((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  void _snack(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 2)));

  Future<bool> _confirm(String title) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
          ],
        ),
      ) ==
      true;

  String get _kind => AssetCollection.kinds[_tab.clamp(0, 2)];

  /// "+" : escolher do projeto aberto o que vai para a coleção.
  Future<void> _add() async {
    if (_tab <= 2) {
      final map = AssetCollection.projectMap(p, _kind);
      if (map.isEmpty) {
        _snack('Este projeto ainda não tem ${const ['imagens', 'sons', 'fontes'][_tab]}. Importe pelo gerenciador do projeto.');
        return;
      }
      final pick = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Guardar na coleção'),
          children: [for (final n in map.keys) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, n), child: Text(n))],
        ),
      );
      if (pick == null) return;
      final n = await _ac.addAsset(_kind, pick, map[pick]!);
      if (mounted) setState(() {});
      _snack('"$n" guardado na coleção.');
    } else if (_tab == 5) {
      final funcs = widget.screen.funcs;
      if (funcs.isEmpty) {
        _snack('Esta tela não tem More Block.');
        return;
      }
      final f = await showDialog<ScreenFunc>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Guardar More Block'),
          children: [for (final f in funcs) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, f), child: Text(f.name))],
        ),
      );
      if (f == null) return;
      await _ac.addMoreBlock(f);
      if (mounted) setState(() {});
    }
  }

  Future<void> _useAsset(String name) async {
    final n = _ac.copyToProject(p, _kind, name);
    await Storage.instance.changed(p);
    _snack('"$n" está no projeto.');
  }

  Widget _assets() {
    final map = _ac.assets[_kind]!;
    if (map.isEmpty) return _empty();
    final names = map.keys.toList()..sort();
    if (_tab == 0) {
      return GridView.builder(
        padding: const EdgeInsets.all(8),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 120, mainAxisSpacing: 8, crossAxisSpacing: 8),
        itemCount: names.length,
        itemBuilder: (_, i) {
          final n = names[i];
          return InkWell(
            key: ValueKey('collImage:$n'),
            onTap: () => _useAsset(n),
            onLongPress: () => _remove(n),
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: Stack(fit: StackFit.expand, children: [
                Image.memory(base64Decode(map[n]!), fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined)),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: double.infinity,
                    color: Colors.black54,
                    padding: const EdgeInsets.all(4),
                    child: Text(n, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12)),
                  ),
                ),
              ]),
            ),
          );
        },
      );
    }
    return ListView(padding: const EdgeInsets.all(8), children: [
      for (final n in names)
        Card(
          child: ListTile(
            key: ValueKey('collAsset:$n'),
            leading: Icon(_tab == 1 ? Icons.music_note : Icons.text_fields),
            title: Text(_tab == 2 ? '$n.ttf' : n),
            subtitle: const Text('Toque para usar neste projeto · segure para tirar'),
            onTap: () => _useAsset(n),
            onLongPress: () => _remove(n),
          ),
        ),
    ]);
  }

  Future<void> _remove(String n) async {
    if (!await _confirm('Tirar "$n" da coleção?')) return;
    await _ac.removeAsset(_kind, n);
    if (mounted) setState(() {});
  }

  Widget _empty() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _tab == 3 ? 'Nenhum widget guardado. No editor, segure um widget e escolha "Salvar na coleção".' : 'Coleção vazia. Toque em + para guardar do projeto aberto.',
            textAlign: TextAlign.center,
          ),
        ),
      );

  Widget _widgets() {
    final items = WidgetCollection.instance.items;
    if (items.isEmpty) return _empty();
    return ListView(padding: const EdgeInsets.all(8), children: [
      for (final t in items)
        Card(
          child: ListTile(
            leading: const Icon(Icons.widgets_outlined),
            title: Text(t.name),
            subtitle: Text('${t.json['type'] ?? ''}'),
            trailing: IconButton(
              tooltip: 'Tirar da coleção',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (!await _confirm('Tirar "${t.name}" da coleção?')) return;
                await WidgetCollection.instance.remove(t);
                if (mounted) setState(() {});
              },
            ),
          ),
        ),
    ]);
  }

  Widget _moreBlocks() {
    final l = _ac.moreBlocks;
    if (l.isEmpty) return _empty();
    return ListView(padding: const EdgeInsets.all(8), children: [
      for (var i = 0; i < l.length; i++)
        Card(
          child: ListTile(
            key: ValueKey('collMoreBlock:$i'),
            leading: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: const Color(0xFF8A55D7), borderRadius: BorderRadius.circular(4)),
              child: Text('${l[i]['name']}', style: const TextStyle(color: Colors.white, fontSize: 12)),
            ),
            title: Text('${l[i]['spec'] ?? l[i]['name']}', maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: const Text('Toque para colocar nesta tela · segure para tirar'),
            onTap: () async {
              final f = _ac.moreBlockToScreen(widget.screen, i);
              if (f == null) return;
              await Storage.instance.changed(p);
              _snack('More Block "${f.name}" está na tela ${widget.screen.name}.');
            },
            onLongPress: () async {
              if (!await _confirm('Tirar "${l[i]['name']}" da coleção?')) return;
              await _ac.removeMoreBlock(i);
              if (mounted) setState(() {});
            },
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final body = !_ready
        ? const Center(child: CircularProgressIndicator())
        : switch (_tab) {
            0 || 1 || 2 => _assets(),
            3 => _widgets(),
            4 => BlockCollectionPage(project: p, screen: widget.screen, showAppBar: false),
            _ => _moreBlocks(),
          };
    return Scaffold(
      appBar: AppBar(title: const Text('Collection Manager')),
      floatingActionButton: _tab == 3 || _tab == 4
          ? null
          : FloatingActionButton(key: const ValueKey('collAdd'), tooltip: 'Guardar na coleção', onPressed: _add, child: const Icon(Icons.add)),
      body: Row(children: [
        NavigationRail(
          key: const ValueKey('collRail'),
          selectedIndex: _tab,
          labelType: NavigationRailLabelType.all,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: [for (final (ic, t) in _tabs) NavigationRailDestination(icon: Icon(ic), label: Text(t))],
        ),
        Expanded(child: body),
      ]),
    );
  }
}
