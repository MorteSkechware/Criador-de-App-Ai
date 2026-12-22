import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../models/button_look.dart';
import '../services/style_engine.dart';
import '../widgets/code_text.dart';
import '../widgets/color_picker_pro.dart';
import '../widgets/look_button.dart';

/// Estilo do botão: cantos, borda, sombra, degradê e toque, com o botão ao vivo em cima.
/// Mexe numa cópia; volta com ela no Salvar (null = saiu sem salvar).
class ButtonLookPage extends StatefulWidget {
  const ButtonLookPage({super.key, required this.project, required this.component});
  final AppProject project;
  final AppComponent component;

  @override
  State<ButtonLookPage> createState() => _ButtonLookPageState();
}

class _ButtonLookPageState extends State<ButtonLookPage> {
  late final AppComponent _c = widget.component.copy()..buttonLook ??= const ButtonLook();

  ButtonLook get _l => _c.buttonLook!;
  void _set(ButtonLook l) => setState(() => _c.buttonLook = l);

  Future<void> _color(int now, void Function(int) apply) async {
    final v = await showProColorPicker(context, value: now, project: widget.project);
    if (v != null && mounted) setState(() => apply(v));
  }

  Future<void> _paste() async {
    final r = await showDialog<StyleReport>(context: context, builder: (_) => _PasteStyleDialog(start: _l));
    if (r != null && mounted) setState(() => r.applyTo(_c));
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.project, cs = Theme.of(context).colorScheme;
    Widget slider(String key, String label, double v, double min, double max, String shown, void Function(double) on) => Row(children: [
          SizedBox(width: 124, child: Text('$label\n$shown', style: const TextStyle(fontSize: 13))),
          Expanded(child: Slider(key: ValueKey(key), value: v.clamp(min, max).toDouble(), min: min, max: max, onChanged: on)),
        ]);
    Widget colorTile(String key, String label, int v, String none, void Function(int) apply) => ListTile(
          key: ValueKey(key),
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          subtitle: v == 0 ? Text(none) : null,
          trailing: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: v == 0 ? null : Color(v), shape: BoxShape.circle, border: Border.all(color: cs.outline)),
          ),
          onTap: () => _color(v, apply),
        );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Estilo do botão'),
        actions: [
          IconButton(key: const ValueKey('pasteStyle'), tooltip: 'Colar código de estilo', icon: const Icon(Icons.content_paste_go), onPressed: _paste),
          TextButton(key: const ValueKey('lookSave'), onPressed: () => Navigator.pop(context, _c), child: const Text('Salvar')),
        ],
      ),
      body: Column(children: [
        Container(
          height: 132,
          width: double.infinity,
          color: p.darkTheme ? const Color(0xFF121212) : const Color(0xFFF5F5F7),
          alignment: Alignment.center,
          child: LookButton(project: p, component: _c),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
            SizedBox(
              height: 40,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final (name, color, look) in buttonStylePresets)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      key: ValueKey('look_$name'),
                      avatar: CircleAvatar(backgroundColor: Color(color == 0x00FFFFFF ? look.borderColor : color)),
                      label: Text(name),
                      onPressed: () => setState(() {
                        // contorno: fundo transparente e o texto na cor da borda
                        _c
                          ..buttonLook = look
                          ..background = color
                          ..color = color == 0x00FFFFFF ? look.borderColor : 0xFFFFFFFF;
                      }),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            slider('lookRadius', 'Cantos', _l.radius, 0, 40, _l.radius >= 28 ? '${_l.radius.round()}dp, pílula' : '${_l.radius.round()}dp',
                (v) => _set(_l.copyWith(radius: v.roundToDouble()))),
            slider('lookElevation', 'Sombra', _l.elevation, 0, 24, '${_l.elevation.round()}dp', (v) => _set(_l.copyWith(elevation: v.roundToDouble()))),
            slider('lookBorder', 'Borda', _l.borderWidth, 0, 6, '${_l.borderWidth.toStringAsFixed(1)}dp',
                (v) => _set(_l.copyWith(borderWidth: (v * 2).roundToDouble() / 2))),
            slider('lookPress', 'Encolher ao tocar', 1 - _l.pressScale, 0, 0.2, _l.pressScale >= 1 ? 'não' : '${((1 - _l.pressScale) * 100).round()}%',
                (v) => _set(_l.copyWith(pressScale: 1 - (v * 100).roundToDouble() / 100))),
            colorTile('lookColor', 'Cor do botão', _c.background, 'a cor do app', (v) => _c.background = v),
            colorTile('lookText', 'Cor do texto', _c.color, 'padrão', (v) => _c.color = v),
            colorTile('lookGradient', 'Segunda cor (degradê)', _l.gradient, 'sem degradê', (v) => _c.buttonLook = _l.copyWith(gradient: v)),
            if (_l.borderWidth > 0)
              colorTile('lookBorderColor', 'Cor da borda', _l.borderColor, 'automática', (v) => _c.buttonLook = _l.copyWith(borderColor: v)),
            SwitchListTile(
              key: const ValueKey('lookGlow'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Brilho'),
              subtitle: const Text('Sombra na cor do botão (Android 9 ou mais novo).'),
              value: _l.glow,
              onChanged: (v) => _set(_l.copyWith(glow: v, elevation: v && _l.elevation == 0 ? 8 : null)),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey('lookRemove'),
              icon: const Icon(Icons.restart_alt),
              label: const Text('Voltar ao botão comum'),
              onPressed: () => Navigator.pop(context, _c..buttonLook = null),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// "Colar código de estilo": o motor lê o trecho e mostra o que entendeu antes de aplicar.
class _PasteStyleDialog extends StatefulWidget {
  const _PasteStyleDialog({required this.start});
  final ButtonLook start;

  @override
  State<_PasteStyleDialog> createState() => _PasteStyleDialogState();
}

class _PasteStyleDialogState extends State<_PasteStyleDialog> {
  final _t = CodeController();

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _t,
        builder: (context, _) {
          final r = StyleEngine.read(_t.text, start: widget.start);
          final cs = Theme.of(context).colorScheme;
          return AlertDialog(
            title: const Text('Colar código de estilo'),
            content: SizedBox(
              width: 360,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Kotlin (Compose), XML do Android ou CSS. Só o visual é aproveitado; o código não roda.', style: TextStyle(fontSize: 13)),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('styleCode'),
                    controller: _t,
                    minLines: 6,
                    maxLines: 12,
                    autocorrect: false,
                    enableSuggestions: false,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'cornerRadius = 24.dp\nelevation = 8.dp'),
                  ),
                  if (_t.text.trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(r.summary, style: const TextStyle(fontSize: 13)),
                    for (final w in r.warnings) Text(w, style: TextStyle(fontSize: 13, color: cs.error)),
                  ],
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
              FilledButton(key: const ValueKey('styleApply'), onPressed: r.found.isEmpty ? null : () => Navigator.pop(context, r), child: const Text('Aplicar')),
            ],
          );
        },
      );
}
