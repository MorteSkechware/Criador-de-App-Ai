import '../models/app_project.dart';
import '../models/button_look.dart';
import 'code_check.dart';
import 'theme_palette.dart';

/// O que o motor achou num código colado.
class StyleReport {
  StyleReport(this.look, {this.color, this.label, this.textSize, this.found = const [], this.warnings = const []});
  final ButtonLook look;

  /// Cor do botão, texto e tamanho do texto, quando o código diz.
  final int? color;
  final String? label;
  final double? textSize;

  /// Nomes do que foi lido (para mostrar) e avisos (ex.: chave sem fechar).
  final List<String> found, warnings;

  String get summary => found.isEmpty
      ? 'Nenhum valor de estilo achado. Ex.: cornerRadius = 24.dp'
      : '${found.length} valor(es) lido(s): ${found.join(', ')}';

  void applyTo(AppComponent c) {
    if (found.isEmpty) return;
    c.buttonLook = look;
    if (color != null) c.background = color!;
    if (label != null) c.text = label!;
    if (textSize != null) c.textSize = textSize!;
  }
}

/// Motor de estilo: lê um trecho de código colado (Kotlin/Compose, XML do Android ou CSS) e tira dele o visual
/// do botão. O código não é executado nem entra no app: só os valores são aproveitados.
class StyleEngine {
  StyleEngine._();

  static const _num = r'(-?\d*\.?\d+)';
  static const _hex = r'(#[0-9a-fA-F]{3,8}\b|0x[0-9a-fA-F]{8}\b)';

  static StyleReport read(String code, {ButtonLook start = const ButtonLook()}) {
    final found = <String>[], warnings = <String>[];
    final css = !CodeCheck.isXml(code) && RegExp(r'[a-z]+-[a-z]+\s*:').hasMatch(code);
    final bad = CodeCheck.check(code);
    if (bad != null) warnings.add('$bad');
    // comentários não contam
    final src = code.replaceAll(RegExp(r'/\*[\s\S]*?\*/|<!--[\s\S]*?-->|(?<!:)//[^\n]*'), '');

    String? first(List<String> patterns) {
      for (final p in patterns) {
        final m = RegExp(p).firstMatch(src);
        if (m != null) return m.group(1);
      }
      return null;
    }

    double? number(String name, List<String> patterns) {
      final v = double.tryParse(first(patterns) ?? '');
      if (v != null) found.add(name);
      return v;
    }

    int? color(String name, List<String> patterns) {
      final v = first(patterns);
      final c = v == null ? null : _color(v, css: css);
      if (v != null && c == null) warnings.add('Cor inválida: $v');
      if (c != null) found.add(name);
      return c;
    }

    final pill = RegExp(r'\bCircleShape\b|RoundedCornerShape\(\s*50\s*\)|border-radius\s*:\s*50%').hasMatch(src);
    if (pill) found.add('cantos');
    final radius = pill
        ? 40.0
        : number('cantos', [
            '\\bcornerRadius\\s*=\\s*$_num',
            'RoundedCornerShape\\(\\s*$_num\\s*\\.dp',
            '(?:android:radius|app:cornerRadius|app:cardCornerRadius)\\s*=\\s*"$_num',
            'border-radius\\s*:\\s*$_num',
          ]);
    final border = number('borda', [
      '\\bborderWidth\\s*=\\s*$_num',
      'BorderStroke\\(\\s*$_num',
      '<stroke[^>]*android:width\\s*=\\s*"$_num',
      'app:strokeWidth\\s*=\\s*"$_num',
      '\\bborder(?:-width)?\\s*:\\s*$_num',
    ]);
    final borderColor = color('cor da borda', [
      '\\bborderColor\\s*=\\s*(?:Color\\()?"?$_hex',
      'BorderStroke\\([^,]*,\\s*(?:color\\s*=\\s*)?Color\\($_hex',
      '<stroke[^>]*android:color\\s*=\\s*"$_hex',
      'app:strokeColor\\s*=\\s*"$_hex',
      '\\bborder(?:-color)?\\s*:[^;]*?$_hex',
    ]);
    final elevation = number('sombra', [
      '\\b(?:elevation|shadowElevation|defaultElevation)\\s*=\\s*$_num',
      '(?:android:elevation|app:elevation|app:cardElevation)\\s*=\\s*"$_num',
      'box-shadow\\s*:\\s*-?[\\d.]+(?:px)?\\s+$_num',
    ]);
    final scale = number('encolher ao tocar', ['\\bscaleOnPress\\s*=\\s*$_num', 'scale\\(\\s*$_num\\s*\\)']);
    final glow = number('brilho', ['\\bglowIntensity\\s*=\\s*$_num']);
    final textSize = number('tamanho do texto', [
      '\\bfontSize\\s*=\\s*$_num',
      'android:textSize\\s*=\\s*"$_num',
      'font-size\\s*:\\s*$_num',
    ]);
    final label = first([r'\blabel\s*=\s*"([^"]+)"', r'android:text\s*=\s*"([^"@?][^"]*)"', r'\bText\(\s*(?:text\s*=\s*)?"([^"]+)"']);
    if (label != null) found.add('texto');

    // degradê: duas cores no código, ou só o pedido (aí a segunda sai da cor do botão)
    final pair = RegExp('(?:linearGradient|horizontalGradient|verticalGradient|linear-gradient)\\([^#0]*?(?:\\d+deg\\s*,\\s*)?(?:Color\\()?$_hex'
            '[^#]*?(?:Color\\()?$_hex')
        .firstMatch(src);
    int? from = pair == null ? null : _color(pair.group(1)!, css: css), to = pair == null ? null : _color(pair.group(2)!, css: css);
    from ??= _color(first(['android:startColor\\s*=\\s*"$_hex']) ?? '');
    to ??= _color(first(['android:endColor\\s*=\\s*"$_hex']) ?? '');
    final base = color('cor', [
          '\\baccentHex\\s*=\\s*"$_hex',
          '\\b(?:containerColor|backgroundColor)\\s*=\\s*Color\\($_hex',
          '<solid[^>]*android:color\\s*=\\s*"$_hex',
          '(?:android:backgroundTint|app:backgroundTint|app:cardBackgroundColor|android:background)\\s*=\\s*"$_hex',
          '\\bbackground(?:-color)?\\s*:\\s*$_hex',
        ]) ??
        from;
    final wants = first([r'\buseGradient\s*=\s*(true|false)\b']);
    var gradient = to ?? 0;
    if (wants == 'false') {
      gradient = 0;
    } else if (wants == 'true' && gradient == 0) {
      gradient = ThemePalette.shiftHue(base ?? 0xFF3F51B5, 42);
    }
    if (gradient != 0 || wants != null) found.add('degradê');

    return StyleReport(
      start.copyWith(
        radius: radius,
        borderWidth: border,
        borderColor: borderColor,
        elevation: elevation,
        gradient: gradient != 0 || wants != null ? gradient : null,
        glow: glow == null ? null : glow > 0.2,
        pressScale: scale,
      ),
      color: base,
      label: label,
      textSize: textSize?.clamp(8, 60).toDouble(),
      found: found,
      warnings: warnings,
    );
  }

  /// No CSS o transparente vem no fim (#RRGGBBAA); no Android, no começo.
  static int? _color(String v, {bool css = false}) {
    if (css && v.startsWith('#') && v.length == 9) return ButtonLook.colorOf('#${v.substring(7)}${v.substring(1, 7)}');
    return ButtonLook.colorOf(v);
  }
}
