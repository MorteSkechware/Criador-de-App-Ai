import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Medidas do encaixe (dente/entalhe) das peças, como blocos de quebra-cabeça.
class Puzzle {
  static const notchX = 14.0; // onde começa o entalhe
  static const notchW = 22.0; // largura do entalhe
  static const notchH = 5.0; // profundidade
  static const arm = 14.0; // largura do "braço" do bloco em C
  static const radius = 4.0;
}

/// Contorno de peça de comando: entalhe em cima ([top]) e dente embaixo ([bottom]).
/// [hat] = topo arredondado (bloco de evento). [bottomAt] = posição x do dente.
class PuzzleBorder extends ShapeBorder {
  const PuzzleBorder({this.top = true, this.bottom = true, this.hat = false, this.bottomAt = Puzzle.notchX, this.topAt = Puzzle.notchX, this.side = BorderSide.none});
  final double topAt;
  final bool top;
  final bool bottom;
  final bool hat;
  final double bottomAt;
  final BorderSide side;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  ShapeBorder scale(double t) => this;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect);

  @override
  Path getOuterPath(Rect r, {TextDirection? textDirection}) {
    const rad = Puzzle.radius, nw = Puzzle.notchW, nh = Puzzle.notchH;
    final nx = topAt;
    final p = Path();
    if (hat) {
      p.moveTo(r.left, r.top + 14);
      p.quadraticBezierTo(r.left + math.min(60, r.width / 2), r.top - 6, r.left + math.min(120, r.width - rad), r.top + 6);
      p.lineTo(r.right - rad, r.top + 6);
      p.quadraticBezierTo(r.right, r.top + 6, r.right, r.top + 6 + rad);
    } else {
      p.moveTo(r.left, r.top + rad);
      p.quadraticBezierTo(r.left, r.top, r.left + rad, r.top);
      if (top) {
        p.lineTo(r.left + nx, r.top);
        p.lineTo(r.left + nx + 4, r.top + nh);
        p.lineTo(r.left + nx + nw - 4, r.top + nh);
        p.lineTo(r.left + nx + nw, r.top);
      }
      p.lineTo(r.right - rad, r.top);
      p.quadraticBezierTo(r.right, r.top, r.right, r.top + rad);
    }
    p.lineTo(r.right, r.bottom - rad);
    p.quadraticBezierTo(r.right, r.bottom, r.right - rad, r.bottom);
    if (bottom) {
      final bx = r.left + bottomAt;
      p.lineTo(bx + nw, r.bottom);
      p.lineTo(bx + nw - 4, r.bottom + nh);
      p.lineTo(bx + 4, r.bottom + nh);
      p.lineTo(bx, r.bottom);
    }
    p.lineTo(r.left + rad, r.bottom);
    p.quadraticBezierTo(r.left, r.bottom, r.left, r.bottom - rad);
    p.close();
    return p;
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    canvas.drawPath(getOuterPath(rect), side.toPaint());
  }
}

/// Hexágono (condição verdadeiro/falso).
class HexBorder extends ShapeBorder {
  const HexBorder({this.side = BorderSide.none});
  final BorderSide side;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  ShapeBorder scale(double t) => this;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect);

  @override
  Path getOuterPath(Rect r, {TextDirection? textDirection}) {
    final h = math.min(r.height / 2, r.width / 4);
    return Path()
      ..moveTo(r.left, r.center.dy)
      ..lineTo(r.left + h, r.top)
      ..lineTo(r.right - h, r.top)
      ..lineTo(r.right, r.center.dy)
      ..lineTo(r.right - h, r.bottom)
      ..lineTo(r.left + h, r.bottom)
      ..close();
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    canvas.drawPath(getOuterPath(rect), side.toPaint());
  }
}

/// Formato da peça de valor: 'b' hexágono, 'd' arredondado, 's' retângulo.
ShapeBorder reporterShape(String type, {BorderSide side = BorderSide.none}) => switch (type) {
      'b' => HexBorder(side: side),
      'd' => StadiumBorder(side: side),
      _ => RoundedRectangleBorder(borderRadius: BorderRadius.circular(3), side: side),
    };

Color puzzleEdge(Color c) => Color.lerp(c, Colors.black, 0.28)!;

/// Peça de comando pronta: [child] dentro do contorno de encaixe.
class PuzzlePiece extends StatelessWidget {
  const PuzzlePiece({
    super.key,
    required this.color,
    required this.child,
    this.top = true,
    this.bottom = true,
    this.hat = false,
    this.bottomAt = Puzzle.notchX,
    this.topAt = Puzzle.notchX,
    this.padding = const EdgeInsets.fromLTRB(10, 8, 12, 8),
  });
  final Color color;
  final Widget child;
  final bool top, bottom, hat;
  final double bottomAt, topAt;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        padding: hat ? padding.copyWith(top: padding.top + 10) : padding,
        decoration: ShapeDecoration(
          color: color,
          shape: PuzzleBorder(top: top, bottom: bottom, hat: hat, bottomAt: bottomAt, topAt: topAt, side: BorderSide(color: puzzleEdge(color), width: 1)),
          shadows: const [BoxShadow(color: Color(0x33000000), blurRadius: 1.5, offset: Offset(0, 1))],
        ),
        child: child,
      );
}
