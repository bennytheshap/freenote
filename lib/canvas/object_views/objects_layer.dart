import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../media_images.dart';
import '../shape_geometry.dart';
import 'image_view.dart';
import 'shape_view.dart';
import 'textbox_view.dart';

/// Shared by every view that is not given its own, so thumbnails and the
/// canvas decode an image once.
final MediaImages sharedMediaImages = MediaImages();

/// Paints [objects] back to front in unscaled slide coordinates. Wrap it in
/// a scale to zoom. Each child is keyed by its object id.
///
/// [overrides] replace an object's geometry for painting only (drag
/// previews); [hiddenText] suppresses the text of one textbox or shape (a
/// text editor draws over it). Without [media], images are grey boxes.
class ObjectsLayer extends StatelessWidget {
  const ObjectsLayer({
    super.key,
    required this.objects,
    required this.media,
    this.images,
    this.overrides = const {},
    this.hiddenText,
  });

  final List<core.SlideObject> objects;
  final MediaLookup? media;
  final MediaImages? images;
  final Map<core.ObjectId, core.Geometry> overrides;
  final core.ObjectId? hiddenText;

  @override
  Widget build(BuildContext context) {
    final images = this.images ?? sharedMediaImages;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final o in objects)
          if (o.isVisible)
            _ObjectView(
              key: ValueKey(o.id),
              object: o,
              media: media,
              images: images,
              overrides: overrides,
              hiddenText: hiddenText,
            ),
      ],
    );
  }
}

class _ObjectView extends StatelessWidget {
  const _ObjectView({
    super.key,
    required this.object,
    required this.media,
    required this.images,
    required this.overrides,
    required this.hiddenText,
  });

  final core.SlideObject object;
  final MediaLookup? media;
  final MediaImages images;
  final Map<core.ObjectId, core.Geometry> overrides;
  final core.ObjectId? hiddenText;

  @override
  Widget build(BuildContext context) {
    final o = object.object;
    if (o is core.Group) {
      return Positioned.fill(
        child: Opacity(
          opacity: o.opacity.clamp(0.0, 1.0),
          child: ObjectsLayer(
            objects: o.children,
            media: media,
            images: images,
            overrides: overrides,
            hiddenText: hiddenText,
          ),
        ),
      );
    }
    final g = overrides[object.id] ?? o.geometry;
    final w = g.size.width, h = g.size.height;
    if (!(w.isFinite && h.isFinite && g.position.x.isFinite) ||
        !g.position.y.isFinite) {
      return const SizedBox.shrink();
    }
    final Widget content;
    switch (o) {
      case core.Textbox():
        content = TextboxView(
          id: object.id,
          object: o,
          hideText: hiddenText == object.id,
        );
      case core.ShapeObject():
        content = Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: ShapeView(
                path: o.path,
                fill: o.fill,
                stroke: o.stroke,
                shadow: o.shadow,
                media: media,
                images: images,
              ),
            ),
            if (o.text != null && hiddenText != object.id)
              TextOverlay(id: object.id, text: o.text!, centered: true),
          ],
        );
      case core.ImageObject():
        content = ImageView(object: o, media: media, images: images);
      case core.UnknownObject():
        if (w <= 0 || h <= 0) return const SizedBox.shrink();
        content = CustomPaint(
          key: ValueKey('unknown_${object.id}'),
          painter: _PlaceholderPainter(),
          size: Size.infinite,
        );
      case core.Group():
        return const SizedBox.shrink();
    }
    return Positioned(
      left: g.position.x,
      top: g.position.y,
      width: math.max(0, w),
      height: math.max(0, h),
      child: Opacity(
        opacity: o.opacity.clamp(0.0, 1.0),
        child: Transform(
          alignment: Alignment.center,
          transform: objectMatrix(g),
          child: content,
        ),
      ),
    );
  }
}

/// The matrix applied about the box centre: mirror (flips), then rotate
/// counter-clockwise (Flutter's rotationZ is clockwise on a y-down screen).
Matrix4 objectMatrix(core.Geometry g) =>
    Matrix4.rotationZ(-g.rotation * math.pi / 180)..multiply(
      Matrix4.diagonal3Values(
        g.flipHorizontal ? -1 : 1,
        g.flipVertical ? -1 : 1,
        1,
      ),
    );

/// A dashed grey outline standing in for an object of an unknown kind.
class _PlaceholderPainter extends CustomPainter {
  static final _rect = core.ShapePath('rectangle', const {});
  static final _stroke = core.Stroke(
    color: core.Color(0.6, 0.6, 0.6, 1),
    width: 2,
    pattern: core.StrokePattern.dash,
  );

  @override
  void paint(Canvas canvas, Size size) {
    paintStroke(canvas, strokePathFor(_rect, size, _stroke), _stroke);
  }

  @override
  bool shouldRepaint(_PlaceholderPainter old) => false;
}
