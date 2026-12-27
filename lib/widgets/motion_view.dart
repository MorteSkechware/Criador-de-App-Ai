import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../models/motion.dart';

/// Desenha um instante de uma animação do Estúdio. As contas são as mesmas do AnimacaoDrawable
/// (services/motion_java.dart): mudou aqui, muda lá.
class MotionPainter extends CustomPainter {
  MotionPainter(this.motion, this.time, {this.project, this.selected, this.revision = 0, this.guideX = false, this.guideY = false}) : super(repaint: time);
  final Motion motion;
  final ValueNotifier<int> time;
  final AppProject? project;

  /// Camada com a moldura de seleção.
  final MotionLayer? selected;

  /// Linhas do meio, mostradas quando a camada arrastada encaixa nele.
  final bool guideX, guideY;

  /// Muda a cada edição (o objeto [motion] é o mesmo).
  final int revision;

  static double scaleFor(Motion m, Size s) => math.min(s.width / Motion.width, s.height / m.height);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(size.width / 2, size.height / 2);
    final scale = scaleFor(motion, size);
    for (final l in motion.layers) {
      if (!l.visible) continue;
      final k = l.at(time.value);
      final a = l.alpha * k.a;
      canvas.save();
      var r = Rect.fromCenter(center: Offset.zero, width: size.width, height: size.height);
      if (l.kind != MotionKind.background) {
        _place(canvas, l, k, scale);
        r = Rect.fromCenter(center: Offset.zero, width: l.w, height: l.h);
      }
      if (a > 0.003) _layer(canvas, l, r, a.clamp(0, 1).toDouble());
      canvas.restore();
    }
    final guide = Paint()
      ..color = const Color(0xFFE91E63)
      ..strokeWidth = 1;
    if (guideX) canvas.drawLine(Offset(0, -size.height / 2), Offset(0, size.height / 2), guide);
    if (guideY) canvas.drawLine(Offset(-size.width / 2, 0), Offset(size.width / 2, 0), guide);
    final s = selected;
    if (s != null && s.kind != MotionKind.background) {
      canvas.save();
      _place(canvas, s, s.at(time.value), scale);
      canvas.drawRect(
        boundsOf(s, project).inflate(4),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2 / math.max(0.05, scale * s.scale)
          ..color = const Color(0xFF26A69A),
      );
      canvas.restore();
    }
    canvas.restore();
  }

  static void _place(Canvas canvas, MotionLayer l, MotionKey k, double scale) => canvas
    ..scale(scale)
    ..translate(l.x + k.x, l.y + k.y)
    ..rotate((l.rotation + k.r) * math.pi / 180)
    ..scale(l.scale * k.s);

  static Color _c(int c, double a) => Color((c & 0xFFFFFF) | (((c >> 24) & 0xFF) * a).round().clamp(0, 255) << 24);

  static Shader _gradient(MotionLayer l, Rect r, double a) {
    final d = MotionLayer.directionPoints(l.dir);
    Offset at(double x, double y) => Offset(r.left + x * r.width, r.top + y * r.height);
    final colors = [l.c1, if (l.c2 != 0) l.c2, l.c3];
    return LinearGradient(
      begin: Alignment(d[0] * 2 - 1, d[1] * 2 - 1),
      end: Alignment(d[2] * 2 - 1, d[3] * 2 - 1),
      colors: [for (final c in colors) _c(c, a)],
    ).createShader(Rect.fromPoints(at(0, 0), at(1, 1)));
  }

  static void _outline(Canvas canvas, Path path, double width, int color, double a) => canvas.drawPath(
        path,
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..strokeWidth = width
          ..color = _c(color, a),
      );

  void _layer(Canvas canvas, MotionLayer l, Rect r, double a) {
    switch (l.kind) {
      case MotionKind.background:
        canvas.drawRect(r, Paint()..shader = _gradient(l, r, a));
      case MotionKind.shape:
        Radius c(int i) => Radius.circular(l.corners[i]);
        final path = l.oval
            ? (Path()..addOval(r))
            : (Path()..addRRect(RRect.fromRectAndCorners(r, topLeft: c(0), topRight: c(1), bottomRight: c(2), bottomLeft: c(3))));
        canvas.drawPath(path, Paint()..shader = _gradient(l, r, a));
        if (l.stroke > 0) _outline(canvas, path, l.stroke, l.strokeColor, a);
      case MotionKind.glow:
        canvas.scale(l.w / 2, l.h / 2);
        final u = Rect.fromCircle(center: Offset.zero, radius: 1);
        canvas.drawCircle(Offset.zero, 1, Paint()..shader = RadialGradient(colors: [_c(l.c1, a), _c(l.c1, 0)]).createShader(u));
      case MotionKind.draw:
        for (final s in l.strokes) {
          _outline(canvas, strokePath(s), s.width, s.color, a);
        }
      case MotionKind.image:
        final im = MotionAssets.image(project, l.image);
        if (im == null) {
          // sem imagem escolhida, ou vetor XML, que só o Android desenha
          canvas
            ..drawRect(r, Paint()..color = _c(0x33808080, a))
            ..drawRect(r, Paint()..style = PaintingStyle.stroke..color = _c(0xFF808080, a));
          return;
        }
        final src = Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble());
        final f = math.min(r.width / src.width, r.height / src.height);
        canvas.drawImageRect(
          im,
          src,
          Rect.fromCenter(center: Offset.zero, width: src.width * f, height: src.height * f),
          Paint()
            ..filterQuality = FilterQuality.medium
            ..color = Color.fromRGBO(0, 0, 0, a)
            ..colorFilter = l.tint == 0 ? null : ColorFilter.mode(Color(l.tint), BlendMode.srcIn),
        );
      case MotionKind.text:
        final lines = l.text.split('\n');
        final widths = [for (final t in lines) _tp(l, t, null, project).width];
        final box = Rect.fromCenter(center: Offset.zero, width: widths.fold(1, math.max), height: l.size * 1.15 * lines.length);
        void write(Paint paint, [Shadow? shadow]) {
          for (var i = 0; i < lines.length; i++) {
            final tp = _tp(l, lines[i], paint, project, shadow);
            final m = tp.computeLineMetrics().firstOrNull;
            if (m == null) continue;
            // linha de base no meio da altura da letra, como o Paint do Android
            final base = (m.ascent - m.descent) / 2 + (i - (lines.length - 1) / 2) * l.size * 1.15;
            tp.paint(canvas, Offset(-widths[i] / 2, base - m.baseline));
          }
        }

        if (l.shadow > 0) write(Paint()..color = _c(l.c1, a), Shadow(color: _c(l.shadowColor, a), blurRadius: l.shadow, offset: Offset(0, l.shadowY)));
        if (l.stroke > 0) {
          write(Paint()
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = l.stroke * 2
            ..color = _c(l.strokeColor, a));
        }
        write(Paint()..shader = _gradient(l, box, a));
    }
  }

  static Path strokePath(MotionStroke s) {
    final p = Path();
    final v = s.points;
    if (v.length < 2) return p;
    var x = v[0], y = v[1];
    p.moveTo(x, y);
    if (v.length == 2) p.lineTo(x + 0.1, y);
    for (var i = 2; i + 1 < v.length; i += 2) {
      p.quadraticBezierTo(x, y, (x + v[i]) / 2, (y + v[i + 1]) / 2);
      x = v[i];
      y = v[i + 1];
    }
    return p..lineTo(x, y);
  }

  static TextPainter _tp(MotionLayer l, String text, Paint? paint, AppProject? project, [Shadow? shadow]) => TextPainter(
        textDirection: TextDirection.ltr,
        maxLines: 1,
        text: TextSpan(
          text: text.isEmpty ? ' ' : text,
          style: TextStyle(
            fontFamily: l.font.startsWith('projeto:') ? MotionAssets.family(project, l.font.substring(8)) : l.font,
            fontSize: l.size,
            fontWeight: l.bold ? FontWeight.bold : FontWeight.normal,
            fontStyle: l.italic ? FontStyle.italic : FontStyle.normal,
            letterSpacing: l.spacing * l.size,
            foreground: paint,
            shadows: shadow == null ? null : [shadow],
          ),
        ),
      )..layout();

  /// Área da camada em volta do centro dela (para a moldura e o toque).
  static Rect boundsOf(MotionLayer l, AppProject? project) {
    switch (l.kind) {
      case MotionKind.text:
        final lines = l.text.split('\n');
        final w = [for (final t in lines) _tp(l, t, null, project).width].fold<double>(20, math.max);
        return Rect.fromCenter(center: Offset.zero, width: w, height: l.size * 1.15 * lines.length);
      case MotionKind.draw:
        Rect? r;
        for (final s in l.strokes) {
          final b = strokePath(s).getBounds().inflate(s.width / 2);
          r = r?.expandToInclude(b) ?? b;
        }
        return r ?? Rect.fromCenter(center: Offset.zero, width: 40, height: 40);
      default:
        return Rect.fromCenter(center: Offset.zero, width: l.w, height: l.h);
    }
  }

  /// Camada em [p] (ponto do palco, em dp a partir do centro); a da frente ganha.
  /// [first]: esta ganha, mesmo coberta (a que já está selecionada).
  static MotionLayer? hit(Motion m, Offset p, int time, AppProject? project, {MotionLayer? first}) {
    for (final l in [?first, ...m.layers.reversed]) {
      if (!l.visible || l.locked || l.kind == MotionKind.background) continue;
      final k = l.at(time);
      final s = math.max(0.01, l.scale * k.s), r = -(l.rotation + k.r) * math.pi / 180;
      final d = p - Offset(l.x + k.x, l.y + k.y);
      final q = Offset(d.dx * math.cos(r) - d.dy * math.sin(r), d.dx * math.sin(r) + d.dy * math.cos(r)) / s;
      if (boundsOf(l, project).inflate(8 / s).contains(q)) return l;
    }
    return null;
  }

  @override
  bool shouldRepaint(MotionPainter old) =>
      old.motion != motion || old.time != time || old.selected != selected || old.guideX != guideX || old.guideY != guideY || old.revision != revision;
}

