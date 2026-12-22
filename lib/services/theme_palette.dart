import 'dart:math';

import '../models/app_project.dart';

/// Paleta completa do tema Material 3: a partir da cor do app sai a segunda e a terceira cor,
/// os fundos e os textos, sempre com contraste que dá para ler.
class ThemePalette {
  ThemePalette._();

  /// O Sketchware Pro só guarda a cor principal: o resto do tema viaja no .swb como comentário num arquivo de
  /// recursos vazio, que não muda nada lá e volta aqui.
  static const swbFile = 'values/criador_tema.xml';

  static bool hasExtras(AppProject p) => p.followSystemTheme || (p.material3 && p.themePalette);

  static String toSwb(AppProject p) => '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
      '    <!-- criador:tema paleta=${p.themePalette}; segunda=${p.secondaryColor}; terceira=${p.tertiaryColor}; '
      'contraste=${p.highContrast}; celular=${p.followSystemTheme}; noite=${p.nightColor} -->\n</resources>\n';

  static void fromSwb(AppProject p) {
    final x = p.resFiles.remove(swbFile);
    final m = {
      for (final m in RegExp(r'(\w+)=(\w+)').allMatches(RegExp('<!-- criador:tema (.*?) -->').firstMatch(x ?? '')?.group(1) ?? '')) m[1]!: m[2]!,
    };
    if (m.isEmpty) return;
    int color(String k) => int.tryParse(m[k] ?? '') ?? 0;
    p
      ..themePalette = m['paleta'] == 'true'
      ..secondaryColor = color('segunda')
      ..tertiaryColor = color('terceira')
      ..highContrast = m['contraste'] == 'true'
      ..followSystemTheme = m['celular'] == 'true'
      ..nightColor = color('noite');
  }

  /// Trios prontos (nome, cor do app, segunda, terceira).
  static const presets = <(String, int, int, int)>[
    ('Índigo', 0xFF6366F1, 0xFF06B6D4, 0xFFF472B6),
    ('Cobre', 0xFFEA580C, 0xFF0EA5E9, 0xFFEAB308),
    ('Esmeralda', 0xFF059669, 0xFF6366F1, 0xFFF59E0B),
    ('Orquídea', 0xFFA855F7, 0xFFEC4899, 0xFF14B8A6),
    ('Oceano', 0xFF0284C7, 0xFF2DD4BF, 0xFF818CF8),
    ('Grafite', 0xFF475569, 0xFF64748B, 0xFF06B6D4),
  ];

  static int secondaryOf(AppProject p, {bool night = false}) =>
      p.secondaryColor != 0 ? p.secondaryColor : shiftHue(night ? p.colorAtNight : p.color, 42);

  static int tertiaryOf(AppProject p, {bool night = false}) =>
      p.tertiaryColor != 0 ? p.tertiaryColor : shiftHue(night ? p.colorAtNight : p.color, 135);

  /// Atributos do tema Material 3 -> cor. [night] = cores do modo escuro do celular.
  static Map<String, int> roles(AppProject p, {required bool dark, bool night = false}) {
    final hc = p.highContrast;
    final text = hc ? 7.0 : 4.5;
    final primary = (night ? p.colorAtNight : p.color) | 0xFF000000;
    final out = <String, int>{};
    final bg = dark
        ? (hc ? 0xFF000000 : mix(0xFF101116, primary, 0.05))
        : (hc ? 0xFFFFFFFF : mix(0xFFFDFCFF, primary, 0.03));
    final fg = dark ? 0xFFFFFFFF : 0xFF000000;
    void family(String name, int seed) {
      // contraste alto: a cor escurece (ou clareia, no escuro) até o texto em cima dela ler bem
      final s = hc ? readable(seed | 0xFF000000, dark ? 0xFF000000 : 0xFFFFFFFF, text) : seed | 0xFF000000;
      final box = dark ? mix(bg, s, 0.32) : mix(0xFFFFFFFF, s, 0.18);
      out['color$name'] = s;
      out['colorOn$name'] = onColor(s);
      out['color${name}Container'] = box;
      out['colorOn${name}Container'] = readable(s, box, text);
    }

    family('Primary', primary);
    family('Secondary', secondaryOf(p, night: night));
    family('Tertiary', tertiaryOf(p, night: night));
    final variant = mix(bg, mix(fg, primary, 0.4), dark ? 0.16 : 0.09);
    out.addAll({
      'android:colorBackground': bg,
      'colorOnBackground': hc ? fg : mix(fg, bg, 0.1),
      'colorSurface': bg,
      'colorOnSurface': hc ? fg : mix(fg, bg, 0.1),
      'colorSurfaceVariant': variant,
      'colorOnSurfaceVariant': readable(mix(fg, bg, hc ? 0.15 : 0.35), variant, text),
      'colorOutline': readable(mix(fg, bg, 0.5), bg, hc ? 4.5 : 3),
      'colorOutlineVariant': mix(bg, fg, hc ? 0.4 : 0.18),
      'colorSurfaceContainerLowest': dark ? mix(bg, 0xFF000000, 0.3) : 0xFFFFFFFF,
      'colorSurfaceContainerLow': mix(bg, primary, 0.04),
      'colorSurfaceContainer': mix(bg, mix(fg, primary, 0.5), 0.06),
      'colorSurfaceContainerHigh': mix(bg, mix(fg, primary, 0.5), 0.09),
      'colorSurfaceContainerHighest': mix(bg, mix(fg, primary, 0.5), 0.13),
    });
    return out;
  }

