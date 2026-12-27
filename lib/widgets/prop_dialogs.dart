import 'package:material_ui/material_ui.dart';

/// Balões pequenos e com a mesma proporção para as propriedades (como os do Sketchware Pro):
/// largura fixa de [propDialogWidth], cantos e espaçamentos iguais, nunca a tela toda.
const double propDialogWidth = 296;

/// Resultado do seletor de número: [value] null = "padrão"/"automático".
class NumberPick {
  const NumberPick(this.value);
  final double? value;
}

/// Moldura comum (como os balões do Sketchware Pro): ícone e título centralizados em cima,
/// conteúdo e botões de texto embaixo, com largura fixa e altura do conteúdo.
class PropDialog extends StatelessWidget {
  const PropDialog({super.key, required this.title, required this.child, required this.actions, this.icon, this.leading});
  final String title;
  final Widget child;
  final List<Widget> actions;
  final IconData? icon;
  /// Botão à esquerda (ex.: "Padrão"), como o "Custom"/"Reset" do Sketchware.
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final maxH = MediaQuery.sizeOf(context).height * 0.6;
    return Dialog(
      key: const ValueKey('propDialog'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: propDialogWidth, minWidth: propDialogWidth, maxHeight: maxH),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 6),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Column(children: [
                if (icon != null) Icon(icon, size: 22, color: cs.primary),
                if (icon != null) const SizedBox(height: 6),
                Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500)),
              ]),
            ),
            const SizedBox(height: 12),
            Flexible(child: Padding(padding: const EdgeInsets.only(right: 8), child: child)),
            const SizedBox(height: 4),
            // se não couber numa linha (fonte grande), o botão da esquerda vai para cima
            OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              children: [leading ?? const SizedBox.shrink(), OverflowBar(overflowAlignment: OverflowBarAlignment.end, children: actions)],
            ),
          ]),
        ),
      ),
    );
  }
}

String _fmt(double v, int decimals) {
  if (decimals == 0) return '${v.round()}';
  final s = v.toStringAsFixed(decimals);
  return s.contains('.') ? s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '') : s;
}

/// Número com campo para digitar, botões − e +, e barra para arrastar.
/// [min]/[max] são o alcance da barra; [hardMin]/[hardMax] o que pode ser digitado.
/// [preview] mostra um exemplo ao vivo (ex.: o texto no tamanho escolhido).
/// [emptyLabel] não nulo = aceita "padrão" (devolve NumberPick(null)).
Future<NumberPick?> pickNumber(
  BuildContext context, {
  required String title,
  required double? value,
  required double min,
  required double max,
  double? hardMin,
  double? hardMax,
  int decimals = 0,
  double? step,
  String unit = '',
  String? emptyLabel,
  IconData? icon,
  Widget Function(double v)? preview,
}) {
  final lo = hardMin ?? min, hi = hardMax ?? max;
  final st = step ?? (decimals == 0 ? 1 : 0.1);
  var v = value;
  final ctrl = TextEditingController(text: v == null ? '' : _fmt(v, decimals));
  String? err;
  return showDialog<NumberPick>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      void put(double? x, {bool fromField = false}) {
        if (x != null) {
          x = double.parse(x.clamp(lo, hi).toStringAsFixed(decimals));
        }
        v = x;
        err = null;
        if (!fromField) {
          ctrl.text = x == null ? '' : _fmt(x, decimals);
          ctrl.selection = TextSelection.collapsed(offset: ctrl.text.length);
        }
        set(() {});
      }

      final cur = v;
      final slider = (cur ?? (value ?? min)).clamp(min, max).toDouble();
      Widget roundBtn(IconData i, String key, VoidCallback onTap) => SizedBox(
            width: 40,
            height: 40,
            child: IconButton.filledTonal(key: ValueKey(key), padding: EdgeInsets.zero, iconSize: 20, onPressed: onTap, icon: Icon(i)),
          );
      return PropDialog(
        title: title,
        icon: icon,
        leading: emptyLabel == null
            ? null
            : TextButton(key: const ValueKey('numDefault'), onPressed: () => Navigator.pop(ctx, const NumberPick(null)), child: Text(emptyLabel)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          TextButton(
            key: const ValueKey('numOk'),
            onPressed: () {
              final t = ctrl.text.trim().replaceAll(',', '.');
              if (t.isEmpty) {
                if (emptyLabel != null) return Navigator.pop(ctx, const NumberPick(null));
                return set(() => err = 'Digite um número');
              }
              final n = double.tryParse(t);
              if (n == null || n.isNaN || n.isInfinite) return set(() => err = 'Número inválido');
              if (n < lo || n > hi) return set(() => err = 'Use de ${_fmt(lo, decimals)} a ${_fmt(hi, decimals)}');
              Navigator.pop(ctx, NumberPick(double.parse(n.toStringAsFixed(decimals))));
            },
            child: const Text('Salvar'),
          ),
        ],
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (preview != null)
              Container(
                key: const ValueKey('numPreview'),
                height: 64,
                width: double.infinity,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: ClipRect(child: preview(cur ?? value ?? min)),
              ),
            if (preview != null) const SizedBox(height: 10),
            Row(children: [
              roundBtn(Icons.remove, 'numMinus', () => put((v ?? value ?? min) - st)),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: const ValueKey('numField'),
                  controller: ctrl,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.numberWithOptions(signed: lo < 0, decimal: decimals > 0),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  decoration: InputDecoration(
                    isDense: true,
                    suffixText: unit.isEmpty ? null : unit,
                    hintText: emptyLabel,
                    errorText: err,
                    errorMaxLines: 2,
                  ),
                  onChanged: (s) {
                    final n = double.tryParse(s.trim().replaceAll(',', '.'));
                    if (n != null && n >= lo && n <= hi) {
                      put(n, fromField: true);
                    } else if (s.trim().isEmpty && emptyLabel != null) {
                      put(null, fromField: true);
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              roundBtn(Icons.add, 'numPlus', () => put((v ?? value ?? min) + st)),
            ]),
            SizedBox(
              height: 40,
              child: Slider(
                key: const ValueKey('numSlider'),
                value: slider,
                min: min,
                max: max,
                divisions: ((max - min) / st).round().clamp(1, 1000),
                label: _fmt(slider, decimals),
                onChanged: (x) => put(x),
              ),
            ),
          ]),
        ),
      );
    }),
  );
}

