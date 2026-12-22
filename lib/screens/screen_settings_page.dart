import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../widgets/new_screen_dialog.dart' show ScreenTypePicker;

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

  /// Aviso do Pro ("Important note"): aparece quando liga Drawer ou FAB e fica até sair.
  bool tip = false;
  late final TextEditingController name, title;
  String? error;

  /// Activity, Fragment, DialogFragment ou BottomSheet. Só dá para escolher ao criar, como no Pro.
  late ScreenType type = widget.screen?.type ?? ScreenType.activity;

  /// Fragment não tem barra, orientação nem teclado próprios: usa os da tela onde aparece.
  bool get full => type == ScreenType.activity;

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
    tip = drawer || draft.fab;
    name = TextEditingController(text: s?.name ?? '');
    title = TextEditingController(text: s?.title ?? '');
  }

  @override
  void dispose() {
    name.dispose();
    title.dispose();
    super.dispose();
  }

  void setDrawer(bool v) => drawer = v;

  void _save() {
    var n = name.text.trim().toLowerCase();
    if (isNew) {
      if (!RegExp(r'^[a-z][a-z0-9_]{0,40}$').hasMatch(n)) {
        setState(() => error = 'Use letras minúsculas, números e _ (ex.: detalhes).');
        return;
      }
      n = '${type.shortName(n)}${type.suffix}';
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
    if (!full) drawer = false;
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
    // como no Pro (AddViewActivity): Drawer liga a Toolbar; tirar a Toolbar desliga o Drawer
    void set(ValueChanged<bool> on, bool v) {
      on(v);
      if (on == setDrawer && v) draft.toolbar = true;
      if (!draft.toolbar) drawer = false;
      if (drawer || draft.fab) tip = true;
    }

    Widget check(String label, IconData icon, Color color, bool v, ValueChanged<bool> on, Key key) => InkWell(
      onTap: () => setState(() => set(on, !v)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: const TextStyle(fontSize: 16))),
            Checkbox(key: key, value: v, onChanged: (x) => setState(() => set(on, x ?? false))),
          ],
        ),
      ),
    );
    Widget label(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
      child: Text(t, style: const TextStyle(fontSize: 15)),
    );
    return Scaffold(
      appBar: AppBar(title: Text(isNew ? 'Nova tela' : 'Editar ${type.shortName(widget.screen!.name)}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: [
          if (isNew) ...[
            ScreenTypePicker(value: type, onChanged: (t) => setState(() => type = t)),
            const SizedBox(height: 16),
          ] else if (!full)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text('${type.label}: ${type.hint}', key: const ValueKey('screenTypeInfo')),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ScreenFeaturePreview(
                key: const ValueKey('screenSettingsPreview'),
                statusBar: full && draft.statusBar,
                toolbar: full && draft.toolbar,
                drawer: full && drawer,
                fab: draft.fab,
                keyboard: full && draft.keyboard != 2,
                color: p.color == 0 ? null : Color(p.color),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  children: [
                    if (full) ...[
                    check('StatusBar', Icons.signal_cellular_alt, Colors.green, draft.statusBar, (v) => draft.statusBar = v,
                        const ValueKey('optStatusBar')),
                    check('Toolbar', Icons.web_asset, const Color(0xFF64B5F6), draft.toolbar, (v) => draft.toolbar = v,
                        const ValueKey('optToolbar')),
                    check('Drawer', Icons.view_sidebar_outlined, const Color(0xFF3949AB), drawer, setDrawer,
                        const ValueKey('optDrawer')),
                    ],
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
              helperText: isNew ? 'Vira ${name.text.trim().isEmpty ? 'nome' : type.shortName(name.text.trim())}${type.suffix}.xml' : '${widget.screen!.activity}.java',
              errorText: error,
              border: const OutlineInputBorder(),
            ),
          ),
          if (full) const SizedBox(height: 12),
          if (full) TextField(
            key: const ValueKey('screenTitle'),
            controller: title,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Título (aparece na Toolbar)', border: OutlineInputBorder()),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            child: !tip
                ? const SizedBox(width: double.infinity)
                : Container(
                    key: const ValueKey('screenSettingsTip'),
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(12)),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline, size: 20, color: cs.primary),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text.rich(TextSpan(children: [
                            TextSpan(text: 'Aviso importante\n', style: TextStyle(fontWeight: FontWeight.w600)),
                            TextSpan(
                              text: 'Com o Drawer ou o FAB a compilação pode demorar mais em alguns aparelhos.',
                              style: TextStyle(fontSize: 12),
                            ),
                          ])),
                        ),
                      ],
                    ),
                  ),
          ),
          if (full) ...[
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

/// Mini celular do "Edit main" do Pro: barra de status, Toolbar, Drawer (verde, entra pela esquerda),
/// FAB (entra pela direita) e teclado (sobe por baixo quando o teclado não é "Escondido"), tudo animado.
class ScreenFeaturePreview extends StatelessWidget {
  const ScreenFeaturePreview({
    super.key,
    required this.statusBar,
    required this.toolbar,
    required this.drawer,
    required this.fab,
    required this.keyboard,
    this.color,
  });

  final bool statusBar, toolbar, drawer, fab, keyboard;
  final Color? color;

  static const w = 106.0, h = 180.0, sb = 9.0, tb = 22.0;
  static const _d = Duration(milliseconds: 250);

  @override
  Widget build(BuildContext context) {
    final bar = color ?? const Color(0xFF0084C2);
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: const Color(0xFF1B1F24),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF2C323A)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Toolbar: fica embaixo da barra de status; sem ela sobe até o topo; desligada some para cima
          AnimatedPositioned(
            key: const ValueKey('previewToolbar'),
            duration: _d,
            left: 0,
            right: 0,
            top: toolbar ? (statusBar ? sb : 0) : -(sb + tb),
            height: tb,
            child: Container(
              color: bar,
              padding: const EdgeInsets.only(left: 4),
              alignment: Alignment.centerLeft,
              child: const Icon(Icons.arrow_back, size: 12, color: Colors.white),
            ),
          ),
          AnimatedPositioned(
            key: const ValueKey('previewStatusbar'),
            duration: _d,
            left: 0,
            right: 0,
            top: statusBar ? 0 : -sb,
            height: sb,
            child: Container(
              color: Colors.black,
              padding: const EdgeInsets.only(right: 4),
              alignment: Alignment.centerRight,
              child: Container(width: 8, height: 3, color: Colors.white70),
            ),
          ),
          // teclado
          AnimatedPositioned(
            key: const ValueKey('previewKeyboard'),
            duration: _d,
            left: 0,
            right: 0,
            bottom: keyboard ? 0 : -48,
            height: 48,
            child: Container(
              color: const Color(0xFFE6E8EB),
              padding: const EdgeInsets.all(3),
              child: Column(
                children: [
                  for (var r = 0; r < 4; r++)
                    Expanded(
                      child: Row(
                        children: [
                          for (var c = 0; c < (r == 3 ? 3 : 9); c++)
                            Expanded(
                              flex: r == 3 && c == 1 ? 5 : 1,
                              child: Container(
                                margin: const EdgeInsets.all(0.8),
                                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(1.5)),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          // FAB
          AnimatedPositioned(
            key: const ValueKey('previewFab'),
            duration: _d,
            right: fab ? 6 : -24,
            bottom: keyboard ? 54 : 6,
            width: 16,
            height: 16,
            child: Container(
              decoration: const BoxDecoration(color: Color(0xFFE91E63), shape: BoxShape.circle),
              child: const Icon(Icons.add, size: 11, color: Colors.white),
            ),
          ),
          // Drawer por cima de tudo, como no Pro
          AnimatedPositioned(
            key: const ValueKey('previewDrawer'),
            duration: _d,
            top: 0,
            bottom: 0,
            left: drawer ? 0 : -w * 0.64,
            width: w * 0.64,
            child: Container(
              color: const Color(0xFF6AAF5C),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(6, 12, 0, 10),
                    child: Icon(Icons.account_circle_outlined, size: 14, color: Colors.white),
                  ),
                  Container(height: 1, color: Colors.white70),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
