import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../services/app_ideas.dart';

/// O que a tela nova tem, como no "Add view" do Sketchware Pro (AddViewActivity): barra de status
/// (desligada = tela cheia), Toolbar, Drawer (menu lateral) e FAB (botão flutuante).
typedef ScreenFeatures = ({bool statusBar, bool toolbar, bool drawer, bool fab});

/// Liga na tela [s] o que foi escolhido; o Drawer ganha a Custom View `drawer_<tela>` (como o _drawer_ do Pro).
void applyScreenFeatures(AppProject p, AppScreen s, ScreenFeatures f) {
  s
    ..statusBar = f.statusBar
    ..toolbar = f.toolbar
    ..fab = f.fab;
  if (f.drawer) {
    final cv = 'drawer_${s.name}';
    if (p.customView(cv) == null) p.customViews.add(AppScreen(name: cv));
    s.drawer = cv;
  }
}

/// Modelos da Custom View no Pro (PresetSettingActivity): "Basic List Item" e "Basic Drawer" são
/// 7 TextViews com 8 de espaço em volta.
enum CustomPreset {
  none('Em branco'),
  listItem('Item de lista básico'),
  drawer('Drawer básico');

  const CustomPreset(this.label);
  final String label;

  List<AppComponent> build() => this == none ? [] : AppIdeas.sampleTexts();
}

/// Nome da tela nova a partir do título, com o final que diz o tipo dela no Sketchware Pro
/// ("Início" + Fragment = inicio_fragment) e sem repetir nome.
String newScreenName(AppProject p, String title, ScreenType type) {
  final base = AppProject.slug(title);
  var n = '$base${type.suffix}', i = 2;
  while (p.screen(n) != null || p.customView(n) != null || n == 'main') {
    n = '$base$i${type.suffix}';
    i++;
  }
  return n;
}

/// Escolha do tipo da tela: Activity, Fragment, DialogFragment ou BottomSheet, como no Sketchware Pro.
class ScreenTypePicker extends StatelessWidget {
  const ScreenTypePicker({super.key, required this.value, required this.onChanged});
  final ScreenType value;
  final ValueChanged<ScreenType> onChanged;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final t in ScreenType.values)
            ChoiceChip(
              key: ValueKey('screenType:${t.name}'),
              label: Text(t.label),
              selected: t == value,
              onSelected: (_) => onChanged(t),
            ),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(value.hint, style: const TextStyle(fontSize: 12)),
        ),
      ]);
}

/// Caixa "Nova tela": título, o que a tela tem (StatusBar, Toolbar, Drawer, FAB, como no Sketchware Pro)
/// e modelo (Em branco, Painel, Lista, Detalhe com ação, Perfil e planos). Devolve null se cancelar.
Future<({String title, ScreenKind kind, ScreenType type, ScreenFeatures features, CustomPreset preset})?> askNewScreen(BuildContext context, {bool custom = false}) {
  final c = TextEditingController();
  var kind = ScreenKind.blank;
  var type = ScreenType.activity;
  var preset = CustomPreset.none;
  var statusBar = true, toolbar = true, drawer = false, fab = false;
  return showDialog<({String title, ScreenKind kind, ScreenType type, ScreenFeatures features, CustomPreset preset})>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(custom ? 'Nova Custom View' : 'Nova tela'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              key: const ValueKey('newScreenTitle'),
              controller: c,
              autofocus: true,
              decoration: InputDecoration(labelText: custom ? 'Nome (ex.: item_contato)' : 'Título (ex.: Detalhes)'),
            ),
            if (custom) ...[
              const SizedBox(height: 8),
              const Text(
                'Custom View é um layout seu para usar como item de lista (ListView, GridView, Spinner, RecyclerView) '
                'ou como Drawer de uma tela.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              const Text('Modelo', style: TextStyle(fontWeight: FontWeight.w600)),
              RadioGroup<CustomPreset>(
                groupValue: preset,
                onChanged: (v) => set(() => preset = v ?? CustomPreset.none),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final k in CustomPreset.values)
                    RadioListTile<CustomPreset>(
                      key: ValueKey('newCustomPreset:${k.name}'),
                      value: k,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(k.label),
                    ),
                ]),
              ),
            ],
            if (!custom) ...[
              const SizedBox(height: 12),
              const Text('Tipo', style: TextStyle(fontWeight: FontWeight.w600)),
              ScreenTypePicker(
                value: type,
                onChanged: (t) => set(() {
                  type = t;
                  // Fragment não tem barra própria: usa a da tela onde aparece
                  if (t != ScreenType.activity) {
                    drawer = false;
                    if (kind == ScreenKind.empty) kind = ScreenKind.blank;
                  }
                }),
              ),
              const SizedBox(height: 12),
              const Text('A tela tem', style: TextStyle(fontWeight: FontWeight.w600)),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final (key, label, icon, on, toggle) in [
                  ('statusBar', 'StatusBar', Icons.signal_cellular_alt, statusBar, () => statusBar = !statusBar),
                  ('toolbar', 'Toolbar', Icons.web_asset, toolbar, () {
                    toolbar = !toolbar;
                    // como no Pro: sem Toolbar não tem Drawer
                    if (!toolbar) drawer = false;
                  }),
                  ('drawer', 'Drawer', Icons.menu_open, drawer, () {
                    drawer = !drawer;
                    if (drawer) toolbar = true;
                  }),
                  ('fab', 'FAB', Icons.add_circle_outline, fab, () => fab = !fab),
                ])
                  if (type == ScreenType.activity || key == 'fab')
                  FilterChip(
                    key: ValueKey('newScreenFeature:$key'),
                    avatar: Icon(icon, size: 18),
                    label: Text(label),
                    selected: on,
                    onSelected: (_) => set(toggle),
                  ),
              ]),
              if (drawer)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text('O Drawer ganha uma Custom View própria (drawer_<tela>) e os blocos de abrir/fechar.',
                      style: TextStyle(fontSize: 12)),
                ),
              const SizedBox(height: 12),
              const Text('Modelo', style: TextStyle(fontWeight: FontWeight.w600)),
              RadioGroup<ScreenKind>(
                groupValue: kind,
                onChanged: (v) => set(() {
                  kind = v ?? ScreenKind.blank;
                  // modelos de Activity do Pro: Empty é tela cheia; Basic e Text têm as duas barras
                  if (const {ScreenKind.blank, ScreenKind.empty, ScreenKind.text}.contains(kind)) {
                    statusBar = toolbar = kind != ScreenKind.empty;
                    if (!toolbar) drawer = false;
                  }
                }),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final k in ScreenKind.values)
                    if (type == ScreenType.activity || k != ScreenKind.empty)
                    RadioListTile<ScreenKind>(
                      key: ValueKey('newScreenKind:${k.name}'),
                      value: k,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(k == ScreenKind.blank && type != ScreenType.activity ? 'Em branco' : k.label),
                      subtitle: k == ScreenKind.blank && type != ScreenType.activity ? null : Text(type == ScreenType.activity ? k.help : k.help.replaceFirst('Com Toolbar e ', ''), style: const TextStyle(fontSize: 12)),
                    ),
                ]),
              ),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, (
              title: c.text.trim(),
              kind: kind,
              type: custom ? ScreenType.activity : type,
              features: (statusBar: statusBar, toolbar: toolbar, drawer: drawer, fab: fab),
              preset: preset,
            )),
            child: const Text('Criar'),
          ),
        ],
      ),
    ),
  );
}