  /// Mistura [a] com [b] (0 = só a, 1 = só b).
  static int mix(int a, int b, double t) {
    int ch(int s) {
      final x = (a >> s) & 0xFF, y = (b >> s) & 0xFF;
      return (x + (y - x) * t).round().clamp(0, 255) << s;
    }

    return 0xFF000000 | ch(16) | ch(8) | ch(0);
  }

  static double _lum(int c) {
    double f(int s) {
      final v = ((c >> s) & 0xFF) / 255;
      return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4).toDouble();
    }

    return 0.2126 * f(16) + 0.7152 * f(8) + 0.0722 * f(0);
  }

  /// Contraste entre duas cores (1 a 21; texto comum precisa de 4,5).
  static double contrast(int a, int b) {
    final x = _lum(a), y = _lum(b);
    return (max(x, y) + 0.05) / (min(x, y) + 0.05);
  }

  /// Texto em cima de uma cor: branco quando dá para ler (como nos botões do Android), senão preto.
  static int onColor(int bg) => contrast(0xFFFFFFFF, bg) > 3 ? 0xFFFFFFFF : 0xFF000000;

  /// Branco ou preto: o de maior contraste.
  static int _best(int bg) => contrast(0xFFFFFFFF, bg) >= contrast(0xFF000000, bg) ? 0xFFFFFFFF : 0xFF000000;

  /// [c] clareada ou escurecida até ter o contraste pedido sobre [bg].
  static int readable(int c, int bg, double ratio) {
    final to = _best(bg);
    for (var t = 0.0; t < 1; t += 0.05) {
      final x = mix(c, to, t);
      if (contrast(x, bg) >= ratio) return x;
    }
    return to;
  }

  /// Gira o tom da cor em [degrees] (mesma saturação e luz; cinza continua cinza).
  static int shiftHue(int argb, double degrees) {
    final r = ((argb >> 16) & 0xFF) / 255, g = ((argb >> 8) & 0xFF) / 255, b = (argb & 0xFF) / 255;
    final hi = max(r, max(g, b)), lo = min(r, min(g, b)), d = hi - lo, l = (hi + lo) / 2;
    if (d == 0) return argb | 0xFF000000;
    final s = d / (1 - (2 * l - 1).abs());
    var h = hi == r ? ((g - b) / d) % 6 : (hi == g ? (b - r) / d + 2 : (r - g) / d + 4);
    h = (h * 60 + degrees) % 360;
    final c = (1 - (2 * l - 1).abs()) * s, x = c * (1 - ((h / 60) % 2 - 1).abs()), m = l - c / 2;
    final (rr, gg, bb) = switch (h ~/ 60) {
      0 => (c, x, 0.0),
      1 => (x, c, 0.0),
      2 => (0.0, c, x),
      3 => (0.0, x, c),
      4 => (x, 0.0, c),
      _ => (c, 0.0, x),
    };
    int ch(double v) => ((v + m) * 255).round().clamp(0, 255);
    return 0xFF000000 | (ch(rr) << 16) | (ch(gg) << 8) | ch(bb);
  }
}
