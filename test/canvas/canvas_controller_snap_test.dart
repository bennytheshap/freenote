import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/canvas/canvas_controller.dart';
import 'package:freenote/canvas/geometry_math.dart';
import 'package:freenote/canvas/selection_frame.dart';
import 'package:freenote/canvas/snap_engine.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/object_commands.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../support/presentations.dart';

const none = Modifiers();
const cmd = Modifiers(command: true);
const shift = Modifiers(shift: true);

/// `a` (100,100 200x100), `b` (700,400 100x100), hidden `hid` (1000,100),
/// unknown `un` (1300,100), rotated `rot` (800,700 200x100 at 90 degrees)
/// and group `gr` of `c1` (100,600) and `c2` (300,600).
core.Presentation fixture() => oneSlide([
  rect('a', geo(x: 100, y: 100, w: 200, h: 100)),
  rect('b', geo(x: 700, y: 400)),
  core.SlideObject(
    id: 'hid',
    object: rect('x', geo(x: 1000, y: 100)).object,
    isVisible: false,
  ),
  unknownObject('un', geo(x: 1300, y: 100)),
  rect('rot', geo(x: 800, y: 700, w: 200, h: 100, rotation: 90)),
  groupOf('gr', [
    rect('c1', geo(x: 100, y: 600)),
    rect('c2', geo(x: 300, y: 600)),
  ]),
]);

late DocumentSession session;
late CanvasController c;
double scale = 1;

core.Geometry geoOf(String id) =>
    core.locateObject(session.presentation, id)!.object.object.geometry;

void select(Set<String> ids) => session.select(ObjectSelection('s1', ids));

