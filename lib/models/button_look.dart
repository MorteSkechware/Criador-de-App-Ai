/// Estilo visual de um botão: cantos, borda, sombra, degradê e o efeito ao tocar.
///
/// No projeto (e no pedido da IA) é um texto curto, ex.: "cornerRadius=24; elevation=8; gradient=#FF06B6D4".
/// No app gerado vira só recurso XML (drawable e animator), então funciona igual em telas,
/// Custom Views, no compilador do celular, na nuvem e no Sketchware Pro.
class ButtonLook {
  const ButtonLook({
    this.radius = 20,
    this.borderWidth = 0,
    this.borderColor = 0,
    this.elevation = 0,
    this.gradient = 0,
    this.glow = false,
    this.pressScale = 1,
  });

  /// Cantos em dp (0 = reto, 40 = pílula).
  final double radius;
  final double borderWidth;

  /// ARGB; 0 = automática (branca ou preta, meio transparente).
  final int borderColor;

  /// Sombra em dp.
  final double elevation;

  /// Segunda cor do degradê (ARGB); 0 = cor lisa.
  final int gradient;

  /// Sombra na cor do botão (Android 9+; antes disso a sombra é a normal).
  final bool glow;

  /// Tamanho do botão enquanto o dedo está em cima (1 = não encolhe).
  final double pressScale;

  ButtonLook copyWith({
    double? radius,
    double? borderWidth,
    int? borderColor,
    double? elevation,
    int? gradient,
    bool? glow,
    double? pressScale,
  }) =>
      ButtonLook(
        radius: (radius ?? this.radius).clamp(0, 40).toDouble(),
        borderWidth: (borderWidth ?? this.borderWidth).clamp(0, 8).toDouble(),
        borderColor: borderColor ?? this.borderColor,
        elevation: (elevation ?? this.elevation).clamp(0, 24).toDouble(),
        gradient: gradient ?? this.gradient,
        glow: glow ?? this.glow,
        pressScale: (pressScale ?? this.pressScale).clamp(0.8, 1).toDouble(),
      );

  static String _n(double v) {
    final s = v.toStringAsFixed(2);
    return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
  }

  static String _hex(int c) => '#${(c & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0').toUpperCase()}';

  /// Texto guardado no projeto.
  String encode() => [
        'cornerRadius=${_n(radius)}',
        if (borderWidth > 0) 'borderWidth=${_n(borderWidth)}',
        if (borderWidth > 0 && borderColor != 0) 'borderColor=${_hex(borderColor)}',
        if (elevation > 0) 'elevation=${_n(elevation)}',
        if (gradient != 0) 'gradient=${_hex(gradient)}',
        if (glow) 'glow=true',
        if (pressScale < 1) 'scaleOnPress=${_n(pressScale)}',
      ].join('; ');

  /// Lê o texto do projeto. Valor torto (ex.: da IA) é ignorado; sem nenhum valor certo devolve null.
  static ButtonLook? decode(Object? v) {
    if (v is! String || v.trim().isEmpty) return null;
    var s = const ButtonLook();
    var any = false;
    for (final m in RegExp(r'([A-Za-z]+)\s*[=:]\s*([^;,\n]+)').allMatches(v)) {
      final raw = m.group(2)!.trim();
      final n = double.tryParse(raw.replaceAll(RegExp(r'\s*(?:\.?dp|px|f)$'), ''));
      final c = colorOf(raw);
      final next = switch (m.group(1)) {
        'cornerRadius' when n != null => s.copyWith(radius: n),
        'borderWidth' when n != null => s.copyWith(borderWidth: n),
        'borderColor' when c != null => s.copyWith(borderColor: c),
        'elevation' when n != null => s.copyWith(elevation: n),
        'gradient' when c != null => s.copyWith(gradient: c),
        'glow' => s.copyWith(glow: raw == 'true'),
        'scaleOnPress' when n != null => s.copyWith(pressScale: n),
        _ => null,
      };
      if (next == null) continue;
      s = next;
      any = true;
    }
    return any ? s : null;
  }

  /// "#RGB", "#RRGGBB", "#AARRGGBB" ou "0xAARRGGBB" -> ARGB.
  static int? colorOf(String v) {
    final m = RegExp(r'^(?:#|0x)([0-9a-fA-F]{3,8})$').firstMatch(v.trim());
    if (m == null) return null;
    var h = m.group(1)!;
    if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
    if (h.length == 6) h = 'FF$h';
    return h.length == 8 ? int.parse(h, radix: 16) : null;
  }

  @override
  bool operator ==(Object other) => other is ButtonLook && other.encode() == encode();
  @override
  int get hashCode => encode().hashCode;
}

/// Estilos prontos do botão (nome, cor do botão, estilo).
const buttonStylePresets = <(String, int, ButtonLook)>[
  ('Pílula neon', 0xFF06B6D4, ButtonLook(radius: 28, elevation: 12, borderWidth: 1.5, gradient: 0xFF6366F1, glow: true, pressScale: 0.91)),
  ('Reto forte', 0xFFF59E0B, ButtonLook(radius: 4, borderWidth: 3, borderColor: 0xFF141824, pressScale: 0.96)),
  ('Aurora', 0xFF38BDF8, ButtonLook(radius: 30, borderWidth: 1, elevation: 8, gradient: 0xFFA855F7, pressScale: 0.94)),
  ('Suave', 0xFF6366F1, ButtonLook(radius: 16, elevation: 3, pressScale: 0.97)),
  ('Pôr do sol', 0xFFEA580C, ButtonLook(radius: 22, elevation: 6, gradient: 0xFFEC4899, pressScale: 0.94)),
  ('Só contorno', 0x00FFFFFF, ButtonLook(radius: 20, borderWidth: 2, borderColor: 0xFF6366F1, pressScale: 0.96)),
];
