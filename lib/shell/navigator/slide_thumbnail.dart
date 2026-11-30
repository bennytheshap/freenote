import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../app/theme.dart';
import '../../canvas/media_images.dart';
import '../canvas/slide_view.dart';

/// Layout constants shared by [SlideThumbnail] and the navigator's scroll
/// maths (item heights are deterministic from the list width).
abstract final class ThumbnailMetrics {
  static const double numberWidth = 28;
  static const double hPad = 8;
  static const double vPad = 4;
  static const double ring = 3;
  static const double skippedHeight = 8;

  static double thumbWidth(double listWidth) =>
      (listWidth - 2 * hPad - numberWidth - 2 * ring).clamp(8, 1e9);

  static double itemHeight(
    double listWidth,
    core.Size2 slideSize,
    bool skipped,
  ) {
    if (skipped) return skippedHeight + 2 * vPad;
    final h = thumbWidth(listWidth) * slideSize.height / slideSize.width;
    return h + 2 * ring + 2 * vPad;
  }
}

/// One navigator row: the 1-based slide number, then a [SlideView] inside a
/// selection ring (solid for the focus slide), or an 8px bar if skipped.
class SlideThumbnail extends StatelessWidget {
  const SlideThumbnail({
    super.key,
    required this.slide,
    required this.number,
    required this.slideSize,
    required this.width,
    required this.selected,
    required this.focused,
    this.media,
    this.images,
    this.layout,
    this.stylesheet,
  });

  final core.Slide slide;
  final int number;
  final core.Size2 slideSize;

  /// Width of the whole row.
  final double width;
  final bool selected;
  final bool focused;

  /// Where image bytes come from; without it images are grey boxes.
  final MediaLookup? media;
  final MediaImages? images;

  /// The slide's layout and the document stylesheet, for the layout
  /// background, chrome and styled placeholders.
  final core.SlideLayout? layout;
  final core.Stylesheet? stylesheet;

  @override
  Widget build(BuildContext context) {
    final accent = focused
        ? FreenoteTheme.selectionAccent
        : FreenoteTheme.selectionAccent.withAlpha(0x80);
    final ringColor = selected ? accent : const Color(0x00000000);
    final Widget body;
    if (slide.isSkipped) {
      body = Center(
        child: SizedBox(
          key: ValueKey('skipped_bar_${slide.id}'),
          height: ThumbnailMetrics.skippedHeight,
          width: ThumbnailMetrics.thumbWidth(width),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: selected ? accent : const Color(0xFFC4C4C4),
              borderRadius: const BorderRadius.all(Radius.circular(2)),
            ),
          ),
        ),
      );
    } else {
      final scale = ThumbnailMetrics.thumbWidth(width) / slideSize.width;
      body = DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: ringColor, width: ThumbnailMetrics.ring),
        ),
        child: RepaintBoundary(
          child: IgnorePointer(
            child: SlideView(
              slide: slide,
              slideSize: slideSize,
              scale: scale,
              media: media,
              images: images,
              layout: layout,
              stylesheet: stylesheet,
              slideNumber: number,
              showPlaceholderHints: false,
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ThumbnailMetrics.hPad,
        vertical: ThumbnailMetrics.vPad,
      ),
      child: Row(
        crossAxisAlignment: slide.isSkipped
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: ThumbnailMetrics.numberWidth,
            child: Padding(
              padding: EdgeInsets.only(
                right: 6,
                top: slide.isSkipped ? 0 : ThumbnailMetrics.ring,
              ),
              child: Text(
                '$number',
                textAlign: TextAlign.right,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontFamily: FreenoteTheme.fontFamily,
                  fontSize: slide.isSkipped ? 9 : 11,
                  height: 1,
                  color: const Color(0xFF6E6E6E),
                ),
              ),
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}
