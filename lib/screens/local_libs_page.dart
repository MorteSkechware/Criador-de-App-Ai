import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../services/apk_builder.dart';
import '../services/local_libs.dart';
import '../services/storage.dart';

/// Gerenciador de bibliotecas locais, como o "Local library manager" do Sketchware Pro: lista as bibliotecas do
/// aparelho com um botão para ligar no projeto, baixar do Maven, importar .jar/.aar/.zip e copiar as do Sketchware Pro.
class LocalLibsPage extends StatefulWidget {
  const LocalLibsPage({super.key, required this.project});
  final AppProject project;

  @override
  State<LocalLibsPage> createState() => _LocalLibsPageState();
}

class _LocalLibsPageState extends State<LocalLibsPage> {
  List<LocalLib>? _libs;
  bool _busy = false;

  AppProject get p => widget.project;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await LocalLibs.list();
    if (mounted) setState(() => _libs = l);
  }

  Future<void> _save() => Storage.instance.changed(p);

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _run(Future<String?> Function() job) async {
    setState(() => _busy = true);
    try {
      final m = await job();
      if (m != null && mounted) _msg(m);
    } catch (e) {
      if (mounted) _msg('$e'.replaceFirst(RegExp(r'^(Exception|FormatException): '), ''));
    } finally {
      await _load();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle(LocalLib l, bool on) async {
    setState(() {
      p.localLibs.remove(l.name);
      if (on) p.localLibs.add(l.name);
    });
    await _save();
  }

  Future<void> _download() async {
    final ctrl = TextEditingController();
    final coord = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Baixar biblioteca'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('libCoordinate'),
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Dependência', hintText: 'com.airbnb.android:lottie:6.4.0'),
            ),
            const SizedBox(height: 8),
            const Text(
              'Procura no Maven Central, Google Maven e JitPack. Vem só a biblioteca pedida: se ela precisar de outras, '
              'baixe cada uma também.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Baixar')),
        ],
      ),
    );
    if (coord == null || coord.trim().isEmpty) return;
    await _run(() async {
      final (lib, warn) = await LocalLibs.download(coord);
      return warn ?? '${lib.name} baixada. Ligue a chave para usar neste projeto.';
    });
  }

  Future<void> _importFile() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final f = r?.files.single;
    if (f == null) return;
    final bytes = f.bytes ?? (f.path == null ? null : await File(f.path!).readAsBytes());
    if (bytes == null) return;
    await _run(() async {
      final (lib, warn) = await LocalLibs.importBytes(f.name, bytes);
      return warn ?? '${lib.name} importada.';
    });
  }

  Future<void> _importPro() async {
    await _run(() async {
      if (!await ApkBuilder.instance.storageStatus()) {
        await ApkBuilder.instance.requestStorage();
        return 'Libere o acesso aos arquivos e toque de novo.';
      }
      final n = await LocalLibs.importFromPro();
      return n == 0 ? 'Nenhuma biblioteca nova em .sketchware/libs/local_libs.' : '$n biblioteca(s) copiada(s) do Sketchware Pro.';
    });
  }

  Future<void> _delete(LocalLib l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Apagar ${l.name}?'),
        content: const Text('A biblioteca sai do aparelho e de todos os projetos que a usam.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apagar')),
        ],
      ),
    );
    if (ok != true) return;
    p.localLibs.remove(l.name);
    await _save();
    await _run(() async {
      await LocalLibs.delete(l.name);
      return null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final libs = _libs;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bibliotecas locais'),
        actions: [
          PopupMenuButton<String>(
            key: const ValueKey('libsMenu'),
            onSelected: (v) => v == 'file' ? _importFile() : _importPro(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'file', child: Text('Importar .jar, .aar ou .zip')),
              PopupMenuItem(value: 'pro', child: Text('Copiar do Sketchware Pro')),
            ],
          ),
        ],
        bottom: _busy ? const PreferredSize(preferredSize: Size.fromHeight(4), child: LinearProgressIndicator()) : null,
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('downloadLib'),
        onPressed: _busy ? null : _download,
        icon: const Icon(Icons.download),
        label: const Text('Baixar'),
      ),
      body: libs == null
          ? const Center(child: CircularProgressIndicator())
          : libs.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      'Nenhuma biblioteca ainda.\nToque em Baixar ou importe um .jar/.aar pelo menu ⋮.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                  children: [
                    for (final l in libs)
                      Card(
                        key: ValueKey('lib:${l.name}'),
                        child: ListTile(
                          leading: Icon(Icons.extension_outlined, color: cs.primary),
                          title: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                            [
                              if (l.package.isNotEmpty) l.package,
                              if (!l.hasDex) 'sem classes.dex (toque para gerar)',
                              if (l.hasRes) 'com recursos',
                            ].join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: l.hasDex ? null : () => _run(() => LocalLibs.dex(l)),
                          onLongPress: () => _delete(l),
                          trailing: Switch(
                            key: ValueKey('libOn:${l.name}'),
                            value: p.localLibs.contains(l.name),
                            onChanged: l.hasDex ? (v) => _toggle(l, v) : null,
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        'Ligue a chave para a biblioteca entrar no APK deste projeto. Toque e segure para apagar.',
                        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
    );
  }
}
