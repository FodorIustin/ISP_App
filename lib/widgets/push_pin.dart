import 'package:flutter/material.dart';

import 'world_map_palette.dart';

/// A classic thumbtack, drawn upright: red head with a flat top cap, a narrow neck, a
/// wider dome base, and a steel needle whose tip is exactly at the point given (the
/// city's position). [height] points tall whatever the zoom.
abstract final class PushPin {
  static const double height = 36;

  /// Relative to the tip: where the head's middle is (the name pill sits next to it).
  static const Offset headCentre = Offset(0, -29.5);

  /// The touch area (44 × 44), relative to the tip: the whole pin and a little more.
  static Rect touchArea(Offset tip) => Rect.fromLTWH(tip.dx - 22, tip.dy - 40, 44, 44);

  /// The pin's own outline on screen (for keeping names off it).
  static Rect bounds(Offset tip) => Rect.fromLTRB(tip.dx - 8, tip.dy - height, tip.dx + 8, tip.dy);

  static void paint(Canvas canvas, Offset tip, WorldMapPalette p, {double scale = 1}) {
    canvas.save();
    canvas.translate(tip.dx, tip.dy);
    canvas.scale(scale);
    final fill = Paint()..isAntiAlias = true;

    // a small soft shadow to the right of the tip
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(5.5, -0.5), width: 11, height: 3.5),
      Paint()
        ..color = p.tackShadow
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
    );

    // needle: steel, with a lighter edge
    canvas.drawPath(
      Path()
        ..moveTo(-0.9, -14)
        ..lineTo(0.9, -14)
        ..lineTo(0.15, 0)
        ..lineTo(-0.15, 0)
        ..close(),
      fill..color = p.needle,
    );
    canvas.drawLine(const Offset(-0.5, -14), const Offset(-0.1, -1),
        Paint()
          ..color = p.needleEdge
          ..strokeWidth = 0.5);

    // dome base: wide at the bottom, rounded on top
    final base = Path()
      ..moveTo(-8, -13)
      ..lineTo(8, -13)
      ..cubicTo(8, -17, 4.5, -19.5, 0, -19.5)
      ..cubicTo(-4.5, -19.5, -8, -17, -8, -13)
      ..close();
    _shaded(canvas, base, const Rect.fromLTRB(-8, -19.5, 8, -13), p);

    // neck: narrow
    final neck = Path()..addRect(const Rect.fromLTRB(-3, -25, 3, -19));
    _shaded(canvas, neck, const Rect.fromLTRB(-3, -25, 3, -19), p);

    // head: a short cylinder...
    final head = Path()
      ..addRRect(RRect.fromRectAndRadius(
          const Rect.fromLTRB(-7.5, -34, 7.5, -24.5), const Radius.circular(2.5)));
    _shaded(canvas, head, const Rect.fromLTRB(-7.5, -34, 7.5, -24.5), p);
    // ...with a thin highlight down its lit side
    canvas.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTRB(-5.2, -32.5, -3.8, -26), const Radius.circular(1)),
        fill..color = p.tackHighlight);

    // flat top cap
    canvas.drawOval(const Rect.fromLTRB(-7.5, -36, 7.5, -32), fill..color = p.tackCap);
    canvas.drawOval(
        const Rect.fromLTRB(-7.5, -36, 7.5, -32),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.6
          ..color = p.tackShade);
    canvas.drawOval(const Rect.fromLTRB(-4.5, -35.4, -0.5, -34.2), fill..color = p.tackHighlight);
    canvas.restore();
  }

  /// Red, with its right side in the darker shade.
  static void _shaded(Canvas canvas, Path shape, Rect box, WorldMapPalette p) {
    canvas.drawPath(shape, Paint()..color = p.tackHead);
    canvas.save();
    canvas.clipPath(shape);
    canvas.drawRect(Rect.fromLTRB(box.left + box.width * 0.62, box.top, box.right, box.bottom),
        Paint()..color = p.tackShade);
    canvas.restore();
  }
}

/// A push pin as a widget (the legend).
class PushPinIcon extends StatelessWidget {
  const PushPinIcon({super.key, this.size = 18});
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size(size * 0.5, size),
        painter: _PushPinIconPainter(),
      );
}

class _PushPinIconPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => PushPin.paint(
      canvas, Offset(size.width / 2, size.height), WorldMapPalette.paperNavy,
      scale: size.height / PushPin.height);

  @override
  bool shouldRepaint(_PushPinIconPainter old) => false;
}
