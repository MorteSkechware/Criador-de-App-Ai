import 'dart:convert';
import 'dart:math' as math;

/// Animação criada no Estúdio de animação: um palco com camadas (degradê, forma, texto e traço)
/// que se mexem por quadros-chave. O mesmo JSON é desenhado aqui (prévia) e no app gerado
/// (AnimacaoDrawable, em services/motion_java.dart), então os dois precisam fazer as mesmas contas.

/// Curva de velocidade: Bézier cúbica de (0,0) a (1,1) ou o "quique" do Android.
class MotionCurve {
  const MotionCurve(this.x1, this.y1, this.x2, this.y2, {this.bounce = false});
  final double x1, y1, x2, y2;
  final bool bounce;

  static const linear = MotionCurve(0, 0, 1, 1);
  static const smooth = MotionCurve(0.42, 0, 0.58, 1);
  static const easeOut = MotionCurve(0.16, 1, 0.3, 1);
  static const overshoot = MotionCurve(0.34, 1.56, 0.64, 1);
  static const snap = MotionCurve(0.05, 0.9, 0.15, 1);
  static const quique = MotionCurve(0.34, 1.32, 0.64, 0.95, bounce: true);

  static const presets = <String, MotionCurve>{
    'Linear': linear,
    'Suave': smooth,
    'Desacelera': easeOut,
    'Passa e volta': overshoot,
    'Rápida': snap,
    'Quique': quique,
  };

  /// Nome da curva pronta igual a esta (null = personalizada).
  String? get presetName => presets.entries.where((e) => e.value == this).firstOrNull?.key;

  static String _n(double v) => v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  /// "Suave", "0.3,0,0.5,1" ou o Java exportado para o Sketchware. null = não entendi.
  static MotionCurve? parse(String text) {
    final t = text.trim();
    for (final e in presets.entries) {
      if (_plain(e.key) == _plain(t)) return e.value;
    }
    if (t.contains('BounceInterpolator')) return quique;
    final java = RegExp(r'PathInterpolator\(([^)]*)\)').firstMatch(t);
    final n = (java?.group(1) ?? t).split(',').map((x) => double.tryParse(x.trim().replaceAll(RegExp(r'f$'), ''))).toList();
    if (n.length != 4 || n.any((x) => x == null || !x.isFinite)) return null;
    final c = MotionCurve(n[0]!.clamp(0, 1).toDouble(), n[1]!.clamp(-2, 3).toDouble(), n[2]!.clamp(0, 1).toDouble(), n[3]!.clamp(-2, 3).toDouble());
    return presets.values.where((p) => p == c).firstOrNull ?? c;
  }

  /// Valor guardado no bloco: o nome da curva pronta ou os quatro números.
  String get label => presetName ?? [x1, y1, x2, y2].map(_n).join(',');

  String get java => bounce
      ? 'new android.view.animation.BounceInterpolator()'
      : 'new android.view.animation.PathInterpolator(${[x1, y1, x2, y2].map((v) => '${_n(v)}f').join(', ')})';

  double transform(double t) {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    if (bounce) return _bounce(t);
    // acha u com x(u) = t por bissecção (x é crescente porque x1 e x2 ficam em 0..1)
    var lo = 0.0, hi = 1.0, u = t;
    for (var i = 0; i < 24; i++) {
      final x = _bez(u, x1, x2);
      if ((x - t).abs() < 1e-5) break;
      if (x < t) {
        lo = u;
      } else {
        hi = u;
      }
      u = (lo + hi) / 2;
    }
    return _bez(u, y1, y2);
  }

  static double _bez(double u, double a, double b) {
    final v = 1 - u;
    return 3 * v * v * u * a + 3 * v * u * u * b + u * u * u;
  }

  /// A mesma fórmula do android.view.animation.BounceInterpolator.
  static double _bounce(double v) {
    double b(double t) => t * t * 8;
    final t = v * 1.1226;
    if (t < 0.3535) return b(t);
    if (t < 0.7408) return b(t - 0.54719) + 0.7;
    if (t < 0.9644) return b(t - 0.8526) + 0.9;
    return b(t - 1.0435) + 0.95;
  }

