import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../models/motion.dart';
import '../services/codegen.dart';
import '../services/storage.dart';
import '../widgets/color_picker_pro.dart';
import '../widgets/images_page.dart';
import '../widgets/motion_view.dart';
import '../widgets/prop_dialogs.dart';

/// Estúdio de animação: o palco em cima e, embaixo, o mesmo painel de propriedades do editor de telas.
/// Devolve o nome da animação salva (null = saiu sem salvar).
class MotionStudioPage extends StatefulWidget {
  const MotionStudioPage({super.key, required this.project, this.name, this.motion, this.newName = 'animacao'});
  final AppProject project;

  /// Animação que já existe no projeto; sem ela, uma nova a partir de [motion].
  final String? name;
  final Motion? motion;
  final String newName;

  @override
  State<MotionStudioPage> createState() => _MotionStudioPageState();
}

class _MotionStudioPageState extends State<MotionStudioPage> with SingleTickerProviderStateMixin {
  AppProject get p => widget.project;
  late Motion m = Motion.fromJson((widget.name == null ? widget.motion ?? Motion() : p.motions[widget.name]!).toJson());
  late String _saved = widget.name == null ? '' : m.encode();
  late final _time = ValueNotifier(m.stillTime);
  late final Ticker _ticker = createTicker(_tick);
  int _from = 0, _rev = 0, _tab = 0;
  int? _sel;
  bool _drawing = false;
  int _penColor = 0xFF212121;
  double _penWidth = 5;
  MotionStroke? _stroke;
  final _undo = <String>[], _redo = <String>[];

  MotionLayer? get _layer => _sel != null && _sel! < m.layers.length ? m.layers[_sel!] : null;

  @override
  void initState() {
    super.initState();
    final i = m.layers.lastIndexWhere((l) => l.kind == MotionKind.text);
    _sel = i >= 0 ? i : (m.layers.isEmpty ? null : m.layers.length - 1);
    _assets();
  }

