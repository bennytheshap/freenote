import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../fill_paint.dart';
import '../media_images.dart';
import '../shape_geometry.dart';
import 'resource_image.dart';
import 'shape_view.dart';

/// Paints an image: the [crop] source rectangle stretched into the box and
/// clipped by [mask], then stroke and shadow. Grey while [image] is null.
class ImagePainter extends CustomPainter {
  const ImagePainter({
    required this.image,
    this.crop = core.CropRect.full,
    this.mask,
    this.stroke,
    this.shadow,
  });

  final ui.Image? image;
  final core.CropRect crop;
  final core.ShapePath? mask;
  final core.Stroke? stroke;
  final core.Shadow? shadow;

  static final _rectangle = core.ShapePath('rectangle', const {});

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final shape = mask ?? _rectangle;
    final outline = mask != null
        ? shapePath(mask!, size)
        : (Path()..addRect(box));
    final hasStroke =
        stroke != null && !stroke!.isEmpty && stroke!.color != null;
    final strokeOutline = hasStroke
        ? strokePathFor(shape, size, stroke!)
        : null;
    paintShadow(
      canvas,
      shadow,
      outline,
      filled: true,
      strokePath: strokeOutline,
      strokeWidth: stroke?.width ?? 0,
    );
    final img = image;
    if (img == null) {
      canvas.drawPath(outline, Paint()..color = kImagePlaceholder);
    } else {
      final c = crop.isValid ? crop : core.CropRect.full;
      final src = Rect.fromLTWH(
        c.left * img.width,
        c.top * img.height,
        c.width * img.width,
        c.height * img.height,
      );
      canvas.save();
      canvas.clipPath(outline);
      canvas.drawImageRect(
        img,
        src,
        box,
        Paint()..filterQuality = FilterQuality.medium,
      );
      canvas.restore();
    }
    if (hasStroke) paintStroke(canvas, strokeOutline!, stroke);
  }

  @override
  bool shouldRepaint(ImagePainter old) =>
      old.image != image ||
      old.crop != crop ||
      old.mask != mask ||
      old.stroke != stroke ||
      old.shadow != shadow;
}

/// An [ImagePainter] filling its parent, with the image decoded through
/// [images]; a grey box without [media] or bytes.
class ImageView extends StatelessWidget {
  const ImageView({
    super.key,
    required this.object,
    required this.media,
    required this.images,
  });

  final core.ImageObject object;
  final MediaLookup? media;
  final MediaImages images;

  @override
  Widget build(BuildContext context) => ResourceImage(
    resource: object.resource,
    media: media,
    images: images,
    builder: (_, image) => CustomPaint(
      painter: ImagePainter(
        image: image,
        crop: object.crop,
        mask: object.mask,
        stroke: object.stroke,
        shadow: object.shadow,
      ),
      size: Size.infinite,
    ),
  );
}
