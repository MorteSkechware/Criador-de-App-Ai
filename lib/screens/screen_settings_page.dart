import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../widgets/phone_preview.dart';

/// "Edit main" / "Create new view" do Sketchware Pro: mini prévia da tela, barra de status, Toolbar,
/// menu lateral (Drawer), FAB, nome, orientação e teclado. Devolve a tela (nova ou editada) ao salvar.
class ScreenSettingsPage extends StatefulWidget {
  const ScreenSettingsPage({super.key, required this.project, this.screen});

  final AppProject project;

  /// null = criar uma tela nova.
  final AppScreen? screen;

  @override
  State<ScreenSettingsPage> createState() => _ScreenSettingsPageState();
}

class _ScreenSettingsPageState extends State<ScreenSettingsPage> {
  late final AppScreen draft;
  late bool drawer;
  late final TextEditingController name, title;
  String? error;

  AppProject get p => widget.project;
  bool get isNew => widget.screen == null;

  @override
  void initState() {
    super.initState();
    final s = widget.screen;
    draft = AppScreen(
      name: s?.name ?? '',
      title: s?.title ?? '',
      components: s?.components ?? [],
      fab: s?.fab ?? false,
      toolbar: s?.toolbar ?? true,
      statusBar: s?.statusBar ?? true,
      // como no Pro, tela nova começa em retrato
      orientation: s?.orientation ?? 0,
      keyboard: s?.keyboard ?? 0,
    );
    drawer = (s?.drawer ?? '').isNotEmpty;
    name = TextEditingController(text: s?.name ?? '');
    title = TextEditingController(text: s?.title ?? '');
  }

  @override
  void dispose() {
    name.dispose();
    title.dispose();
    super.dispose();
  }

  void _save() {
    var n = name.text.trim().toLowerCase();
    if (isNew) {
      if (!RegExp(r'^[a-z][a-z0-9_]{0,40}$').hasMatch(n)) {
        setState(() => error = 'Use letras minúsculas, números e _ (ex.: detalhes).');
        return;
      }
      if (p.screen(n) != null || p.customView(n) != null || n == 'main') {
        setState(() => error = 'Já existe uma tela com esse nome.');
        return;
      }
    } else {
      n = widget.screen!.name;
    }
    final s = widget.screen ?? AppScreen(name: n);
    s
      ..title = title.text.trim().isEmpty && isNew ? n : title.text.trim()
      ..fab = draft.fab
      ..toolbar = draft.toolbar
      ..statusBar = draft.statusBar
      ..orientation = draft.orientation
      ..keyboard = draft.keyboard;
    if (drawer && s.drawer.isEmpty) {
      final cv = 'drawer_$n';
      if (p.customView(cv) == null) p.customViews.add(AppScreen(name: cv));
      s.drawer = cv;
    } else if (!drawer) {
      s.drawer = '';
    }
    if (isNew) p.screens.add(s);
    p.link();
    Navigator.pop(context, s);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget check(String label, IconData icon, Color color, bool v, ValueChanged<bool> on, Key key) => InkWell(
      onTap: () => setState(() => on(!v)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: const TextStyle(fontSize: 16))),
            Checkbox(key: key, value: v, onChanged: (x) => setState(() => on(x ?? false))),
          ],
        ),
      ),
    );
    Widget label(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
      child: Text(t, style: const TextStyle(fontSize: 15)),
    );
    // a prévia mostra a barra de status, a Toolbar e o FAB conforme as caixas
    final preview = AppScreen(
      name: draft.name.isEmpty ? 'nova' : draft.name,
      title: title.text.trim().isEmpty ? (name.text.trim().isEmpty ? p.name : name.text.trim()) : title.text.trim(),
      components: draft.components,
      fab: draft.fab,
      toolbar: draft.toolbar,
      statusBar: draft.statusBar,
    );
    return Scaffold(
      appBar: AppBar(title: Text(isNew ? 'Nova tela' : 'Editar ${widget.screen!.name}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 112,
                child: IgnorePointer(child: PhonePreview(key: const ValueKey('screenSettingsPreview'), project: p, screen: preview)),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  children: [
                    check('StatusBar', Icons.signal_cellular_alt, Colors.green, draft.statusBar, (v) => draft.statusBar = v,
                        const ValueKey('optStatusBar')),
                    check('Toolbar', Icons.web_asset, const Color(0xFF64B5F6), draft.toolbar, (v) => draft.toolbar = v,
                        const ValueKey('optToolbar')),
                    check('Drawer', Icons.view_sidebar_outlined, const Color(0xFF3949AB), drawer, (v) => drawer = v,
                        const ValueKey('optDrawer')),
                    check('FAB', Icons.add_circle, const Color(0xFFE91E63), draft.fab, (v) => draft.fab = v, const ValueKey('optFab')),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          TextField(
            key: const ValueKey('screenName'),
            controller: name,
            enabled: isNew,
            onChanged: (_) => setState(() => error = null),
            decoration: InputDecoration(
              labelText: 'Nome',
              helperText: isNew ? 'Vira ${name.text.trim().isEmpty ? 'nome' : name.text.trim()}.xml' : '${widget.screen!.activity}.java',
              errorText: error,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('screenTitle'),
            controller: title,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Título (aparece na Toolbar)', border: OutlineInputBorder()),
          ),
          label('Orientação da tela'),
          SegmentedButton<int>(
            key: const ValueKey('optOrientation'),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 0, label: Text('Retrato')),
              ButtonSegment(value: 1, label: Text('Paisagem')),
              ButtonSegment(value: 2, label: Text('As duas')),
            ],
            selected: {draft.orientation},
            onSelectionChanged: (v) => setState(() => draft.orientation = v.first),
          ),
          label('Teclado'),
          SegmentedButton<int>(
            key: const ValueKey('optKeyboard'),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 0, label: Text('Padrão')),
              ButtonSegment(value: 1, label: Text('Visível')),
              ButtonSegment(value: 2, label: Text('Escondido')),
            ],
            selected: {draft.keyboard},
            onSelectionChanged: (v) => setState(() => draft.keyboard = v.first),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.tonal(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancelar'),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('screenSettingsSave'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), backgroundColor: cs.primary),
                  onPressed: _save,
                  child: Text(isNew ? 'Criar' : 'Salvar'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
