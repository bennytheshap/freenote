import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../text_style.dart';
import 'shape_view.dart';

final _rectangle = core.ShapePath('rectangle', const {});

/// Text inside the [kTextInset] box of its parent. It never clips: taller
/// text overflows the bottom ([centered] false) or both ends ([centered]).
class TextOverlay extends StatelessWidget {
  const TextOverlay({
    super.key,
    required this.id,
    required this.text,
    this.centered = false,
    this.fontScale = 1.0,
    this.clip = false,
  });

  final core.ObjectId id;
  final core.Text text;
  final bool centered;

  /// Multiplies every font size (shrink-to-fit).
  final double fontScale;

  /// Clips the text to the box (when it still overflows at the smallest
  /// shrink scale).
  final bool clip;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.all(kTextInset),
      child: OverflowBox(
        alignment: centered ? Alignment.center : Alignment.topLeft,
        minHeight: 0,
        maxHeight: double.infinity,
        child: TextBlock(
          key: ValueKey('text_block_$id'),
          text: text,
          fontScale: fontScale,
        ),
      ),
    );
    return Positioned.fill(child: clip ? ClipRect(child: content) : content);
  }
}

/// A text box: optional fill and stroke behind its text.
class TextboxView extends StatelessWidget {
  const TextboxView({
    super.key,
    required this.id,
    required this.object,
    this.hideText = false,
    this.text,
  });

  final core.ObjectId id;
  final core.Textbox object;
  final bool hideText;

  /// Shown instead of the object's own text (a placeholder prompt or a live
  /// slide number).
  final core.Text? text;

  @override
  Widget build(BuildContext context) {
    final hasStroke = object.stroke != null && !object.stroke!.isEmpty;
    Widget build(double scale) => Stack(
      clipBehavior: Clip.none,
      children: [
        if (object.fill != null || hasStroke)
          Positioned.fill(
            child: CustomPaint(
              painter: ShapePainter(
                path: _rectangle,
                fill: object.fill,
                stroke: object.stroke,
              ),
            ),
          ),
        if (!hideText)
          TextOverlay(
            id: id,
            text: text ?? object.text,
            fontScale: scale,
            clip: object.shrinkToFit,
          ),
      ],
    );
    if (!object.shrinkToFit || hideText) return build(1.0);
    return LayoutBuilder(
      builder: (context, constraints) => build(
        computeShrinkScale(
          text ?? object.text,
          Size(
            constraints.maxWidth - 2 * kTextInset,
            constraints.maxHeight - 2 * kTextInset,
          ),
        ),
      ),
    );
  }
}
