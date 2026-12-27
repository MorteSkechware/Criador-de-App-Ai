import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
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
  bool _pen = false, _saving = false;
  late int _penColor = _ink;
  double _penWidth = 5;
  MotionStroke? _stroke;
  final _undo = <String>[], _redo = <String>[];

  /// Cor que aparece no palco (tema claro ou escuro).
  int get _ink => p.darkTheme ? 0xFFFFFFFF : 0xFF212121;

  /// Só desenha com uma camada de traço escolhida (excluir ou desfazer não deixa o palco preso no lápis).
  bool get _drawing => _pen && _layer?.kind == MotionKind.draw;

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
    _noteTimer?.cancel();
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
    if (_saving) return false; // toque duplo em Salvar criava duas
    if (m.layers.where((l) => l.visible).isEmpty) {
      _say('Adicione alguma coisa antes de salvar.');
      return false;
    }
    _saving = true;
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
    if (m.encode() == _saved || m.layers.isEmpty) return Navigator.pop(context);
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
    final k = await _pickKind();
    if (k == null || !mounted) return;
    final kind = MotionKind.values.byName(k);
    // um segundo fundo ficava escondido atrás do primeiro: melhor levar à cor do que já existe
    final back = m.layers.indexWhere((l) => l.kind == MotionKind.background);
    if (kind == MotionKind.background && back >= 0) {
      setState(() {
        _sel = back;
        _tab = 1;
      });
      return _say('A animação já tem fundo. Escolha a cor dele aqui embaixo.');
    }
    final l = MotionLayer(kind: kind, name: kind.label);
    switch (kind) {
      case MotionKind.text:
        l
          ..text = 'Texto'
          ..c1 = _ink
          ..c3 = _ink;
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
      _pen = kind == MotionKind.draw;
      _tab = 0;
    });
    await _assets();
    if (kind == MotionKind.text && mounted) await _editText(l);
  }

  /// Aviso na linha de dica (um balão embaixo cobriria os botões do painel).
  String? _note;
  Timer? _noteTimer;
  void _say(String t) {
    _noteTimer?.cancel();
    _noteTimer = Timer(const Duration(seconds: 4), () => setState(() => _note = null));
    setState(() => _note = t);
  }

  static const _kindHelp = <MotionKind, String>{
    MotionKind.background: 'A cor ou o degradê de trás',
    MotionKind.shape: 'Retângulo, cartão ou bolinha',
    MotionKind.glow: 'Mancha de cor que some nas bordas',
    MotionKind.text: 'Título, frase ou número',
    MotionKind.image: 'Foto do projeto ou ícone pronto',
    MotionKind.draw: 'Desenhar com o dedo',
  };

  Future<String?> _pickKind() => showDialog<String>(
    context: context,
    builder: (ctx) => PropDialog(
      title: 'O que você quer colocar?',
      icon: Icons.add,
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar'))],
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final k in const [MotionKind.text, MotionKind.shape, MotionKind.image, MotionKind.background, MotionKind.glow, MotionKind.draw])
              ListTile(
                key: ValueKey('nova_${k.name}'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: Icon(_kindIcon(k)),
                title: Text(k.label),
                subtitle: Text(_kindHelp[k]!),
                onTap: () => Navigator.pop(ctx, k.name),
              ),
          ],
        ),
      ),
    ),
  );

  Future<void> _editText(MotionLayer l) => pickText(
    context,
    'Texto',
    l.text,
    (v) {
      _change(() => l.text = v);
      return null;
    },
    lines: 3,
    icon: Icons.text_fields,
  );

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
          child: Wrap(
            children: [
              for (final e in motionIcons.entries)
                IconButton(key: ValueKey('icon_${e.key}'), tooltip: e.key, icon: Icon(e.value), onPressed: () => Navigator.pop(ctx, e.key)),
            ],
          ),
        ),
      ),
    );
    if (icon == null) return null;
    final name = 'ic_anim_$icon';
    p.images[name] ??= base64Encode(await iconPng(motionIcons[icon]!));
    return name;
  }

  void _duplicate() => _change(() {
    m.layers.insert(
      _sel! + 1,
      _layer!.copy()
        ..name = '${_layer!.name.replaceFirst(RegExp(r' \(cópia\)$'), '')} (cópia)'
        ..locked = false
        ..x += 10
        ..y += 10,
    );
    _sel = _sel! + 1;
  });

  void _remove(int i) => _change(() {
    final now = _layer;
    m.layers.removeAt(i);
    final at = now == null ? -1 : m.layers.indexOf(now);
    _sel = at >= 0 ? at : (m.layers.isEmpty ? null : (i - 1).clamp(0, m.layers.length - 1));
    _pen = false;
  });

  /// Todas as camadas: escolher, esconder, travar e arrastar para mudar a ordem.
  Future<void> _layers() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        void edit(VoidCallback f) {
          _change(f);
          set(() {});
        }

        // a da frente em cima
        final list = m.layers.reversed.toList();
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Camadas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500)),
              const Text('A de cima fica na frente. Arraste pelo ≡ para trocar a ordem.', style: TextStyle(fontSize: 12)),
              Flexible(
                child: ReorderableListView(
                  shrinkWrap: true,
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.only(bottom: 16),
                  onReorderItem: (a, b) => edit(() {
                    final now = _layer;
                    list.insert(b, list.removeAt(a));
                    m.layers = list.reversed.toList();
                    _sel = now == null ? null : m.layers.indexOf(now);
                  }),
                  children: [
                    for (final (i, l) in list.indexed)
                      ListTile(
                        key: ObjectKey(l),
                        selected: l == _layer,
                        leading: Icon(_kindIcon(l.kind)),
                        title: Text(l.kind == MotionKind.text ? l.text.split('\n').first : l.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: () {
                          setState(() {
                            _sel = m.layers.indexOf(l);
                            _pen = false;
                          });
                          Navigator.pop(ctx);
                        },
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: l.visible ? 'Esconder' : 'Mostrar',
                              icon: Icon(l.visible ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
                              onPressed: () => edit(() => l.visible = !l.visible),
                            ),
                            IconButton(
                              tooltip: l.locked ? 'Destravar' : 'Travar no lugar',
                              icon: Icon(l.locked ? Icons.lock_outline : Icons.lock_open, size: 20),
                              onPressed: () => edit(() => l.locked = !l.locked),
                            ),
                            ReorderableDragStartListener(
                              index: i,
                              child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );

  // ---------------------------------------------------------------- palco
  double _s0 = 1, _r0 = 0;
  bool _dragging = false, _snapped = false, _guideX = false, _guideY = false;
  int _fingers = 0;

  /// Onde o dedo tocou, e onde a camada estaria sem o encaixe no meio.
  Offset _down = Offset.zero, _free = Offset.zero;

  Offset _toStage(Offset o, Size s) => (o - s.center(Offset.zero)) / MotionPainter.scaleFor(m, s);

  void _tap(Size size) {
    final h = MotionPainter.hit(m, _toStage(_down, size), _time.value, p);
    if (h == null) {
      // tocar no vazio escolhe o fundo, que é travado para não sair do lugar
      final back = m.layers.indexWhere((l) => l.kind == MotionKind.background);
      if (back >= 0) setState(() => _sel = back);
      return;
    }
    if (h == _layer && h.kind == MotionKind.text) {
      _editText(h);
      return;
    }
    setState(() => _sel = m.layers.indexOf(h));
  }

  void _start(Size size) {
    if (_ticker.isActive) _ticker.stop();
    final now = _layer, free = now != null && !now.locked && now.visible && now.kind != MotionKind.background;
    // vale o ponto do toque (o gesto só começa depois de andar um pouco, já fora de uma peça pequena);
    // com dois dedos mexe na escolhida, mesmo que eles não caibam em cima dela
    final hit = _fingers > 1 && free ? now : MotionPainter.hit(m, _toStage(_down, size), _time.value, p, first: free ? now : null);
    if (hit != null) _sel = m.layers.indexOf(hit);
    _dragging = hit != null;
    _snapped = false;
    final l = _layer;
    if (_dragging && l != null) {
      _s0 = l.scale;
      _r0 = l.rotation;
      _free = Offset(l.x, l.y);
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
    if (!_dragging) return;
    if (!_snapped) _snap(); // só guarda o desfazer quando algo muda de verdade
    _snapped = true;
    final l = _layer!, f = MotionPainter.scaleFor(m, size);
    setState(() {
      _free += d.focalPointDelta / f;
      // encaixa no meio do palco
      _guideX = _free.dx.abs() < 5;
      _guideY = _free.dy.abs() < 5;
      l
        ..x = _guideX ? 0 : _free.dx
        ..y = _guideY ? 0 : _free.dy;
      if (d.pointerCount > 1) {
        l
          ..scale = (_s0 * d.scale).clamp(0.05, 10).toDouble()
          ..rotation = _r0 + d.rotation * 180 / math.pi;
      }
      _rev++;
    });
  }

  // o lápis segue o dedo desde o toque, sem esperar o gesto de arrastar
  int? _penPointer;
  void _penDown(PointerDownEvent e, Size size) {
    if (!_drawing || _penPointer != null) return;
    if (_ticker.isActive) _ticker.stop();
    _penPointer = e.pointer;
    _snap();
    final l = _layer!;
    setState(() {
      l.strokes.add(_stroke = MotionStroke(_local(l, _toStage(e.localPosition, size)), color: _penColor, width: _penWidth));
      _rev++;
    });
  }

  void _penMove(PointerMoveEvent e, Size size) {
    if (_stroke == null || e.pointer != _penPointer || _layer == null) return;
    final q = _local(_layer!, _toStage(e.localPosition, size));
    final v = _stroke!.points;
    // pontos muito juntos só deixam o app pesado
    if ((q[0] - v[v.length - 2]).abs() + (q[1] - v.last).abs() < 2 || v.length > 1600) return;
    setState(() {
      v.addAll(q);
      _rev++;
    });
  }

  void _penUp(int pointer) {
    if (pointer != _penPointer) return;
    _penPointer = null;
    _stroke = null;
  }

  // ---------------------------------------------------------------- propriedades
  Future<void> _num(
    String label,
    double v,
    void Function(double) set, {
    double min = 0,
    double max = 100,
    double? hardMin,
    double? hardMax,
    int decimals = 0,
    double? step,
    String unit = '',
    IconData? icon,
  }) async {
    final r = await pickNumber(
      context,
      title: label,
      value: v,
      min: min,
      max: max,
      hardMin: hardMin ?? min,
      hardMax: hardMax ?? max,
      decimals: decimals,
      step: step,
      unit: unit,
      icon: icon,
    );
    if (r?.value != null) _change(() => set(r!.value!));
  }

  Future<void> _color(int v, void Function(int) set) async {
    final r = await showProColorPicker(context, value: v, project: p);
    if (r != null) _change(() => set(r == proTransparent ? 0 : r));
  }

  String _n(double v) => v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  String _cn(int c) => c == 0 ? 'NONE' : CodeGen.hex(c);

  Widget _card(IconData i, String label, String value, VoidCallback tap, {bool accent = false, List<int>? colors}) =>
      PropCard(i, label, value, tap, accent: accent, tapKey: ValueKey('anim_$label'), colors: colors == null ? null : [for (final c in colors) Color(c)]);

  /// O que a camada é: texto, imagem, formato, tamanho.
  List<Widget> _basic(MotionLayer l) {
    final k = l.kind;
    return [
      if (k == MotionKind.text) ...[
        _card(Icons.text_fields, 'Texto', l.text, () => _editText(l), accent: true),
        _card(
          Icons.format_size,
          'Tamanho',
          '${_n(l.size)}sp',
          () => _num('Tamanho do texto', l.size, (v) => l.size = v, min: 8, max: 80, hardMin: 4, hardMax: 200, unit: 'sp'),
        ),
        _card(Icons.font_download_outlined, 'Fonte', l.font.startsWith('projeto:') ? l.font.substring(8) : MotionLayer.fonts[l.font] ?? l.font, () async {
          final v = await pickChoice(
            context,
            'Fonte',
            {...MotionLayer.fonts, for (final n in p.fonts.keys) 'projeto:$n': n},
            l.font,
            icon: Icons.font_download_outlined,
          );
          if (v == null) return;
          _change(() => l.font = v);
          await _assets();
        }),
        _card(Icons.format_paint_outlined, 'Estilo', l.bold ? (l.italic ? 'negrito+itálico' : 'negrito') : (l.italic ? 'itálico' : 'normal'), () async {
          final v = await pickChoice(context, 'Estilo do texto', const {
            'n': 'normal',
            'b': 'negrito',
            'i': 'itálico',
            'bi': 'negrito + itálico',
          }, '${l.bold ? 'b' : ''}${l.italic ? 'i' : ''}'.padRight(1, 'n'));
          if (v != null) {
            _change(
              () => l
                ..bold = v.contains('b')
                ..italic = v.contains('i'),
            );
          }
        }),
        _card(
          Icons.space_bar,
          'Entre letras',
          _n(l.spacing),
          () => _num('Espaço entre letras', l.spacing, (v) => l.spacing = v, max: 1, decimals: 2, step: 0.02),
        ),
      ],
      if (k == MotionKind.image)
        _card(Icons.image_outlined, 'Imagem', l.image, () async {
          final n = await _pickImage(l.image);
          if (n == null) return;
          _change(() => l.image = n);
          await _assets();
        }, accent: true),
      if (k == MotionKind.draw) ...[
        _card(_drawing ? Icons.check : Icons.draw_outlined, _drawing ? 'Parar' : 'Desenhar', '', () => setState(() => _pen = !_drawing), accent: _drawing),
        _card(Icons.format_color_text, 'Cor do lápis', _cn(_penColor), () async {
          final r = await showProColorPicker(context, value: _penColor, project: p, transparent: false);
          if (r != null && r != 0) setState(() => _penColor = r);
        }, colors: [_penColor]),
        _card(Icons.line_weight, 'Espessura', '${_n(_penWidth)}dp', () => _num('Espessura', _penWidth, (v) => _penWidth = v, min: 1, max: 40)),
        _card(Icons.backspace_outlined, 'Limpar', '${l.strokes.length} traço(s)', () => _change(l.strokes.clear)),
      ],
      if (k == MotionKind.shape) ...[
        _card(Icons.interests_outlined, 'Formato', l.oval ? 'oval' : 'retângulo', () => _change(() => l.oval = !l.oval)),
        if (!l.oval)
          _card(
            Icons.rounded_corner,
            'Cantos',
            l.corners.every((c) => c == l.corners.first) ? '${_n(l.corners.first)}dp' : l.corners.map(_n).join(' '),
            () async {
              final r = await showDialog<List<double>>(context: context, builder: (_) => _CornersDialog(l.corners));
              if (r != null) _change(() => l.corners = r);
            },
          ),
      ],
      if (k == MotionKind.shape || k == MotionKind.glow || k == MotionKind.image) ...[
        _card(
          Icons.width_normal_outlined,
          'Largura',
          '${_n(l.w)}dp',
          () => _num('Largura', l.w, (v) => l.w = v, min: 4, max: 320, hardMin: 1, hardMax: 4000, unit: 'dp'),
        ),
        _card(Icons.height, 'Altura', '${_n(l.h)}dp', () => _num('Altura', l.h, (v) => l.h = v, min: 4, max: 320, hardMin: 1, hardMax: 4000, unit: 'dp')),
      ],
      if (k == MotionKind.background) _card(Icons.palette_outlined, 'Mudar a cor', _cn(l.c1), () => setState(() => _tab = 1), accent: true, colors: _swatch(l)),
      if (k == MotionKind.background || k == MotionKind.draw || k == MotionKind.glow) _card(Icons.height, 'Altura do palco', '${_n(m.height)}dp', _stageHeight),
      _card(Icons.badge_outlined, 'Nome', l.name, () async {
        await pickText(context, 'Nome da camada', l.name, (v) {
          if (v.trim().isEmpty) return 'Escreva um nome';
          _change(() => l.name = v.trim());
          return null;
        });
      }),
      _card(Icons.copy, 'Duplicar', '', _duplicate),
    ];
  }

  Future<void> _stageHeight() => _num('Altura (a largura é sempre a da tela)', m.height, (v) => m.height = v, min: 40, max: 640, unit: 'dp');

  List<int> _swatch(MotionLayer l) => l.isGradient ? [l.c1, if (l.c2 != 0) l.c2, l.c3] : [l.c1, l.c1];

  /// Cor lisa ou degradê, borda e sombra.
  List<Widget> _colors(MotionLayer l) {
    final k = l.kind;
    final fill = k == MotionKind.background || k == MotionKind.shape || k == MotionKind.text;
    return [
      if (k == MotionKind.draw) const Padding(padding: EdgeInsets.all(16), child: Text('A cor do lápis fica na aba Básico.')),
      if (k == MotionKind.image)
        _card(
          Icons.format_color_fill,
          'Cor por cima',
          l.tint == 0 ? 'a da imagem' : _cn(l.tint),
          () => _color(l.tint, (c) => l.tint = c),
          colors: l.tint == 0 ? null : [l.tint],
        ),
      if (k == MotionKind.glow) _card(Icons.palette_outlined, 'Cor', _cn(l.c1), () => _color(l.c1, (c) => l.c1 = c), colors: [l.c1]),
      if (fill) ...[
        // uma cor só pinta tudo; antes eram duas para trocar, e parecia que não mudava
        _card(
          Icons.palette_outlined,
          'Cor',
          l.isGradient ? 'uma só' : _cn(l.c1),
          () => _color(
            l.c1,
            (c) => l
              ..c1 = c
              ..c2 = 0
              ..c3 = c,
          ),
          colors: [l.c1],
          accent: !l.isGradient,
        ),
        _card(
          Icons.gradient,
          'Degradê',
          l.isGradient ? 'ligado' : 'escolher',
          () => _pickGradient(l),
          accent: l.isGradient,
          colors: l.isGradient ? _swatch(l) : const [0xFF1976D2, 0xFF00ACC1],
        ),
        if (l.isGradient) ...[
          _card(Icons.palette_outlined, 'Cor inicial', _cn(l.c1), () => _color(l.c1, (c) => l.c1 = c), colors: [l.c1]),
          _card(Icons.palette_outlined, 'Cor do meio', l.c2 == 0 ? 'sem' : _cn(l.c2), () => _color(l.c2, (c) => l.c2 = c), colors: l.c2 == 0 ? null : [l.c2]),
          _card(Icons.palette_outlined, 'Cor final', _cn(l.c3), () => _color(l.c3, (c) => l.c3 = c), colors: [l.c3]),
          _card(Icons.south_east, 'Direção', MotionLayer.directions[l.dir]!, () async {
            final v = await pickChoice(context, 'Direção do degradê', MotionLayer.directions, l.dir);
            if (v != null) _change(() => l.dir = v);
          }),
        ],
      ],
      if (k == MotionKind.shape || k == MotionKind.text) ...[
        _card(
          Icons.border_style,
          k == MotionKind.text ? 'Contorno' : 'Borda',
          '${_n(l.stroke)}dp',
          () => _num('Borda', l.stroke, (v) => l.stroke = v, max: 12, hardMax: 40, decimals: 1, step: 0.5, unit: 'dp'),
        ),
        _card(Icons.border_color_outlined, 'Cor da borda', _cn(l.strokeColor), () => _color(l.strokeColor, (c) => l.strokeColor = c), colors: [l.strokeColor]),
      ],
      if (k == MotionKind.text) ...[
        _card(Icons.layers_outlined, 'Sombra', _n(l.shadow), () => _num('Sombra', l.shadow, (v) => l.shadow = v, max: 25)),
        _card(Icons.format_color_fill, 'Cor da sombra', _cn(l.shadowColor), () => _color(l.shadowColor, (c) => l.shadowColor = c), colors: [l.shadowColor]),
      ],
      _card(
        Icons.opacity,
        'Transparência',
        '${(100 - l.alpha * 100).round()}%',
        () => _num('Transparência', 100 - l.alpha * 100, (v) => l.alpha = 1 - v / 100, max: 100, step: 5, unit: '%'),
      ),
    ];
  }

  Future<void> _pickGradient(MotionLayer l) async {
    final all = {...Motion.gradients, 'Cor do app': (p.color, Motion.shade(p.color, 0.6))};
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => PropDialog(
        title: 'Degradê',
        icon: Icons.gradient,
        actions: [
          if (l.isGradient) TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('Sem degradê')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        ],
        child: SingleChildScrollView(
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in all.entries)
                InkWell(
                  key: ValueKey('degrade_${e.key}'),
                  onTap: () => Navigator.pop(ctx, e.key),
                  child: SizedBox(
                    width: 82,
                    child: Column(
                      children: [
                        Container(
                          height: 44,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Theme.of(ctx).colorScheme.outlineVariant),
                            gradient: LinearGradient(colors: [Color(e.value.$1), Color(e.value.$2)]),
                          ),
                        ),
                        Text(e.key, style: const TextStyle(fontSize: 11), overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (v == null) return;
    _change(() {
      l.c2 = 0;
      if (v.isEmpty) {
        l.c3 = l.c1;
      } else {
        l
          ..c1 = all[v]!.$1
          ..c3 = all[v]!.$2;
      }
    });
  }

  List<Widget> _position(MotionLayer l) => l.kind == MotionKind.background
      ? [
          const Padding(padding: EdgeInsets.all(16), child: Text('O fundo ocupa o palco inteiro.')),
          _card(Icons.height, 'Altura do palco', '${_n(m.height)}dp', _stageHeight),
        ]
      : [
          _card(
            Icons.filter_center_focus,
            'Pôr no meio',
            '',
            () => _change(
              () => l
                ..x = 0
                ..y = 0,
            ),
            accent: true,
          ),
          _card(
            Icons.east,
            'Posição X',
            '${_n(l.x)}dp',
            () => _num('Posição X (0 = meio)', l.x, (v) => l.x = v, min: -160, max: 160, hardMin: -2000, hardMax: 2000, unit: 'dp'),
          ),
          _card(
            Icons.south,
            'Posição Y',
            '${_n(l.y)}dp',
            () => _num('Posição Y (0 = meio)', l.y, (v) => l.y = v, min: -160, max: 160, hardMin: -2000, hardMax: 2000, unit: 'dp'),
          ),
          _card(
            Icons.open_in_full,
            'Escala',
            _n(l.scale),
            () => _num('Escala', l.scale, (v) => l.scale = v, min: 0.1, max: 3, hardMin: 0.05, hardMax: 10, decimals: 2, step: 0.05),
          ),
          _card(Icons.rotate_right, 'Rotação', '${_n(l.rotation)}°', () => _num('Rotação', l.rotation, (v) => l.rotation = v, min: -180, max: 180, unit: '°')),
        ];

  /// Mexer num valor aqui grava o quadro-chave no instante mostrado.
  void _setKey(MotionLayer l, void Function(MotionKey k) f) => _change(() {
    final t = _time.value, now = l.at(t);
    if (l.keys.isEmpty && t > 0) l.putKey(MotionKey(0));
    final k = MotionKey(t, x: now.x, y: now.y, s: now.s, r: now.r, a: now.a, curve: now.curve);
    f(k);
    l.putKey(k);
  });

  static const _moveIcons = <String, IconData>{
    'Parado': Icons.block,
    'Aparecer': Icons.blur_on,
    'Zoom': Icons.zoom_in,
    'Deslizar': Icons.keyboard_double_arrow_right,
    'Quicar': Icons.sports_basketball_outlined,
    'Girar': Icons.rotate_right,
    'Pulsar': Icons.favorite_border,
    'Flutuar': Icons.waves,
  };

  /// Movimentos prontos: um toque aplica e já mostra.
  List<Widget> _movement(MotionLayer l) {
    final now = l.moveName;
    return [
      for (final e in _moveIcons.entries)
        _card(e.value, e.key, '', () {
          _change(() => l.applyMove(e.key, m.duration));
          _replay();
        }, accent: now == e.key),
      if (l.keys.isNotEmpty) ...[
        _card(Icons.hourglass_empty, 'Começa em', '${_n(l.start / 1000)} s', () async {
          await _num(
            'Começa em',
            l.start / 1000,
            (v) => l.retime(start: (v * 1000).round(), duration: m.duration),
            max: m.duration / 1000,
            decimals: 1,
            step: 0.1,
            unit: 's',
          );
          _replay();
        }),
        _card(Icons.speed, 'Dura', '${_n(l.span / 1000)} s', () async {
          await _num(
            'Quanto dura o movimento',
            l.span / 1000,
            (v) => l.retime(span: (v * 1000).round(), duration: m.duration),
            min: math.min(0.1, m.duration / 1000),
            max: m.duration / 1000,
            decimals: 1,
            step: 0.1,
            unit: 's',
          );
          _replay();
        }),
      ],
      _card(
        Icons.timer_outlined,
        'Tempo total',
        '${_n(m.duration / 1000)} s',
        () => _num(
          'Tempo total da animação',
          m.duration / 1000,
          (v) {
            m.setDuration((v * 1000).round());
            _time.value = _time.value.clamp(0, m.duration);
          },
          min: 0.3,
          max: 10,
          hardMax: 20,
          decimals: 1,
          step: 0.1,
          unit: 's',
        ),
      ),
      _card(m.loop ? Icons.repeat : Icons.repeat_one, m.loop ? 'Repete sempre' : 'Toca uma vez', '', () => _change(() => m.loop = !m.loop)),
    ];
  }

  void _replay() {
    if (!mounted) return;
    if (_ticker.isActive) _ticker.stop();
    _time.value = 0;
    _play();
  }

  /// Quadros-chave: para quem quer montar o movimento na mão.
  List<Widget> _frames(MotionLayer l) {
    final k = l.at(_time.value);
    final here = l.keys.where((x) => (x.t - _time.value).abs() < 20).firstOrNull;
    return [
      _card(Icons.show_chart, 'Curva', _curveKey(l)?.curve.presetName ?? (l.keys.length < 2 ? 'sem movimento' : 'própria'), () => _curveSheet(l), accent: true),
      _card(
        here == null ? Icons.add_circle_outline : Icons.remove_circle_outline,
        here == null ? 'Marcar aqui' : 'Tirar marca',
        '${_n(_time.value / 1000)} s',
        () => here == null ? _setKey(l, (_) {}) : _change(() => l.keys.remove(here)),
      ),
      _card(
        Icons.east,
        'Mover X',
        '${_n(k.x)}dp',
        () => _num('Mover na horizontal', k.x, (v) => _setKeyIn(l, (q) => q.x = v), min: -300, max: 300, hardMin: -2000, hardMax: 2000, unit: 'dp'),
      ),
      _card(
        Icons.south,
        'Mover Y',
        '${_n(k.y)}dp',
        () => _num('Mover na vertical', k.y, (v) => _setKeyIn(l, (q) => q.y = v), min: -300, max: 300, hardMin: -2000, hardMax: 2000, unit: 'dp'),
      ),
      _card(
        Icons.open_in_full,
        'Ampliar',
        _n(k.s),
        () => _num('Ampliar (1 = normal)', k.s, (v) => _setKeyIn(l, (q) => q.s = v), max: 3, hardMax: 20, decimals: 2, step: 0.05),
      ),
      _card(
        Icons.rotate_right,
        'Girar',
        '${_n(k.r)}°',
        () => _num('Girar', k.r, (v) => _setKeyIn(l, (q) => q.r = v), min: -360, max: 360, hardMin: -3600, hardMax: 3600, unit: '°'),
      ),
      _card(Icons.opacity, 'Opacidade', _n(k.a), () => _num('Opacidade', k.a, (v) => _setKeyIn(l, (q) => q.a = v), max: 1, decimals: 2, step: 0.05)),
      for (final q in l.keys) _card(Icons.radio_button_checked, 'Marca', '${_n(q.t / 1000)} s', () => _seek(q.t.toDouble()), accent: q == here),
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

  Future<void> _curveSheet(MotionLayer l) async {
    final k = _curveKey(l);
    if (k == null) return _say('Escolha um movimento primeiro, na aba Movimento.');
    if (_ticker.isActive) _play();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Jeito de chegar', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500)),
                Text('Como a camada chega na marca de ${_n(k.t / 1000)} s. Toque num jeito pronto ou arraste os pontos.', style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final e in MotionCurve.presets.entries)
                      ChoiceChip(
                        key: ValueKey('curva_${e.key}'),
                        label: Text(e.key, style: const TextStyle(fontSize: 12)),
                        visualDensity: VisualDensity.compact,
                        selected: k.curve == e.value,
                        onSelected: (_) {
                          _change(() => k.curve = e.value);
                          set(() {});
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                CurveEditor(
                  key: const ValueKey('curveEditor'),
                  curve: k.curve,
                  onStart: _snap,
                  onChanged: (c) {
                    setState(() {
                      k.curve = c;
                      _rev++;
                    });
                    set(() {});
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    _replay();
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
    IconButton act(IconData i, String tip, VoidCallback? f) =>
        IconButton(tooltip: tip, visualDensity: VisualDensity.compact, icon: Icon(i, size: 20), onPressed: f);
    return Material(
      color: cs.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 4, 0),
              child: Row(
                children: [
                  Icon(l == null ? Icons.layers_outlined : _kindIcon(l.kind), size: 18, color: cs.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: InkWell(
                      key: const ValueKey('pickLayer'),
                      onTap: _layers,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                l?.name ?? 'Nada aqui ainda',
                                style: const TextStyle(fontWeight: FontWeight.w600),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const Icon(Icons.arrow_drop_down),
                          ],
                        ),
                      ),
                    ),
                  ),
                  act(Icons.layers_outlined, 'Camadas', _layers),
                  act(Icons.delete_outline, 'Excluir camada', l == null ? null : () => _remove(_sel!)),
                  // tela estreita ou letra grande: só o sinal de mais
                  if (MediaQuery.sizeOf(context).width / MediaQuery.textScalerOf(context).scale(1) < 340)
                    IconButton.filledTonal(key: const ValueKey('animAdd'), tooltip: 'Adicionar', onPressed: _add, icon: const Icon(Icons.add))
                  else
                    FilledButton.tonalIcon(
                      key: const ValueKey('animAdd'),
                      style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: _add,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Adicionar'),
                    ),
                  const SizedBox(width: 6),
                ],
              ),
            ),
            if (l != null) ...[
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  children: [
                    for (final (i, t) in const [(0, 'Básico'), (1, 'Cores'), (2, 'Posição'), (3, 'Movimento'), (4, 'Avançado')])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          key: ValueKey('animTab$i'),
                          label: Text(t, style: const TextStyle(fontSize: 12)),
                          selected: _tab == i,
                          showCheckmark: false,
                          visualDensity: VisualDensity.compact,
                          labelPadding: const EdgeInsets.symmetric(horizontal: 3),
                          shape: const StadiumBorder(),
                          side: BorderSide.none,
                          onSelected: (_) => setState(() => _tab = i),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(
                height: 96,
                // só os quadros mudam com o tempo; o resto não precisa ser refeito a cada instante
                child: _tab == 4
                    ? ValueListenableBuilder(valueListenable: _time, builder: (_, _, _) => _cards(_frames(l)))
                    : _cards(switch (_tab) {
                        0 => _basic(l),
                        1 => _colors(l),
                        2 => _position(l),
                        _ => _movement(l),
                      }),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _cards(List<Widget> cards) => ListView(
    // camada ou aba diferente começa do início
    key: ValueKey('animProps$_tab/$_sel'),
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(5, 2, 5, 6),
    children: cards,
  );

  /// O próximo passo, numa linha.
  String get _hint {
    final l = _layer;
    if (l == null) return 'Toque em Adicionar para pôr um texto, uma forma ou uma imagem.';
    if (_drawing) return 'Desenhe com o dedo no palco. Toque em Parar quando terminar.';
    if (_ticker.isActive) return 'Tocando. Toque no palco para mexer.';
    if (_tab == 3) return 'Toque num movimento para ver como fica.';
    if (_tab == 4) return 'Pare num instante, mude um valor e ele vira uma marca no tempo.';
    if (l.kind == MotionKind.background) return 'Fundo escolhido. A cor fica na aba Cores.';
    if (l.locked) return 'Esta camada está travada. Destrave em Camadas para mover.';
    if (l.kind == MotionKind.text) return 'Arraste para mover, dois dedos para o tamanho, toque no texto para escrever.';
    return 'Arraste para mover, dois dedos para aumentar e girar.';
  }

  Future<void> _help() => showDialog<void>(
    context: context,
    builder: (ctx) => PropDialog(
      title: 'Como animar',
      icon: Icons.help_outline,
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendi'))],
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, t) in const [
              'Adicionar: ponha um texto, forma, imagem ou desenho.',
              'Cores: escolha uma cor ou um degradê pronto.',
              'Arraste no palco para pôr no lugar. Dois dedos aumentam e giram.',
              'Movimento: toque em Zoom, Quicar, Deslizar… e veja na hora.',
              'Salvar: depois toque em Pôr na tela para usar no app.',
            ].indexed)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(radius: 13, child: Text('${i + 1}', style: const TextStyle(fontSize: 13))),
                title: Text(t),
              ),
          ],
        ),
      ),
    ),
  );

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
            IconButton(key: const ValueKey('animHelp'), tooltip: 'Como animar', onPressed: _help, icon: const Icon(Icons.help_outline)),
            TextButton(key: const ValueKey('animSave'), onPressed: _save, child: const Text('Salvar')),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: Container(
                color: cs.surfaceContainerHighest,
                padding: const EdgeInsets.all(12),
                alignment: Alignment.center,
                child: AspectRatio(
                  aspectRatio: Motion.width / m.height,
                  child: LayoutBuilder(
                    builder: (ctx, box) {
                      final size = box.biggest;
                      return Listener(
                        onPointerDown: (e) {
                          _fingers++;
                          if (_fingers == 1) _down = e.localPosition;
                          _penDown(e, size);
                        },
                        onPointerMove: (e) => _penMove(e, size),
                        onPointerUp: (e) {
                          _fingers--;
                          _penUp(e.pointer);
                        },
                        onPointerCancel: (e) {
                          _fingers--;
                          _penUp(e.pointer);
                        },
                        child: GestureDetector(
                          key: const ValueKey('animStage'),
                          dragStartBehavior: DragStartBehavior.down,
                          onTap: _drawing ? null : () => _tap(size),
                          onScaleStart: _drawing ? null : (_) => _start(size),
                          onScaleUpdate: _drawing ? null : (d) => _update(d, size),
                          onScaleEnd: _drawing
                              ? null
                              : (_) => setState(() {
                                  _dragging = false;
                                  _guideX = _guideY = false;
                                }),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: p.darkTheme ? const Color(0xFF121212) : Colors.white,
                              border: Border.all(color: cs.outlineVariant),
                            ),
                            child: CustomPaint(
                              size: size,
                              painter: MotionPainter(
                                m,
                                _time,
                                project: p,
                                revision: _rev,
                                selected: _ticker.isActive || _drawing ? null : _layer,
                                guideX: _guideX,
                                guideY: _guideY,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: Text(
                _note ?? _hint,
                key: const ValueKey('animHint'),
                maxLines: 2,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: _note == null ? cs.onSurfaceVariant : cs.primary, fontWeight: _note == null ? null : FontWeight.w600),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('animPlay'),
                    tooltip: _ticker.isActive ? 'Pausar' : 'Tocar',
                    onPressed: _play,
                    icon: Icon(_ticker.isActive ? Icons.pause : Icons.play_arrow),
                  ),
                  Expanded(
                    child: _TimeBar(
                      key: const ValueKey('animTime'),
                      time: _time,
                      duration: m.duration,
                      marks: [for (final k in _layer?.keys ?? const <MotionKey>[]) k.t],
                      onChanged: _seek,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ValueListenableBuilder(
                    valueListenable: _time,
                    builder: (_, t, _) => SizedBox(width: 44, child: Text('${(t / 1000).toStringAsFixed(1)} s')),
                  ),
                  IconButton(
                    key: const ValueKey('animLoop'),
                    tooltip: m.loop ? 'Repete sempre' : 'Toca uma vez',
                    onPressed: () => _change(() => m.loop = !m.loop),
                    icon: Icon(m.loop ? Icons.repeat : Icons.repeat_one, color: m.loop ? cs.primary : null),
                  ),
                ],
              ),
            ),
            _panel(),
          ],
        ),
      ),
    );
  }
}

/// Barra de tempo: arrasta para ver o instante; as marcas são os quadros da camada escolhida (e o dedo encaixa nelas).
class _TimeBar extends StatelessWidget {
  const _TimeBar({super.key, required this.time, required this.duration, required this.marks, required this.onChanged});
  final ValueNotifier<int> time;
  final int duration;
  final List<int> marks;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final w = box.maxWidth - 20;
      void go(double x) {
        final t = ((x - 10) / w * duration).clamp(0, duration).toDouble();
        final near = marks.where((k) => (k - t).abs() * w / duration < 8).firstOrNull;
        onChanged(near?.toDouble() ?? t);
      }

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onTapDown: (d) => go(d.localPosition.dx),
        onHorizontalDragUpdate: (d) => go(d.localPosition.dx),
        child: CustomPaint(size: Size(box.maxWidth, 44), painter: _TimePainter(time, duration, marks, Theme.of(context).colorScheme)),
      );
    },
  );
}

class _TimePainter extends CustomPainter {
  _TimePainter(this.time, this.duration, this.marks, this.cs) : super(repaint: time);
  final ValueNotifier<int> time;
  final int duration;
  final List<int> marks;
  final ColorScheme cs;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    double x(int t) => 10 + (size.width - 20) * t.clamp(0, duration) / duration;
    final line = Paint()
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(Offset(10, y), Offset(size.width - 10, y), line..color = cs.outlineVariant)
      ..drawLine(Offset(10, y), Offset(x(time.value), y), line..color = cs.primary);
    for (final k in marks) {
      canvas
        ..save()
        ..translate(x(k), y)
        ..rotate(math.pi / 4)
        ..drawRect(Rect.fromCenter(center: Offset.zero, width: 10, height: 10), Paint()..color = cs.tertiary)
        ..restore();
    }
    canvas.drawCircle(Offset(x(time.value), y), 8, Paint()..color = cs.primary);
  }

  @override
  bool shouldRepaint(_TimePainter old) => true;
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
    Widget row(String label, double x, ValueChanged<double> f) => Row(
      children: [
        SizedBox(width: 96, child: Text(label, style: const TextStyle(fontSize: 12))),
        Expanded(
          child: Slider(value: x.clamp(0, 100).toDouble(), max: 100, divisions: 100, onChanged: (n) => setState(() => f(n))),
        ),
        SizedBox(width: 26, child: Text('${x.round()}')),
      ],
    );
    return PropDialog(
      title: 'Cantos',
      icon: Icons.rounded_corner,
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        TextButton(onPressed: () => Navigator.pop(context, v), child: const Text('Salvar')),
      ],
      child: SingleChildScrollView(
        child: Column(
          children: [
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Todos iguais'), value: same, onChanged: (x) => setState(() => same = x)),
            if (same) row('Todos', v.first, (n) => v.fillRange(0, 4, n)) else for (var i = 0; i < 4; i++) row(names[i], v[i], (n) => v[i] = n),
          ],
        ),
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