/// Fontes e imagens do projeto carregadas para a prévia.
class MotionAssets {
  static final _fonts = <String>{};
  static final _images = <String, ui.Image>{};
  static String? family(AppProject? p, String name) => p == null ? null : 'proj_${p.id}_$name';

  static String _key(AppProject p, String name) => '${p.id}/$name/${p.images[name]?.length}/${p.images[name]?.hashCode}';
  static ui.Image? image(AppProject? p, String name) => p == null || !p.images.containsKey(name) ? null : _images[_key(p, name)];

  static Future<void> load(AppProject p, Iterable<Motion> motions) async {
    final layers = [for (final m in motions) ...m.layers];
    for (final n in {for (final l in layers) if (l.font.startsWith('projeto:')) l.font.substring(8)}) {
      final f = p.fonts[n];
      if (f == null || !_fonts.add('${p.id}/$n')) continue;
      try {
        await (FontLoader(family(p, n)!)..addFont(Future.value(ByteData.sublistView(base64Decode(f))))).load();
      } catch (_) {
        _fonts.remove('${p.id}/$n');
      }
    }
    for (final n in {for (final l in layers) if (l.kind == MotionKind.image) l.image}) {
      final b = p.images[n];
      if (b == null || _images.containsKey(_key(p, n))) continue;
      try {
        final codec = await ui.instantiateImageCodec(base64Decode(b));
        _images[_key(p, n)] = (await codec.getNextFrame()).image;
      } catch (_) {}
    }
  }
}

