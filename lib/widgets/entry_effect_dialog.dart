import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../models/blocks.dart';
import '../models/motion.dart';
import 'motion_view.dart';
import 'prop_dialogs.dart';

/// Animação de entrada de uma peça: é o bloco "animar efeito" no "Ao abrir" da tela.
class EntryAnimation {
  static AppAction? of(AppScreen s, String id) =>
      s.onOpen.where((a) => a.block?.op == 'animarEfeito' && a.block!.params.firstOrNull == id).firstOrNull;

  static String label(AppScreen s, String id) {
    final v = of(s, id)?.block?.params.elementAtOrNull(1);
    return v == null ? 'nenhuma' : EntryEffect.nameOf('$v') ?? 'própria';
  }

  static void set(AppScreen s, String id, String effect, {required int ms, required int delay, required MotionCurve curve, required bool loop}) {
    final params = <Object?>[id, effect, '$ms', '$delay', curve.label, '$loop'];
    final a = of(s, id);
    if (a != null) {
      a.block!.params = params;
    } else {
      s.onOpen.add(AppAction.ofBlock(Block(op: 'animarEfeito', params: params)));
    }
  }

  static void remove(AppScreen s, String id) => s.onOpen.removeWhere((a) => a.block?.op == 'animarEfeito' && a.block!.params.firstOrNull == id);
}

/// Escolhe a entrada de [c], com prévia. Devolve true se mudou.
Future<bool> pickEntryAnimation(BuildContext context, AppScreen s, AppComponent c, {int color = 0xFF2196F3}) async =>
    await showDialog<bool>(context: context, builder: (_) => _EntryDialog(s, c, color)) ?? false;

class _EntryDialog extends StatefulWidget {
  const _EntryDialog(this.s, this.c, this.color);
  final AppScreen s;
  final AppComponent c;
  final int color;

  @override
  State<_EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<_EntryDialog> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(vsync: this);
  /// Efeito guardado no bloco (pode ser um escrito à mão, que não está na lista).
  String _own = '';
  String _effect = '';
  double _ms = 600, _delay = 0;
  MotionCurve _curve = MotionCurve.easeOut;
  bool _loop = false;

  @override
  void initState() {
    super.initState();
    final v = EntryAnimation.of(widget.s, widget.c.id)?.block?.params;
    if (v != null) {
      double num(int i, double def) => double.tryParse('${v.elementAtOrNull(i)}') ?? def;
      _own = '${v.elementAtOrNull(1) ?? ''}';
      _effect = EntryEffect.nameOf(_own) ?? _own;
      _ms = num(2, 600);
      _delay = num(3, 0);
      _curve = MotionCurve.parse('${v.elementAtOrNull(4)}') ?? MotionCurve.easeOut;
      _loop = v.elementAtOrNull(5) == 'true';
    }
    _play();
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _play() {
    if (_effect.isEmpty) return _anim.stop();
    _anim.duration = Duration(milliseconds: _ms.round().clamp(1, 60000));
    if (_loop) {
      _anim.repeat(reverse: true);
    } else {
      _anim.forward(from: 0);
    }
  }

  void _pick(String n) => setState(() {
        _effect = n;
        final e = EntryEffect.presets[n];
        if (e != null) {
          _ms = e.ms.toDouble();
          _curve = e.curve;
          _loop = e.loop;
        }
        _play();
      });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final e = EntryEffect.presets[_effect];
    Widget slider(String label, double v, double max, ValueChanged<double> f) => Row(children: [
          SizedBox(width: 60, child: Text(label, style: const TextStyle(fontSize: 12))),
          Expanded(
            child: Slider(key: ValueKey('entrada_$label'), value: v.clamp(0, max).toDouble(), max: max, divisions: (max / 50).round(), onChanged: (x) => setState(() => f(x)), onChangeEnd: (_) => _play()),
          ),
          SizedBox(width: 56, child: Text('${v.round()} ms', style: const TextStyle(fontSize: 12))),
        ]);
    return PropDialog(
      title: 'Animação de entrada',
      icon: Icons.animation,
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        TextButton(
          key: const ValueKey('entrada_salvar'),
          onPressed: () {
            if (_effect.isEmpty) {
              EntryAnimation.remove(widget.s, widget.c.id);
            } else {
              EntryAnimation.set(widget.s, widget.c.id, _effect, ms: _ms.round(), delay: _delay.round(), curve: _curve, loop: _loop);
            }
            Navigator.pop(context, true);
          },
          child: const Text('Salvar'),
        ),
      ],
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          GestureDetector(
            onTap: _play,
            child: Container(
              height: 110,
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: cs.surfaceContainerLowest, border: Border.all(color: cs.outlineVariant), borderRadius: BorderRadius.circular(8)),
              child: AnimatedBuilder(
                animation: _anim,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  decoration: BoxDecoration(color: Color(widget.color), borderRadius: BorderRadius.circular(6)),
                  child: Text(widget.c.id, style: const TextStyle(color: Colors.white)),
                ),
                builder: (_, child) {
                  if (e == null) return child!;
                  final left = 1 - _curve.transform(_anim.value);
                  return Opacity(
                    opacity: (e.alpha + (1 - e.alpha) * _anim.value).clamp(0, 1).toDouble(),
                    child: Transform.translate(
                      offset: Offset(e.dx * left, e.dy * left) * 0.5,
                      child: Transform.rotate(angle: e.rotation * left * 3.14159265 / 180, child: Transform.scale(scale: 1 + (e.scale - 1) * left, child: child)),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 2, children: [
            for (final n in ['', if (_own.isNotEmpty && EntryEffect.nameOf(_own) == null) _own, ...EntryEffect.presets.keys])
              ChoiceChip(
                key: ValueKey('efeito_$n'),
                label: Text(n.isEmpty ? 'Nenhuma' : EntryEffect.presets.containsKey(n) ? n : 'Própria', style: const TextStyle(fontSize: 12)),
                visualDensity: VisualDensity.compact,
                showCheckmark: false,
                selected: _effect == n,
                onSelected: (_) => _pick(n),
              ),
          ]),
          if (_effect.isNotEmpty) ...[
            slider('Duração', _ms, 3000, (v) => _ms = v < 50 ? 50 : v),
            slider('Atraso', _delay, 3000, (v) => _delay = v),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Repetir sempre'),
              value: _loop,
              onChanged: (v) => setState(() {
                _loop = v;
                _play();
              }),
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('Curva: ${_curve.presetName ?? 'própria'}', style: const TextStyle(fontSize: 14)),
              children: [
                Wrap(spacing: 6, children: [
                  for (final x in MotionCurve.presets.entries)
                    ChoiceChip(
                      label: Text(x.key, style: const TextStyle(fontSize: 12)),
                      visualDensity: VisualDensity.compact,
                      showCheckmark: false,
                      selected: _curve == x.value,
                      onSelected: (_) => setState(() {
                        _curve = x.value;
                        _play();
                      }),
                    ),
                ]),
                CurveEditor(curve: _curve, onChanged: (v) => setState(() => _curve = v)),
              ],
            ),
          ],
        ]),
      ),
    );
  }
}