/// Escolha de uma opção numa lista curta (rola se tiver muitas).
/// [thumbs] = miniatura à direita de cada opção (ex.: imagens no "Background resource").
/// [leading] = botão extra à esquerda; recebe o contexto do balão.
Future<String?> pickChoice(BuildContext context, String title, Map<String, String> options, String current,
        {IconData? icon, Widget Function(String key)? thumbs, Widget Function(BuildContext ctx)? leading}) =>
    showDialog<String>(
      context: context,
      builder: (ctx) => PropDialog(
        title: title,
        icon: icon,
        leading: leading?.call(ctx),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar'))],
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final e in options.entries)
              InkWell(
                key: ValueKey('choice:${e.key}'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => Navigator.pop(ctx, e.key),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
                  child: Row(children: [
                    Icon(e.key == current ? Icons.radio_button_checked : Icons.radio_button_off,
                        size: 20, color: e.key == current ? Theme.of(ctx).colorScheme.primary : null),
                    const SizedBox(width: 12),
                    Expanded(child: Text(e.value, style: const TextStyle(fontSize: 14))),
                    if (thumbs != null) SizedBox(width: 40, height: 40, child: thumbs(e.key)),
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );

/// Texto livre (uma ou várias linhas). [apply] devolve a mensagem de erro, ou null se aceitou.
Future<void> pickText(BuildContext context, String title, String value, String? Function(String) apply,
    {int lines = 1, bool number = false, IconData? icon}) async {
  final ctrl = TextEditingController(text: value);
  String? err;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => PropDialog(
        title: title,
        icon: icon,
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          TextButton(
            key: const ValueKey('textOk'),
            onPressed: () {
              final r = apply(ctrl.text);
              if (r != null) {
                set(() => err = r);
              } else {
                Navigator.pop(ctx);
              }
            },
            child: const Text('Salvar'),
          ),
        ],
        child: TextField(
          controller: ctrl,
          autofocus: true,
          minLines: 1,
          maxLines: lines,
          keyboardType: number ? const TextInputType.numberWithOptions(signed: true, decimal: true) : null,
          decoration: InputDecoration(isDense: true, errorText: err, errorMaxLines: 3),
        ),
      ),
    ),
  );
}

/// Gravidade com caixas de marcar (como o "Gravity" do Sketchware Pro): pode juntar uma horizontal e uma vertical.
/// Devolve as partes juntas com "|" ('' = padrão), ou null se cancelou.
Future<String?> pickGravity(BuildContext context, String title, String current, {IconData? icon, String defaultLabel = 'Padrão'}) {
  const opts = [
    ('start', 'left (início)'),
    ('end', 'right (fim)'),
    ('center', 'center'),
    ('center_horizontal', 'center_horizontal'),
    ('top', 'top'),
    ('bottom', 'bottom'),
    ('center_vertical', 'center_vertical'),
  ];
  const horizontal = {'start', 'end', 'center_horizontal'};
  const vertical = {'top', 'bottom', 'center_vertical'};
  final sel = current.split('|').where((x) => opts.any((o) => o.$1 == x)).toSet();
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        void toggle(String k) => set(() {
              if (sel.remove(k)) return;
              // uma só de cada direção; "center" já é as duas
              if (k == 'center') sel.clear();
              if (horizontal.contains(k)) sel.removeAll({...horizontal, 'center'});
              if (vertical.contains(k)) sel.removeAll({...vertical, 'center'});
              sel.add(k);
            });
        return PropDialog(
          title: title,
          icon: icon,
          leading: TextButton(onPressed: () => Navigator.pop(ctx, ''), child: Text(defaultLabel)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            TextButton(
              key: const ValueKey('gravOk'),
              onPressed: () => Navigator.pop(ctx, [for (final o in opts) if (sel.contains(o.$1)) o.$1].join('|')),
              child: const Text('Salvar'),
            ),
          ],
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final (k, l) in opts)
                InkWell(
                  key: ValueKey('grav:$k'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => toggle(k),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(children: [
                      Checkbox(value: sel.contains(k), visualDensity: VisualDensity.compact, onChanged: (_) => toggle(k)),
                      const SizedBox(width: 4),
                      Expanded(child: Text(l, style: const TextStyle(fontSize: 14))),
                    ]),
                  ),
                ),
            ]),
          ),
        );
      },
    ),
  );
}

