import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../app/icons.dart';
import '../../app/theme.dart';
import '../../document/document_session.dart';
import '../canvas_controller.dart';
import '../geometry_math.dart';
import '../selection_frame.dart';

/// The resize cursor for dragging [h] on a frame turned by [rotation]
/// degrees: the nearest of the four axis cursors.
MouseCursor resizeCursorFor(Handle h, double rotation) =>
    switch (resizeAxis(h, rotation)) {
      0 => SystemMouseCursors.resizeLeftRight,
      45 => SystemMouseCursors.resizeUpRightDownLeft,
      90 => SystemMouseCursors.resizeUpDown,
      _ => SystemMouseCursors.resizeUpLeftDownRight,
    };

/// The frame box of [f] with [preview] applied: a single target's preview
/// geometry, or the union of the targets' previews. While a resize or
/// rotate runs, the controller's [CanvasController.gestureFrame] wins.
core.Geometry frameBoxWith(
  SelectionFrame f,
  Map<core.ObjectId, core.Geometry> preview,
) {
  if (preview.isEmpty) return f.box;
  if (f.single) return preview[f.targets.single.id] ?? f.box;
  return boundingGeometry([
    for (final t in f.targets) preview[t.id] ?? t.object.geometry,
  ]);
}

/// The selection overlay over the slide-sized box: a 1-pixel accent
/// outline per selected visible object (rotated), the selection frame with
/// eight square resize handles and a rotate handle, and a lock badge when
/// the selection holds a locked object (which then shows no handles; nor
/// does one holding an unknown object). Everything is drawn in screen
/// pixels, so handles keep their size at any [scale], and it follows the
/// controller's live preview.
class CanvasSelectionOverlay extends StatelessWidget {
  const CanvasSelectionOverlay({
    super.key,
    required this.controller,
    required this.session,
    required this.slide,
    required this.scale,
  });

  final CanvasController controller;
  final DocumentSession session;
  final core.ObjectId slide;
  final double scale;

  static const _badge = 16.0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, session]),
    builder: (context, _) {
      final preview = controller.preview;
      final f = selectionFrameFor(session, slide);
      final box = f == null
          ? null
          : controller.gestureFrame ?? frameBoxWith(f, preview);
      final rawHandles = f != null && f.hasHandles && isFiniteGeometry(box!)
          ? handleSpecsFor(box, scale)
          : const <HandleSpec>[];
      final handles = controller.mode == CanvasMode.crop
          ? [
              for (final h in rawHandles)
                if (h.handle is! RotateHandle) h,
            ]
          : rawHandles;
      final badgeAt = f != null && f.locked && isFiniteGeometry(f.box)
          ? rotatedBounds(f.box).topRight * scale
          : null;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: SelectionOverlayPainter(
                  outlines: selectionOutlines(session, slide, preview),
                  frame: handles.isEmpty ? null : box,
                  handles: handles,
                  scale: scale,
                ),
              ),
            ),
          ),
          if (badgeAt != null)
            Positioned(
              left: badgeAt.dx + 4,
              top: badgeAt.dy - 4 - _badge,
              width: _badge,
              height: _badge,
              child: const IgnorePointer(child: _LockBadge()),
            ),
        ],
      );
    },
  );
}

class _LockBadge extends StatelessWidget {
  const _LockBadge();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    key: const Key('selection-lock-badge'),
    decoration: BoxDecoration(
      color: const Color(0xFFFFFFFF),
      border: Border.all(color: FreenoteTheme.selectionAccent),
      borderRadius: BorderRadius.circular(3),
    ),
    child: const Center(
      child: Icon(
        FreenoteIcons.lock,
        size: 10,
        color: FreenoteTheme.selectionAccent,
      ),
    ),
  );
}

/// Paints the selection overlay in screen pixels. [outlines], [frame] and
/// the [handles]' centres are in slide space; handle sizes are slide units
/// that are constant in screen pixels ([handleSpecsFor]).
class SelectionOverlayPainter extends CustomPainter {
  const SelectionOverlayPainter({
    required this.outlines,
    required this.frame,
    required this.handles,
    required this.scale,
  });

  final List<core.Geometry> outlines;

  /// The handle frame, or null when the selection shows no handles.
  final core.Geometry? frame;
  final List<HandleSpec> handles;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = FreenoteTheme.selectionAccent;
    final fill = Paint()..color = const Color(0xFFFFFFFF);
    void polygon(core.Geometry g) {
      if (!isFiniteGeometry(g)) return;
      final cs = [for (final c in objectCorners(g)) c * scale];
      canvas.drawPath(Path()..addPolygon(cs, true), stroke);
    }

    outlines.forEach(polygon);
    final f = frame;
    if (f == null || handles.isEmpty) return;
    polygon(f);
    Offset at(FrameHandle h) =>
        handles.firstWhere((s) => s.handle == h).center * scale;
    final top = at(const ResizeHandle(Handle.top));
    for (final h in handles) {
      final c = h.center * scale;
      final side = h.size * scale;
      if (h.handle is RotateHandle) {
        canvas
          ..drawLine(top, c, stroke)
          ..drawCircle(c, side / 2, fill)
          ..drawCircle(c, side / 2, stroke);
        continue;
      }
      final r = Rect.fromCenter(center: Offset.zero, width: side, height: side);
      canvas
        ..save()
        ..translate(c.dx, c.dy)
        // Rotation is counter-clockwise on screen; the canvas turns
        // clockwise for positive angles.
        ..rotate(-h.rotation * math.pi / 180)
        ..drawRect(r, fill)
        ..drawRect(r, stroke)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(SelectionOverlayPainter old) =>
      old.scale != scale ||
      old.frame != frame ||
      !_sameList(old.outlines, outlines) ||
      old.handles.length != handles.length;
}

bool _sameList(List<core.Geometry> a, List<core.Geometry> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