  Future<void> _assets() async {
    await MotionAssets.load(p, [m]);
    if (mounted) setState(() => _rev++);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- tocar
  void _tick(Duration d) {
    final t = _from + d.inMilliseconds;
    if (!m.loop && t >= m.duration) {
      _ticker.stop();
      _time.value = m.duration;
      setState(() {});
      return;
    }
    _time.value = t % m.duration;
  }

  void _play() {
    setState(() {
      if (_ticker.isActive) {
        _ticker.stop();
      } else {
        _from = _time.value >= m.duration - 20 ? 0 : _time.value;
        _ticker.start();
      }
    });
  }

  void _seek(double v) {
    if (_ticker.isActive) _ticker.stop();
    setState(() => _time.value = v.round());
  }

  // ---------------------------------------------------------------- desfazer
  void _snap() {
    final now = m.encode();
    if (_undo.lastOrNull == now) return;
    _undo.add(now);
    if (_undo.length > 60) _undo.removeAt(0);
    _redo.clear();
  }

  void _change(VoidCallback f) {
    _snap();
    setState(() {
      f();
      _rev++;
    });
  }

  void _swap(List<String> from, List<String> to) {
    if (from.isEmpty) return;
    to.add(m.encode());
    setState(() {
      m = Motion.fromJson(jsonDecode(from.removeLast()) as Map);
      if (_sel != null && _sel! >= m.layers.length) _sel = m.layers.isEmpty ? null : m.layers.length - 1;
      _time.value = _time.value.clamp(0, m.duration);
      _rev++;
    });
    _assets();
  }

  // ---------------------------------------------------------------- salvar
  Future<bool> _save() async {
    if (m.layers.where((l) => l.visible).isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Adicione uma camada antes de salvar.')));
      return false;
    }
    var name = widget.name;
    if (name == null) {
      name = p.addMotion(widget.newName, m);
    } else {
      p.motions[name] = m;
    }
    _saved = m.encode();
    await Storage.instance.changed(p);
    if (mounted) Navigator.pop(context, name);
    return true;
  }

  Future<void> _leave() async {
    if (m.encode() == _saved || (widget.name == null && _undo.isEmpty)) return Navigator.pop(context);
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Salvar a animação?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'sair'), child: const Text('Sair sem salvar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'salvar'), child: const Text('Salvar')),
        ],
      ),
    );
    if (!mounted) return;
    if (r == 'salvar') await _save();
    if (r == 'sair' && mounted) Navigator.pop(context);
  }

  // ---------------------------------------------------------------- camadas
  Future<void> _add() async {
    final k = await pickChoice(context, 'Nova camada', {for (final k in MotionKind.values) k.name: k.label}, '', icon: Icons.add);
    if (k == null || !mounted) return;
    final kind = MotionKind.values.byName(k);
    final l = MotionLayer(kind: kind, name: kind.label);
    switch (kind) {
      case MotionKind.text:
        l
          ..text = 'Texto'
          ..c1 = 0xFF212121
          ..c3 = 0xFF212121;
      case MotionKind.background || MotionKind.shape || MotionKind.glow:
        l
          ..c1 = p.color
          ..c3 = p.color
          ..w = kind == MotionKind.glow ? 160 : 200
          ..h = kind == MotionKind.glow ? 160 : 80;
      case MotionKind.image:
        final n = await _pickImage('');
        if (n == null || !mounted) return;
        l
          ..image = n
          ..w = 80
          ..h = 80;
      case MotionKind.draw:
        break;
    }
    _change(() {
      if (kind == MotionKind.background) {
        m.layers.insert(0, l);
        _sel = 0;
      } else {
        m.layers.add(l);
        _sel = m.layers.length - 1;
      }
      _drawing = kind == MotionKind.draw;
      _tab = 0;
    });
    await _assets();
  }

  /// Imagem do projeto ou um dos ícones prontos (o ícone entra em Imagens).
  Future<String?> _pickImage(String current) async {
    final how = await pickChoice(context, 'Imagem ou ícone', const {'image': 'Imagem do projeto', 'icon': 'Ícone pronto'}, '', icon: Icons.image_outlined);
    if (how == null || !mounted) return null;
    if (how == 'image') {
      final n = await pickProjectImage(context, p, current: current);
      return n == null || n.isEmpty ? null : n;
    }
    final icon = await showDialog<String>(
      context: context,
      builder: (ctx) => PropDialog(
        title: 'Ícone',
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar'))],
        child: SingleChildScrollView(
          child: Wrap(children: [
            for (final e in motionIcons.entries)
              IconButton(key: ValueKey('icon_${e.key}'), tooltip: e.key, icon: Icon(e.value), onPressed: () => Navigator.pop(ctx, e.key)),
          ]),
        ),
      ),
    );
    if (icon == null) return null;
    final name = 'ic_anim_$icon';
    p.images[name] ??= base64Encode(await iconPng(motionIcons[icon]!));
    return name;
  }

  void _moveLayer(int d) {
    final i = _sel!;
    final j = i + d;
    if (j < 0 || j >= m.layers.length) return;
    _change(() {
      m.layers.insert(j, m.layers.removeAt(i));
      _sel = j;
    });
  }

  // ---------------------------------------------------------------- palco
  double _s0 = 1, _r0 = 0;
  bool _dragging = false;

  Offset _toStage(Offset o, Size s) => (o - s.center(Offset.zero)) / MotionPainter.scaleFor(m, s);

  void _start(ScaleStartDetails d, Size size) {
    if (_ticker.isActive) _ticker.stop();
    final at = _toStage(d.localFocalPoint, size);
    if (_drawing && _layer?.kind == MotionKind.draw) {
      _snap();
      final l = _layer!;
      setState(() => l.strokes.add(_stroke = MotionStroke(_local(l, at), color: _penColor, width: _penWidth)));
      return;
    }
    final hit = MotionPainter.hit(m, at, _time.value, p);
    if (hit != null) _sel = m.layers.indexOf(hit);
    final l = _layer;
    _dragging = hit != null && l != null;
    if (_dragging) {
      _snap();
      _s0 = l!.scale;
      _r0 = l.rotation;
    }
    setState(() {});
  }

  /// Ponto do palco nas medidas da própria camada (que pode estar girada ou ampliada).
  List<double> _local(MotionLayer l, Offset at) {
    final k = l.at(_time.value);
    final d = at - Offset(l.x + k.x, l.y + k.y), r = -(l.rotation + k.r) * math.pi / 180, s = math.max(0.01, l.scale * k.s);
    return [(d.dx * math.cos(r) - d.dy * math.sin(r)) / s, (d.dx * math.sin(r) + d.dy * math.cos(r)) / s];
  }

  void _update(ScaleUpdateDetails d, Size size) {
    if (_stroke != null) {
      final q = _local(_layer!, _toStage(d.localFocalPoint, size));
      final v = _stroke!.points;
      // pontos muito juntos só deixam o app pesado
      if ((q[0] - v[v.length - 2]).abs() + (q[1] - v.last).abs() < 2 || v.length > 1600) return;
      setState(() {
        v.addAll(q);
        _rev++;
      });
      return;
    }
    if (!_dragging) return;
    final l = _layer!, f = MotionPainter.scaleFor(m, size);
    setState(() {
      l
        ..x += d.focalPointDelta.dx / f
        ..y += d.focalPointDelta.dy / f;
      if (d.pointerCount > 1) {
        l
          ..scale = (_s0 * d.scale).clamp(0.05, 10).toDouble()
          ..rotation = _r0 + d.rotation * 180 / math.pi;
      }
      _rev++;
    });
  }

  // ---------------------------------------------------------------- propriedades
  Future<void> _num(String label, double v, void Function(double) set,
      {double min = 0, double max = 100, double? hardMin, double? hardMax, int decimals = 0, double? step, String unit = '', IconData? icon}) async {
    final r = await pickNumber(context,
        title: label, value: v, min: min, max: max, hardMin: hardMin ?? min, hardMax: hardMax ?? max, decimals: decimals, step: step, unit: unit, icon: icon);
    if (r?.value != null) _change(() => set(r!.value!));
  }

  Future<void> _color(int v, void Function(int) set) async {
    final r = await showProColorPicker(context, value: v, project: p);
    if (r != null) _change(() => set(r == proTransparent ? 0 : r));
  }

  String _n(double v) => v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  String _cn(int c) => c == 0 ? 'NONE' : CodeGen.hex(c);

  Widget _card(IconData i, String label, String value, VoidCallback tap, {bool accent = false}) =>
      PropCard(i, label, value, tap, accent: accent, tapKey: ValueKey('anim_$label'));

  List<Widget> _basic(MotionLayer l) {
    final k = l.kind;
    final gradient = k == MotionKind.background || k == MotionKind.shape || k == MotionKind.text;
    return [
      if (k == MotionKind.text) ...[
        _card(Icons.text_fields, 'Texto', l.text, () async {
          await pickText(context, 'Texto', l.text, (v) {
            _change(() => l.text = v);
            return null;
          }, lines: 3, icon: Icons.text_fields);
        }),
        _card(Icons.format_size, 'Tamanho', '${_n(l.size)}sp', () => _num('Tamanho do texto', l.size, (v) => l.size = v, min: 8, max: 80, hardMin: 4, hardMax: 200, unit: 'sp')),
        _card(Icons.font_download_outlined, 'Fonte', l.font.startsWith('projeto:') ? l.font.substring(8) : MotionLayer.fonts[l.font] ?? l.font, () async {
          final v = await pickChoice(context, 'Fonte', {...MotionLayer.fonts, for (final n in p.fonts.keys) 'projeto:$n': n}, l.font, icon: Icons.font_download_outlined);
          if (v == null) return;
          _change(() => l.font = v);
          await _assets();
        }),
        _card(Icons.format_paint_outlined, 'Estilo', l.bold ? (l.italic ? 'negrito+itálico' : 'negrito') : (l.italic ? 'itálico' : 'normal'), () async {
          final v = await pickChoice(context, 'Estilo do texto', const {'n': 'normal', 'b': 'negrito', 'i': 'itálico', 'bi': 'negrito + itálico'},
              '${l.bold ? 'b' : ''}${l.italic ? 'i' : ''}'.padRight(1, 'n'));
          if (v != null) {
            _change(() => l
              ..bold = v.contains('b')
              ..italic = v.contains('i'));
          }
        }),
        _card(Icons.space_bar, 'Entre letras', _n(l.spacing), () => _num('Espaço entre letras', l.spacing, (v) => l.spacing = v, max: 1, decimals: 2, step: 0.02)),
      ],
      if (k == MotionKind.image) ...[
        _card(Icons.image_outlined, 'Imagem', l.image, () async {
          final n = await _pickImage(l.image);
          if (n == null) return;
          _change(() => l.image = n);
          await _assets();
        }),
        _card(Icons.format_color_fill, 'Cor por cima', _cn(l.tint), () => _color(l.tint, (c) => l.tint = c)),
      ],
      if (k == MotionKind.draw) ...[
        _card(_drawing ? Icons.check : Icons.draw_outlined, _drawing ? 'Parar' : 'Desenhar', '', () => setState(() => _drawing = !_drawing), accent: _drawing),
        _card(Icons.format_color_text, 'Cor do traço', _cn(_penColor), () async {
          final r = await showProColorPicker(context, value: _penColor, project: p, transparent: false);
          if (r != null && r != 0) setState(() => _penColor = r);
        }),
        _card(Icons.line_weight, 'Espessura', '${_n(_penWidth)}dp', () => _num('Espessura', _penWidth, (v) => _penWidth = v, min: 1, max: 40)),
        _card(Icons.backspace_outlined, 'Limpar', '${l.strokes.length} traço(s)', () => _change(l.strokes.clear)),
      ],
      if (gradient || k == MotionKind.glow) _card(Icons.palette_outlined, gradient ? 'Cor inicial' : 'Cor', _cn(l.c1), () => _color(l.c1, (c) => l.c1 = c)),
      if (gradient) ...[
        _card(Icons.palette_outlined, 'Cor do meio', _cn(l.c2), () => _color(l.c2, (c) => l.c2 = c)),
        _card(Icons.palette_outlined, 'Cor final', _cn(l.c3), () => _color(l.c3, (c) => l.c3 = c)),
        _card(Icons.south_east, 'Direção', MotionLayer.directions[l.dir]!, () async {
          final v = await pickChoice(context, 'Direção do degradê', MotionLayer.directions, l.dir);
          if (v != null) _change(() => l.dir = v);
        }),
      ],
      if (k == MotionKind.shape) ...[
        _card(Icons.interests_outlined, 'Formato', l.oval ? 'oval' : 'retângulo', () => _change(() => l.oval = !l.oval)),
        if (!l.oval)
          _card(Icons.rounded_corner, 'Cantos', l.corners.every((c) => c == l.corners.first) ? '${_n(l.corners.first)}dp' : l.corners.map(_n).join(' '), () async {
            // a ordem do balão é esquerda, cima, direita, baixo; aqui vale girando a partir do canto de cima à esquerda
            final r = await showDialog<List<double>>(context: context, builder: (_) => _CornersDialog(l.corners));
            if (r != null) _change(() => l.corners = r);
          }),
      ],
      if (k == MotionKind.shape || k == MotionKind.glow || k == MotionKind.image) ...[
        _card(Icons.width_normal_outlined, 'Largura', '${_n(l.w)}dp', () => _num('Largura', l.w, (v) => l.w = v, min: 4, max: 320, hardMin: 1, hardMax: 4000, unit: 'dp')),
        _card(Icons.height, 'Altura', '${_n(l.h)}dp', () => _num('Altura', l.h, (v) => l.h = v, min: 4, max: 320, hardMin: 1, hardMax: 4000, unit: 'dp')),
      ],
      if (k == MotionKind.shape || k == MotionKind.text) ...[
        _card(Icons.border_style, k == MotionKind.text ? 'Contorno' : 'Borda', '${_n(l.stroke)}dp', () => _num('Borda', l.stroke, (v) => l.stroke = v, max: 12, hardMax: 40, decimals: 1, step: 0.5, unit: 'dp')),
        _card(Icons.border_color_outlined, 'Cor da borda', _cn(l.strokeColor), () => _color(l.strokeColor, (c) => l.strokeColor = c)),
      ],
      if (k == MotionKind.text) ...[
        _card(Icons.layers_outlined, 'Sombra', _n(l.shadow), () => _num('Sombra', l.shadow, (v) => l.shadow = v, max: 25)),
        _card(Icons.format_color_fill, 'Cor da sombra', _cn(l.shadowColor), () => _color(l.shadowColor, (c) => l.shadowColor = c)),
      ],
      if (k != MotionKind.background) ...[
        _card(Icons.east, 'Posição X', '${_n(l.x)}dp', () => _num('Posição X (0 = meio)', l.x, (v) => l.x = v, min: -160, max: 160, hardMin: -2000, hardMax: 2000, unit: 'dp')),
        _card(Icons.south, 'Posição Y', '${_n(l.y)}dp', () => _num('Posição Y (0 = meio)', l.y, (v) => l.y = v, min: -160, max: 160, hardMin: -2000, hardMax: 2000, unit: 'dp')),
        _card(Icons.open_in_full, 'Escala', _n(l.scale), () => _num('Escala', l.scale, (v) => l.scale = v, min: 0.1, max: 3, hardMin: 0.05, hardMax: 10, decimals: 2, step: 0.05)),
        _card(Icons.rotate_right, 'Rotação', '${_n(l.rotation)}°', () => _num('Rotação', l.rotation, (v) => l.rotation = v, min: -180, max: 180, unit: '°')),
      ],
      _card(Icons.opacity, 'Alpha', _n(l.alpha), () => _num('Alpha (0 = invisível)', l.alpha, (v) => l.alpha = v, max: 1, decimals: 2, step: 0.05)),
      _card(l.visible ? Icons.visibility_outlined : Icons.visibility_off_outlined, l.visible ? 'Visível' : 'Escondida', '', () => _change(() => l.visible = !l.visible)),
      _card(l.locked ? Icons.lock_outline : Icons.lock_open, l.locked ? 'Travada' : 'Solta', '', () => _change(() => l.locked = !l.locked)),
      _card(Icons.badge_outlined, 'Nome', l.name, () async {
        await pickText(context, 'Nome da camada', l.name, (v) {
          if (v.trim().isEmpty) return 'Escreva um nome';
          _change(() => l.name = v.trim());
          return null;
        });
      }),
      _card(Icons.copy, 'Duplicar', '', () => _change(() {
            m.layers.insert(_sel! + 1, l.copy()..name = '${l.name} 2'..x += 10..y += 10);
            _sel = _sel! + 1;
          })),
    ];
  }

  /// Mexer num valor aqui grava o quadro-chave no instante mostrado.
  void _setKey(MotionLayer l, void Function(MotionKey k) f) => _change(() {
        final t = _time.value, now = l.at(t);
        if (l.keys.isEmpty && t > 0) l.putKey(MotionKey(0));
        final k = MotionKey(t, x: now.x, y: now.y, s: now.s, r: now.r, a: now.a, curve: now.curve);
        f(k);
        l.putKey(k);
      });

  List<Widget> _movement(MotionLayer l) {
    final k = l.at(_time.value);
    final here = l.keys.where((x) => (x.t - _time.value).abs() < 20).firstOrNull;
    return [
      _card(Icons.animation, 'Movimento', l.keys.isEmpty ? 'parado' : '${l.keys.length} quadro(s)', () async {
        final v = await pickChoice(context, 'Movimento', {for (final x in MotionLayer.moves) x: x}, '', icon: Icons.animation);
        if (v == null) return;
        _change(() => l.applyMove(v, m.duration));
        if (_ticker.isActive) _ticker.stop();
        _time.value = 0;
        _play();
      }, accent: true),
      _card(Icons.timer_outlined, 'Duração', '${_n(m.duration / 1000)} s', () => _num('Duração da animação', m.duration / 1000, (v) {
            m.setDuration((v * 1000).round());
            _time.value = _time.value.clamp(0, m.duration);
          }, min: 0.3, max: 10, hardMax: 20, decimals: 1, step: 0.1, unit: 's')),
      _card(here == null ? Icons.add_circle_outline : Icons.remove_circle_outline, here == null ? 'Marcar quadro' : 'Tirar quadro', '${_n(_time.value / 1000)} s',
          () => here == null ? _setKey(l, (_) {}) : _change(() => l.keys.remove(here))),
      _card(Icons.east, 'Mover X', '${_n(k.x)}dp', () => _num('Mover na horizontal', k.x, (v) => _setKeyIn(l, (q) => q.x = v), min: -300, max: 300, hardMin: -2000, hardMax: 2000, unit: 'dp')),
      _card(Icons.south, 'Mover Y', '${_n(k.y)}dp', () => _num('Mover na vertical', k.y, (v) => _setKeyIn(l, (q) => q.y = v), min: -300, max: 300, hardMin: -2000, hardMax: 2000, unit: 'dp')),
      _card(Icons.open_in_full, 'Ampliar', _n(k.s), () => _num('Ampliar (1 = normal)', k.s, (v) => _setKeyIn(l, (q) => q.s = v), max: 3, hardMax: 20, decimals: 2, step: 0.05)),
      _card(Icons.rotate_right, 'Girar', '${_n(k.r)}°', () => _num('Girar', k.r, (v) => _setKeyIn(l, (q) => q.r = v), min: -360, max: 360, hardMin: -3600, hardMax: 3600, unit: '°')),
      _card(Icons.opacity, 'Opacidade', _n(k.a), () => _num('Opacidade', k.a, (v) => _setKeyIn(l, (q) => q.a = v), max: 1, decimals: 2, step: 0.05)),
      for (final q in l.keys)
        _card(Icons.radio_button_checked, 'Quadro', '${_n(q.t / 1000)} s', () => _seek(q.t.toDouble()), accent: q == here),
    ];
  }

  /// Igual a [_setKey], para quando o "desfazer" já foi guardado por [_num].
  void _setKeyIn(MotionLayer l, void Function(MotionKey k) f) {
    final t = _time.value, now = l.at(t);
    if (l.keys.isEmpty && t > 0) l.putKey(MotionKey(0));
    final k = MotionKey(t, x: now.x, y: now.y, s: now.s, r: now.r, a: now.a, curve: now.curve);
    f(k);
    l.putKey(k);
  }

  /// Quadro cuja chegada a aba Curva edita: o próximo depois do instante mostrado.
  MotionKey? _curveKey(MotionLayer l) => l.keys.length < 2 ? null : l.keys.skip(1).where((k) => k.t >= _time.value - 20).firstOrNull ?? l.keys.last;

  Widget _curve(MotionLayer l) {
    final k = _curveKey(l);
    if (k == null) {
      return const Padding(padding: EdgeInsets.all(20), child: Text('Escolha um movimento primeiro. A curva diz se a camada chega devagar, rápido ou quicando.'));
    }
    return ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 12), children: [
      SizedBox(
        height: 40,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final e in MotionCurve.presets.entries)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                key: ValueKey('curva_${e.key}'),
                label: Text(e.key, style: const TextStyle(fontSize: 12)),
                visualDensity: VisualDensity.compact,
                selected: k.curve == e.value,
                onSelected: (_) => _change(() => k.curve = e.value),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 6),
      CurveEditor(
        key: const ValueKey('curveEditor'),
        curve: k.curve,
        onStart: _snap,
        onChanged: (c) => setState(() {
          k.curve = c;
          _rev++;
        }),
      ),
      const SizedBox(height: 4),
      Text('Chegada no quadro de ${_n(k.t / 1000)} s', style: Theme.of(context).textTheme.bodySmall),
    ]);
  }

  IconData _kindIcon(MotionKind k) => switch (k) {
        MotionKind.background => Icons.wallpaper,
        MotionKind.shape => Icons.interests_outlined,
        MotionKind.glow => Icons.blur_circular,
        MotionKind.text => Icons.text_fields,
        MotionKind.image => Icons.image_outlined,
        MotionKind.draw => Icons.draw_outlined,
      };

  Widget _panel() {
    final cs = Theme.of(context).colorScheme;
    final l = _layer;
    IconButton act(IconData i, String tip, VoidCallback? f) => IconButton(tooltip: tip, visualDensity: VisualDensity.compact, icon: Icon(i, size: 20), onPressed: f);
    return Material(
      color: cs.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 4, 0),
            child: Row(children: [
              Icon(l == null ? Icons.layers_outlined : _kindIcon(l.kind), size: 18, color: cs.primary),
              const SizedBox(width: 6),
              Expanded(
                child: PopupMenuButton<int>(
                  key: const ValueKey('pickLayer'),
                  tooltip: 'Escolher camada',
                  onSelected: (i) => setState(() {
                    _sel = i;
                    _drawing = false;
                  }),
                  itemBuilder: (_) => [
                    // a da frente primeiro
                    for (var i = m.layers.length - 1; i >= 0; i--)
                      PopupMenuItem(
                        value: i,
                        child: Row(children: [
                          Icon(_kindIcon(m.layers[i].kind), size: 18),
                          const SizedBox(width: 8),
                          Flexible(child: Text(m.layers[i].name, style: TextStyle(fontWeight: i == _sel ? FontWeight.bold : FontWeight.normal))),
                        ]),
                      ),
                  ],
                  child: Row(children: [
                    Flexible(child: Text(l?.name ?? 'Sem camadas', style: const TextStyle(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis)),
                    const Icon(Icons.arrow_drop_down),
                  ]),
                ),
              ),
              act(Icons.add, 'Nova camada', _add),
              act(Icons.arrow_upward, 'Trazer para a frente', l == null ? null : () => _moveLayer(1)),
              act(Icons.arrow_downward, 'Mandar para trás', l == null ? null : () => _moveLayer(-1)),
              act(
                Icons.delete_outline,
                'Excluir camada',
                l == null
                    ? null
                    : () => _change(() {
                          m.layers.removeAt(_sel!);
                          _sel = m.layers.isEmpty ? null : (_sel! - 1).clamp(0, m.layers.length - 1);
                          _drawing = false;
                        }),
              ),
            ]),
          ),
          if (l != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(children: [
                for (final (i, t) in const [(0, 'Básico'), (1, 'Movimento'), (2, 'Curva')])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      key: ValueKey('animTab$i'),
                      label: Text(t, style: const TextStyle(fontSize: 12)),
                      selected: _tab == i,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      shape: const StadiumBorder(),
                      side: BorderSide.none,
                      onSelected: (_) => setState(() => _tab = i),
                    ),
                  ),
              ]),
            ),
            SizedBox(
              height: _tab == 2 ? 250 : 96,
              child: _tab == 2
                  ? _curve(l)
                  // os valores do quadro seguem o tempo mostrado
                  : ValueListenableBuilder(
                      valueListenable: _time,
                      builder: (_, _, _) => ListView(
                        key: ValueKey('animProps$_tab'),
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(5, 2, 5, 6),
                        children: _tab == 0 ? _basic(l) : _movement(l),
                      ),
                    ),
            ),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.name ?? 'Nova animação'),
          actions: [
            IconButton(tooltip: 'Desfazer', onPressed: _undo.isEmpty ? null : () => _swap(_undo, _redo), icon: const Icon(Icons.undo)),
            IconButton(tooltip: 'Refazer', onPressed: _redo.isEmpty ? null : () => _swap(_redo, _undo), icon: const Icon(Icons.redo)),
            IconButton(
              tooltip: 'Altura da animação',
              onPressed: () => _num('Altura (a largura é sempre a da tela)', m.height, (v) => m.height = v, min: 40, max: 640, unit: 'dp'),
              icon: const Icon(Icons.height),
            ),
            IconButton(key: const ValueKey('animSave'), tooltip: 'Salvar', onPressed: _save, icon: const Icon(Icons.save_outlined)),
          ],
        ),
        body: Column(children: [
          Expanded(
            child: Container(
              color: cs.surfaceContainerHighest,
              padding: const EdgeInsets.all(12),
              alignment: Alignment.center,
              child: AspectRatio(
                aspectRatio: Motion.width / m.height,
                child: LayoutBuilder(builder: (ctx, box) {
                  final size = box.biggest;
                  return GestureDetector(
                    key: const ValueKey('animStage'),
                    onTapUp: (d) {
                      if (_drawing) return;
                      final h = MotionPainter.hit(m, _toStage(d.localPosition, size), _time.value, p);
                      if (h != null) setState(() => _sel = m.layers.indexOf(h));
                    },
                    onScaleStart: (d) => _start(d, size),
                    onScaleUpdate: (d) => _update(d, size),
                    onScaleEnd: (_) => setState(() {
                      _stroke = null;
                      _dragging = false;
                    }),
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: p.darkTheme ? const Color(0xFF121212) : Colors.white, border: Border.all(color: cs.outlineVariant)),
                      child: CustomPaint(
                        size: size,
                        painter: MotionPainter(m, _time, project: p, revision: _rev, selected: _ticker.isActive || _drawing ? null : _layer),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(children: [
              IconButton(
                key: const ValueKey('animPlay'),
                tooltip: _ticker.isActive ? 'Pausar' : 'Tocar',
                onPressed: _play,
                icon: Icon(_ticker.isActive ? Icons.pause : Icons.play_arrow),
              ),
              Expanded(
                child: ValueListenableBuilder(
                  valueListenable: _time,
                  builder: (_, t, _) => Slider(
                    key: const ValueKey('animTime'),
                    value: t.clamp(0, m.duration).toDouble(),
                    max: m.duration.toDouble(),
                    onChanged: _seek,
                  ),
                ),
              ),
              ValueListenableBuilder(valueListenable: _time, builder: (_, t, _) => SizedBox(width: 44, child: Text('${(t / 1000).toStringAsFixed(1)} s'))),
              IconButton(
                key: const ValueKey('animLoop'),
                tooltip: m.loop ? 'Repete sempre' : 'Toca uma vez',
                onPressed: () => _change(() => m.loop = !m.loop),
                icon: Icon(m.loop ? Icons.repeat : Icons.repeat_one, color: m.loop ? cs.primary : null),
              ),
            ]),
          ),
          _panel(),
        ]),
      ),
    );
  }
}

/// Os quatro cantos da forma.
class _CornersDialog extends StatefulWidget {
  const _CornersDialog(this.corners);
  final List<double> corners;

  @override
  State<_CornersDialog> createState() => _CornersDialogState();
}

class _CornersDialogState extends State<_CornersDialog> {
  late final v = [...widget.corners];
  late bool same = v.every((c) => c == v.first);

  @override
  Widget build(BuildContext context) {
    const names = ['Cima à esquerda', 'Cima à direita', 'Baixo à direita', 'Baixo à esquerda'];
    Widget row(String label, double x, ValueChanged<double> f) => Row(children: [
          SizedBox(width: 96, child: Text(label, style: const TextStyle(fontSize: 12))),
          Expanded(child: Slider(value: x.clamp(0, 100).toDouble(), max: 100, divisions: 100, onChanged: (n) => setState(() => f(n)))),
          SizedBox(width: 26, child: Text('${x.round()}')),
        ]);
    return PropDialog(
      title: 'Cantos',
      icon: Icons.rounded_corner,
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        TextButton(onPressed: () => Navigator.pop(context, v), child: const Text('Salvar')),
      ],
      child: SingleChildScrollView(
        child: Column(children: [
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Todos iguais'), value: same, onChanged: (x) => setState(() => same = x)),
          if (same)
            row('Todos', v.first, (n) => v.fillRange(0, 4, n))
          else
            for (var i = 0; i < 4; i++) row(names[i], v[i], (n) => v[i] = n),
        ]),
      ),
    );
  }
}

