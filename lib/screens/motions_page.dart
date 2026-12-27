import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as pth;

import '../models/app_project.dart';
import '../models/motion.dart';
import '../services/apk_builder.dart';
import '../services/motion_folder.dart';
import '../services/motion_java.dart';
import '../services/storage.dart';
import '../widgets/motion_view.dart';
import '../widgets/prop_dialogs.dart';
import '../widgets/save_action.dart';
import 'motion_studio_page.dart';

/// Escolhe um modelo e abre o estúdio. Devolve o nome da animação criada.
Future<String?> createMotion(BuildContext context, AppProject p) async {
  final all = {for (final e in Motion.templates.entries) e.key: e.value(p.name, p.color)};
  final t = await showDialog<String>(
    context: context,
    builder: (ctx) => PropDialog(
      title: 'Nova animação',
      icon: Icons.animation,
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar'))],
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final e in all.entries)
            InkWell(
              key: ValueKey('modelo_${e.key}'),
              onTap: () => Navigator.pop(ctx, e.key),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  MotionThumb(project: p, motion: e.value, width: 120, height: 60),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(e.key),
                      Text(Motion.templateHelp[e.key] ?? '', style: TextStyle(fontSize: 11, color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
                    ]),
                  ),
                ]),
              ),
            ),
        ]),
      ),
    ),
  );
  if (t == null || !context.mounted) return null;
  return Navigator.push<String>(context, MaterialPageRoute(builder: (_) => MotionStudioPage(project: p, motion: all[t], newName: t == 'Em branco' ? 'animacao' : t)));
}

/// Miniatura parada de uma animação.
class MotionThumb extends StatelessWidget {
  const MotionThumb({super.key, required this.project, required this.motion, this.width = 40, this.height = 40});
  final AppProject project;
  final Motion motion;
  final double width, height;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: project.darkTheme ? const Color(0xFF121212) : Colors.white,
          border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(6),
        ),
        child: MotionView(motion: motion, project: project),
      );
}

/// Animações do projeto: criar, editar, pôr na tela e guardar na pasta em .swb.
class MotionsPage extends StatefulWidget {
  const MotionsPage({super.key, required this.project, this.screen, this.dir = MotionFolder.path});
  final AppProject project;

  /// Tela aberta no editor, para "Pôr na tela".
  final AppScreen? screen;
  final String dir;

  @override
  State<MotionsPage> createState() => _MotionsPageState();
}

class _MotionsPageState extends State<MotionsPage> {
  AppProject get p => widget.project;

