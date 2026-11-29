import 'dart:math' as math;
import 'dart:ui';

import 'geometry_math.dart' show Handle;

/// Orientation of a [Guide] line.
enum GuideAxis { vertical, horizontal }

/// One guide line, in slide points.
///
/// An alignment guide ([equalSpacing] false) with axis [GuideAxis.vertical]
/// is the vertical line `x = position` running from `y = from` to
/// `y = to`; [GuideAxis.horizontal] is the line `y = position` from
/// `x = from` to `x = to`.
///
/// An equal-spacing guide marks one gap of a row of boxes. Its [axis] is
/// the direction of the segment (the axis the spacing is measured along):
/// [GuideAxis.horizontal] for gaps between boxes side by side, drawn at
/// `y = position` from `x = from` (the gap's start) to `x = to` (its end);
/// [GuideAxis.vertical] for a column, drawn at `x = position` from
/// `y = from` to `y = to`. [position] is the perpendicular coordinate the
/// segment is drawn at (the middle of the overlap of the two boxes that
/// bound the gap).
final class Guide {
  const Guide({
    required this.axis,
    required this.position,
    required this.from,
    required this.to,
    this.equalSpacing = false,
  });

  final GuideAxis axis;
  final double position;
  final double from, to;
  final bool equalSpacing;

  @override
  bool operator ==(Object other) =>
      other is Guide &&
      other.axis == axis &&
      other.position == position &&
      other.from == from &&
      other.to == to &&
      other.equalSpacing == equalSpacing;

  @override
  int get hashCode => Object.hash(axis, position, from, to, equalSpacing);

  @override
  String toString() =>
      'Guide(${axis.name} $position, $from..$to'
      '${equalSpacing ? ', equal spacing' : ''})';
}

/// The outcome of a snap.
///
/// For [snapMove], [delta] is the offset to ADD to the moving box. For
/// [snapResize] it is the offset to add to the dragged corner or edge: `dx`
/// applies to the left or right edge being dragged, `dy` to the top or
/// bottom edge (an axis the handle does not move is 0). [guides] are drawn
/// at the snapped positions.
final class SnapResult {
  const SnapResult(this.delta, this.guides);

  static const none = SnapResult(Offset.zero, []);

  final Offset delta;
  final List<Guide> guides;
}

const _eps = 1e-6;

bool _finite(Rect r) =>
    r.left.isFinite && r.top.isFinite && r.right.isFinite && r.bottom.isFinite;

// One candidate coordinate: [at] on an axis, belonging to [box] (the slide
// rect for the slide's own lines).
typedef _Line = (double at, Rect box);

List<_Line> _lines(Iterable<Rect> boxes, bool horizontal) => [
  for (final b in boxes) ...[
    (horizontal ? b.left : b.top, b),
    (horizontal ? b.center.dx : b.center.dy, b),
    (horizontal ? b.right : b.bottom, b),
  ],
];

/// The nearest (smallest distance, then first found) of [targets] to any of
/// [mine] within [threshold], as (delta, target coordinate).
(double, double)? _nearest(
  List<double> mine,
  List<_Line> targets,
  double threshold,
) {
  (double, double)? best;
  for (final m in mine) {
    for (final (t, _) in targets) {
      final d = t - m;
      if (d.abs() > threshold) continue;
      if (best == null || d.abs() < best.$1.abs()) best = (d, t);
    }
  }
  return best;
}

/// The vertical (for [horizontal] true, an x position) alignment guide at
/// [at], spanning [moved] and every box that has a line at [at].
Guide _alignGuide(double at, bool horizontal, Rect moved, List<_Line> lines) {
  double lo(Rect r) => horizontal ? r.top : r.left;
  double hi(Rect r) => horizontal ? r.bottom : r.right;
  var from = lo(moved), to = hi(moved);
  final seen = <Rect>{};
  for (final (t, box) in lines) {
    if ((t - at).abs() > _eps || !seen.add(box)) continue;
    from = math.min(from, lo(box));
    to = math.max(to, hi(box));
  }
  return Guide(
    axis: horizontal ? GuideAxis.vertical : GuideAxis.horizontal,
    position: at,
    from: from,
    to: to,
  );
}

// A gap along the main axis between two boxes; a null box is the moving box.
typedef _Gap = (double start, double end, Rect? a, Rect? b);

final class _Spacing {
  const _Spacing(this.shift, this.gaps);
  final double shift;
  final List<_Gap> gaps;
}