Matcher geoNear(double x, double y, double w, double h) => predicate<Object?>(
  (g) =>
      g is core.Geometry &&
      (g.position.x - x).abs() < 1e-6 &&
      (g.position.y - y).abs() < 1e-6 &&
      (g.size.width - w).abs() < 1e-6 &&
      (g.size.height - h).abs() < 1e-6,
  'geometry ($x,$y ${w}x$h)',
);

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

  group('move', () {
    test('snaps to another object; commit uses the snapped geometry', () {
      select({'a'});
      final rev = session.revision;
      c.pointerDown(const Offset(150, 150), none);
      c.pointerMove(const Offset(747, 447), none); // a at 697,397
      expect(c.preview['a'], geoNear(700, 400, 200, 100));
      expect(c.guides, isNotEmpty);
      expect(
        c.guides.where((g) => g.axis == GuideAxis.vertical).single.position,
        700,
      );
      expect(session.revision, rev, reason: 'no edits during the drag');
      c.pointerUp(const Offset(747, 447), none);
      expect(c.guides, isEmpty);
      expect(c.preview, isEmpty);
      expect(session.revision, rev + 1);
      expect(session.undo.undoLabel, 'Move');
      expect(geoOf('a'), geoNear(700, 400, 200, 100));
      session.undo.undo();
      expect(geoOf('a'), geoNear(100, 100, 200, 100));
    });

    test('previews are plain when nothing is in range', () {
      select({'a'});
      c.pointerDown(const Offset(150, 150), none);
      c.pointerMove(const Offset(180, 210), none);
      expect(c.preview['a'], geoNear(130, 160, 200, 100));
      expect(c.guides, isEmpty);
      c.pointerUp(const Offset(180, 210), none);
      expect(geoOf('a'), geoNear(130, 160, 200, 100));
    });

    test('threshold is 6 screen pixels: 6 / scale points', () {
      scale = 2;
      select({'a'});
      // a ends 2.5 points (5 px) from b's left edge: snaps at 2x...
      c.pointerDown(const Offset(150, 150), none);
      c.pointerMove(const Offset(747.5, 150), none);
      expect(c.preview['a']!.position.x, 700);
      // ...but 4 points (8 px) away does not.
      c.pointerMove(const Offset(746, 150), none);
      expect(c.preview['a']!.position.x, 696);
      c.cancel();
    });

    test('command held disables snapping, re-read on every move', () {
      select({'a'});
      c.pointerDown(const Offset(150, 150), none);
      c.pointerMove(const Offset(747, 447), none);
      expect(c.preview['a'], geoNear(700, 400, 200, 100));
      c.pointerMove(const Offset(747, 447), cmd);
      expect(c.preview['a'], geoNear(697, 397, 200, 100));
      expect(c.guides, isEmpty);
      c.pointerUp(const Offset(747, 447), cmd);
      expect(geoOf('a'), geoNear(697, 397, 200, 100));
    });

    test('hidden, unknown and selected objects are not snap targets', () {
      select({'a'});
      c.pointerDown(const Offset(150, 150), none);
      // a.left 1003: the hidden box's left (1000) and centre (1100 vs 1103).
      c.pointerMove(const Offset(1053, 150), none);
      expect(c.preview['a']!.position.x, 1003);
      // Near the unknown object's left edge (1300).
      c.pointerMove(const Offset(1348, 150), none);
      expect(c.preview['a']!.position.x, 1298);
      expect(c.guides, isEmpty);
      c.cancel();
    });

    test('a multi-selection snaps as one union box', () {
      select({'a', 'b'}); // union 100..800 x 100..500
      c.pointerDown(const Offset(150, 150), none);
      c.pointerMove(const Offset(53, 150), none); // union left at 3
      expect(c.preview['a']!.position.x, 0);
      expect(c.preview['b']!.position.x, 600);
      expect(c.preview['b']!.position.y, 400);
      c.pointerUp(const Offset(53, 150), none);
      expect(geoOf('a').position.x, 0);
      expect(geoOf('b').position.x, 600);
    });

    test('alt-drag duplicates at the snapped offset', () {
      select({'a'});
      c.pointerDown(const Offset(150, 150), const Modifiers(alt: true));
      c.pointerMove(const Offset(747, 447), const Modifiers(alt: true));
      c.pointerUp(const Offset(747, 447), const Modifiers(alt: true));
      expect(geoOf('a'), geoNear(100, 100, 200, 100));
      final slide = session.presentation.slides.single;
      expect(
        slide.contents.any(
          (o) =>
              o.id != 'a' &&
              o.id != 'b' &&
              (o.object.geometry.position.x - 700).abs() < 1e-6 &&
              (o.object.geometry.position.y - 400).abs() < 1e-6 &&
              o.object.geometry.size.width == 200,
        ),
        isTrue,
      );
    });

    test('guides are cleared on pointer up, cancel, stale and dispose', () {
      select({'a'});
      void snapped() {
        c.pointerDown(const Offset(150, 150), none);
        c.pointerMove(const Offset(747, 447), none);
        expect(c.guides, isNotEmpty);
      }

      snapped();
      c.cancel();
      expect(c.guides, isEmpty);
      expect(c.measurementLabel, isNull);
      expect(c.pointerSlidePoint, isNull);
      snapped();
      session.nudge(const Offset(1, 0)); // the document changed underneath
      c.pointerMove(const Offset(760, 447), none);
      expect(c.guides, isEmpty);
      expect(c.gesture, isA<IdleGesture>());
      final other = CanvasController(session: session, scale: () => 1)
        ..pointerDown(const Offset(250, 150), none)
        ..pointerMove(const Offset(850, 450), none);
      expect(other.guides, isNotEmpty);
      other.dispose();
      expect(other.guides, isEmpty);
    });

    test('non-finite pointer positions never throw or snap', () {
      select({'a'});
      c.pointerDown(const Offset(150, 150), none);
      c.pointerMove(const Offset(double.nan, 150), none);
      c.pointerUp(const Offset(double.nan, 150), none);
      expect(geoOf('a'), geoNear(100, 100, 200, 100));
    });
  });

  group('resize', () {
    test('snaps the dragged edges; unmoved edges stay', () {
      select({'a'});
      c.pointerDown(const Offset(300, 200), none); // bottomRight
      c.pointerMove(const Offset(697, 397), none);
      expect(c.preview['a'], geoNear(100, 100, 600, 300));
      expect(c.gestureFrame, geoNear(100, 100, 600, 300));
      expect(c.guides, hasLength(2));
      c.pointerUp(const Offset(697, 397), none);
      expect(c.guides, isEmpty);
      expect(session.undo.undoLabel, 'Resize');
      expect(geoOf('a'), geoNear(100, 100, 600, 300));
    });

    test('an edge handle snaps one axis and the left edge to the slide', () {
      select({'a'});
      c.pointerDown(const Offset(300, 150), none); // right
      c.pointerMove(const Offset(697, 190), none);
      expect(c.preview['a'], geoNear(100, 100, 600, 100));
      expect(c.guides, hasLength(1));
      c.cancel();
      c.pointerDown(const Offset(100, 150), none); // left
      c.pointerMove(const Offset(3, 150), none);
      expect(c.preview['a'], geoNear(0, 100, 300, 100));
      c.cancel();
    });

    test('command, shift and alt skip snapping', () {
      select({'a'});
      for (final m in const [cmd, shift, Modifiers(alt: true)]) {
        c.pointerDown(const Offset(300, 150), none);
        c.pointerMove(const Offset(697, 150), m);
        expect(c.guides, isEmpty, reason: '$m');
        final w = c.preview['a']!.size.width;
        expect(w == 597 || m.shift || m.alt, isTrue, reason: '$m');
        expect(w, isNot(600), reason: '$m');
        c.cancel();
      }
    });

    test('a rotated frame is not snapped', () {
      select({'rot'});
      final box = geoOf('rot');
      final h = handleSpecsFor(
        box,
        1,
      ).firstWhere((s) => s.handle == const ResizeHandle(Handle.right));
      final end = h.center + const Offset(0, -347); // top lands at ~3
      c.pointerDown(h.center, none);
      c.pointerMove(end, none);
      final expected = resizeByHandle(box, Handle.right, end - h.center);
      expect(c.guides, isEmpty);
      expect(c.preview['rot']!.size.width, closeTo(expected.size.width, 1e-9));
      expect(c.preview['rot']!.position.y, closeTo(expected.position.y, 1e-9));
      c.cancel();
    });

    test('the dragged selection is not its own snap target', () {
      select({'a'});
      c.pointerDown(const Offset(300, 150), none);
      // Right edge to a's own centre (200): would be a self snap.
      c.pointerMove(const Offset(203, 150), none);
      expect(c.preview['a']!.size.width, 103);
      c.cancel();
    });
  });

  group('measurements', () {
    test('move shows the union top-left, rounded', () {
      select({'a'});
      expect(c.measurementLabel, isNull);
      c.pointerDown(const Offset(150, 150), none);
      expect(c.measurementLabel, isNull, reason: 'still a click');
      c.pointerMove(const Offset(180.4, 210), none);
      expect(c.measurementLabel, 'X: 130  Y: 160');
      expect(c.pointerSlidePoint, const Offset(180.4, 210));
      c.pointerMove(const Offset(747, 447), none);
      expect(c.measurementLabel, 'X: 700  Y: 400', reason: 'snapped');
      c.cancel();
      expect(c.measurementLabel, isNull);
    });

    test('resize shows W and H', () {
      select({'a'});
      c.pointerDown(const Offset(300, 200), none);
      expect(c.measurementLabel, isNull);
      c.pointerMove(const Offset(697, 397), none);
      expect(c.measurementLabel, 'W: 600  H: 300');
      expect(c.pointerSlidePoint, const Offset(697, 397));
      c.cancel();
    });

    test('rotate shows the rotation in (-180, 180]', () {
      select({'a'});
      final handle = handleSpecsFor(
        geoOf('a'),
        1,
      ).firstWhere((s) => s.handle is RotateHandle);
      c.pointerDown(handle.center, none);
      c.pointerMove(const Offset(400, 150), none); // right of the centre
      expect(c.measurementLabel, '-90°');
      c.pointerMove(const Offset(200, 400), none); // below the centre
      expect(c.measurementLabel, '180°');
      c.pointerMove(const Offset(100, 150), none); // left
      expect(c.measurementLabel, '90°');
      c.cancel();
    });

    test('marquee shows no measurement', () {
      c.pointerDown(const Offset(1500, 900), none);
      c.pointerMove(const Offset(1600, 950), none);
      expect(c.marquee, isNotNull);
      expect(c.measurementLabel, isNull);
      expect(c.pointerSlidePoint, isNull);
      c.cancel();
    });
  });
}