  Object toJson() => bounce ? 'quique' : [x1, y1, x2, y2];
  static MotionCurve fromJson(Object? j) {
    if (j == 'quique') return quique;
    if (j is List && j.length == 4) return parse(j.join(',')) ?? smooth;
    return smooth;
  }

  @override
  bool operator ==(Object other) =>
      other is MotionCurve && other.x1 == x1 && other.y1 == y1 && other.x2 == x2 && other.y2 == y2 && other.bounce == bounce;
  @override
  int get hashCode => Object.hash(x1, y1, x2, y2, bounce);
}

String _plain(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[áàâã]'), 'a')
    .replaceAll(RegExp('[éê]'), 'e')
    .replaceAll('í', 'i')
    .replaceAll(RegExp('[óôõ]'), 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ç', 'c')
    .replaceAll(RegExp('[^a-z0-9]'), '');

/// Efeito de entrada de uma peça da tela (bloco "animar"): de onde ela sai até ficar no lugar.
class EntryEffect {
  const EntryEffect(this.dx, this.dy, this.scale, this.rotation, this.alpha, {this.curve = MotionCurve.easeOut, this.loop = false, this.ms = 600});

  /// Deslocamento em dp, escala, giro em graus e opacidade no começo.
  final double dx, dy, scale, rotation, alpha;

  /// O que combina com o efeito (usado ao escolher no painel).
  final MotionCurve curve;
  final bool loop;
  final int ms;

  static const presets = <String, EntryEffect>{
    'Aparecer': EntryEffect(0, 0, 1, 0, 0),
    'Zoom': EntryEffect(0, 0, 0.4, 0, 0, curve: MotionCurve.overshoot),
    'Da esquerda': EntryEffect(-160, 0, 1, -6, 0),
    'Da direita': EntryEffect(160, 0, 1, 6, 0),
    'De baixo': EntryEffect(0, 90, 1, 0, 0),
    'De cima': EntryEffect(0, -90, 1, 0, 0),
    'Girar': EntryEffect(0, -90, 0.55, -180, 0, curve: MotionCurve.overshoot, ms: 800),
    'Quicar': EntryEffect(0, -120, 0.8, 0, 0, curve: MotionCurve.quique, ms: 1000),
    'Pulsar': EntryEffect(0, 0, 0.92, 0, 0.75, curve: MotionCurve.smooth, loop: true, ms: 900),
    'Flutuar': EntryEffect(0, 14, 1, -2, 1, curve: MotionCurve.smooth, loop: true, ms: 1500),
  };

  /// Nome do efeito a partir do que a IA escreveu ou do Java exportado para o Sketchware.
  static String? nameOf(String text) {
    final t = text.trim();
    for (final e in presets.entries) {
      if (_plain(e.key) == _plain(t) || e.value.java.replaceAll(' ', '') == t.replaceAll(' ', '')) return e.key;
    }
    return null;
  }

  String get java => 'new float[] {${[dx, dy, scale, rotation, alpha].map((v) => '${v}f').join(', ')}}';
}

enum MotionKind {
  background('Fundo'),
  shape('Forma'),
  glow('Degradê redondo'),
  text('Texto'),
  image('Imagem ou ícone'),
  draw('Traço livre');

  const MotionKind(this.label);
  final String label;
}

/// Quadro-chave: valores somados (ou multiplicados) ao lugar da camada.
class MotionKey {
  MotionKey(this.t, {this.x = 0, this.y = 0, this.s = 1, this.r = 0, this.a = 1, this.curve = MotionCurve.easeOut});
  int t;
  double x, y, s, r, a;

  /// Curva do caminho que chega neste quadro.
  MotionCurve curve;

  factory MotionKey.fromJson(Map j) => MotionKey(
        _i(j['t'], 0).clamp(0, 60000),
        x: _d(j['x'], 0),
        y: _d(j['y'], 0),
        s: _d(j['s'], 1).clamp(0, 20).toDouble(),
        r: _d(j['r'], 0),
        a: _d(j['a'], 1).clamp(0, 1).toDouble(),
        curve: MotionCurve.fromJson(j['c']),
      );
  Map<String, dynamic> toJson() => {'t': t, 'x': x, 'y': y, 's': s, 'r': r, 'a': a, 'c': curve.toJson()};
}

double _d(Object? v, double def) => v is num && v.isFinite ? v.toDouble() : def;
int _i(Object? v, int def) => v is num && v.isFinite ? v.toInt() : def;
int _color(Object? v, int def) {
  final m = RegExp(r'^#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$').firstMatch('$v');
  if (m == null) return def;
  final n = int.parse(m[1]!, radix: 16);
  return m[1]!.length == 6 ? 0xFF000000 | n : n;
}

String _hex(int v) => '#${(v & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0').toUpperCase()}';