/// Equal-spacing candidates for [m] along the x axis ([horizontal]) or y
/// axis, among the boxes of [others] that overlap it on the other axis; the
/// smallest shift within [threshold], or null.
_Spacing? _equalSpacing(
  Rect m,
  Iterable<Rect> others,
  bool horizontal,
  double threshold,
) {
  double lo(Rect r) => horizontal ? r.left : r.top;
  double hi(Rect r) => horizontal ? r.right : r.bottom;
  double plo(Rect r) => horizontal ? r.top : r.left;
  double phi(Rect r) => horizontal ? r.bottom : r.right;
  final row = [
    for (final o in others)
      if (plo(o) < phi(m) - _eps && phi(o) > plo(m) + _eps) o,
  ]..sort((a, b) => lo(a).compareTo(lo(b)));
  if (row.isEmpty) return null;
  Rect? before, after;
  for (final o in row) {
    if (hi(o) <= lo(m) + _eps) {
      if (before == null || hi(o) > hi(before)) before = o;
    } else if (lo(o) >= hi(m) - _eps) {
      if (after == null || lo(o) < lo(after)) after = o;
    }
  }
  if (before == null && after == null) return null;
  _Spacing? best;
  void offer(_Spacing s) {
    if (s.shift.abs() > threshold) return;
    if (best == null || s.shift.abs() < best!.shift.abs()) best = s;
  }

  if (before != null && after != null) {
    final gapBefore = lo(m) - hi(before);
    final gapAfter = lo(after) - hi(m);
    final s = (gapAfter - gapBefore) / 2;
    final g = (gapBefore + gapAfter) / 2;
    offer(
      _Spacing(s, [
        (hi(before), hi(before) + g, before, null),
        (lo(after) - g, lo(after), null, after),
      ]),
    );
  }
  // Continue the rhythm of an existing gap between two other boxes.
  for (var i = 0; i + 1 < row.length; i++) {
    final p = row[i], q = row[i + 1];
    final g = lo(q) - hi(p);
    if (g <= _eps) continue;
    final ref = (hi(p), lo(q), p, q);
    if (before != null) {
      final s = hi(before) + g - lo(m);
      if (after == null || hi(m) + s <= lo(after) + _eps) {
        offer(_Spacing(s, [(hi(before), hi(before) + g, before, null), ref]));
      }
    }
    if (after != null) {
      final s = lo(after) - g - hi(m);
      if (before == null || lo(m) + s >= hi(before) - _eps) {
        offer(_Spacing(s, [(lo(after) - g, lo(after), null, after), ref]));
      }
    }
  }
  return best;
}

Guide _gapGuide(_Gap gap, bool horizontal, Rect moved) {
  final a = gap.$3 ?? moved, b = gap.$4 ?? moved;
  double plo(Rect r) => horizontal ? r.top : r.left;
  double phi(Rect r) => horizontal ? r.bottom : r.right;
  final lo = math.max(plo(a), plo(b)), hi = math.min(phi(a), phi(b));
  final at = lo < hi ? (lo + hi) / 2 : (plo(a) + phi(a) + plo(b) + phi(b)) / 4;
  return Guide(
    axis: horizontal ? GuideAxis.horizontal : GuideAxis.vertical,
    position: at,
    from: gap.$1,
    to: gap.$2,
    equalSpacing: true,
  );
}

/// The direction a resize [h] drags: `(-1, 0, 1)` for left/none/right on x
/// and top/none/bottom on y.
(int, int) handleSigns(Handle h) => (
  switch (h) {
    Handle.topLeft || Handle.left || Handle.bottomLeft => -1,
    Handle.topRight || Handle.right || Handle.bottomRight => 1,
    _ => 0,
  },
  switch (h) {
    Handle.topLeft || Handle.top || Handle.topRight => -1,
    Handle.bottomLeft || Handle.bottom || Handle.bottomRight => 1,
    _ => 0,
  },
);

bool _validInputs(Rect moving, Size slide, double threshold) =>
    _finite(moving) &&
    slide.width.isFinite &&
    slide.height.isFinite &&
    threshold.isFinite &&
    threshold >= 0;