/// Resultado de [pickSides]: [sides] = [esquerda, cima, direita, baixo]; [reset] = voltar ao padrão.
class SidesPick {
  const SidesPick(this.sides, {this.reset = false});
  final List<int> sides;
  final bool reset;
  bool get same => sides.every((x) => x == sides.first);
}

/// Padding/margem: um campo para todos os lados ou um campo por lado (como no Sketchware Pro).
Future<SidesPick?> pickSides(BuildContext context, String title, List<int> current,
    {IconData? icon, String allLabel = 'Todos os lados iguais', String? defaultLabel, int max = 500}) {
  const names = ['esquerda', 'cima', 'direita', 'baixo'];
  var all = current.every((x) => x == current.first);
  final ctrls = [for (final v in current) TextEditingController(text: '$v')];
  String? err;
  return showDialog<SidesPick>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      Widget field(int i, String label) => TextField(
            key: ValueKey('side:$i'),
            controller: ctrls[i],
            keyboardType: TextInputType.number,
            decoration: InputDecoration(isDense: true, labelText: label, suffixText: 'dp', border: const OutlineInputBorder()),
            onChanged: (s) {
              if (all) {
                for (final c in ctrls.skip(1)) {
                  c.text = s;
                }
              }
            },
          );
      return PropDialog(
        title: title,
        icon: icon,
        leading: defaultLabel == null
            ? null
            : TextButton(onPressed: () => Navigator.pop(ctx, SidesPick(current, reset: true)), child: Text(defaultLabel)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          TextButton(
            key: const ValueKey('sidesOk'),
            onPressed: () {
              final v = [for (final c in all ? List.filled(4, ctrls[0]) : ctrls) int.tryParse(c.text.trim())];
              if (v.any((x) => x == null || x < 0 || x > max)) return set(() => err = 'Use números de 0 a $max');
              Navigator.pop(ctx, SidesPick(v.cast<int>()));
            },
            child: const Text('Salvar'),
          ),
        ],
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 4),
            if (all)
              field(0, 'Valor')
            else ...[
              Row(children: [Expanded(child: field(0, names[0])), const SizedBox(width: 10), Expanded(child: field(2, names[2]))]),
              const SizedBox(height: 12),
              Row(children: [Expanded(child: field(1, names[1])), const SizedBox(width: 10), Expanded(child: field(3, names[3]))]),
            ],
            if (err != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(err!, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 12))),
            const SizedBox(height: 4),
            InkWell(
              key: const ValueKey('sidesAll'),
              onTap: () => set(() {
                all = !all;
                if (all) {
                  for (final c in ctrls.skip(1)) {
                    c.text = ctrls[0].text;
                  }
                }
              }),
              child: Row(children: [
                Checkbox(value: all, visualDensity: VisualDensity.compact, onChanged: (_) => set(() {
                      all = !all;
                      if (all) {
                        for (final c in ctrls.skip(1)) {
                          c.text = ctrls[0].text;
                        }
                      }
                    })),
                Expanded(child: Text(allLabel, style: const TextStyle(fontSize: 14))),
              ]),
            ),
          ]),
        ),
      );
    }),
  );
}

/// Cartão de propriedade igual ao property_grid_item do Sketchware Pro (80×80, ícone 24, título 11 sp).
class PropCard extends StatelessWidget {
  const PropCard(this.icon, this.label, this.value, this.onTap, {super.key, this.accent = false, this.tapKey, this.colors});
  final IconData icon;
  final String label, value;
  final VoidCallback onTap;
  final bool accent;
  final Key? tapKey;

  /// Cores mostradas no lugar do ícone (duas ou mais = degradê).
  final List<Color>? colors;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = accent ? cs.onPrimaryContainer : cs.onSurface;
    return Padding(
      padding: const EdgeInsets.all(4),
      child: Material(
        color: accent ? cs.primaryContainer : cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: tapKey,
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            width: 80,
            height: 80,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (colors == null)
                  Icon(icon, size: 24, color: fg)
                else
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: cs.outline),
                      gradient: LinearGradient(colors: colors!.length == 1 ? [colors!.first, colors!.first] : colors!),
                    ),
                  ),
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: value.isEmpty ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, height: 1.15, color: fg),
                  ),
                ),
                if (value.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      value.split('\n').first,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
