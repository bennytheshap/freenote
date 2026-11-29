import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

/// The placeholder grey used wherever an image is missing or not loaded.
const kImagePlaceholder = Color(0xFFBDBDBD);

Color uiColor(core.Color c) =>
    Color.from(alpha: c.alpha, red: c.red, green: c.green, blue: c.blue);

core.Color coreColor(Color c) => core.Color(
  c.r.clamp(0.0, 1.0),
  c.g.clamp(0.0, 1.0),
  c.b.clamp(0.0, 1.0),
  c.a.clamp(0.0, 1.0),
);

/// A linear gradient across [rect]. [core.GradientFill.angle] is
/// counter-clockwise degrees; 0 runs left to right. The gradient line passes
/// through the centre and is long enough that the corners take the end
/// colours.
ui.Shader gradientShader(core.GradientFill g, Rect rect) {
  final a = g.angle * math.pi / 180;
  final dir = Offset(math.cos(a), -math.sin(a));
  final half = (rect.width * dir.dx.abs() + rect.height * dir.dy.abs()) / 2;
  final c = rect.center;
  return ui.Gradient.linear(
    c - dir * half,
    c + dir * half,
    [for (final s in g.stops) uiColor(s.color)],
    [for (final s in g.stops) s.fraction.clamp(0.0, 1.0)],
  );
}

/// The paint that fills [rect] with [fill], or null when it paints nothing
/// (no fill, or a gradient without stops). An [core.ImageFill] covers the
/// rect with [image] (centre-cropped), or is flat grey while it is null.
Paint? paintForFill(core.Fill? fill, Rect rect, {ui.Image? image}) {
  final paint = Paint();
  switch (fill) {
    case null:
      return null;
    case core.ColorFill(:final color):
      paint.color = uiColor(color);
    case core.GradientFill g when g.stops.length >= 2:
      paint.shader = gradientShader(g, rect);
    case core.GradientFill g when g.stops.length == 1:
      paint.color = uiColor(g.stops.single.color);
    case core.GradientFill():
      return null;
    case core.ImageFill():
      if (image == null || rect.isEmpty) {
        paint.color = kImagePlaceholder;
      } else {
        final s = math.max(
          rect.width / image.width,
          rect.height / image.height,
        );
        final m = Matrix4.translationValues(
          rect.left + (rect.width - image.width * s) / 2,
          rect.top + (rect.height - image.height * s) / 2,
          0,
        )..multiply(Matrix4.diagonal3Values(s, s, 1));
        paint.shader = ImageShader(
          image,
          TileMode.clamp,
          TileMode.clamp,
          m.storage,
        );
      }
  }
  return paint;
}