class MotionStroke {
  MotionStroke(this.points, {this.color = 0xFF212121, this.width = 5});

  /// x0, y0, x1, y1… em dp, a partir do centro da camada.
  List<double> points;
  int color;
  double width;

  factory MotionStroke.fromJson(Map j) {
    final pts = [for (final x in (j['p'] as List? ?? const [])) if (x is num && x.isFinite) x.toDouble()];
    if (pts.length.isOdd) pts.removeLast();
    return MotionStroke(pts,
        color: _color(j['color'], 0xFF212121), width: _d(j['w'], 5).clamp(0.5, 60).toDouble());
  }
  Map<String, dynamic> toJson() => {'p': [for (final v in points) double.parse(v.toStringAsFixed(1))], 'color': _hex(color), 'w': width};
}

class MotionLayer {
  MotionLayer({
    required this.kind,
    required this.name,
    this.visible = true,
    this.locked = false,
    this.x = 0,
    this.y = 0,
    this.scale = 1,
    this.rotation = 0,
    this.alpha = 1,
    this.w = 260,
    this.h = 90,
    this.oval = false,
    this.c1 = 0xFFFFFFFF,
    this.c2 = 0,
    this.c3 = 0xFFFFFFFF,
    this.dir = 'TL_BR',
    List<double>? corners,
    this.stroke = 0,
    this.strokeColor = 0xFF757575,
    this.text = '',
    this.image = '',
    this.tint = 0,
    this.size = 34,
    this.font = 'sans-serif',
    this.bold = true,
    this.italic = false,
    this.spacing = 0,
    this.shadow = 0,
    this.shadowColor = 0xCC000000,
    this.shadowY = 6,
    List<MotionStroke>? strokes,
    List<MotionKey>? keys,
  })  : corners = corners ?? [20, 20, 20, 20],
        strokes = strokes ?? [],
        keys = keys ?? [];

  MotionKind kind;
  String name;
  bool visible, locked;

  /// Centro da camada a partir do centro do palco (dp).
  double x, y, scale, rotation, alpha;

  /// Tamanho da forma (dp). O fundo ocupa tudo.
  double w, h;
  bool oval;

  /// Degradê: c1 até c3, passando por c2 (0 = sem cor do meio).
  int c1, c2, c3;
  String dir;

  /// Cantos: cima esquerda, cima direita, baixo direita, baixo esquerda (dp).
  List<double> corners;

  /// Borda da forma ou contorno do texto.
  double stroke;
  int strokeColor;
  String text;

  /// Imagem do projeto (nome) e a cor posta por cima dela (0 = as cores da imagem).
  String image;
  int tint;
  double size;

  /// Família do Android ("serif", "sans-serif-black"…) ou "projeto:nome" para uma fonte do projeto.
  String font;
  bool bold, italic;

  /// Espaço entre letras em "em", como no Android.
  double spacing;
  double shadow;
  int shadowColor;
  double shadowY;
  List<MotionStroke> strokes;
  List<MotionKey> keys;

  static const directions = <String, String>{
    'LEFT_RIGHT': '→',
    'TOP_BOTTOM': '↓',
    'TL_BR': '↘',
    'BL_TR': '↗',
    'RIGHT_LEFT': '←',
    'BOTTOM_TOP': '↑',
    'BR_TL': '↖',
    'TR_BL': '↙',
  };