/// Ícones prontos que podem entrar numa animação.
const motionIcons = <String, IconData>{
  'estrela': Icons.star,
  'coracao': Icons.favorite,
  'casa': Icons.home,
  'pessoa': Icons.person,
  'grupo': Icons.groups,
  'carrinho': Icons.shopping_cart,
  'sacola': Icons.shopping_bag,
  'etiqueta': Icons.sell,
  'presente': Icons.card_giftcard,
  'sino': Icons.notifications,
  'mensagem': Icons.chat,
  'email': Icons.email,
  'telefone': Icons.phone,
  'local': Icons.place,
  'relogio': Icons.schedule,
  'calendario': Icons.event,
  'camera': Icons.photo_camera,
  'musica': Icons.music_note,
  'play': Icons.play_arrow,
  'jogo': Icons.sports_esports,
  'trofeu': Icons.emoji_events,
  'foguete': Icons.rocket_launch,
  'raio': Icons.bolt,
  'fogo': Icons.local_fire_department,
  'comida': Icons.restaurant,
  'cafe': Icons.local_cafe,
  'carro': Icons.directions_car,
  'livro': Icons.menu_book,
  'escola': Icons.school,
  'dinheiro': Icons.attach_money,
  'grafico': Icons.bar_chart,
  'cadeado': Icons.lock,
  'engrenagem': Icons.settings,
  'busca': Icons.search,
  'certo': Icons.check_circle,
  'mais': Icons.add_circle,
  'nuvem': Icons.cloud,
  'sol': Icons.wb_sunny,
  'pet': Icons.pets,
  'saude': Icons.health_and_safety,
};

/// Ícone como PNG transparente de 192 px (preto; a cor se põe na camada).
Future<List<int>> iconPng(IconData icon) async {
  final rec = ui.PictureRecorder();
  TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(fontFamily: icon.fontFamily, package: icon.fontPackage, fontSize: 192, height: 1, color: const Color(0xFF000000)),
    ),
  )
    ..layout()
    ..paint(Canvas(rec), Offset.zero);
  final img = await rec.endRecording().toImage(192, 192);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}
