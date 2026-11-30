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
  });

  final core.ObjectId id;
  final core.Text text;
  final bool centered;

  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: Padding(
      padding: const EdgeInsets.all(kTextInset),
      child: OverflowBox(
        alignment: centered ? Alignment.center : Alignment.topLeft,
        minHeight: 0,
        maxHeight: double.infinity,
        child: TextBlock(key: ValueKey('text_block_$id'), text: text),
      ),
    ),
  );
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
    return Stack(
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
        if (!hideText) TextOverlay(id: id, text: text ?? object.text),
      ],
    );
  }
}