  /// Começo e fim do degradê num quadrado de 0 a 1.
  static List<double> directionPoints(String d) => switch (d) {
        'LEFT_RIGHT' => const [0, 0, 1, 0],
        'RIGHT_LEFT' => const [1, 0, 0, 0],
        'TOP_BOTTOM' => const [0, 0, 0, 1],
        'BOTTOM_TOP' => const [0, 1, 0, 0],
        'BL_TR' => const [0, 1, 1, 0],
        'BR_TL' => const [1, 1, 0, 0],
        'TR_BL' => const [1, 0, 0, 1],
        _ => const [0, 0, 1, 1],
      };

  static const fonts = <String, String>{
    'sans-serif': 'Padrão',
    'sans-serif-black': 'Pesada',
    'sans-serif-condensed': 'Estreita',
    'sans-serif-light': 'Fina',
    'serif': 'Serifa',
    'monospace': 'Código',
    'casual': 'Casual',
    'cursive': 'Manuscrita',
  };

  factory MotionLayer.fromJson(Map j) {
    final cs = [for (final x in (j['corners'] as List? ?? const [])) _d(x, 0).clamp(0, 500).toDouble()];
    final keys = [for (final k in (j['keys'] as List? ?? const [])) if (k is Map) MotionKey.fromJson(k)]..sort((a, b) => a.t.compareTo(b.t));
    final kind = MotionKind.values.where((k) => k.name == j['kind']).firstOrNull ?? MotionKind.shape;
    return MotionLayer(
      kind: kind,
      name: '${j['name'] ?? kind.label}',
      visible: j['visible'] != false,
      locked: j['locked'] == true,
      x: _d(j['x'], 0),
      y: _d(j['y'], 0),
      scale: _d(j['scale'], 1).clamp(0.05, 10).toDouble(),
      rotation: _d(j['rotation'], 0),
      alpha: _d(j['alpha'], 1).clamp(0, 1).toDouble(),
      w: _d(j['w'], 260).clamp(1, 4000).toDouble(),
      h: _d(j['h'], 90).clamp(1, 4000).toDouble(),
      oval: j['oval'] == true,
      c1: _color(j['c1'], 0xFFFFFFFF),
      c2: _color(j['c2'], 0),
      c3: _color(j['c3'], 0xFFFFFFFF),
      dir: directions.containsKey(j['dir']) ? '${j['dir']}' : 'TL_BR',
      corners: cs.length == 4 ? cs : null,
      stroke: _d(j['stroke'], 0).clamp(0, 40).toDouble(),
      strokeColor: _color(j['strokeColor'], 0xFF757575),
      text: '${j['text'] ?? ''}',
      image: '${j['image'] ?? ''}',
      tint: _color(j['tint'], 0),
      size: _d(j['size'], 34).clamp(4, 200).toDouble(),
      font: '${j['font'] ?? 'sans-serif'}',
      bold: j['bold'] != false,
      italic: j['italic'] == true,
      spacing: _d(j['spacing'], 0).clamp(-0.2, 2).toDouble(),
      shadow: _d(j['shadow'], 0).clamp(0, 40).toDouble(),
      shadowColor: _color(j['shadowColor'], 0xCC000000),
      shadowY: _d(j['shadowY'], 6),
      strokes: [for (final s in (j['strokes'] as List? ?? const [])) if (s is Map) MotionStroke.fromJson(s)],
      keys: keys,
    );
  }

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'name': name,
        if (!visible) 'visible': false,
        if (locked) 'locked': true,
        'x': x,
        'y': y,
        'scale': scale,
        'rotation': rotation,
        'alpha': alpha,
        'w': w,
        'h': h,
        if (oval) 'oval': true,
        'c1': _hex(c1),
        'c2': _hex(c2),
        'c3': _hex(c3),
        'dir': dir,
        'corners': corners,
        'stroke': stroke,
        'strokeColor': _hex(strokeColor),
        if (kind == MotionKind.image) ...{'image': image, 'tint': _hex(tint)},
        if (kind == MotionKind.text) ...{
          'text': text,
          'size': size,
          'font': font,
          'bold': bold,
          'italic': italic,
          'spacing': spacing,
          'shadow': shadow,
          'shadowColor': _hex(shadowColor),
          'shadowY': shadowY,
        },
        if (strokes.isNotEmpty) 'strokes': [for (final s in strokes) s.toJson()],
        if (keys.isNotEmpty) 'keys': [for (final k in keys) k.toJson()],
      };

  MotionLayer copy() => MotionLayer.fromJson(toJson());

  /// Onde a camada está no tempo [t] (só o que os quadros-chave mudam).
  MotionKey at(int t) {
    if (keys.isEmpty) return MotionKey(t);
    if (t <= keys.first.t) return keys.first;
    if (t >= keys.last.t) return keys.last;
    final i = keys.lastIndexWhere((k) => k.t <= t);
    final a = keys[i], b = keys[i + 1];
    final f = b.curve.transform((t - a.t) / math.max(1, b.t - a.t));
    double mix(double p, double q) => p + (q - p) * f;
    return MotionKey(t, x: mix(a.x, b.x), y: mix(a.y, b.y), s: mix(a.s, b.s), r: mix(a.r, b.r), a: mix(a.a, b.a).clamp(0, 1).toDouble(), curve: b.curve);
  }

  /// Grava um quadro-chave (troca o que já houver no mesmo instante).
  void putKey(MotionKey k) {
    keys
      ..removeWhere((x) => (x.t - k.t).abs() < 20)
      ..add(k)
      ..sort((a, b) => a.t.compareTo(b.t));
  }

  /// Movimentos prontos, com quadros-chave de verdade (dá para ajustar depois).
  static const moves = ['Parado', 'Zoom', 'Deslizar', 'Pulsar', 'Girar', 'Flutuar', 'Quicar', 'Aparecer'];

  /// Quando o movimento começa e quanto ele dura (ms).
  int get start => keys.isEmpty ? 0 : keys.first.t;
  int get span => keys.isEmpty ? 0 : keys.last.t - keys.first.t;

  /// Leva os quadros para outro começo ou outra duração, sem mudar o desenho do movimento.
  void retime({int? start, int? span, required int duration}) {
    if (keys.isEmpty) return;
    final from = this.start, old = this.span;
    final len = (span ?? old).clamp(math.min(old, 1), duration).toInt();
    final at = (start ?? from).clamp(0, duration - len).toInt();
    for (final k in keys) {
      k.t = at + (old == 0 ? 0 : ((k.t - from) * len / old).round());
    }
  }

  /// Movimento pronto que está em uso ('' = mexido à mão). O tempo não conta.
  String get moveName {
    String look(List<MotionKey> l) => [for (final k in l) '${k.x},${k.y},${k.s},${k.r},${k.a},${k.curve.label}'].join('|');
    final now = look(keys);
    return moves.where((n) => look((copy()..applyMove(n, 3000)).keys) == now).firstOrNull ?? '';
  }

  /// Troca o movimento e mantém o atraso que a pessoa escolheu.
  void applyMove(String move, int duration) {
    final wait = start;
    int at(double f) => (duration * f).round();
    const out = MotionCurve.easeOut, over = MotionCurve.overshoot, soft = MotionCurve.smooth;
    keys = switch (move) {
      'Zoom' => [MotionKey(0, s: 0.4, a: 0), MotionKey(at(0.28), curve: over)],
      'Deslizar' => [MotionKey(0, x: -160, r: -6, a: 0), MotionKey(at(0.3), curve: out)],
      'Pulsar' => [MotionKey(0, s: 0.94, a: 0.7), MotionKey(at(0.5), s: 1.08, curve: soft), MotionKey(duration, s: 0.94, a: 0.7, curve: soft)],
      'Girar' => [MotionKey(0, y: -90, s: 0.55, r: -180, a: 0), MotionKey(at(0.38), curve: over)],
      'Flutuar' => [MotionKey(0, y: 8, r: -2), MotionKey(at(0.5), y: -8, r: 2, s: 1.03, curve: soft), MotionKey(duration, y: 8, r: -2, curve: soft)],
      'Quicar' => [MotionKey(0, y: -120, s: 0.8, a: 0), MotionKey(at(0.5), curve: MotionCurve.quique)],
      'Aparecer' => [MotionKey(0, a: 0), MotionKey(at(0.4), curve: soft)],
      _ => [],
    };
    if (wait > 0) retime(start: wait, duration: duration);
  }

  /// Uma cor só, ou um degradê?
  bool get isGradient => c2 != 0 || c1 != c3;
}

