import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../fill_paint.dart';
import '../media_images.dart';
import '../shape_geometry.dart';
import 'resource_image.dart';

/// Paints [outline] as a blurred, offset copy in the shadow colour:
/// [offset] points along [core.Shadow.angle] (degrees counter-clockwise),
/// Gaussian sigma `blur / 2`. The copy is the fill (if [filled]) and the
/// stroke (if [stroke] is not null).
void paintShadow(
  Canvas canvas,
  core.Shadow? shadow,
  Path outline, {
  required bool filled,
  Path? strokePath,
  double strokeWidth = 0,
}) {
  if (shadow == null || shadow.isNone || shadow.color == null) return;
  final a = shadow.angle * math.pi / 180;
  final d = Offset(math.cos(a), -math.sin(a)) * shadow.offset;
  final color = uiColor(
    shadow.color!,
  ).withValues(alpha: (shadow.color!.alpha * shadow.opacity).clamp(0.0, 1.0));
  final sigma = shadow.blur / 2;
  final paint = Paint()..color = color;
  if (sigma > 0) paint.maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);
  canvas.save();
  canvas.translate(d.dx, d.dy);
  if (filled) canvas.drawPath(outline, paint);
  if (strokePath != null) {
    canvas.drawPath(
      strokePath,
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );
  }
  canvas.restore();
}

/// Strokes [path] centred on it with [stroke]; nothing for an empty stroke.
void paintStroke(Canvas canvas, Path path, core.Stroke? stroke) {
  if (stroke == null || stroke.isEmpty || stroke.color == null) return;
  canvas.drawPath(
    path,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke.width
      ..color = uiColor(stroke.color!),
  );
}

bool _hasStroke(core.Stroke? s) => s != null && !s.isEmpty && s.color != null;

/// Paints a shape: shadow, fill, stroke, and for the line preset the marks
/// at its ends. Fields are public for tests.
class ShapePainter extends CustomPainter {
  const ShapePainter({
    required this.path,
    this.fill,
    this.stroke,
    this.shadow,
    this.fillImage,
  });

  final core.ShapePath path;
  final core.Fill? fill;
  final core.Stroke? stroke;
  final core.Shadow? shadow;

  /// The decoded image of an [core.ImageFill], once loaded.
  final ui.Image? fillImage;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = shapePath(path, size);
    final closed = isClosedShape(path);
    final stroked = _hasStroke(stroke);
    final strokeOutline = stroked ? strokePathFor(path, size, stroke!) : null;
    paintShadow(
      canvas,
      shadow,
      outline,
      filled: closed && fill != null,
      strokePath: strokeOutline,
      strokeWidth: stroke?.width ?? 0,
    );
    if (closed) {
      final paint = paintForFill(fill, Offset.zero & size, image: fillImage);
      if (paint != null) canvas.drawPath(outline, paint);
    }
    if (stroked) {
      paintStroke(canvas, strokeOutline!, stroke);
      final ends = Paint()..color = uiColor(stroke!.color!);
      for (final mark in lineEndPaths(path, size, stroke!.width)) {
        canvas.drawPath(mark, ends);
      }
    }
  }

  @override
  bool shouldRepaint(ShapePainter old) =>
      old.path != path ||
      old.fill != fill ||
      old.stroke != stroke ||
      old.shadow != shadow ||
      old.fillImage != fillImage;
}

/// A [ShapePainter] filling its parent; an [core.ImageFill] is decoded
/// through [images].
class ShapeView extends StatelessWidget {
  const ShapeView({
    super.key,
    required this.path,
    this.fill,
    this.stroke,
    this.shadow,
    this.media,
    required this.images,
  });

  final core.ShapePath path;
  final core.Fill? fill;
  final core.Stroke? stroke;
  final core.Shadow? shadow;
  final MediaLookup? media;
  final MediaImages images;

  @override
  Widget build(BuildContext context) {
    Widget paint(ui.Image? image) => CustomPaint(
      painter: ShapePainter(
        path: path,
        fill: fill,
        stroke: stroke,
        shadow: shadow,
        fillImage: image,
      ),
      size: Size.infinite,
    );
    if (fill case core.ImageFill(:final resource)) {
      return ResourceImage(
        resource: resource,
        media: media,
        images: images,
        builder: (_, image) => paint(image),
      );
    }
    return paint(null);
  }
}
