import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../app/theme.dart';
import '../canvas_controller.dart';
import '../snap_engine.dart';

/// Where the measurement tooltip sits relative to the pointer, in screen
/// pixels (below and to the right).
const kLabelOffset = 16.0;

/// Length of an equal-spacing segment's end ticks, in screen pixels.
const kSpacingTick = 4.0;

/// The smart guides and the live measurement tooltip of a
/// [CanvasController], over the slide-sized box (the same coordinates as
/// the selection overlay: slide space times [scale], drawn in screen
/// pixels so lines stay 1 pixel wide at any zoom). [outset] is how far the
/// box's interactive area reaches past the slide; the tooltip stays inside
/// it. Listens to the controller only.
class GuidesOverlay extends StatelessWidget {
  const GuidesOverlay({
    super.key,
    required this.controller,
    required this.scale,
    required this.outset,
  });

  final CanvasController controller;
  final double scale;
  final double outset;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final label = controller.measurementLabel;
      final at = controller.pointerSlidePoint;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: GuidesPainter(controller.guides, scale),
              ),
            ),
          ),
          if (label != null && at != null)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomSingleChildLayout(
                  delegate: _LabelLayout(at * scale, outset),
                  child: GuideLabel(label),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// The tooltip chip: Inter 12 white on a dark rounded rectangle.
class GuideLabel extends StatelessWidget {
  const GuideLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    key: const Key('guide-label'),
    decoration: BoxDecoration(
      color: const Color(0xE6222222),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Text(
        text,
        softWrap: false,
        style: const TextStyle(
          fontFamily: FreenoteTheme.fontFamily,
          fontSize: 12,
          height: 1.2,
          color: Color(0xFFFFFFFF),
          decoration: TextDecoration.none,
          fontWeight: FontWeight.w400,
        ),
      ),
    ),
  );
}

/// Puts the tooltip [kLabelOffset] pixels below-right of [pointer],
/// flipping to the other side before it would leave the box grown by
/// [outset].
class _LabelLayout extends SingleChildLayoutDelegate {
  const _LabelLayout(this.pointer, this.outset);

  final Offset pointer;
  final double outset;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) =>
      BoxConstraints.loose(
        Size(c.maxWidth + 2 * outset, c.maxHeight + 2 * outset),
      );

  @override
  Offset getPositionForChild(Size size, Size child) {
    double place(double p, double extent, double c) {
      var v = p + kLabelOffset;
      if (v + c > extent + outset) v = p - kLabelOffset - c;
      return v < -outset ? -outset : v;
    }

    return Offset(
      place(pointer.dx, size.width, child.width),
      place(pointer.dy, size.height, child.height),
    );
  }

  @override
  bool shouldRelayout(_LabelLayout old) =>
      old.pointer != pointer || old.outset != outset;
}

/// Paints [guides] (slide space) at [scale]: alignment lines 1 pixel wide
/// in [FreenoteTheme.guideColor]; equal-spacing marks as thin segments with
/// a small tick at each end.
class GuidesPainter extends CustomPainter {
  const GuidesPainter(this.guides, this.scale);

  final List<Guide> guides;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = FreenoteTheme.guideColor;
    for (final g in guides) {
      if (!g.position.isFinite || !g.from.isFinite || !g.to.isFinite) continue;
      final vertical = g.axis == GuideAxis.vertical;
      Offset pt(double along, double across) => vertical
          ? Offset(across * scale, along * scale)
          : Offset(along * scale, across * scale);
      canvas.drawLine(pt(g.from, g.position), pt(g.to, g.position), paint);
      if (!g.equalSpacing) continue;
      final tick = kSpacingTick / 2;
      for (final end in [g.from, g.to]) {
        final c = pt(end, g.position);
        final d = vertical ? Offset(tick, 0) : Offset(0, tick);
        canvas.drawLine(c - d, c + d, paint);
      }
    }
  }

  @override
  bool shouldRepaint(GuidesPainter old) =>
      old.scale != scale || !listEquals(old.guides, guides);
}
