import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/canvas/canvas_controller.dart';
import 'package:freenote/canvas/geometry_math.dart';
import 'package:freenote/canvas/selection_frame.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/object_commands.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../support/presentations.dart';

const none = Modifiers();
const shift = Modifiers(shift: true);
const alt = Modifiers(alt: true);

/// Back to front: `a` (100,100 200x100), `b` (500,100 100x100), rotated
/// `rot` (800,400 200x100 at 90 degrees, centre 900,450), group `gr` of
/// `c1` (100,600 100x100) and `c2` (300,600 100x100) (box 100..400 x
/// 600..700), locked `lk` (1000,100 100x100), unknown `un` (1200,100
/// 100x100), `ov` (290,190 50x50) lying over a's bottom-right corner, a
/// zero-height line `ln` (600,900 200x0) and a small `sm` (1500,900 10x10).
core.Presentation fixture() => oneSlide([
  rect('a', geo(x: 100, y: 100, w: 200, h: 100)),
  rect('b', geo(x: 500, y: 100)),
  rect('rot', geo(x: 800, y: 400, w: 200, h: 100, rotation: 90)),
  groupOf('gr', [
    rect('c1', geo(x: 100, y: 600)),
    rect('c2', geo(x: 300, y: 600)),
  ]),
  rect('lk', geo(x: 1000, y: 100), locked: true),
  unknownObject('un', geo(x: 1200, y: 100)),
  rect('ov', geo(x: 290, y: 190, w: 50, h: 50)),
  rect('ln', geo(x: 600, y: 900, w: 200, h: 0)),
  rect('sm', geo(x: 1500, y: 900, w: 10, h: 10)),
]);

late DocumentSession session;
late CanvasController c;
double scale = 1;

core.Geometry geoOf(String id) =>
    core.locateObject(session.presentation, id)!.object.object.geometry;

Selection objs(Set<String> ids) => ObjectSelection('s1', ids);

void drag(List<Offset> points, [Modifiers m = none]) {
  c.pointerDown(points.first, m);
  for (final p in points.skip(1)) {
    c.pointerMove(p, m);
  }
  c.pointerUp(points.last, m);
}

Matcher closeToGeo(core.Geometry g) => _CloseToGeo(g);

final class _CloseToGeo extends Matcher {
  const _CloseToGeo(this.g);
  final core.Geometry g;

  @override
  bool matches(Object? item, Map<dynamic, dynamic> matchState) {
    if (item is! core.Geometry) return false;
    bool near(double a, double b) => (a - b).abs() < 1e-6;
    return near(item.position.x, g.position.x) &&
        near(item.position.y, g.position.y) &&
        near(item.size.width, g.size.width) &&
        near(item.size.height, g.size.height) &&
        near(item.rotation, g.rotation);
  }

  @override
  Description describe(Description d) => d.add('close to $g');
}

Matcher near(Offset o) =>
    predicate<Offset>((p) => (p - o).distance < 1e-6, 'is within 1e-6 of $o');

Offset centreOf(String id) => objectCenter(geoOf(id));