  void _say(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t)));

  Future<void> _changed() async {
    await Storage.instance.changed(p);
    if (mounted) setState(() {});
  }

  Future<void> _new() async {
    final n = await createMotion(context, p);
    if (!mounted) return;
    setState(() {});
    // o passo seguinte de quem acabou de criar
    if (n != null) await _place(n);
  }

  Future<void> _edit(String n) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => MotionStudioPage(project: p, name: n)));
    if (mounted) setState(() {});
  }

  Iterable<AppComponent> _users(String n) => [for (final s in p.screens) ...s.all.where((c) => c.bgImage == n)];

  Future<void> _place(String n) async {
    var s = widget.screen;
    if (s == null || p.isCustomView(s)) {
      final v = p.screens.length == 1 ? p.screens.first.name : await pickChoice(context, 'Pôr em qual tela?', {for (final s in p.screens) s.name: s.name}, '');
      if (v == null || !mounted) return;
      s = p.screen(v);
    }
    if (s == null) return;
    final pieces = [for (final c in s.all) if (!c.isIncluded && c.type != CompType.space && c.type != CompType.divider) c];
    final how = await pickChoice(
      context,
      'Pôr "$n" na tela',
      {
        'topo': 'No topo da tela',
        'fundo': 'Atrás de tudo que está na tela',
        if (pieces.isNotEmpty) 'peca': 'Como fundo de uma peça',
      },
      '',
      icon: Icons.add_to_home_screen,
    );
    if (how == null || !mounted) return;
    switch (how) {
      case 'topo':
        s.components.insert(0, MotionFolder.component(p, s, n));
      case 'fundo':
        MotionFolder.behind(p, s, n);
      case 'peca':
        final id = await pickChoice(context, 'Em qual peça?', {for (final c in pieces) c.id: '${c.id} (${c.type.label})'}, '');
        final c = id == null ? null : s.find(id);
        if (c == null) return;
        MotionFolder.setBackground(p, c, n);
    }
    await _changed();
    if (mounted) _say('Pronto, está na tela ${s.name}. Volte ao editor para ver.');
  }

  Future<bool> _access() async {
    // em teste ou no computador a pasta é outra e não tem permissão para pedir
    if (widget.dir != MotionFolder.path || await ApkBuilder.instance.storageStatus()) return true;
    await ApkBuilder.instance.requestStorage();
    if (mounted) _say('Permita o acesso aos arquivos e toque de novo.');
    return false;
  }

  Future<void> _export(String n) async {
    if (!await _access()) return;
    try {
      final f = File(pth.join(widget.dir, '$n.swb'));
      if (await f.exists() && mounted) {
        final v = await pickChoice(context, '"$n.swb" já está na pasta', const {'sim': 'Trocar pelo novo'}, '');
        if (v == null) return;
      }
      await MotionFolder.save(p, n, dir: widget.dir);
      _say('Guardada em ${widget.dir.replaceFirst('/storage/emulated/0/', '')}/$n.swb');
    } catch (e) {
      if (mounted) _say('Não consegui guardar: $e');
    }
  }

  Future<void> _bring() async {
    if (!await _access()) return;
    final files = await MotionFolder.list(dir: widget.dir);
    if (!mounted) return;
    if (files.isEmpty) return _say('A pasta ${widget.dir.replaceFirst('/storage/emulated/0/', '')} ainda está vazia.');
    final f = await pickChoice(context, 'Trazer da pasta', {for (final f in files) f.path: pth.basenameWithoutExtension(f.path)}, '', icon: Icons.folder_outlined);
    if (f == null) return;
    try {
      final got = await MotionFolder.load(p, File(f));
      await _changed();
      if (mounted) _say(got.isEmpty ? 'Esse .swb não tem animação feita no Criador.' : 'Pronto: ${got.join(', ')}');
    } catch (e) {
      if (mounted) _say('Não consegui ler: $e');
    }
  }

  Future<void> _menu(String n, String v) async {
    switch (v) {
      case 'editar':
        await _edit(n);
      case 'por':
        await _place(n);
      case 'guardar':
        await _export(n);
      case 'duplicar':
        p.addMotion(n, Motion.fromJson(p.motions[n]!.toJson()));
        await _changed();
      case 'nome':
        await pickText(context, 'Nome da animação', n, (v) {
          final t = v.trim();
          if (t == n) return null;
          if (!Motion.validName.hasMatch(t)) return 'Use letras minúsculas, números e _';
          if (MotionJava.taken(p.motions.keys.where((k) => k != n), t) || p.images.containsKey(t) || p.resFiles.containsKey('drawable/$t.xml')) return 'Esse nome já existe';
          for (final c in _users(n).toList()) {
            c.bgImage = t;
          }
          p.motions = {for (final e in p.motions.entries) e.key == n ? t : e.key: e.value};
          return null;
        });
        await _changed();
      case 'excluir':
        final used = _users(n).length;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('Excluir "$n"?'),
            content: used == 0 ? null : Text('$used peça(s) do app ficam sem essa animação.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Excluir')),
            ],
          ),
        );
        if (ok != true) return;
        for (final c in _users(n).toList()) {
          c.bgImage = '';
        }
        p.motions.remove(n);
        await _changed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Animações'), actions: [
        IconButton(key: const ValueKey('animBring'), tooltip: 'Trazer da pasta', onPressed: _bring, icon: const Icon(Icons.folder_open_outlined)),
        SaveAction(project: p),
      ]),
      floatingActionButton: FloatingActionButton.extended(key: const ValueKey('animNew'), onPressed: _new, icon: const Icon(Icons.add), label: const Text('Nova')),
      body: p.motions.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(28),
                child: Text('Nenhuma animação ainda.\n\n1. Toque em Nova e escolha um modelo\n2. Troque o texto, a cor e o movimento\n3. Salve e escolha onde pôr na tela', textAlign: TextAlign.center),
              ),
            )
          : ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
              for (final e in p.motions.entries)
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: ValueKey('anim_item_${e.key}'),
                    onTap: () => _edit(e.key),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Container(
                        height: 120,
                        color: p.darkTheme ? const Color(0xFF121212) : Colors.white,
                        child: MotionView(key: ValueKey('view_${e.key}_${e.value.hashCode}'), motion: e.value, project: p),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(e.key, style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text(
                                '${(e.value.duration / 1000).toStringAsFixed(1)} s · ${_users(e.key).isEmpty ? 'fora das telas' : 'em ${_users(e.key).length} peça(s)'}',
                                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                              ),
                            ]),
                          ),
                          TextButton(onPressed: () => _place(e.key), child: const Text('Pôr na tela')),
                          IconButton(tooltip: 'Guardar na pasta (.swb)', onPressed: () => _export(e.key), icon: const Icon(Icons.drive_file_move_outlined)),
                          PopupMenuButton<String>(
                            onSelected: (v) => _menu(e.key, v),
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'editar', child: Text('Editar')),
                              PopupMenuItem(value: 'por', child: Text('Pôr na tela')),
                              PopupMenuItem(value: 'guardar', child: Text('Guardar na pasta')),
                              PopupMenuItem(value: 'nome', child: Text('Mudar o nome')),
                              PopupMenuItem(value: 'duplicar', child: Text('Duplicar')),
                              PopupMenuItem(value: 'excluir', child: Text('Excluir')),
                            ],
                          ),
                        ]),
                      ),
                    ]),
                  ),
                ),
            ]),
    );
  }
}
