import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../services/storage.dart';
import 'save_action.dart';

/// Nome válido para recurso de imagem a partir do nome do arquivo.
String imageNameFrom(String file, Iterable<String> taken) {
  var n = file.toLowerCase();
  final dot = n.lastIndexOf('.');
  if (dot > 0) n = n.substring(0, dot);
  n = n.replaceAll(RegExp(r'[^a-z0-9_]'), '_').replaceAll(RegExp(r'_+'), '_');
  if (!RegExp(r'^[a-z]').hasMatch(n)) n = 'img_$n';
  if (n.length > 36) n = n.substring(0, 36);
  final base = n;
  var i = 2;
  while (taken.contains(n)) {
    n = '$base$i';
    i++;
  }
  return n;
}

/// Escolhe uma foto do aparelho e guarda no projeto. Retorna o nome ou null.
Future<String?> addProjectImage(BuildContext context, AppProject p) async {
  final r = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
  final f = r?.files.single;
  final Uint8List? bytes = f?.bytes;
  if (f == null || bytes == null) return null;
  if (bytes.length > 2 * 1024 * 1024) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Imagem grande demais (máx. 2 MB). Reduza e tente de novo.')));
    }
    return null;
  }
  final name = imageNameFrom(f.name, {...p.images.keys, ...p.motions.keys});
  p.images[name] = base64Encode(bytes);
  await Storage.instance.changed(p);
  return name;
}

Widget projectImage(AppProject p, String name, {double? size, BoxFit fit = BoxFit.cover}) {
  final b64 = p.images[name];
  if (b64 == null) return Icon(Icons.image_not_supported_outlined, size: size);
  try {
    return Image.memory(base64Decode(b64), width: size, height: size, fit: fit, gaplessPlayback: true,
        errorBuilder: (_, _, _) => Icon(Icons.broken_image_outlined, size: size));
  } catch (_) {
    return Icon(Icons.broken_image_outlined, size: size);
  }
}

/// Escolher imagem do projeto (com opção de adicionar nova). Retorna o nome, '' para nenhuma, null se cancelou.
Future<String?> pickProjectImage(BuildContext context, AppProject p, {String current = ''}) => showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Imagem', style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 8),
            if (p.images.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('Nenhuma imagem no projeto ainda.')),
            if (p.images.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.45),
                child: GridView.count(
                  shrinkWrap: true,
                  crossAxisCount: 4,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  children: [
                    for (final n in p.images.keys)
                      InkWell(
                        onTap: () => Navigator.pop(ctx, n),
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: n == current ? Colors.orange : Colors.grey.withValues(alpha: 0.3), width: n == current ? 3 : 1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(children: [
                            Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(6), child: projectImage(p, n, fit: BoxFit.contain))),
                            Text(n, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10)),
                          ]),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 4, children: [
              TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('Nenhuma')),
              FilledButton.icon(
                onPressed: () async {
                  final n = await addProjectImage(ctx, p);
                  if (n != null && ctx.mounted) Navigator.pop(ctx, n);
                },
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('Adicionar foto'),
              ),
            ]),
          ]),
        ),
      ),
    );

/// Gerenciador de imagens do projeto (como o Image Manager do Sketchware).
class ImagesPage extends StatefulWidget {
  const ImagesPage({super.key, required this.project});
  final AppProject project;

  @override
  State<ImagesPage> createState() => _ImagesPageState();
}

class _ImagesPageState extends State<ImagesPage> {
  AppProject get p => widget.project;

  Future<void> _delete(String n) async {
    final used = [
      for (final s in p.screens)
        for (final c in s.all)
          if (c.type == CompType.image && c.text == n) '${s.name}/${c.id}',
    ];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remover "$n"?'),
        content: Text(used.isEmpty ? 'A imagem sai do projeto.' : 'Ela está em uso: ${used.join(', ')}. Esses lugares ficam sem imagem.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remover')),
        ],
      ),
    );
    if (ok != true) return;
    p.images.remove(n);
    for (final s in p.screens) {
      for (final c in s.all) {
        if (c.type == CompType.image && c.text == n) c.text = '';
      }
    }
    await Storage.instance.changed(p);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final names = p.images.keys.toList()..sort();
    return Scaffold(
      appBar: AppBar(title: const Text('Imagens do projeto'), actions: [SaveAction(project: p)]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await addProjectImage(context, p);
          if (mounted) setState(() {});
        },
        icon: const Icon(Icons.add_photo_alternate_outlined),
        label: const Text('Adicionar foto'),
      ),
      body: names.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Adicione fotos e ícones para usar no ImageView e no bloco "mostrar imagem".', textAlign: TextAlign.center),
              ),
            )
          : ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
              for (final n in names)
                Card(
                  child: ListTile(
                    leading: ClipRRect(borderRadius: BorderRadius.circular(6), child: projectImage(p, n, size: 48)),
                    title: Text(n),
                    subtitle: Text('${(p.images[n]!.length * 3 / 4 / 1024).round()} KB · R.drawable.$n'),
                    trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _delete(n)),
                  ),
                ),
            ]),
    );
  }
}