void main() {
  setUp(() {
    scale = 1;
    session = sessionWith(fixture());
    c = CanvasController(session: session, scale: () => scale);
  });

  tearDown(() {
    c.dispose();
    session.dispose();
  });

  group('resize', () {
    test('dragging bottomRight resizes and previews; pointer up is one Resize step', () {
      session.select(objs({'a'}));
      final rev = session.revision;
      c.pointerDown(const Offset(300, 200), none);
      expect(c.gesture, isA<ResizeGesture>());
      c.pointerMove(const Offset(350, 250), none);
      c.pointerMove(const Offset(400, 260), none);
      expect(c.preview['a'], closeToGeo(geo(x: 100, y: 100, w: 300, h: 160)));
      expect(c.gestureFrame, closeToGeo(geo(x: 100, y: 100, w: 300, h: 160)));
      expect(session.revision, rev, reason: 'no edits during the drag');
      expect(geoOf('a'), geo(x: 100, y: 100, w: 200, h: 100));
      c.pointerUp(const Offset(400, 260), none);
      expect(c.preview, isEmpty);
      expect(c.gesture, isA<IdleGesture>());
      expect(session.revision, rev + 1);
      expect(session.undo.undoLabel, 'Resize');
      expect(geoOf('a'), closeToGeo(geo(x: 100, y: 100, w: 300, h: 160)));
      expect(session.selection, objs({'a'}));
      session.undo.undo();
      expect(geoOf('a'), geo(x: 100, y: 100, w: 200, h: 100));
    });

    test('shift keeps aspect; alt resizes from the centre', () {
      session.select(objs({'a'}));
      drag(const [Offset(300, 200), Offset(400, 200)], shift);
      expect(geoOf('a'), closeToGeo(geo(x: 100, y: 100, w: 300, h: 150)));
      session.undo.undo();
      // Right edge handle at (300,150), dragged 50 right from the centre.
      drag(const [Offset(300, 150), Offset(350, 150)], alt);
      expect(geoOf('a'), closeToGeo(geo(x: 50, y: 100, w: 300, h: 100)));
    });

    test('toggling shift mid-drag changes the preview', () {
      session.select(objs({'a'}));
      c.pointerDown(const Offset(300, 200), none);
      c.pointerMove(const Offset(400, 200), none);
      expect(c.preview['a'], closeToGeo(geo(x: 100, y: 100, w: 300, h: 100)));
      c.pointerMove(const Offset(400, 200), shift);
      expect(c.preview['a'], closeToGeo(geo(x: 100, y: 100, w: 300, h: 150)));
      c.pointerMove(const Offset(400, 200), none);
      expect(c.preview['a'], closeToGeo(geo(x: 100, y: 100, w: 300, h: 100)));
      c.pointerUp(const Offset(400, 200), none);
      expect(geoOf('a'), closeToGeo(geo(x: 100, y: 100, w: 300, h: 100)));
    });

    test('press and release on a handle without moving makes no edit', () {
      session.select(objs({'a'}));
      final rev = session.revision;
      drag(const [Offset(300, 200)]);
      expect(session.revision, rev);
      expect(session.selection, objs({'a'}));
    });

    test('resize past the opposite edge clamps at minimum size', () {
      session.select(objs({'a'}));
      c.pointerDown(const Offset(300, 200), none);
      c.pointerMove(const Offset(-500, -900), none);
      expect(
        c.preview['a'],
        closeToGeo(geo(x: 100, y: 100, w: kMinObjectSize, h: kMinObjectSize)),
      );
      // A non-finite pointer leaves the preview as it was.
      c.pointerMove(const Offset(double.nan, double.nan), none);
      c.pointerMove(const Offset(double.infinity, 5), none);
      expect(
        c.preview['a'],
        closeToGeo(geo(x: 100, y: 100, w: kMinObjectSize, h: kMinObjectSize)),
      );
      c.pointerUp(const Offset(double.nan, double.nan), none);
      final g = geoOf('a');
      expect(isFiniteGeometry(g), isTrue);
      expect(g, closeToGeo(geo(x: 100, y: 100, w: 4, h: 4)));
    });

    test('cancelled resize restores geometry', () {
      session.select(objs({'a'}));
      final rev = session.revision;
      final label = session.undo.undoLabel;
      c.pointerDown(const Offset(300, 200), none);
      c.pointerMove(const Offset(400, 300), none);
      expect(c.preview, isNotEmpty);
      c.cancel();
      expect(c.preview, isEmpty);
      expect(c.gestureFrame, isNull);
      expect(c.gesture, isA<IdleGesture>());
      c.pointerUp(const Offset(400, 300), none);
      expect(session.revision, rev);
      expect(geoOf('a'), geo(x: 100, y: 100, w: 200, h: 100));
      expect(session.undo.undoLabel, label);
    });

    test('a document change mid-resize cancels it', () {
      session.select(objs({'a'}));
      c.pointerDown(const Offset(300, 200), none);
      c.pointerMove(const Offset(400, 300), none);
      session.setGeometry({'b': geo(x: 0, y: 0)});
      final rev = session.revision;
      c.pointerMove(const Offset(450, 300), none);
      expect(c.preview, isEmpty);
      c.pointerUp(const Offset(450, 300), none);
      expect(session.revision, rev);
      expect(geoOf('a'), geo(x: 100, y: 100, w: 200, h: 100));
    });

    test('handles take priority over an overlapping object', () {
      session.select(objs({'a'}));
      // `ov` lies on top of a's bottom-right handle.
      c.pointerDown(const Offset(300, 200), none);
      expect(session.selection, objs({'a'}));
      expect(c.gesture, isA<ResizeGesture>());
      // Command: no snapping to `ov`'s centre.
      const cmd = Modifiers(command: true);
      c.pointerMove(const Offset(320, 220), cmd);
      c.pointerUp(const Offset(320, 220), cmd);
      expect(geoOf('a'), closeToGeo(geo(x: 100, y: 100, w: 220, h: 120)));
      expect(geoOf('ov'), geo(x: 290, y: 190, w: 50, h: 50));
    });

    test('handle hit radius is 8 screen pixels at any scale', () {
      session.select(objs({'a'}));
      scale = 2;
      // 7.5 screen px right of the right-edge handle: 3.75 slide units.
      expect(
        c.handleAt(const Offset(303.75, 150)),
        const ResizeHandle(Handle.right),
      );
      expect(c.handleAt(const Offset(304.5, 150)), isNull);
      scale = 0.5;
      expect(
        c.handleAt(const Offset(315, 150)),
        const ResizeHandle(Handle.right),
      );
      expect(c.handleAt(const Offset(317, 150)), isNull);
    });

    test('multi selection resize scales each member inside the union box', () {
      session.select(objs({'a', 'b'}));
      // Union 100..600 x 100..200; bottomRight to (1100,300) doubles it.
      c.pointerDown(const Offset(600, 200), none);
      expect(session.selection, objs({'a', 'b'}));
      c.pointerMove(const Offset(1100, 300), none);
      expect(c.preview['a'], closeToGeo(geo(x: 100, y: 100, w: 400, h: 200)));
      expect(c.preview['b'], closeToGeo(geo(x: 900, y: 100, w: 200, h: 200)));
      expect(c.gestureFrame, closeToGeo(geo(x: 100, y: 100, w: 1000, h: 200)));
      final rev = session.revision;
      c.pointerUp(const Offset(1100, 300), none);
      expect(session.revision, rev + 1);
      expect(session.undo.undoLabel, 'Resize');
      expect(geoOf('a'), closeToGeo(geo(x: 100, y: 100, w: 400, h: 200)));
      expect(geoOf('b'), closeToGeo(geo(x: 900, y: 100, w: 200, h: 200)));
      session.undo.undo();
      expect(geoOf('b'), geo(x: 500, y: 100));
    });

    test('group resize moves descendants; undo restores', () {
      session.select(objs({'gr'}));
      c.pointerDown(const Offset(400, 700), none);
      c.pointerMove(const Offset(700, 800), none);
      expect(c.preview['gr'], closeToGeo(geo(x: 100, y: 600, w: 600, h: 200)));
      expect(c.preview['c1'], closeToGeo(geo(x: 100, y: 600, w: 200, h: 200)));
      expect(c.preview['c2'], closeToGeo(geo(x: 500, y: 600, w: 200, h: 200)));
      c.pointerUp(const Offset(700, 800), none);
      expect(session.undo.undoLabel, 'Resize');
      expect(geoOf('c2'), closeToGeo(geo(x: 500, y: 600, w: 200, h: 200)));
      expect(geoOf('gr'), closeToGeo(geo(x: 100, y: 600, w: 600, h: 200)));
      session.undo.undo();
      expect(geoOf('c2'), geo(x: 300, y: 600));
      expect(geoOf('gr'), geo(x: 100, y: 600, w: 300, h: 100));
    });

    test('a selected group in a multi selection maps its children', () {
      session.select(objs({'gr', 'a'}));
      // Union 100..400 x 100..700 (300x600); bottom handle (250,700) +600.
      c.pointerDown(const Offset(250, 700), none);
      c.pointerMove(const Offset(250, 1300), none);
      expect(c.preview['c2'], closeToGeo(geo(x: 300, y: 1100, w: 100, h: 200)));
      c.pointerUp(const Offset(250, 1300), none);
      expect(geoOf('c2'), closeToGeo(geo(x: 300, y: 1100, w: 100, h: 200)));
      expect(geoOf('a'), closeToGeo(geo(x: 100, y: 100, w: 200, h: 200)));
    });
  });

  group('rotate', () {
    test('rotate handle sets rotation; shift snaps to 15 degrees', () {
      session.select(objs({'b'}));
      // b's centre is (550,150); its rotate handle 24 px above the top.
      c.pointerDown(const Offset(550, 76), none);
      expect(c.gesture, isA<RotateGesture>());
      expect(session.selection, objs({'b'}));
      c.pointerMove(const Offset(450, 150), none);
      expect(c.preview['b'], closeToGeo(geo(x: 500, y: 100, rotation: 90)));
      final rev = session.revision;
      c.pointerUp(const Offset(450, 150), none);
      expect(session.revision, rev + 1);
      expect(session.undo.undoLabel, 'Rotate');
      expect(geoOf('b'), closeToGeo(geo(x: 500, y: 100, rotation: 90)));

      session.undo.undo();
      // 20 degrees counter-clockwise from straight up.
      const r = 100.0;
      final p =
          const Offset(550, 150) +
          Offset(
            -math.sin(20 * math.pi / 180) * r,
            -math.cos(20 * math.pi / 180) * r,
          );
      c.pointerDown(const Offset(550, 76), none);
      c.pointerMove(p, none);
      expect(c.preview['b']!.rotation, closeTo(20, 1e-6));
      c.pointerMove(p, shift);
      expect(c.preview['b']!.rotation, 15);
      c.pointerUp(p, shift);
      expect(geoOf('b').rotation, 15);
    });

    test(
      'pointer on the rotate handle of a rotated object is its rotation',
      () {
        session.select(objs({'rot'}));
        // Centre (900,450); at 90 degrees the top centre is (850,450) and the
        // handle 24 px further along the frame's up direction (-1,0).
        final spec = handleSpecsFor(
          geoOf('rot'),
          1,
        ).firstWhere((h) => h.handle is RotateHandle);
        expect(spec.center.dx, closeTo(826, 1e-9));
        expect(spec.center.dy, closeTo(450, 1e-9));
        final rev = session.revision;
        c.pointerDown(const Offset(826, 450), none);
        expect(c.gesture, isA<RotateGesture>());
        // Within the drag threshold nothing previews.
        c.pointerMove(const Offset(826, 451), none);
        expect(c.preview, isEmpty);
        c.pointerMove(const Offset(826, 420), none);
        expect(c.preview['rot']!.rotation, isNot(closeTo(90, 1e-3)));
        c.pointerMove(const Offset(826, 450), none);
        expect(c.preview['rot']!.rotation, closeTo(90, 1e-9));
        c.pointerUp(const Offset(826, 450), none);
        expect(session.revision, rev, reason: 'no change, no edit');
        expect(geoOf('rot').rotation, 90);
      },
    );

    test('multi selection rotate turns members about the union centre', () {
      session.select(objs({'a', 'b'}));
      // Union 100..600 x 100..200, centre (350,150); handle at (350,76).
      c.pointerDown(const Offset(350, 76), none);
      c.pointerMove(const Offset(250, 150), none);
      expect(c.gestureFrame!.rotation, closeTo(90, 1e-9));
      c.pointerUp(const Offset(250, 150), none);
      expect(session.undo.undoLabel, 'Rotate');
      // b's centre (550,150) is 200 right of the union centre: after a
      // quarter turn counter-clockwise it is 200 above it.
      expect(centreOf('b').dx, closeTo(350, 1e-6));
      expect(centreOf('b').dy, closeTo(-50, 1e-6));
      expect(geoOf('b').rotation, closeTo(90, 1e-9));
      expect(centreOf('a').dx, closeTo(350, 1e-6));
      expect(centreOf('a').dy, closeTo(300, 1e-6));
    });

    test('group rotate turns descendants; undo restores', () {
      session.select(objs({'gr'}));
      // Box 100..400 x 600..700, centre (250,650); handle (250,576).
      c.pointerDown(const Offset(250, 576), none);
      c.pointerMove(const Offset(150, 650), none);
      expect(c.preview['c2']!.rotation, closeTo(90, 1e-9));
      c.pointerUp(const Offset(150, 650), none);
      expect(session.undo.undoLabel, 'Rotate');
      expect(centreOf('c2').dx, closeTo(250, 1e-6));
      expect(centreOf('c2').dy, closeTo(550, 1e-6));
      expect(geoOf('c2').rotation, closeTo(90, 1e-9));
      expect(geoOf('gr').rotation, closeTo(90, 1e-9));
      session.undo.undo();
      expect(geoOf('c2'), geo(x: 300, y: 600));
      expect(geoOf('gr').rotation, 0);
    });

    test('cancelled rotate restores geometry', () {
      session.select(objs({'b'}));
      final rev = session.revision;
      c.pointerDown(const Offset(550, 76), none);
      c.pointerMove(const Offset(450, 150), none);
      c.cancel();
      expect(c.preview, isEmpty);
      c.pointerUp(const Offset(450, 150), none);
      expect(session.revision, rev);
      expect(geoOf('b'), geo(x: 500, y: 100));
    });
  });

  group('frame and handles', () {
    test('locked selection has no handles', () {
      session.select(objs({'lk'}));
      final f = selectionFrameFor(session, 's1')!;
      expect(f.locked, isTrue);
      expect(f.hasHandles, isFalse);
      expect(c.handleAt(const Offset(1100, 200)), isNull);
      final rev = session.revision;
      // Pressing where the rotate handle would be is an ordinary press.
      c.pointerDown(const Offset(1050, 76), none);
      expect(c.gesture, isNot(isA<RotateGesture>()));
      c.pointerUp(const Offset(1050, 76), none);
      session.select(objs({'lk'}));
      drag(const [Offset(1100, 200), Offset(1200, 300)]);
      expect(session.revision, rev);
      expect(geoOf('lk'), geo(x: 1000, y: 100));
      // A multi selection with a locked member has no handles either.
      session.select(objs({'a', 'lk'}));
      expect(selectionFrameFor(session, 's1')!.hasHandles, isFalse);
    });

    test('a selection holding an unknown object has no handles', () {
      session.select(objs({'a', 'un'}));
      final f = selectionFrameFor(session, 's1')!;
      expect(f.hasHandles, isFalse);
      expect(f.locked, isFalse);
      expect(c.handleAt(const Offset(1300, 200)), isNull);
    });

    test('single object frame is its rotated box; several use the union', () {
      session.select(objs({'rot'}));
      expect(selectionFrameFor(session, 's1')!.box, geoOf('rot'));
      session.select(objs({'a', 'rot'}));
      final f = selectionFrameFor(session, 's1')!;
      // rot's rotated bounds are 850..950 x 350..550.
      expect(f.box, closeToGeo(geo(x: 100, y: 100, w: 850, h: 450)));
      expect(f.box.rotation, 0);
    });

    test('handleSpecsFor places handles on a rotated frame', () {
      final g = geo(x: 800, y: 400, w: 200, h: 100, rotation: 90);
      final specs = handleSpecsFor(g, 2);
      expect(specs, hasLength(9));
      final cs = objectCorners(g);
      Offset at(FrameHandle h) => specs.firstWhere((s) => s.handle == h).center;
      bool near(Offset a, Offset b) => (a - b).distance < 1e-9;
      expect(near(at(const ResizeHandle(Handle.topLeft)), cs[0]), isTrue);
      expect(near(at(const ResizeHandle(Handle.topRight)), cs[1]), isTrue);
      expect(near(at(const ResizeHandle(Handle.bottomRight)), cs[2]), isTrue);
      expect(near(at(const ResizeHandle(Handle.bottomLeft)), cs[3]), isTrue);
      expect(
        near(at(const ResizeHandle(Handle.top)), (cs[0] + cs[1]) / 2),
        isTrue,
      );
      // 24 screen px at scale 2 is 12 slide units beyond the top centre.
      expect(
        near(at(const RotateHandle()), const Offset(850 - 12, 450)),
        isTrue,
      );
      for (final s in specs) {
        expect(s.size * 2, s.handle is RotateHandle ? 8 : 7);
        expect(s.rotation, 90);
      }
    });

    test('hoveredHandle follows hover and clears off the handles', () {
      session.select(objs({'a'}));
      var notified = 0;
      c.addListener(() => notified++);
      c.hover(const Offset(300, 150));
      expect(c.hoveredHandle, const ResizeHandle(Handle.right));
      c.hover(const Offset(200, 76));
      expect(c.hoveredHandle, const RotateHandle());
      c.hover(const Offset(200, 150));
      expect(c.hoveredHandle, isNull);
      expect(notified, 3);
    });
  });

  group('clicks and small objects', () {
    test('a click on a handle of a zero-height line writes nothing', () {
      session.select(objs({'ln'}));
      final rev = session.revision;
      final label = session.undo.undoLabel;
      for (final p in const [
        Offset(800, 900), // Right end.
        Offset(700, 876), // Rotate handle.
      ]) {
        c.pointerDown(p, none);
        expect(c.gesture, anyOf(isA<ResizeGesture>(), isA<RotateGesture>()));
        c.pointerMove(p + const Offset(1, 1), none); // Under the threshold.
        expect(c.preview, isEmpty);
        c.pointerUp(p + const Offset(1, 1), none);
      }
      expect(session.revision, rev);
      expect(session.undo.undoLabel, label);
      expect(geoOf('ln'), geo(x: 600, y: 900, w: 200, h: 0));
    });

    test('a real drag on a zero-height line handle resizes it', () {
      session.select(objs({'ln'}));
      drag(const [Offset(800, 900), Offset(850, 900)]);
      expect(session.undo.undoLabel, 'Resize');
      expect(geoOf('ln').size.width, closeTo(250, 1e-9));
      expect(geoOf('ln').size.height, kMinObjectSize);
    });

    test('pressing the middle of a thin line moves it', () {
      session.select(objs({'ln'}));
      drag(const [Offset(700, 900), Offset(700, 950)]);
      expect(session.undo.undoLabel, 'Move');
      expect(geoOf('ln').position.x, 600);
      expect(geoOf('ln').position.y, 950);
    });

    test('pressing the centre of a small selected object moves it', () {
      session.select(objs({'sm'}));
      c.pointerDown(const Offset(1505, 905), none);
      expect(c.gesture, isA<PendingGesture>());
      c.pointerMove(const Offset(1555, 905), none);
      c.pointerUp(const Offset(1555, 905), none);
      expect(session.undo.undoLabel, 'Move');
      expect(geoOf('sm'), geo(x: 1550, y: 900, w: 10, h: 10));
    });

    test('a press just outside a small body near a handle resizes', () {
      session.select(objs({'sm'}));
      // 7 px right of the right edge: inside the 8 px disc, off the body.
      c.pointerDown(const Offset(1517, 905), none);
      expect(c.gesture, isA<ResizeGesture>());
      c.pointerMove(const Offset(1527, 905), none);
      c.pointerUp(const Offset(1527, 905), none);
      expect(session.undo.undoLabel, 'Resize');
      expect(geoOf('sm'), closeToGeo(geo(x: 1500, y: 900, w: 20, h: 10)));
      // On the body a corner grabs only within its drawn 7 px square.
      expect(
        c.handleAt(const Offset(1502, 901)),
        const ResizeHandle(Handle.topLeft),
      );
      expect(c.handleAt(const Offset(1510, 905)), isNull);
    });
  });

  group('crop handles', () {
    /// Replaces the fixture with one image `im` at 100,100 200x200 (plus
    /// shape `b` far away) and enters crop mode on it.
    void useImage({
      core.CropRect crop = core.CropRect.full,
      double rotation = 0,
      bool flipH = false,
      bool flipV = false,
    }) {
      c.dispose();
      session.dispose();
      session = sessionWith(
        oneSlide([
          slideObject(
            'im',
            core.ImageObject(
              geometry: geo(
                x: 100,
                y: 100,
                w: 200,
                h: 200,
                rotation: rotation,
                flipH: flipH,
                flipV: flipV,
              ),
              resource: core.Resource.indirect('a.png'),
              crop: crop,
            ),
          ),
          rect('b', geo(x: 1500, y: 800)),
        ]),
      );
      c = CanvasController(session: session, scale: () => scale);
      expect(c.beginCrop('im'), isTrue);
    }

    core.ImageObject img() =>
        core.locateObject(session.presentation, 'im')!.object.object
            as core.ImageObject;

    /// Asserts exactly one 'Crop Image' step was added since [rev] and that
    /// undoing it restores [geometry] and [crop].
    void expectOneCropStep(
      int rev,
      core.Geometry geometry,
      core.CropRect crop,
    ) {
      expect(session.revision, rev + 1);
      expect(session.undo.undoLabel, 'Crop Image');
      session.undoLast();
      expect(session.undo.undoLabel, isNot('Crop Image'));
      expect(img().geometry, closeToGeo(geometry));
      expect(img().crop, crop);
    }

    final half = core.CropRect(left: 0.2, top: 0.2, width: 0.5, height: 0.5);

    test('flipH: the visual left handle trims the source right edge', () {
      useImage(crop: half, flipH: true);
      final g0 = img().geometry;
      final rev = session.revision;
      drag(const [Offset(100, 200), Offset(120, 200), Offset(140, 200)]);
      expect(img().crop.left, closeTo(0.2, 1e-9));
      expect(img().crop.width, closeTo(0.4, 1e-9));
      expect(img().geometry, closeToGeo(geo(x: 140, y: 100, w: 160, h: 200)));
      expect(img().geometry.flipHorizontal, isTrue);
      expectOneCropStep(rev, g0, half);
    });

    test('flipV and both: corner handles follow the visual corner', () {
      useImage(crop: half, flipV: true);
      drag(const [Offset(300, 100), Offset(300, 140)]); // visual top-right
      expect(img().crop.top, closeTo(0.2, 1e-9));
      expect(img().crop.height, closeTo(0.4, 1e-9));
      expect(img().geometry, closeToGeo(geo(x: 100, y: 140, w: 200, h: 160)));

      useImage(crop: half, flipH: true, flipV: true);
      drag(const [Offset(100, 100), Offset(140, 140)]); // visual top-left
      expect(img().crop.left, closeTo(0.2, 1e-9));
      expect(img().crop.top, closeTo(0.2, 1e-9));
      expect(img().crop.width, closeTo(0.4, 1e-9));
      expect(img().crop.height, closeTo(0.4, 1e-9));
      expect(img().geometry, closeToGeo(geo(x: 140, y: 140, w: 160, h: 160)));
    });

    test('flipped pan: the picture follows the pointer', () {
      useImage(crop: half, flipH: true, flipV: true);
      final g0 = img().geometry;
      final rev = session.revision;
      drag(const [Offset(200, 200), Offset(240, 220)]);
      // Source 400 wide: dragging +40,+20 visually moves left/top by
      // +0.1/+0.05 on a mirrored image; the frame does not move.
      expect(img().crop.left, closeTo(0.3, 1e-9));
      expect(img().crop.top, closeTo(0.25, 1e-9));
      expect(img().geometry, closeToGeo(g0));
      expectOneCropStep(rev, g0, half);
    });

    test('rotated and flipped: the visual opposite edge stays put', () {
      useImage(crop: half, rotation: 90, flipH: true);
      final before = objectCorners(img().geometry);
      // Rotation 90 (counter-clockwise): the object's local left edge
      // (local x = 0) is on screen at the bottom, y = 300; local +x points
      // up. Drag that handle up by 40 (local +40).
      drag(const [Offset(200, 300), Offset(200, 260)]);
      expect(img().crop.left, closeTo(0.2, 1e-9));
      expect(img().crop.width, closeTo(0.4, 1e-9));
      final after = objectCorners(img().geometry);
      expect(after[1], near(before[1]));
      expect(after[2], near(before[2]));
    });

    test('rotated: a pan moves along the object axes', () {
      useImage(crop: half, rotation: 90);
      // Screen up = local +x on a 90-degree object: left decreases.
      drag(const [Offset(200, 200), Offset(200, 160)]);
      expect(img().crop.left, closeTo(0.1, 1e-9));
      expect(img().crop.top, closeTo(0.2, 1e-9));
    });

    test('already-cropped narrow image: handles never throw', () {
      final narrow = core.CropRect(left: 0.97, top: 0, width: 0.03, height: 1);
      useImage(crop: narrow);
      // Right handle of a crop ending at the source edge.
      drag(const [Offset(300, 200), Offset(320, 200), Offset(250, 200)]);
      expect(img().crop.isValid, isTrue);
      expect(img().crop.width, lessThanOrEqualTo(0.03 + 1e-9));
      // A crop narrower than 5% at the source's left edge.
      useImage(crop: core.CropRect(left: 0, top: 0, width: 0.03, height: 0.03));
      drag(const [Offset(100, 100), Offset(130, 130), Offset(120, 110)]);
      expect(img().crop.isValid, isTrue);
      useImage(crop: narrow);
      final rev = session.revision;
      // Left handle inward, then far outward.
      drag(const [Offset(100, 200), Offset(150, 200), Offset(-500, 200)]);
      expect(img().crop.isValid, isTrue);
      expect(session.undo.undoLabel, 'Crop Image');
      expect(session.revision, rev + 1);
      // Right handle of the now wider crop past the source edge.
      final r = img().geometry.position.x + img().geometry.size.width;
      drag([Offset(r, 200), Offset(r + 500, 200)]);
      expect(img().crop.isValid, isTrue);
      expect(img().crop.left + img().crop.width, lessThanOrEqualTo(1 + 1e-9));
    });

    test('Esc during a crop drag (endCrop) leaves no edit', () {
      useImage(crop: half);
      final rev = session.revision;
      c.pointerDown(const Offset(100, 200), none);
      c.pointerMove(const Offset(150, 200), none);
      expect(c.cropPreview, isNotNull);
      c.endCrop();
      c.pointerMove(const Offset(160, 200), none);
      c.pointerUp(const Offset(160, 200), none);
      expect(session.revision, rev);
      expect(img().crop, half);
      expect(c.preview, isEmpty);
    });

    test('the hidden rotate handle does nothing in crop mode', () {
      useImage();
      final rev = session.revision;
      // The rotate handle sits above the top edge's centre.
      final f = c.handleFrame!;
      final p = [for (var y = 99.0; y > 40; y -= 1) Offset(200, y)]
          .firstWhere((p) => handleAtPoint(f.box, p, scale: 1) is RotateHandle);
      c.pointerDown(p, none);
      expect(c.gesture, isNot(isA<RotateGesture>()));
      c.pointerMove(p + const Offset(80, 0), none);
      c.pointerUp(p + const Offset(80, 0), none);
      expect(session.revision, rev);
      expect(img().geometry.rotation, 0);
      expect(c.mode, CanvasMode.crop);
    });
  });
}
