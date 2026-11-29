import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

/// Paints [slide] at `slideSize * scale`. Today it draws only the
/// background; plan 3 adds a contents layer above it.
class SlideView extends StatelessWidget {
  const SlideView({
    super.key,
    required this.slide,
    required this.slideSize,
    this.scale = 1,
  });

  final core.Slide slide;
  final core.Size2 slideSize;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: slideSize.width * scale,
      height: slideSize.height * scale,
      child: CustomPaint(
        painter: SlideBackgroundPainter(slide.background),
        size: Size.infinite,
      ),
    );
  }
}

/// Paints a slide background fill over its whole canvas: a solid colour, a
/// linear gradient, or (until plan 3) flat grey for an image. A null fill is
/// white.
class SlideBackgroundPainter extends CustomPainter {
  const SlideBackgroundPainter(this.fill);

  final core.Fill? fill;

  static const imagePlaceholder = Color(0xFFBDBDBD);

  static Color toUiColor(core.Color c) =>
      Color.from(alpha: c.alpha, red: c.red, green: c.green, blue: c.blue);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint();
    switch (fill) {
      case core.ColorFill(:final color):
        paint.color = toUiColor(color);
      case core.GradientFill gradient when gradient.stops.length >= 2:
        // Angle is counter-clockwise degrees; 0 runs left to right. The
        // gradient line passes through the centre and is long enough that
        // the corners take the end colours.
        final a = gradient.angle * math.pi / 180;
        final dir = Offset(math.cos(a), -math.sin(a));
        final half =
            (size.width * dir.dx.abs() + size.height * dir.dy.abs()) / 2;
        final c = rect.center;
        paint.shader = ui.Gradient.linear(
          c - dir * half,
          c + dir * half,
          [for (final s in gradient.stops) toUiColor(s.color)],
          [for (final s in gradient.stops) s.fraction.clamp(0.0, 1.0)],
        );
      case core.GradientFill gradient when gradient.stops.length == 1:
        paint.color = toUiColor(gradient.stops.single.color);
      case core.ImageFill():
        paint.color = imagePlaceholder;
      case core.GradientFill() || null:
        paint.color = const Color(0xFFFFFFFF);
    }
    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(SlideBackgroundPainter old) => old.fill != fill;
}
