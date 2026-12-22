import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../services/storage.dart';
import '../services/theme_palette.dart';
import 'color_picker_pro.dart';

/// Paleta do tema Material 3: três cores, contraste alto e cores do papel de parede, com uma amostra do resultado.
class ThemePaletteEditor extends StatefulWidget {
  const ThemePaletteEditor({super.key, required this.project});
  final AppProject project;

  @override
  State<ThemePaletteEditor> createState() => _ThemePaletteEditorState();
}

class _ThemePaletteEditorState extends State<ThemePaletteEditor> {
  AppProject get p => widget.project;

  Future<void> _change(VoidCallback f) async {
    setState(f);
    await Storage.instance.changed(p);
  }

  Future<void> _pick(int now, void Function(int) apply) async {
    final v = await showProColorPicker(context, value: now, project: p);
    if (v != null && mounted) await _change(() => apply(v));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget swatch(String key, String label, int color, bool auto, VoidCallback onTap) => Expanded(
          child: InkWell(
            key: ValueKey(key),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Column(children: [
                Container(
                  height: 44,
                  decoration: BoxDecoration(color: Color(color), borderRadius: BorderRadius.circular(12), border: Border.all(color: cs.outlineVariant)),
                ),
                const SizedBox(height: 4),
                Text(auto ? '$label (automática)' : label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
              ]),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 16),
      SwitchListTile(
        key: const ValueKey('themePalette'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Paleta completa'),
        subtitle: const Text('Três cores, fundos e textos combinando. Desligada, o app usa só a cor principal.'),
        value: p.themePalette,
        onChanged: (v) => _change(() => p.themePalette = v),
      ),
      if (p.themePalette) ...[
        SizedBox(
          height: 40,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final (name, a, b, c) in ThemePalette.presets)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ActionChip(
                  key: ValueKey('palette_$name'),
                  avatar: CircleAvatar(backgroundColor: Color(a)),
                  label: Text(name),
                  onPressed: () => _change(() => p
                    ..color = a
                    ..nightColor = 0
                    ..secondaryColor = b
                    ..tertiaryColor = c),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          swatch('palette1', 'Principal', p.color, false, () => _pick(p.color, (v) {
                if (v == 0 || v == proTransparent) return;
                p
                  ..color = v
                  ..nightColor = 0;
              })),
          swatch('palette2', 'Segunda', ThemePalette.secondaryOf(p), p.secondaryColor == 0,
              () => _pick(p.secondaryColor, (v) => p.secondaryColor = v == proTransparent ? 0 : v)),
          swatch('palette3', 'Terceira', ThemePalette.tertiaryOf(p), p.tertiaryColor == 0,
              () => _pick(p.tertiaryColor, (v) => p.tertiaryColor = v == proTransparent ? 0 : v)),
        ]),
        const SizedBox(height: 12),
        _sample(p.followSystemTheme ? false : p.darkTheme),
        if (p.followSystemTheme) ...[const SizedBox(height: 8), _sample(true, night: true)],
        SwitchListTile(
          key: const ValueKey('highContrast'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Contraste alto'),
          subtitle: const Text('Fundo e texto bem separados, mais fácil de ler.'),
          value: p.highContrast,
          onChanged: (v) => _change(() => p.highContrast = v),
        ),
      ],
      SwitchListTile(
        key: const ValueKey('dynamicColors'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Cores do papel de parede'),
        subtitle: const Text('No Android 12 ou mais novo o app pega as cores do celular da pessoa. Nos outros, usa as daqui.'),
        value: p.dynamicColors,
        onChanged: (v) => _change(() => p.dynamicColors = v),
      ),
    ]);
  }

  /// Amostra: fundo, texto e as três cores como o app vai mostrar.
  Widget _sample(bool dark, {bool night = false}) {
    final r = ThemePalette.roles(p, dark: dark, night: night);
    Color c(String k) => Color(r[k]!);
    Widget chip(String text, String name) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(color: c('color$name'), borderRadius: BorderRadius.circular(16)),
          child: Text(text, style: TextStyle(fontSize: 12.5, color: c('colorOn$name'))),
        );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: c('colorSurface'), borderRadius: BorderRadius.circular(14), border: Border.all(color: c('colorOutlineVariant'))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(night ? 'Modo escuro' : 'Como fica', style: TextStyle(color: c('colorOnSurface'), fontWeight: FontWeight.w600)),
        Text('Texto de apoio', style: TextStyle(color: c('colorOnSurfaceVariant'), fontSize: 12.5)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          chip('Principal', 'Primary'),
          chip('Segunda', 'Secondary'),
          chip('Terceira', 'Tertiary'),
          chip('Cartão', 'PrimaryContainer'),
        ]),
      ]),
    );
  }
}
