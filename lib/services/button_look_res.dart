import '../models/app_project.dart';
import '../models/button_look.dart';
import 'theme_palette.dart';

/// Recursos XML do estilo do botão (drawable com ondinha + animator do toque) e os atributos do layout.
class ButtonLookRes {
  ButtonLookRes._();

  static const prefix = 'estilo_';
  static const _mark = 'criador:estilo ';

  /// Atributos do layout que o estilo escreve (não são "personalizados").
  static const ownAttrs = {'android:stateListAnimator', 'app:backgroundTint'};

  static String _hex(int argb) => '#${(argb & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0').toUpperCase()}';

  /// Nome curto que só depende do conteúdo: dois botões iguais usam o mesmo arquivo.
  static String _hash(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
    }
    return h.toRadixString(16).padLeft(8, '0');
  }

  static int _base(AppProject p, AppComponent c) => c.background == 0 ? p.color : c.background;

  /// Botão sem cor própria num app com as cores do papel de parede: segue o tema.
  static bool _themed(AppProject p, AppComponent c) => c.background == 0 && p.dynamicOn;

  static String _key(AppProject p, AppComponent c) => '${c.buttonLook!.encode()}|${_themed(p, c) ? 'tema' : _hex(_base(p, c))}';

  static String drawable(AppProject p, AppComponent c) => '$prefix${_hash(_key(p, c))}';

  static String _animator(AppComponent c) => '${prefix}toque_${_hash('${c.buttonLook!.pressScale}|${c.scaleX}|${c.scaleY}')}';

  static List<String> attrs(AppProject p, AppComponent c, {required bool androidx}) {
    final l = c.buttonLook!;
    return [
      'android:background="@drawable/${drawable(p, c)}"',
      // o MaterialButton pinta o fundo com a cor do tema se isto não for tirado
      if (androidx) 'app:backgroundTint="@null"',
      'android:elevation="${l.elevation}dp"',
      'android:stateListAnimator="${l.pressScale < 1 ? '@animator/${_animator(c)}' : '@null'}"',
    ];
  }

  static bool has(AppComponent c) => c.buttonLook != null && c.type.isButton;

  /// Arquivos de res/ (caminho sem "res/") de todos os botões com estilo.
  static Map<String, String> files(AppProject p) => {
        for (final s in [...p.screens, ...p.customViews])
          for (final c in s.all)
            if (has(c)) ...{
              'drawable/${drawable(p, c)}.xml': _drawableXml(p, c),
              if (c.buttonLook!.pressScale < 1) 'animator/${_animator(c)}.xml': _animatorXml(c),
            },
      };

  static String _drawableXml(AppProject p, AppComponent c) {
    final l = c.buttonLook!;
    final base = _base(p, c);
    final fill = _themed(p, c) ? '?attr/colorPrimary' : _hex(base);
    // cor de cima (borda e ondinha): em fundo transparente vale o tema claro/escuro do app
    final on = (base >> 24) < 0x40 ? (p.darkTheme ? 0xFFFFFFFF : 0xFF000000) : ThemePalette.onColor(base | 0xFF000000);
    final border = l.borderColor != 0 ? l.borderColor : (on & 0xFFFFFF) | 0x59000000;
    final corners = '            <corners android:radius="${l.radius}dp" />\n';
    return '<?xml version="1.0" encoding="utf-8"?>\n'
        '<!-- $_mark${l.encode()} -->\n'
        '<ripple xmlns:android="http://schemas.android.com/apk/res/android" android:color="${_hex((on & 0xFFFFFF) | 0x33000000)}">\n'
        '    <item android:id="@android:id/mask">\n'
        '        <shape android:shape="rectangle">\n'
        '            <solid android:color="#FFFFFFFF" />\n$corners'
        '        </shape>\n'
        '    </item>\n'
        '    <item>\n'
        '        <shape android:shape="rectangle">\n'
        '${l.gradient != 0 ? '            <gradient android:angle="0" android:startColor="$fill" android:endColor="${_hex(l.gradient)}" />\n' : '            <solid android:color="$fill" />\n'}'
        '$corners'
        '${l.borderWidth > 0 ? '            <stroke android:width="${l.borderWidth}dp" android:color="${_hex(border)}" />\n' : ''}'
        '        </shape>\n'
        '    </item>\n'
        '</ripple>\n';
  }

  static String _animatorXml(AppComponent c) {
    String set(double k, int ms, String curve) => [
          for (final (n, v) in [('scaleX', c.scaleX), ('scaleY', c.scaleY)])
            '            <objectAnimator android:propertyName="$n" android:duration="$ms" android:valueTo="${(v * k).toStringAsFixed(3)}" '
                'android:valueType="floatType" android:interpolator="@android:anim/$curve" />\n',
        ].join();
    return '<?xml version="1.0" encoding="utf-8"?>\n'
        '<selector xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <item android:state_pressed="true">\n        <set>\n${set(c.buttonLook!.pressScale, 90, 'decelerate_interpolator')}        </set>\n    </item>\n'
        '    <item>\n        <set>\n${set(1, 260, 'overshoot_interpolator')}        </set>\n    </item>\n'
        '</selector>\n';
  }

  /// Projeto .swb feito no Criador: o desenho do estilo volta a ser estilo editável.
  static void restore(AppProject p) {
    final used = <String>{};
    for (final s in [...p.screens, ...p.customViews]) {
      for (final c in s.all) {
        if (!c.type.isButton || !c.bgImage.startsWith(prefix)) continue;
        final m = RegExp('<!-- $_mark(.*?) -->').firstMatch(p.resFiles['drawable/${c.bgImage}.xml'] ?? '');
        final look = ButtonLook.decode(m?.group(1));
        if (look == null) continue;
        // o Pro não guarda cor transparente (ex.: só contorno): ela volta do desenho
        final fill = ButtonLook.colorOf(RegExp('(?:<solid|<gradient[^>]*) android:(?:color|startColor)="(#[0-9A-F]{8})"')
                .allMatches(p.resFiles['drawable/${c.bgImage}.xml']!)
                .lastOrNull
                ?.group(1) ??
            '');
        if (c.background == 0 && fill != null && fill != p.color) c.background = fill;
        used.add('drawable/${c.bgImage}.xml');
        final anim = c.customAttrs['android:stateListAnimator'] ?? '';
        if (anim.startsWith('@animator/')) used.add('${anim.substring(1)}.xml');
        c
          ..buttonLook = look
          ..bgImage = ''
          ..customAttrs.removeWhere((k, _) => ownAttrs.contains(k) || k == 'android:elevation');
      }
    }
    used.forEach(p.resFiles.remove);
  }
}
