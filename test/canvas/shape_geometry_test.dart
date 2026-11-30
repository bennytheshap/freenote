import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/canvas/shape_geometry.dart';
import 'package:freenote_core/freenote_core.dart' as core;

core.ShapePath sp(String preset, [Map<String, double> params = const {}]) =>
    core.ShapePath(preset, params);

const box = Size(200, 100);

/// Counts corners of the first contour: samples the tangent at 2000 evenly
/// spaced offsets and counts (cyclically) the steps where the direction turns
/// by more than 0.1 rad. Curves turn far less than that per step; a polygon
/// vertex turns by its full exterior angle (>= 30 degrees for sides <= 12).
int cornerCount(Path path) {
  final m = path.computeMetrics().first;
  const n = 2000;
  final angles = [
    for (var i = 0; i < n; i++)
      m.getTangentForOffset(m.length * (i + 0.5) / n)!.angle,
  ];
  var corners = 0;
  for (var i = 0; i < n; i++) {
    var d = (angles[(i + 1) % n] - angles[i]).abs();
    if (d > math.pi) d = 2 * math.pi - d;
    if (d > 0.1) corners++;
  }
  return corners;
}

int contours(Path p) => p.computeMetrics().length;

void main() {
  test('rectangle path bounds equal the size', () {
    expect(shapePath(sp('rectangle'), box).getBounds(), Offset.zero & box);
  });

  test('ellipse contains its centre and not its corner', () {
    final p = shapePath(sp('ellipse'), box);
    expect(p.contains(const Offset(100, 50)), isTrue);
    expect(p.contains(const Offset(2, 2)), isFalse);
    expect(p.getBounds(), Offset.zero & box);
  });

  test('rounded_rectangle radius is a fraction of the shorter side and '
      'is clamped', () {
    // 0.2 of 100 = 20: (3,3) is cut off, (21,21) is inside.
    final p = shapePath(sp('rounded_rectangle', {'corner_radius': 0.2}), box);
    expect(p.contains(const Offset(3, 3)), isFalse);
    expect(p.contains(const Offset(21, 21)), isTrue);
    expect(p.contains(const Offset(100, 1)), isTrue);
    // Missing param uses the default 0.2.
    final d = shapePath(sp('rounded_rectangle'), box);
    expect(d.contains(const Offset(3, 3)), isFalse);
    // 5 clamps to 0.5: a stadium; (5,5) is far outside the semicircle.
    final big = shapePath(sp('rounded_rectangle', {'corner_radius': 5}), box);
    expect(big.contains(const Offset(5, 5)), isFalse);
    expect(big.contains(const Offset(50, 50)), isTrue);
    // Negative clamps to 0: square corner.
    final neg = shapePath(sp('rounded_rectangle', {'corner_radius': -1}), box);
    expect(neg.contains(const Offset(1, 1)), isTrue);
  });

  test('triangle and right_triangle', () {
    final t = shapePath(sp('triangle'), box);
    expect(t.contains(const Offset(100, 5)), isTrue);
    expect(t.contains(const Offset(5, 5)), isFalse);
    expect(t.contains(const Offset(5, 95)), isTrue);
    final r = shapePath(sp('right_triangle'), box);
    expect(r.contains(const Offset(5, 95)), isTrue);
    expect(r.contains(const Offset(195, 95)), isFalse);
    expect(r.contains(const Offset(5, 5)), isTrue);
    expect(r.contains(const Offset(195, 5)), isFalse);
  });

  test('star has 2×points vertices; polygon has sides vertices', () {
    expect(cornerCount(shapePath(sp('star'), box)), 10);
    expect(cornerCount(shapePath(sp('star', {'points': 7}), box)), 14);
    expect(cornerCount(shapePath(sp('polygon'), box)), 5);
    expect(cornerCount(shapePath(sp('polygon', {'sides': 8}), box)), 8);
    // First vertex straight up: top-centre is the topmost point.
    final star = shapePath(sp('star'), box);
    expect(star.getBounds().top, closeTo(0, 1e-9));
    expect(star.contains(const Offset(100, 2)), isTrue);
    expect(star.contains(const Offset(5, 5)), isFalse);
    // Inner ratio changes the area: a fat star contains a point a thin
    // one misses.
    final fat = shapePath(sp('star', {'inner_ratio': 0.9}), box);
    final thin = shapePath(sp('star', {'inner_ratio': 0.1}), box);
    expect(fat.contains(const Offset(30, 50)), isTrue);
    expect(thin.contains(const Offset(30, 50)), isFalse);
  });

  test('sides and points are clamped and rounded', () {
    expect(cornerCount(shapePath(sp('polygon', {'sides': 1}), box)), 3);
    expect(cornerCount(shapePath(sp('polygon', {'sides': 99}), box)), 12);
    expect(cornerCount(shapePath(sp('polygon', {'sides': 5.6}), box)), 6);
    // Square box: in a wide box the 3-point star's bottom vertex is nearly flat.
    expect(
      cornerCount(shapePath(sp('star', {'points': 0}), const Size(100, 100))),
      6,
    );
  });

  test('arrow head occupies head_ratio of the length', () {
    final a = shapePath(sp('arrow', {'head_ratio': 0.4}), box);
    expect(a.getBounds(), Offset.zero & box);
    // Head starts at x = 120: full height there, tapering to the tip.
    expect(a.contains(const Offset(125, 5)), isTrue);
    expect(a.contains(const Offset(115, 5)), isFalse);
    // Shaft is 50% of the height.
    expect(a.contains(const Offset(50, 40)), isTrue);
    expect(a.contains(const Offset(50, 20)), isFalse);
    expect(a.contains(const Offset(50, 80)), isFalse);
    // Tip tapers.
    expect(a.contains(const Offset(195, 5)), isFalse);
    expect(a.contains(const Offset(195, 50)), isTrue);
  });

  test('double_arrow has heads at both ends', () {
    final a = shapePath(sp('double_arrow', {'head_ratio': 0.3}), box);
    expect(a.getBounds(), Offset.zero & box);
    expect(a.contains(const Offset(55, 5)), isTrue); // left head
    expect(a.contains(const Offset(145, 5)), isTrue); // right head
    expect(a.contains(const Offset(100, 5)), isFalse); // shaft only
    expect(a.contains(const Offset(100, 50)), isTrue);
  });

  test('callout tail may lie outside the box and bounds include it', () {
    final c = shapePath(sp('callout'), box); // tip (50, 125)
    final b = c.getBounds();
    expect(b.left, closeTo(0, 1e-9));
    expect(b.top, closeTo(0, 1e-9));
    expect(b.right, closeTo(200, 1e-9));
    expect(b.bottom, closeTo(125, 1e-9));
    expect(c.contains(const Offset(100, 50)), isTrue);
    expect(c.contains(const Offset(50, 110)), isTrue); // inside the tail
    expect(c.contains(const Offset(150, 110)), isFalse);
    expect(contours(c), 1);
    // Tail to the right of the box.
    final r = shapePath(sp('callout', {'tail_x': 1.3, 'tail_y': 0.5}), box);
    expect(r.getBounds().right, closeTo(260, 1e-9));
    expect(r.contains(const Offset(230, 50)), isTrue);
    expect(contours(r), 1);
  });

  test('line goes from (x1,y1) to (x2,y2) scaled to the box and is not '
      'closed', () {
    final p = sp('line', {'x1': 0.1, 'y1': 0.2, 'x2': 0.9, 'y2': 0.8});
    final path = shapePath(p, box);
    final m = path.computeMetrics().single;
    expect(m.isClosed, isFalse);
    expect(m.getTangentForOffset(0)!.position, const Offset(20, 20));
    expect(m.getTangentForOffset(m.length)!.position, const Offset(180, 80));
    expect(isClosedShape(p), isFalse);
    expect(isClosedShape(sp('rectangle')), isTrue);
    expect(isClosedShape(sp('star')), isTrue);
    // Default: left to right along the top.
    final d = shapePath(sp('line'), box).computeMetrics().single;
    expect(d.getTangentForOffset(d.length)!.position, const Offset(200, 0));
  });

  test('out-of-range and NaN params are clamped, unknown preset falls back '
      'to rectangle', () {
    expect(shapePath(sp('zigzag'), box).getBounds(), Offset.zero & box);
    expect(shapePath(sp('zigzag'), box).contains(const Offset(1, 1)), isTrue);
    final nan = shapePath(
      sp('star', {'points': double.nan, 'inner_ratio': double.infinity}),
      box,
    );
    expect(cornerCount(nan), 10); // NaN points falls back to default 5
    // inner_ratio infinity -> clamped/defaulted but finite bounds.
    expect(nan.getBounds().isFinite, isTrue);
    final hi = shapePath(sp('arrow', {'head_ratio': 7}), box);
    // clamped to 0.95: shaft occupies only x < 10.
    expect(hi.contains(const Offset(5, 40)), isTrue);
    expect(hi.contains(const Offset(5, 10)), isFalse);
    expect(hi.contains(const Offset(15, 10)), isTrue);
    final lo = shapePath(sp('arrow', {'head_ratio': -3}), box);
    // clamped to 0.05: head starts at x=190.
    expect(lo.contains(const Offset(180, 10)), isFalse);
    expect(lo.contains(const Offset(180, 50)), isTrue);
    final line = shapePath(sp('line', {'x2': double.nan}), box);
    expect(line.getBounds().isFinite, isTrue);
  });

  test('zero and negative sizes do not throw', () {
    for (final preset in [...core.kShapePresets, 'nope']) {
      for (final s in const [Size.zero, Size(-5, 10), Size(10, -5)]) {
        final p = shapePath(sp(preset), s);
        expect(p.getBounds().isFinite, isTrue, reason: '$preset $s');
        strokePathFor(
          sp(preset),
          s,
          core.Stroke(color: core.Color(0, 0, 0, 1), width: 2),
        );
        lineEndPaths(sp(preset, {'end_end': 1}), s, 2);
      }
    }
    expect(shapePath(sp('rectangle'), Size.zero).getBounds(), Rect.zero);
  });

  core.Stroke stroke(core.StrokePattern pattern, [double w = 2]) =>
      core.Stroke(color: core.Color(0, 0, 0, 1), width: w, pattern: pattern);

  test('dash pattern produces more than one contour; solid produces one', () {
    final rect = sp('rectangle');
    expect(
      contours(strokePathFor(rect, box, stroke(core.StrokePattern.solid))),
      1,
    );
    final dash = strokePathFor(rect, box, stroke(core.StrokePattern.dash));
    // Perimeter 600, period 6*2+4*2 = 20: about 30 dashes.
    expect(contours(dash), greaterThan(20));
    expect(dash.computeMetrics().first.length, closeTo(12, 1e-6)); // 6x width
    final dot = strokePathFor(rect, box, stroke(core.StrokePattern.dot));
    expect(contours(dot), greaterThan(contours(dash)));
    expect(dot.computeMetrics().first.length, closeTo(2, 1e-6));
    // Zero width falls back to width 1 for the pattern.
    final z = strokePathFor(rect, box, stroke(core.StrokePattern.dash, 0));
    expect(z.computeMetrics().first.length, closeTo(6, 1e-6));
    // Lines dash too.
    expect(
      contours(strokePathFor(sp('line'), box, stroke(core.StrokePattern.dash))),
      greaterThan(5),
    );
  });

  test('line end marks exist for arrow and circle and none for none', () {
    Map<String, double> ends(int s, int e) => {
      'x1': 0.1,
      'y1': 0.5,
      'x2': 0.9,
      'y2': 0.5,
      'start_end': s.toDouble(),
      'end_end': e.toDouble(),
    };
    expect(lineEndPaths(sp('line', ends(0, 0)), box, 2), isEmpty);
    expect(lineEndPaths(sp('rectangle', ends(1, 1)), box, 2), isEmpty);
    final both = lineEndPaths(sp('line', ends(1, 2)), box, 4);
    expect(both, hasLength(2));
    // start arrow: tip at (20,50) pointing away from the line, length 16.
    final arrow = both[0].getBounds();
    expect(arrow.left, closeTo(20 - 0, 1e-9)); // tip at the endpoint
    expect(arrow.right, closeTo(20 + 16, 1e-9));
    expect(arrow.height, closeTo(20, 1e-9)); // half-width 2.5*4 = 10
    expect(both[0].contains(const Offset(30, 50)), isTrue);
    // end circle radius 8 centred (180,50).
    expect(
      both[1].getBounds(),
      Rect.fromCircle(center: const Offset(180, 50), radius: 8),
    );
    // Minimums for thin strokes: arrow length 8, circle radius 4.
    final thin = lineEndPaths(sp('line', ends(1, 2)), box, 0.5);
    expect(thin[0].getBounds().width, closeTo(8, 1e-9));
    expect(thin[1].getBounds().width, closeTo(8, 1e-9));
    // Square: side 4*w (min 8), rotated with the line.
    final sq = lineEndPaths(
      sp('line', {'x1': 0, 'y1': 0, 'x2': 1, 'y2': 1, 'end_end': 3}),
      const Size(100, 100),
      5,
    );
    expect(sq, hasLength(1));
    final sb = sq.single.getBounds();
    expect(sb.center.dx, closeTo(100, 1e-9));
    expect(sb.width, closeTo(20 * math.sqrt2, 1e-4)); // 45 degrees rotated
    // Zero-length line has no marks.
    expect(
      lineEndPaths(sp('line', {'x2': 0, 'y2': 0, 'start_end': 1}), box, 2),
      isEmpty,
    );
  });

  test('lineEndOf maps 0-3 and unknown numbers to none', () {
    LineEnd e(double v) => lineEndOf(sp('line', {'start_end': v}), 'start_end');
    expect(e(0), LineEnd.none);
    expect(e(1), LineEnd.arrow);
    expect(e(2), LineEnd.circle);
    expect(e(3), LineEnd.square);
    expect(e(9), LineEnd.none);
    expect(e(-1), LineEnd.none);
    expect(e(double.nan), LineEnd.none);
    expect(lineEndOf(sp('line'), 'start_end'), LineEnd.none);
  });

  test('kShapeDefaults has the pinned values', () {
    expect(kShapeDefaults['star'], {'points': 5, 'inner_ratio': 0.45});
    expect(kShapeDefaults['callout']!['tail_y'], 1.25);
    expect(kShapeDefaults['rectangle'], isEmpty);
    for (final preset in core.kShapePresets) {
      expect(kShapeDefaults, contains(preset));
    }
  });

  test('defaultShapeDescription names shapes by kind and proportions', () {
    String d(String preset, [double w = 200, double h = 100]) =>
        defaultShapeDescription(sp(preset), (width: w, height: h));
    expect(d('rectangle', 100, 100), 'Square');
    expect(d('rectangle'), 'Rectangle');
    expect(d('ellipse', 80, 80), 'Circle');
    expect(d('ellipse'), 'Ellipse');
    expect(d('rounded_rectangle', 50, 50), 'Rounded square');
    expect(d('rounded_rectangle'), 'Rounded rectangle');
    expect(d('triangle'), 'Triangle');
    expect(d('right_triangle'), 'Right triangle');
    expect(d('arrow'), 'Arrow');
    expect(d('double_arrow'), 'Double arrow');
    expect(d('star'), 'Star');
    expect(d('polygon'), 'Polygon');
    expect(d('callout'), 'Callout');
    expect(d('line'), 'Line');
    expect(
      defaultShapeDescription(
        core.ShapePath('line', const {ShapeParam.endEnd: 1}),
        (width: 100, height: 0),
      ),
      'Arrow line',
    );
    expect(d('mystery'), 'Shape');
  });
}
