import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/canvas/geometry_math.dart';
import 'package:freenote/canvas/snap_engine.dart';

const slide = Size(1920, 1080);
const t = 6.0;

List<Guide> aligned(SnapResult r) => [
  for (final g in r.guides)
    if (!g.equalSpacing) g,
];
List<Guide> spacing(SnapResult r) => [
  for (final g in r.guides)
    if (g.equalSpacing) g,
];

SnapResult move(Rect m, [List<Rect> others = const []]) =>
    snapMove(m, others: others, slide: slide, threshold: t);

void main() {
  group('snapMove alignment', () {
    test('snaps left edge to slide left within threshold and not beyond', () {
      final r = move(const Rect.fromLTWH(4, 300, 100, 50));
      expect(r.delta, const Offset(-4, 0));
      expect(r.guides, hasLength(1));
      expect(r.guides.single.axis, GuideAxis.vertical);
      expect(r.guides.single.position, 0);
      expect(r.guides.single.from, 0, reason: 'spans the slide');
      expect(r.guides.single.to, 1080);
      expect(move(const Rect.fromLTWH(6, 300, 100, 50)).delta.dx, -6);
      final far = move(const Rect.fromLTWH(6.5, 300, 100, 50));
      expect(far.delta, Offset.zero);
      expect(far.guides, isEmpty);
    });

    test('snaps right edge to slide right and bottom to slide bottom', () {
      final r = move(const Rect.fromLTWH(1815, 1000, 100, 77));
      expect(r.delta, const Offset(5, 3));
    });

    test('snaps centre to slide centre on both axes', () {
      final r = move(const Rect.fromLTWH(912, 492, 100, 100));
      expect(r.delta, const Offset(-2, -2));
      final v = r.guides.singleWhere((g) => g.axis == GuideAxis.vertical);
      final h = r.guides.singleWhere((g) => g.axis == GuideAxis.horizontal);
      expect(v.position, 960);
      expect(h.position, 540);
    });

    test("snaps to another object's edges and centre", () {
      const other = Rect.fromLTWH(500, 200, 200, 100);
      // Right edge of the other (700).
      var r = move(const Rect.fromLTWH(703, 800, 100, 100), [other]);
      expect(r.delta, const Offset(-3, 0));
      var g = r.guides.single;
      expect(g.axis, GuideAxis.vertical);
      expect(g.position, 700);
      expect(g.from, 200, reason: 'spans both boxes');
      expect(g.to, 900);
      // Centre (600) to centre.
      r = move(const Rect.fromLTWH(553, 800, 100, 100), [other]);
      expect(r.delta, const Offset(-3, 0));
      expect(r.guides.single.position, 600);
      // Top edge of the other (200) on the Y axis.
      r = move(const Rect.fromLTWH(1000, 204, 100, 100), [other]);
      expect(r.delta, const Offset(0, -4));
      g = r.guides.single;
      expect(g.axis, GuideAxis.horizontal);
      expect(g.position, 200);
      expect(g.from, 500);
      expect(g.to, 1100);
    });

    test('nearest candidate wins when two are in range', () {
      const a = Rect.fromLTWH(500, 100, 20, 20);
      const b = Rect.fromLTWH(506, 100, 400, 20);
      final r = move(const Rect.fromLTWH(504, 800, 100, 50), [a, b]);
      expect(r.delta.dx, 2);
      expect(r.guides.single.position, 506);
    });

    test('non-finite input skips snapping', () {
      for (final bad in [
        const Rect.fromLTWH(double.nan, 0, 10, 10),
        const Rect.fromLTWH(0, double.infinity, 10, 10),
      ]) {
        final r = move(bad);
        expect(r.delta, Offset.zero);
        expect(r.guides, isEmpty);
      }
      final r = snapMove(
        const Rect.fromLTWH(4, 4, 10, 10),
        others: const [Rect.fromLTWH(double.nan, 0, 1, 1)],
        slide: slide,
        threshold: double.nan,
      );
      expect(r.delta, Offset.zero);
      // A bad other box is ignored; the rest still snaps.
      final ok = snapMove(
        const Rect.fromLTWH(4, 300, 10, 10),
        others: const [Rect.fromLTWH(double.nan, 0, 1, 1)],
        slide: slide,
        threshold: t,
      );
      expect(ok.delta.dx, -4);
    });
  });

  group('snapMove equal spacing', () {
    const l = Rect.fromLTWH(200, 300, 100, 100);
    const r = Rect.fromLTWH(700, 300, 100, 100);

    test('between two neighbours the gap before equals the gap after', () {
      final s = move(const Rect.fromLTWH(453, 300, 100, 100), [l, r]);
      expect(s.delta.dx, closeTo(-3, 1e-9));
      final gaps = spacing(s);
      expect(gaps, hasLength(2));
      for (final g in gaps) {
        expect(g.axis, GuideAxis.horizontal, reason: 'segment along x');
        expect(g.position, 350, reason: 'drawn at the boxes mid height');
      }
      expect(gaps.map((g) => (g.from, g.to)).toSet(), {
        (300.0, 450.0),
        (550.0, 700.0),
      });
      expect(aligned(s).every((g) => g.axis == GuideAxis.horizontal), isTrue);
    });

    test('vertical rows snap the same way', () {
      const top = Rect.fromLTWH(300, 200, 100, 100);
      const bottom = Rect.fromLTWH(300, 700, 100, 100);
      final s = move(const Rect.fromLTWH(300, 453, 100, 100), [top, bottom]);
      expect(s.delta.dy, closeTo(-3, 1e-9));
      final gaps = spacing(s);
      expect(gaps, hasLength(2));
      expect(gaps.every((g) => g.axis == GuideAxis.vertical), isTrue);
      expect(gaps.every((g) => g.position == 350), isTrue);
    });

    test('continues an existing gap rhythm', () {
      const a = Rect.fromLTWH(100, 300, 100, 100);
      const b = Rect.fromLTWH(300, 300, 100, 100); // gap 100
      final s = move(const Rect.fromLTWH(503, 300, 100, 100), [a, b]);
      expect(s.delta.dx, closeTo(-3, 1e-9));
      final gaps = spacing(s);
      expect(gaps, hasLength(2));
      expect(gaps.map((g) => (g.from, g.to)).toSet(), {
        (400.0, 500.0),
        (200.0, 300.0),
      });
    });

    test('boxes that are not in a row do not take part', () {
      const a = Rect.fromLTWH(100, 700, 100, 100);
      const b = Rect.fromLTWH(300, 700, 100, 100);
      final s = move(const Rect.fromLTWH(503, 300, 100, 100), [a, b]);
      expect(s.delta.dx, 0);
      expect(spacing(s), isEmpty);
    });

    test('out of range gives no spacing snap', () {
      final s = move(const Rect.fromLTWH(470, 300, 100, 100), [l, r]);
      // Gaps 170 and 130: needs 20 points.
      expect(s.delta.dx, 0);
      expect(spacing(s), isEmpty);
    });

    test('alignment beats equal spacing when it moves the box less', () {
      // Equal spacing would move -3; a box elsewhere has its left edge 1 to
      // the right of the moving left edge.
      const other = Rect.fromLTWH(454, 800, 50, 50);
      final s = move(const Rect.fromLTWH(453, 300, 100, 100), [l, r, other]);
      expect(s.delta.dx, 1);
      expect(spacing(s), isEmpty);
      expect(s.guides.any((g) => g.position == 454), isTrue);
    });

    test('equal spacing wins when it moves the box less than alignment', () {
      // Alignment candidate 5 away, equal spacing 3 away.
      const other = Rect.fromLTWH(458, 800, 50, 50);
      final s = move(const Rect.fromLTWH(453, 300, 100, 100), [l, r, other]);
      expect(s.delta.dx, closeTo(-3, 1e-9));
      expect(spacing(s), hasLength(2));
      expect(s.guides.any((g) => g.position == 458), isFalse);
    });
  });

  group('snapResize', () {
    const other = Rect.fromLTWH(500, 300, 100, 100);
    SnapResult resize(Rect m, Handle h, [List<Rect> others = const []]) =>
        snapResize(m, h, others: others, slide: slide, threshold: t);

    test('snaps only the edges the handle moves', () {
      const m = Rect.fromLTRB(3, 100, 497, 297);
      // Right edge to 500; the left edge (3 from the slide) is not dragged.
      var r = resize(m, Handle.right, [other]);
      expect(r.delta, const Offset(3, 0));
      expect(r.guides.single.axis, GuideAxis.vertical);
      expect(r.guides.single.position, 500);
      // Corner: right to 500 and bottom to 300.
      r = resize(m, Handle.bottomRight, [other]);
      expect(r.delta, const Offset(3, 3));
      expect(r.guides, hasLength(2));
      // Edge handle: only that axis.
      r = resize(m, Handle.bottom, [other]);
      expect(r.delta, const Offset(0, 3));
      expect(r.guides.single.axis, GuideAxis.horizontal);
      // Left edge against slide left.
      r = resize(m, Handle.left);
      expect(r.delta, const Offset(-3, 0));
      r = resize(m, Handle.topLeft);
      expect(r.delta, const Offset(-3, 0));
    });

    test('snaps a dragged edge to the slide centre and other centres', () {
      final r = resize(const Rect.fromLTRB(100, 100, 963, 300), Handle.right);
      expect(r.delta.dx, -3);
      expect(r.guides.single.position, 960);
      final c = resize(const Rect.fromLTRB(100, 100, 553, 300), Handle.right, [
        other,
      ]);
      expect(c.delta.dx, -3); // 550 is the other's centre
    });

    test('no snap out of range and non-finite skipped', () {
      final r = resize(const Rect.fromLTRB(10, 100, 480, 297), Handle.right);
      expect(r.delta, Offset.zero);
      expect(r.guides, isEmpty);
      final bad = resize(
        const Rect.fromLTRB(3, 100, double.nan, 297),
        Handle.left,
      );
      expect(bad.delta, Offset.zero);
      expect(bad.guides, isEmpty);
    });
  });
}