class Motion {
  Motion({this.height = 160, this.duration = 3000, this.loop = true, List<MotionLayer>? layers}) : layers = layers ?? [];

  /// O palco tem sempre 320 dp de largura; no app ele é ampliado para caber na peça.
  static const double width = 320;
  double height;
  int duration;
  bool loop;

  /// De trás para a frente.
  List<MotionLayer> layers;

  static final validName = RegExp(r'^[a-z][a-z0-9_]{0,40}$');

  factory Motion.fromJson(Map j) => Motion(
        height: _d(j['height'], 160).clamp(40, 640).toDouble(),
        duration: _i(j['duration'], 3000).clamp(300, 20000),
        loop: j['loop'] != false,
        layers: [for (final l in (j['layers'] as List? ?? const [])) if (l is Map) MotionLayer.fromJson(l)],
      );

  static Motion? tryParse(String text) {
    try {
      final j = jsonDecode(text);
      return j is Map ? Motion.fromJson(j) : null;
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
        'height': height,
        'duration': duration,
        'loop': loop,
        'layers': [for (final l in layers) l.toJson()],
      };

  String encode() => jsonEncode(toJson());

  /// Muda a duração levando os quadros-chave junto.
  void setDuration(int ms) {
    final d = ms.clamp(300, 20000);
    for (final l in layers) {
      for (final k in l.keys) {
        k.t = (k.t * d / duration).round();
      }
    }
    duration = d;
  }

  /// Instante bom para mostrar parado: quando todas as entradas já terminaram.
  int get stillTime {
    var t = 0;
    for (final l in layers) {
      final k = l.keys.where((k) => k.t < duration * 0.9 && k.a >= 0.95).lastOrNull;
      if (k != null && k.t > t) t = k.t;
    }
    return t;
  }

  /// Degradês prontos: cor inicial e cor final.
  static const gradients = <String, (int, int)>{
    'Oceano': (0xFF1976D2, 0xFF00ACC1),
    'Pôr do sol': (0xFFFF7043, 0xFFFFB74D),
    'Floresta': (0xFF2E7D32, 0xFF9CCC65),
    'Uva': (0xFF6A1B9A, 0xFFAB47BC),
    'Cereja': (0xFFC62828, 0xFFEF5350),
    'Noite': (0xFF1A237E, 0xFF3949AB),
    'Café': (0xFF4E342E, 0xFFA1887F),
    'Grafite': (0xFF37474F, 0xFF90A4AE),
    'Areia': (0xFFFFE0B2, 0xFFFFF8E1),
  };

  /// Modelos para começar. As cores seguem a cor do app.
  static final templates = <String, Motion Function(String title, int color)>{
    'Letreiro': _sign,
    'Cartão com destaque': _card,
    'Promoção': _promo,
    'Título simples': _title,
    'Fundo em movimento': _background,
    'Em branco': (_, _) => Motion(layers: [MotionLayer(kind: MotionKind.background, name: 'Fundo', locked: true)]),
  };

  static const templateHelp = <String, String>{
    'Letreiro': 'Nome da loja numa placa',
    'Cartão com destaque': 'Cartão com uma bolinha flutuando',
    'Promoção': 'Texto que pulsa',
    'Título simples': 'Só o título, entrando de lado',
    'Fundo em movimento': 'Para ficar atrás da tela',
    'Em branco': 'Começar do zero',
  };

  static Motion _sign(String title, int color) {
    final m = Motion(height: 160, loop: false, layers: [
      MotionLayer(kind: MotionKind.background, name: 'Fundo', locked: true, c1: color, c3: color),
      MotionLayer(kind: MotionKind.shape, name: 'Placa', w: 280, h: 112, corners: [12, 12, 12, 12]),
      MotionLayer(kind: MotionKind.text, name: 'Título', y: -12, text: title, size: _fit(title, 30, 250), c1: 0xFF212121, c3: 0xFF212121),
      MotionLayer(kind: MotionKind.text, name: 'Subtítulo', y: 24, text: 'Bem-vindo', size: 14, bold: false, c1: 0xFF757575, c3: 0xFF757575),
    ]);
    m.layers[1].applyMove('Zoom', m.duration);
    m.layers[2].applyMove('Deslizar', m.duration);
    m.layers[3].applyMove('Aparecer', m.duration);
    return m;
  }

  static Motion _card(String title, int color) {
    final m = Motion(height: 150, duration: 4000, layers: [
      MotionLayer(kind: MotionKind.shape, name: 'Cartão', w: 304, h: 134, corners: [20, 20, 20, 20], c1: shade(color, 1.15), c3: shade(color, 0.6)),
      MotionLayer(kind: MotionKind.shape, name: 'Bolha', x: 112, y: -28, w: 120, h: 120, oval: true, c1: 0x33FFFFFF, c3: 0x0FFFFFFF),
      MotionLayer(kind: MotionKind.text, name: 'Título', y: -12, text: title, size: _fit(title, 26, 260), c1: 0xFFFFFFFF, c3: 0xFFFFFFFF),
      MotionLayer(kind: MotionKind.text, name: 'Subtítulo', y: 20, text: 'Toque para começar', size: 13, bold: false, c1: 0xDDFFFFFF, c3: 0xDDFFFFFF),
    ]);
    m.layers[1].applyMove('Flutuar', m.duration);
    return m;
  }

  static Motion _promo(String title, int color) {
    final m = Motion(height: 140, layers: [
      MotionLayer(kind: MotionKind.background, name: 'Fundo', locked: true, c1: color, c3: shade(color, 0.7), dir: 'LEFT_RIGHT'),
      MotionLayer(kind: MotionKind.text, name: 'Destaque', y: -14, text: 'PROMOÇÃO', size: 34, c1: 0xFFFFFFFF, c3: 0xFFFFFFFF, shadow: 4, shadowY: 2, shadowColor: 0x66000000),
      MotionLayer(kind: MotionKind.text, name: 'Texto', y: 26, text: 'Só hoje em $title', size: 14, c1: 0xFFFFFFFF, c3: 0xFFFFFFFF),
    ]);
    m.layers[1].applyMove('Pulsar', m.duration);
    return m;
  }

  static Motion _title(String title, int color) {
    final m = Motion(height: 90, duration: 1800, loop: false, layers: [
      MotionLayer(kind: MotionKind.text, name: 'Título', text: title, size: _fit(title, 32, 300), c1: color, c3: shade(color, 0.6), dir: 'LEFT_RIGHT'),
    ]);
    m.layers[0].applyMove('Deslizar', m.duration);
    return m;
  }

  static Motion _background(String title, int color) {
    final m = Motion(height: 480, duration: 6000, layers: [
      MotionLayer(kind: MotionKind.background, name: 'Fundo', locked: true, c1: shade(color, 0.55), c3: shade(color, 0.2)),
      MotionLayer(kind: MotionKind.glow, name: 'Luz 1', x: -80, y: -120, w: 320, h: 320, c1: shade(color, 1.3), alpha: 0.55),
      MotionLayer(kind: MotionKind.glow, name: 'Luz 2', x: 90, y: 130, w: 280, h: 280, c1: 0xFFFFFFFF, alpha: 0.2),
    ]);
    m.layers[1].keys = [MotionKey(0), MotionKey(3000, x: 70, y: 60, s: 1.15, curve: MotionCurve.smooth), MotionKey(6000, curve: MotionCurve.smooth)];
    m.layers[2].keys = [MotionKey(0), MotionKey(3000, x: -80, y: -50, s: 0.9, curve: MotionCurve.smooth), MotionKey(6000, curve: MotionCurve.smooth)];
    return m;
  }

  /// Tamanho de letra que cabe em [room] dp (estimado pela quantidade de letras).
  static double _fit(String t, double size, double room) => math.max(12, math.min(size, room / math.max(1, t.length) / 0.68)).floorToDouble();

  /// Clareia (f > 1) ou escurece (f < 1) uma cor.
  static int shade(int c, double f) {
    int ch(int s) {
      final v = (c >> s) & 0xFF;
      return (f <= 1 ? v * f : v + (255 - v) * (f - 1)).round().clamp(0, 255) << s;
    }

    return 0xFF000000 | ch(16) | ch(8) | ch(0);
  }
}
