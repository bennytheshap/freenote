import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/canvas/geometry_math.dart';
import 'package:freenote_core/freenote_core.dart' as core;

core.Geometry geo(
  double x,
  double y,
  double w,
  double h, {
  double rotation = 0,
  bool flipH = false,
  bool flipV = false,
}) => core.Geometry(
  position: (x: x, y: y),
  size: (width: w, height: h),
  rotation: rotation,
  flipHorizontal: flipH,
  flipVertical: flipV,
);

Matcher near(Offset o) =>
    predicate<Offset>((p) => (p - o).distance < 1e-9, 'is within 1e-9 of $o');

Offset topLeftOf(core.Geometry g) => Offset(g.position.x, g.position.y);

void main() {
  test(
    'corners of a 100x50 box at (10,20) with rotation 90 about its centre',
    () {
      final c = objectCorners(geo(10, 20, 100, 50, rotation: 90));
      expect(c, hasLength(4));
      expect(c[0], near(const Offset(35, 95)));
      expect(c[1], near(const Offset(35, -5)));
      expect(c[2], near(const Offset(85, -5)));
      expect(c[3], near(const Offset(85, 95)));
      expect(objectCenter(geo(10, 20, 100, 50)), const Offset(60, 45));
    },
  );

  test('rotatedBounds of 100x100 rotated 45 has width about 141.421', () {
    final r = rotatedBounds(geo(0, 0, 100, 100, rotation: 45));
    expect(r.width, closeTo(100 * math.sqrt2, 1e-9));
    expect(r.height, closeTo(100 * math.sqrt2, 1e-9));
    expect(r.center.dx, closeTo(50, 1e-9));
  });

  test('unionBounds', () {
    expect(unionBounds(const []), Rect.zero);
    expect(
      unionBounds([geo(0, 0, 10, 10), geo(20, 30, 10, 10)]),
      const Rect.fromLTRB(0, 0, 30, 40),
    );
  });

  test('hit test honours rotation', () {
    final g = geo(0, 0, 100, 20, rotation: 90); // vertical bar around (50,10)
    expect(hitObject(g, const Offset(10, 10)), isFalse); // inside axis box
    expect(hitObject(g, const Offset(50, -30)), isTrue); // inside rotated
    expect(hitObject(g, const Offset(50, 10)), isTrue);
  });

  test('hit tolerance expands the shape', () {
    final g = geo(0, 0, 10, 10);
    expect(hitObject(g, const Offset(12, 5)), isFalse);
    expect(hitObject(g, const Offset(12, 5), tolerance: 3), isTrue);
    expect(hitObject(g, const Offset(14, 5), tolerance: 3), isFalse);
  });

  test('toObjectSpace is the inverse of rotation', () {
    final g = geo(10, 20, 100, 50, rotation: 90);
    final corners = objectCorners(g);
    expect(toObjectSpace(g, corners[0]), near(Offset.zero));
    expect(toObjectSpace(g, corners[1]), near(const Offset(100, 0)));
    expect(toObjectSpace(g, corners[2]), near(const Offset(100, 50)));
    expect(toObjectSpace(g, corners[3]), near(const Offset(0, 50)));
    expect(toObjectSpace(g, objectCenter(g)), near(const Offset(50, 25)));
  });

  test(
    'resize bottomRight on a rotated box keeps top-left fixed in slide space',
    () {
      final g = geo(10, 20, 100, 50, rotation: 30);
      final before = objectCorners(g)[0];
      // Drag along the object's own x axis (slide direction of local +x).
      final a = 30 * math.pi / 180;
      final d = Offset(math.cos(a), -math.sin(a)) * 40;
      final r = resizeByHandle(g, Handle.bottomRight, d);
      expect(r.size.width, closeTo(140, 1e-9));
      expect(r.size.height, closeTo(50, 1e-9));
      expect(r.rotation, 30);
      expect(objectCorners(r)[0], near(before));
    },
  );

  test('resize on a 90 rotated box: dragging up in slide grows width', () {
    final g = geo(10, 20, 100, 50, rotation: 90);
    final before = objectCorners(g)[0];
    final r = resizeByHandle(g, Handle.right, const Offset(0, -10));
    expect(r.size.width, closeTo(110, 1e-9));
    expect(r.size.height, closeTo(50, 1e-9));
    expect(objectCorners(r)[0], near(before));
    expect(objectCorners(r)[3], near(objectCorners(g)[3]));
  });

  test('negative delta shrinks, left handle keeps right edge', () {
    final g = geo(10, 20, 100, 50);
    final r = resizeByHandle(g, Handle.left, const Offset(30, 0));
    expect(r.size.width, closeTo(70, 1e-9));
    expect(r.position.x, closeTo(40, 1e-9));
    expect(r.position.y, 20);
  });

  test('keepAspect keeps ratio on corner handles', () {
    final g = geo(0, 0, 100, 50, rotation: 20);
    final r = resizeByHandle(
      g,
      Handle.bottomRight,
      const Offset(60, 5),
      keepAspect: true,
    );
    expect(r.size.width / r.size.height, closeTo(2, 1e-9));
    expect(r.size.width, greaterThan(100));
    expect(objectCorners(r)[0], near(objectCorners(g)[0]));
    // Edge handles ignore keepAspect.
    final e = resizeByHandle(
      g,
      Handle.right,
      const Offset(20, 0),
      keepAspect: true,
    );
    expect(e.size.height, 50);
  });

  test('fromCenter keeps the centre fixed', () {
    final g = geo(10, 20, 100, 50, rotation: 33);
    final r = resizeByHandle(
      g,
      Handle.topLeft,
      const Offset(-10, -7),
      fromCenter: true,
    );
    expect(objectCenter(r), near(objectCenter(g)));
    expect(r.size.width, greaterThan(100));
    final e = resizeByHandle(
      g,
      Handle.bottom,
      const Offset(3, 9),
      fromCenter: true,
    );
    expect(objectCenter(e), near(objectCenter(g)));
  });

  test('resize never yields size below minimum', () {
    final g = geo(10, 20, 100, 50, rotation: 15);
    final r = resizeByHandle(g, Handle.bottomRight, const Offset(-900, -900));
    expect(r.size.width, kMinObjectSize);
    expect(r.size.height, kMinObjectSize);
    expect(objectCorners(r)[0], near(objectCorners(g)[0]));
    final k = resizeByHandle(
      g,
      Handle.topLeft,
      const Offset(900, 900),
      keepAspect: true,
    );
    expect(k.size.width, greaterThanOrEqualTo(kMinObjectSize));
    expect(k.size.height, greaterThanOrEqualTo(kMinObjectSize));
    expect(k.size.width / k.size.height, closeTo(2, 1e-9));
  });

  test('resize preserves flips, unknown keys; non-finite delta is zero', () {
    final g = core.Geometry(
      position: (x: 1, y: 2),
      size: (width: 30, height: 40),
      rotation: 10,
      flipHorizontal: true,
      flipVertical: true,
      positionUnknown: const {'p': 1},
      sizeUnknown: const {'s': 2},
      unknown: const {'u': 3},
    );
    final r = resizeByHandle(g, Handle.bottomRight, const Offset(5, 5));
    expect(r.flipHorizontal && r.flipVertical, isTrue);
    expect(r.positionUnknown, {'p': 1});
    expect(r.sizeUnknown, {'s': 2});
    expect(r.unknown, {'u': 3});
    final n = resizeByHandle(
      g,
      Handle.bottomRight,
      const Offset(double.nan, double.infinity),
    );
    expect(n.size, g.size);
    expect(n.position.x, closeTo(1, 1e-9));
    expect(n.position.y, closeTo(2, 1e-9));
  });

  test('rotationFromPointer: above is 0, left is 90, snap rounds to 15', () {
    final g = geo(0, 0, 100, 100);
    expect(rotationFromPointer(g, const Offset(50, -100)), closeTo(0, 1e-9));
    expect(rotationFromPointer(g, const Offset(-100, 50)), closeTo(90, 1e-9));
    expect(rotationFromPointer(g, const Offset(200, 50)), closeTo(-90, 1e-9));
    expect(rotationFromPointer(g, const Offset(50, 200)), closeTo(180, 1e-9));
    // 20 degrees CCW from straight up: x = -tan(20)*100 left.
    final p = Offset(50 - 100 * math.tan(20 * math.pi / 180), -50);
    expect(rotationFromPointer(g, p), closeTo(20, 1e-9));
    expect(rotationFromPointer(g, p, snap: true), 15);
    final q = Offset(50 - 100 * math.tan(23 * math.pi / 180), -50);
    expect(rotationFromPointer(g, q, snap: true), 30);
  });

  test('applyTransform moves, scales and rotates a child with its box', () {
    final oldBox = geo(0, 0, 100, 100);
    final child = geo(0, 0, 20, 10); // centre (10,5), offset (-40,-45)
    // Move + scale 2x horizontally.
    final scaled = applyTransform(child, oldBox, geo(100, 0, 200, 100));
    expect(scaled.size.width, closeTo(40, 1e-9));
    expect(scaled.size.height, closeTo(10, 1e-9));
    expect(objectCenter(scaled), near(const Offset(200 - 80, 5)));
    // Rotate 90 about the box centre.
    final rot = applyTransform(
      child,
      oldBox,
      geo(0, 0, 100, 100, rotation: 90),
    );
    expect(rot.rotation, closeTo(90, 1e-9));
    // offset (-40,-45) rotated 90 CCW -> (-45, 40); centre (5, 90).
    expect(objectCenter(rot), near(const Offset(5, 90)));
    expect(rot.size, child.size);
  });

  test('group box 0 -> 0 transform returns the child unchanged', () {
    final box = geo(5, 5, 100, 80, rotation: 20);
    final child = core.Geometry(
      position: (x: 9, y: 11),
      size: (width: 20, height: 10),
      rotation: 7,
      flipHorizontal: true,
      unknown: const {'k': 1},
    );
    expect(applyTransform(child, box, box), child);
    final zero = geo(0, 0, 0, 0);
    expect(applyTransform(child, zero, zero), child);
  });

  test('applyTransform with zero-size old box does not produce NaN', () {
    final child = geo(0, 0, 10, 10);
    final r = applyTransform(child, geo(0, 0, 0, 0), geo(10, 10, 50, 50));
    expect(isFiniteGeometry(r), isTrue);
  });

  test('non-finite input rejected', () {
    expect(sanitizeGeometry(geo(double.nan, 0, 10, 10)), isNull);
    expect(sanitizeGeometry(geo(0, 0, double.infinity, 10)), isNull);
    expect(sanitizeGeometry(geo(0, 0, 10, 10, rotation: double.nan)), isNull);
    expect(sanitizeGeometry(geo(0, 0, 0, 10)), isNull);
    expect(sanitizeGeometry(geo(0, 0, 10, -1)), isNull);
    expect(sanitizeGeometry(geo(0, 0, 2, 10))!.size.width, 4);
    expect(sanitizeGeometry(geo(0, 0, 10, 10, rotation: 270))!.rotation, -90);
    expect(sanitizeGeometry(geo(0, 0, 10, 10, rotation: -180))!.rotation, 180);
    expect(isFiniteGeometry(geo(0, 0, 10, 10)), isTrue);
    expect(isFiniteGeometry(geo(0, 0, double.nan, 10)), isFalse);
    expect(sanitizeGeometry(geo(1e300, 0, 1e300, 10)), isNotNull);
  });

  test('boundingGeometry of rotated children encloses every corner', () {
    final gs = [
      geo(0, 0, 100, 40, rotation: 30),
      geo(200, 100, 50, 50, rotation: 45, flipH: true),
    ];
    final b = boundingGeometry(gs);
    expect(b.rotation, 0);
    final r = Rect.fromLTWH(
      b.position.x,
      b.position.y,
      b.size.width,
      b.size.height,
    );
    for (final g in gs) {
      for (final c in objectCorners(g)) {
        expect(c.dx, greaterThanOrEqualTo(r.left - 1e-9));
        expect(c.dx, lessThanOrEqualTo(r.right + 1e-9));
        expect(c.dy, greaterThanOrEqualTo(r.top - 1e-9));
        expect(c.dy, lessThanOrEqualTo(r.bottom + 1e-9));
      }
    }
    final e = boundingGeometry(const []);
    expect(e.size, (width: 0.0, height: 0.0));
  });

  test('applyTransform scales along the old box axes (90 and 30 degrees)', () {
    // Box 100x100 rotated 90, centre (50,50). Child centre sits at local
    // offset (20,-10) along the box's own axes: slide offset (-10,-20).
    final box90 = geo(0, 0, 100, 100, rotation: 90);
    final child = geo(35, 25, 10, 10, rotation: 0);
    expect(objectCenter(child), const Offset(40, 30));
    final n90 = geo(100, 100, 200, 50, rotation: 90); // centre (200,125)
    final r90 = applyTransform(child, box90, n90);
    // Local offset scaled (x2, x0.5) = (40,-5) -> slide (-5,-40).
    expect(objectCenter(r90), near(const Offset(195, 85)));
    expect(r90.size.width, closeTo(20, 1e-9));
    expect(r90.size.height, closeTo(5, 1e-9));
    expect(r90.rotation, closeTo(0, 1e-9));

    final c = math.cos(30 * math.pi / 180), s = math.sin(30 * math.pi / 180);
    final box30 = geo(0, 0, 100, 100, rotation: 30);
    // Child centre at local (20,-10): slide offset (20c-10s, -20s-10c).
    final ch30 = geo(
      50 + 20 * c - 10 * s - 5,
      50 - 20 * s - 10 * c - 5,
      10,
      10,
    );
    final n30 = geo(100, 100, 200, 50, rotation: 30); // centre (200,125)
    final r30 = applyTransform(ch30, box30, n30);
    // Local (40,-5) -> slide (40c-5s, -40s-5c).
    expect(
      objectCenter(r30),
      near(Offset(200 + 40 * c - 5 * s, 125 - 40 * s - 5 * c)),
    );
  });

  test('group move translates every child by exactly the box delta', () {
    final oldBox = geo(10, 20, 120, 80, rotation: 30);
    final newBox = geo(55, -15, 120, 80, rotation: 30);
    for (final child in [
      geo(15, 25, 30, 10),
      geo(60, 70, 20, 20, rotation: 40),
    ]) {
      final r = applyTransform(child, oldBox, newBox);
      expect(r.position.x, closeTo(child.position.x + 45, 1e-9));
      expect(r.position.y, closeTo(child.position.y - 35, 1e-9));
      expect(r.size.width, closeTo(child.size.width, 1e-9));
      expect(r.size.height, closeTo(child.size.height, 1e-9));
      expect(r.rotation, closeTo(child.rotation, 1e-9));
    }
  });

  test('topLeft and top handles on a rotated box keep the far side fixed', () {
    final g = geo(10, 20, 100, 50, rotation: 30);
    final cs = objectCorners(g);
    final r = resizeByHandle(g, Handle.topLeft, const Offset(7, -12));
    expect(objectCorners(r)[2], near(cs[2]));
    expect(r.size.width, isNot(100));
    final t = resizeByHandle(g, Handle.top, const Offset(-9, 14));
    final mid = (cs[2] + cs[3]) / 2;
    final tc = objectCorners(t);
    expect(tc[2], near(cs[2]));
    expect(tc[3], near(cs[3]));
    expect((tc[2] + tc[3]) / 2, near(mid));
    expect(t.size.width, closeTo(100, 1e-9));
  });

  group('crop math', () {
    test('panCrop stays inside the unit square', () {
      final c = core.CropRect(left: 0.2, top: 0.25, width: 0.5, height: 0.5);
      // Dragging right reveals more of the left of the image (left decreases).
      final right = panCrop(c, const Offset(40, 0), const Size(200, 200));
      expect(right.left, closeTo(0.1, 1e-9));
      expect(right.width, closeTo(0.5, 1e-9));
      expect(right.top, closeTo(0.25, 1e-9));

      // Huge pan clamps inside [0, 1 - width] x [0, 1 - height].
      final farRight = panCrop(
        c,
        const Offset(10000, 10000),
        const Size(200, 200),
      );
      expect(farRight.left, closeTo(0, 1e-9));
      expect(farRight.top, closeTo(0, 1e-9));
      expect(farRight.width, closeTo(0.5, 1e-9));
      expect(farRight.height, closeTo(0.5, 1e-9));

      final farLeft = panCrop(
        c,
        const Offset(-10000, -10000),
        const Size(200, 200),
      );
      expect(farLeft.left, closeTo(0.5, 1e-9));
      expect(farLeft.top, closeTo(0.5, 1e-9));
      expect(farLeft.left + farLeft.width, closeTo(1.0, 1e-9));
      expect(farLeft.top + farLeft.height, closeTo(1.0, 1e-9));
    });

    test('resizeCrop never goes below 5% and keeps displayed scale', () {
      final c = core.CropRect.full;
      final box = const Size(200, 100);
      final source = const Size(400, 200);

      // Drag left edge far past right edge: width clamps to 5%.
      final minCrop = resizeCrop(c, Handle.left, const Offset(500, 0), box);
      expect(minCrop.width, closeTo(0.05, 1e-9));
      expect(minCrop.left, closeTo(0.95, 1e-9));
      expect(minCrop.isValid, isTrue);

      // Drag right edge inward by 50 pt -> crop width = 0.75.
      final next = resizeCrop(c, Handle.right, const Offset(-50, 0), box);
      expect(next.left, closeTo(0.0, 1e-9));
      expect(next.width, closeTo(0.75, 1e-9));

      // Frame geometry changes with crop so displayed scale (pt per source px) is constant.
      final oldG = geo(100, 100, 200, 100);
      final newG = cropFrameGeometry(oldG, c, next);
      final oldScaleX = oldG.size.width / (c.width * source.width);
      final newScaleX = newG.size.width / (next.width * source.width);
      expect(newScaleX, closeTo(oldScaleX, 1e-9));
      expect(newG.size.width, closeTo(150, 1e-9));
      expect(newG.position.x, closeTo(100, 1e-9));
    });

    test('resizeCrop never throws on narrow or right-edge crops', () {
      const box = Size(30, 30);
      final narrow = core.CropRect(left: 0, top: 0, width: 0.03, height: 0.03);
      final edge = core.CropRect(
        left: 0.97,
        top: 0.97,
        width: 0.03,
        height: 0.03,
      );
      for (final c in [narrow, edge]) {
        for (final h in Handle.values) {
          for (final d in const [
            Offset(5, 5),
            Offset(-5, -5),
            Offset(0, 0),
            Offset(1000, -1000),
          ]) {
            final r = resizeCrop(c, h, d, box);
            expect(r.isValid, isTrue, reason: '$c $h $d');
          }
        }
        // A press without movement leaves the narrow crop as it is (not
        // silently widened to 5%).
        expect(resizeCrop(c, Handle.left, Offset.zero, box), c);
        expect(resizeCrop(c, Handle.bottomRight, Offset.zero, box), c);
      }
      // Growing a narrow crop still works.
      final grown = resizeCrop(narrow, Handle.right, const Offset(30, 0), box);
      expect(grown.width, closeTo(0.06, 1e-9));
      expect(grown.left, 0);
    });

    test('flipped images: handles and pan follow the visual edges', () {
      final c = core.CropRect(left: 0.2, top: 0.2, width: 0.5, height: 0.5);
      const box = Size(200, 200); // fullW = fullH = 400
      // flipH: dragging the VISUAL left handle inward by 40 trims the
      // source's RIGHT edge.
      final h = resizeCrop(
        c,
        Handle.left,
        const Offset(40, 0),
        box,
        flipHorizontal: true,
      );
      expect(h.left, closeTo(0.2, 1e-9));
      expect(h.width, closeTo(0.4, 1e-9));
      // The frame shrinks from the visual left: its left moves right by 40.
      final g = geo(100, 100, 200, 200, flipH: true);
      final hg = cropFrameGeometry(g, c, h);
      expect(hg.position.x, closeTo(140, 1e-9));
      expect(hg.size.width, closeTo(160, 1e-9));
      expect(hg.position.y, closeTo(100, 1e-9));
      expect(hg.flipHorizontal, isTrue);

      // flipV: dragging the visual top handle down by 40 trims the bottom.
      final v = resizeCrop(
        c,
        Handle.top,
        const Offset(0, 40),
        box,
        flipVertical: true,
      );
      expect(v.top, closeTo(0.2, 1e-9));
      expect(v.height, closeTo(0.4, 1e-9));
      final vg = cropFrameGeometry(geo(100, 100, 200, 200, flipV: true), c, v);
      expect(vg.position.y, closeTo(140, 1e-9));
      expect(vg.size.height, closeTo(160, 1e-9));

      // Both: visual top-left corner maps to the source bottom-right.
      final b = resizeCrop(
        c,
        Handle.topLeft,
        const Offset(40, 40),
        box,
        flipHorizontal: true,
        flipVertical: true,
      );
      expect(b.left, closeTo(0.2, 1e-9));
      expect(b.top, closeTo(0.2, 1e-9));
      expect(b.width, closeTo(0.4, 1e-9));
      expect(b.height, closeTo(0.4, 1e-9));
      final bg = cropFrameGeometry(
        geo(100, 100, 200, 200, flipH: true, flipV: true),
        c,
        b,
      );
      expect(topLeftOf(bg), near(const Offset(140, 140)));

      // Visual right handle outward on flipH grows the source's LEFT edge;
      // the frame grows to the visual right with its left fixed.
      final r = resizeCrop(
        c,
        Handle.right,
        const Offset(40, 0),
        box,
        flipHorizontal: true,
      );
      expect(r.left, closeTo(0.1, 1e-9));
      expect(r.width, closeTo(0.6, 1e-9));
      final rg = cropFrameGeometry(g, c, r);
      expect(rg.position.x, closeTo(100, 1e-9));
      expect(rg.size.width, closeTo(240, 1e-9));

      // Pan: dragging right on a flipped image moves the picture right,
      // i.e. reveals more of the source's RIGHT (left increases).
      final p = panCrop(c, const Offset(40, 0), box, flipHorizontal: true);
      expect(p.left, closeTo(0.3, 1e-9));
      final pv = panCrop(c, const Offset(0, 40), box, flipVertical: true);
      expect(pv.top, closeTo(0.3, 1e-9));
      expect(pv.left, closeTo(0.2, 1e-9));
    });

    test('full image geometry of a flipped crop sits behind the frame', () {
      final c = core.CropRect(left: 0.2, top: 0.1, width: 0.5, height: 0.5);
      final full = fullImageGeometry(geo(100, 100, 200, 200, flipH: true), c);
      // Source width 400: visual left of the full image is at
      // 100 - (1 - 0.7) * 400 = -20; top unflipped: 100 - 0.1 * 400 = 60.
      expect(full.position.x, closeTo(-20, 1e-9));
      expect(full.position.y, closeTo(60, 1e-9));
      expect(full.size.width, closeTo(400, 1e-9));
    });

    test('flipped and rotated: frame keeps the image fixed on the slide', () {
      // Rotation 90 + flipH; trimming the visual left keeps the visual
      // right edge (in object space) fixed on the slide.
      final g = geo(100, 100, 200, 100, rotation: 90, flipH: true);
      final c = core.CropRect(left: 0, top: 0, width: 0.5, height: 1);
      final n = resizeCrop(
        c,
        Handle.left,
        const Offset(50, 0),
        const Size(200, 100),
        flipHorizontal: true,
      );
      expect(n.left, closeTo(0, 1e-9));
      expect(n.width, closeTo(0.375, 1e-9));
      final ng = cropFrameGeometry(g, c, n);
      final before = objectCorners(g);
      final after = objectCorners(ng);
      // Visual right edge (corners 1 and 2) stays put.
      expect(after[1], near(before[1]));
      expect(after[2], near(before[2]));
    });

    test('flipped and rotated at 30 degrees: crop resize and pan', () {
      final g = geo(100, 100, 200, 100, rotation: 30, flipH: true, flipV: true);
      final c = core.CropRect(left: 0.2, top: 0.1, width: 0.5, height: 0.5);
      final box = Size(g.size.width, g.size.height); // fullW = 400, fullH = 200
      const start = Offset(150, 150);

      // Drag visually right 40 and down 20 along the 30-degree rotated object axes.
      final rad = 30 * math.pi / 180;
      final cos30 = math.cos(rad);
      final sin30 = math.sin(rad);
      final slideEnd =
          start + Offset(40 * cos30 + 20 * sin30, -40 * sin30 + 20 * cos30);
      final localDelta = toObjectSpace(g, slideEnd) - toObjectSpace(g, start);
      expect(localDelta, near(const Offset(40, 20)));

      // Resize visual topLeft inward: with flipH + flipV, trims source right/bottom.
      final resized = resizeCrop(
        c,
        Handle.topLeft,
        localDelta,
        box,
        flipHorizontal: g.flipHorizontal,
        flipVertical: g.flipVertical,
      );
      expect(resized.left, closeTo(0.2, 1e-9));
      expect(resized.top, closeTo(0.1, 1e-9));
      expect(resized.width, closeTo(0.4, 1e-9));
      expect(resized.height, closeTo(0.4, 1e-9));

      final ng = cropFrameGeometry(g, c, resized);
      expect(ng.rotation, 30);
      expect(ng.flipHorizontal, isTrue);
      expect(ng.flipVertical, isTrue);
      // Visual bottomRight corner (corner 2) stays fixed on the slide.
      expect(objectCorners(ng)[2], near(objectCorners(g)[2]));
      // Full uncropped image geometry stays fixed on the slide.
      final fullBefore = fullImageGeometry(g, c);
      final fullAfter = fullImageGeometry(ng, resized);
      expect(fullAfter.position.x, closeTo(fullBefore.position.x, 1e-9));
      expect(fullAfter.position.y, closeTo(fullBefore.position.y, 1e-9));
      expect(fullAfter.size.width, closeTo(fullBefore.size.width, 1e-9));
      expect(fullAfter.size.height, closeTo(fullBefore.size.height, 1e-9));
      expect(fullAfter.rotation, 30);

      // Pan visually right 40 and down 20 at 30 degrees with flipH + flipV:
      // reveals more of the source's right and bottom (left and top increase).
      final panned = panCrop(
        c,
        localDelta,
        box,
        flipHorizontal: g.flipHorizontal,
        flipVertical: g.flipVertical,
      );
      expect(panned.left, closeTo(0.3, 1e-9));
      expect(panned.top, closeTo(0.2, 1e-9));
      expect(panned.width, closeTo(0.5, 1e-9));
      expect(panned.height, closeTo(0.5, 1e-9));
    });
  });
}
