import 'package:material_ui/material_ui.dart';

import '../models/app_project.dart';
import '../services/theme_palette.dart';

/// Botão com estilo, igual ao que sai no app. Com [live] ele encolhe ao toque, como no celular.
class LookButton extends StatefulWidget {
  const LookButton({super.key, required this.project, required this.component, this.live = true});
  final AppProject project;
  final AppComponent component;
  final bool live;

  @override
  State<LookButton> createState() => _LookButtonState();
}

class _LookButtonState extends State<LookButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.component, l = c.buttonLook!;
    final base = c.background == 0 ? widget.project.color : c.background;
    final clear = (base >> 24) < 0x40;
    final on = clear ? (widget.project.darkTheme ? 0xFFFFFFFF : 0xFF000000) : ThemePalette.onColor(base | 0xFF000000);
    final shape = BorderRadius.circular(l.radius);
    final shadow = l.glow ? Color(base | 0xFF000000).withValues(alpha: 0.55) : Colors.black38;
    final box = Container(
      constraints: const BoxConstraints(minHeight: 48, minWidth: 88),
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 24),
      decoration: BoxDecoration(
        color: l.gradient == 0 ? Color(base) : null,
        gradient: l.gradient == 0 ? null : LinearGradient(colors: [Color(base), Color(l.gradient)]),
        borderRadius: shape,
        border: l.borderWidth > 0
            ? Border.all(width: l.borderWidth, color: Color(l.borderColor != 0 ? l.borderColor : (on & 0xFFFFFF) | 0x59000000))
            : null,
        boxShadow: l.elevation > 0 && !clear ? [BoxShadow(color: shadow, blurRadius: l.elevation * 1.2, offset: Offset(0, l.elevation / 2.5))] : null,
      ),
      child: Align(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          c.type == CompType.button ? c.text.toUpperCase() : c.text,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Color(c.color == 0 ? on : c.color),
            fontSize: c.textSize,
            fontWeight: c.bold ? FontWeight.bold : FontWeight.w500,
            fontStyle: c.italic ? FontStyle.italic : FontStyle.normal,
          ),
        ),
      ),
    );
    if (!widget.live) return box;
    return Listener(
      onPointerDown: (_) => setState(() => _down = true),
      onPointerUp: (_) => setState(() => _down = false),
      onPointerCancel: (_) => setState(() => _down = false),
      child: AnimatedScale(
        scale: _down ? l.pressScale : 1,
        duration: Duration(milliseconds: _down ? 90 : 260),
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: box,
      ),
    );
  }
}
