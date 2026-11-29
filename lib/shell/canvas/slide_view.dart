import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../canvas/fill_paint.dart';
import '../../canvas/media_images.dart';
import '../../canvas/object_views/objects_layer.dart';

/// Paints [slide] at `slideSize * scale`: the background, then its objects
/// (in unscaled slide coordinates, scaled as one and clipped to the slide).
///
/// Without [media] image objects are grey boxes. [overrides] replace object
/// geometry for painting; [hiddenText] hides one object's text.
class SlideView extends StatelessWidget {
  const SlideView({
    super.key,
    required this.slide,
    required this.slideSize,
    this.scale = 1,
    this.media,
    this.images,
    this.overrides = const {},
    this.hiddenText,
  });

  final core.Slide slide;
  final core.Size2 slideSize;
  final double scale;
  final MediaLookup? media;

  /// The decode cache; shared by default.
  final MediaImages? images;
  final Map<core.ObjectId, core.Geometry> overrides;
  final core.ObjectId? hiddenText;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: slideSize.width * scale,
      height: slideSize.height * scale,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: SlideBackgroundPainter(slide.background),
            ),
          ),
          Positioned.fill(
            child: ClipRect(
              child: Transform.scale(
                scale: scale,
                alignment: Alignment.topLeft,
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: slideSize.width,
                  maxWidth: slideSize.width,
                  minHeight: slideSize.height,
                  maxHeight: slideSize.height,
                  child: ObjectsLayer(
                    objects: slide.contents,
                    media: media,
                    images: images,
                    overrides: overrides,
                    hiddenText: hiddenText,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Paints a slide background fill over its whole canvas: a solid colour, a
/// linear gradient, or flat grey for an image. A null fill is white.
class SlideBackgroundPainter extends CustomPainter {
  const SlideBackgroundPainter(this.fill);

  final core.Fill? fill;

  static const imagePlaceholder = kImagePlaceholder;

  static Color toUiColor(core.Color c) => uiColor(c);

  static core.Color fromUiColor(Color c) => coreColor(c);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint =
        paintForFill(fill, rect) ?? (Paint()..color = const Color(0xFFFFFFFF));
    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(SlideBackgroundPainter old) => old.fill != fill;
}
