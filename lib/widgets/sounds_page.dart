import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../models/blocks.dart';
import '../services/storage.dart';
import 'images_page.dart' show imageNameFrom;
import 'save_action.dart';

/// Tamanho máximo de um som (fica dentro do projeto e do APK).
const maxSoundBytes = 8 * 1024 * 1024;

/// Blocos que usam o som [name] (MediaPlayer / SoundPool).
List<String> soundUses(AppProject p, String name) {
  final out = <String>[];
  void walk(String where, List<AppAction> l) {
    for (final a in l) {
      final b = a.block;
      if (b == null) continue;
      void blk(Block x) {
        final d = x.def;
        if (d != null) {
          final t = d.params;
          for (var i = 0; i < x.params.length && i < t.length; i++) {
            if (t[i] == 'm.sound' && x.params[i] == name) out.add(where);
          }
        }
        for (final v in x.params) {
          if (v is Block) blk(v);
        }
        walk(where, x.sub1);
        walk(where, x.sub2);
      }

      blk(b);
    }
  }

  for (final s in p.screens) {
    walk(s.name, s.onOpen);
    walk(s.name, s.onFab);
    for (final l in [for (final c in s.all) ...c.events.values, for (final v in s.vars) ...v.events.values]) {
      walk(s.name, l);
    }
    for (final f in s.funcs) {
      walk(s.name, f.actions);
    }
  }
  return out.toSet().toList();
}

/// Escolhe um som do aparelho e guarda no projeto. Retorna o nome ou null.
Future<String?> addProjectSound(BuildContext context, AppProject p) async {
  final r = await FilePicker.platform.pickFiles(type: FileType.audio, withData: true);
  final f = r?.files.single;
  final Uint8List? bytes = f?.bytes;
  if (f == null || bytes == null) return null;
  if (bytes.length > maxSoundBytes) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Som grande demais (máx. 8 MB). Use um arquivo menor.')));
    }
    return null;
  }
  final name = imageNameFrom(f.name, {...p.sounds.keys, ...p.images.keys}).replaceFirst(RegExp(r'^img_'), 'som_');
  p.sounds[name] = base64Encode(bytes);
  await Storage.instance.changed(p);
  return name;
}

class SoundsPage extends StatefulWidget {
  const SoundsPage({super.key, required this.project});
  final AppProject project;

  @override
  State<SoundsPage> createState() => _SoundsPageState();
}

class _SoundsPageState extends State<SoundsPage> {
  AppProject get p => widget.project;

  Future<void> _delete(String n) async {
    final used = soundUses(p, n);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remover "$n"?'),
        content: Text(used.isEmpty ? 'O som sai do projeto.' : 'Ele é usado em blocos das telas: ${used.join(', ')}. Esses blocos vão ficar com aviso.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remover')),
        ],
      ),
    );
    if (ok != true) return;
    p.sounds.remove(n);
    await Storage.instance.changed(p);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final names = p.sounds.keys.toList()..sort();
    return Scaffold(
      appBar: AppBar(title: const Text('Sons do projeto'), actions: [SaveAction(project: p)]),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('addSound'),
        onPressed: () async {
          await addProjectSound(context, p);
          if (mounted) setState(() {});
        },
        icon: const Icon(Icons.library_music_outlined),
        label: const Text('Adicionar som'),
      ),
      body: names.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Adicione músicas e efeitos (MP3, OGG, WAV). Depois crie um MediaPlayer ou SoundPool na aba Componentes '
                  'e use os blocos "carregar som".',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
              for (final n in names)
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.music_note)),
                    title: Text(n),
                    subtitle: Text('${(p.sounds[n]!.length * 3 / 4 / 1024).round()} KB · R.raw.$n'),
                    trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _delete(n)),
                  ),
                ),
            ]),
    );
  }
}