/// Uma animação parada (no quadro em que tudo já entrou) ou tocando.
class MotionView extends StatefulWidget {
  const MotionView({super.key, required this.motion, this.project, this.playing = false});
  final Motion motion;
  final AppProject? project;
  final bool playing;

  @override
  State<MotionView> createState() => _MotionViewState();
}

class _MotionViewState extends State<MotionView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _time = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    _sync();
    _load();
  }

  String _loaded = '';
  void _load() {
    final p = widget.project;
    // só o que esta animação usa; se nada mudou, não carrega de novo
    final key = [for (final l in widget.motion.layers) '${l.font}|${l.image}|${p?.images[l.image]?.hashCode}'].join(',');
    if (p == null || key == _loaded) return;
    _loaded = key;
    MotionAssets.load(p, [widget.motion]).then((_) {
      if (mounted) setState(() => _revision++);
    });
  }

  int _revision = 0;

  @override
  void didUpdateWidget(MotionView old) {
    super.didUpdateWidget(old);
    _sync();
    _load();
  }

  void _sync() {
    if (widget.playing && !_ticker.isActive) {
      _ticker.start();
    } else if (!widget.playing) {
      _ticker.stop();
      _time.value = widget.motion.stillTime;
    }
  }

  void _tick(Duration d) {
    final t = d.inMilliseconds, m = widget.motion;
    // quem não repete toca de novo aqui depois de uma pausa: é só uma prévia
    _time.value = m.loop ? t % m.duration : math.min(m.duration, t % (m.duration + 1200));
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(painter: MotionPainter(widget.motion, _time, project: widget.project, revision: _revision), size: Size.infinite));
}