/// Snaps [moving] (a box being dragged) to guides, all within [threshold]
/// points (callers pass `6 / scale`).
///
/// On each axis the box's left/centre/right (top/centre/bottom) are tested
/// against the slide's edges and centre and every [others] box's
/// edges/centre; the nearest candidate wins (ties go to the first found).
/// Then equal spacing is tried per axis for [others] that sit in a row with
/// the box (their extents overlap it on the other axis): the gap before the
/// box is made equal to the gap after it, or to an existing gap between two
/// other boxes (continuing the rhythm). An equal-spacing snap replaces an
/// alignment snap on the same axis only when it moves the box strictly
/// less; otherwise alignment wins.
///
/// [SnapResult.delta] is added to [moving]. Non-finite input (a non-finite
/// [moving], [slide] or [threshold]) skips snapping; non-finite [others]
/// are ignored.
SnapResult snapMove(
  Rect moving, {
  required Iterable<Rect> others,
  required Size slide,
  required double threshold,
}) {
  if (!_validInputs(moving, slide, threshold)) return SnapResult.none;
  final boxes = [
    for (final o in others)
      if (_finite(o)) o,
  ];
  final slideRect = Offset.zero & slide;
  final xLines = _lines([slideRect, ...boxes], true);
  final yLines = _lines([slideRect, ...boxes], false);
  final xHit = _nearest(
    [moving.left, moving.center.dx, moving.right],
    xLines,
    threshold,
  );
  final yHit = _nearest(
    [moving.top, moving.center.dy, moving.bottom],
    yLines,
    threshold,
  );
  var dx = xHit?.$1 ?? 0.0, dy = yHit?.$1 ?? 0.0;
  var alignX = xHit != null, alignY = yHit != null;
  _Spacing? spaceX, spaceY;
  final ex = _equalSpacing(moving.shift(Offset(0, dy)), boxes, true, threshold);
  if (ex != null && (xHit == null || ex.shift.abs() < xHit.$1.abs())) {
    dx = ex.shift;
    spaceX = ex;
    alignX = false;
  }
  final ey = _equalSpacing(
    moving.shift(Offset(dx, 0)),
    boxes,
    false,
    threshold,
  );
  if (ey != null && (yHit == null || ey.shift.abs() < yHit.$1.abs())) {
    dy = ey.shift;
    spaceY = ey;
    alignY = false;
  }
  final fin = moving.shift(Offset(dx, dy));
  final guides = <Guide>[
    if (alignX) _alignGuide(xHit!.$2, true, fin, xLines),
    if (alignY) _alignGuide(yHit!.$2, false, fin, yLines),
    if (spaceX != null)
      for (final g in spaceX.gaps) _gapGuide(g, true, fin),
    if (spaceY != null)
      for (final g in spaceY.gaps) _gapGuide(g, false, fin),
  ];
  if (!dx.isFinite || !dy.isFinite) return SnapResult.none;
  return SnapResult(Offset(dx, dy), guides);
}

/// Snaps the edges of [moving] (the box as resized so far) that [handle]
/// drags, to the slide's edges and centre and [others]' edges and centres,
/// within [threshold]. Edges the handle does not move are left alone (a
/// corner handle drags two edges, an edge handle one); there is no equal
/// spacing.
///
/// [SnapResult.delta] is added to the dragged edge(s): `dx` to the left
/// edge (left handles) or the right edge (right handles), `dy` to the top
/// or bottom edge; an axis the handle does not move is 0. Guides lie at
/// the snapped coordinates. Non-finite input skips snapping.
SnapResult snapResize(
  Rect moving,
  Handle handle, {
  required Iterable<Rect> others,
  required Size slide,
  required double threshold,
}) {
  if (!_validInputs(moving, slide, threshold)) return SnapResult.none;
  final (hx, hy) = handleSigns(handle);
  final boxes = [
    for (final o in others)
      if (_finite(o)) o,
  ];
  final slideRect = Offset.zero & slide;
  final xLines = _lines([slideRect, ...boxes], true);
  final yLines = _lines([slideRect, ...boxes], false);
  final xHit = hx == 0
      ? null
      : _nearest([hx < 0 ? moving.left : moving.right], xLines, threshold);
  final yHit = hy == 0
      ? null
      : _nearest([hy < 0 ? moving.top : moving.bottom], yLines, threshold);
  final dx = xHit?.$1 ?? 0.0, dy = yHit?.$1 ?? 0.0;
  final fin = Rect.fromLTRB(
    moving.left + (hx < 0 ? dx : 0),
    moving.top + (hy < 0 ? dy : 0),
    moving.right + (hx > 0 ? dx : 0),
    moving.bottom + (hy > 0 ? dy : 0),
  );
  return SnapResult(Offset(dx, dy), [
    if (xHit != null) _alignGuide(xHit.$2, true, fin, xLines),
    if (yHit != null) _alignGuide(yHit.$2, false, fin, yLines),
  ]);
}