/// Desenho da curva; com [onChanged] dá para arrastar os dois pontos.
class CurveEditor extends StatefulWidget {
  const CurveEditor({super.key, required this.curve, this.onChanged, this.onStart});
  final MotionCurve curve;
  final ValueChanged<MotionCurve>? onChanged;
  final VoidCallback? onStart;

  @override
  State<CurveEditor> createState() => _CurveEditorState();
}

class _CurveEditorState extends State<CurveEditor> {
  int _drag = 0;
  bool _moved = false;

  /// O gráfico vai de -0,5 a 1,75 na vertical, para caber a curva que passa do ponto.
  static Offset toPx(double x, double y, Size s) => Offset(14 + x * (s.width - 28), s.height * (1.75 - y) / 2.25);
  static Offset fromPx(Offset o, Size s) => Offset((o.dx - 14) / (s.width - 28), 1.75 - o.dy * 2.25 / s.height);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (ctx, box) {
      final size = Size(box.maxWidth, 170);
      final c = widget.curve;
      void move(Offset p) {
        final v = fromPx(p, size);
        double r(double x) => (x * 100).round() / 100;
        final x = r(v.dx.clamp(0, 1).toDouble()), y = r(v.dy.clamp(-0.5, 1.75).toDouble());
        widget.onChanged!(_drag == 1 ? MotionCurve(x, y, c.x2, c.y2) : MotionCurve(c.x1, c.y1, x, y));
      }

      final paint = CustomPaint(size: size, painter: _CurvePainter(c, cs, widget.onChanged != null && !c.bounce));
      if (widget.onChanged == null) return paint;
      // segue o dedo desde o toque, e a lista em volta não rola junto
      return RawGestureDetector(
        gestures: {EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(EagerGestureRecognizer.new, (_) {})},
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (d) {
            final a = (toPx(c.x1, c.y1, size) - d.localPosition).distance, b = (toPx(c.x2, c.y2, size) - d.localPosition).distance;
            _drag = a <= b ? 1 : 2;
            _moved = false;
          },
          onPointerMove: (d) {
            if (!_moved) widget.onStart?.call();
            _moved = true;
            move(d.localPosition);
          },
          child: paint,
        ),
      );
    });
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.c, this.cs, this.handles);
  final MotionCurve c;
  final ColorScheme cs;
  final bool handles;

  @override
  void paint(Canvas canvas, Size size) {
    Offset at(double x, double y) => _CurveEditorState.toPx(x, y, size);
    final guide = Paint()..color = cs.outlineVariant;
    canvas
      ..drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)), Paint()..color = cs.surfaceContainerHighest)
      ..drawLine(at(0, 0), at(1, 0), guide)
      ..drawLine(at(0, 1), at(1, 1), guide);
    final path = Path();
    for (var i = 0; i <= 80; i++) {
      final p = at(i / 80, c.transform(i / 80));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = cs.primary,
    );
    if (!handles) return;
    final line = Paint()
      ..color = cs.tertiary
      ..strokeWidth = 1.5;
    for (final (from, to) in [(at(0, 0), at(c.x1, c.y1)), (at(1, 1), at(c.x2, c.y2))]) {
      canvas
        ..drawLine(from, to, line)
        ..drawCircle(to, 9, Paint()..color = cs.tertiary);
    }
  }

  @override
  bool shouldRepaint(_CurvePainter old) => old.c != c || old.cs != cs || old.handles != handles;
}
