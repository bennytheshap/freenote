import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/canvas/canvas_controller.dart';
import 'package:freenote/canvas/geometry_math.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../support/presentations.dart';

const none = Modifiers();
const shift = Modifiers(shift: true);
const command = Modifiers(command: true);
const alt = Modifiers(alt: true);

/// Back to front: `a` (100,100 200x200), `b` (200,200 200x200, over `a`),
/// locked `lk` (1000,100 100x100), group `gr` of `c1` (500,600 100x100) and
/// `c2` (700,600 100x100), hidden `hid` over `b` (250,250 50x50), unknown
/// `un` (1200,100 100x100), locked group `lg` of `lc` (1400,600 100x100),
/// rotated `rot` (1500,100 300x100 at 90 degrees: rotated bounds
/// 1600..1700 x 0..300).
core.Presentation fixture() => oneSlide([
  rect('a', geo(x: 100, y: 100, w: 200, h: 200)),
  rect('b', geo(x: 200, y: 200, w: 200, h: 200)),
  rect('lk', geo(x: 1000, y: 100), locked: true),
  groupOf('gr', [
    rect('c1', geo(x: 500, y: 600)),
    rect('c2', geo(x: 700, y: 600)),
  ]),
  core.SlideObject(
    id: 'hid',
    isVisible: false,
    object: rect('x', geo(x: 250, y: 250, w: 50, h: 50)).object,
  ),
  unknownObject('un', geo(x: 1200, y: 100)),
  groupOf('lg', [rect('lc', geo(x: 1400, y: 600))], locked: true),
  rect('rot', geo(x: 1500, y: 100, w: 300, h: 100, rotation: 90)),
]);

late DocumentSession session;
late CanvasController c;
double scale = 1;

core.Geometry geoOf(String id) =>
    core.locateObject(session.presentation, id)!.object.object.geometry;

Offset posOf(String id) {
  final g = geoOf(id);
  return Offset(g.position.x, g.position.y);
}

Selection objs(Set<String> ids) => ObjectSelection('s1', ids);
final slideSel = SlideSelection(['s1']);

void click(Offset p, [Modifiers m = none, int count = 1]) {
  c.pointerDown(p, m, clickCount: count);
  c.pointerUp(p, m);
}

void drag(Offset from, Offset to, [Modifiers m = none]) {
  c.pointerDown(from, m);
  c.pointerMove(Offset.lerp(from, to, 0.5)!, m);
  c.pointerMove(to, m);
  c.pointerUp(to, m);
}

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

  group('click selection', () {
    test('click selects topmost object; hidden object is skipped', () {
      click(const Offset(260, 260)); // a, b and the hidden one overlap.
      expect(session.selection, objs({'b'}));
      click(const Offset(150, 150));
      expect(session.selection, objs({'a'}));
    });

    test('unknown object is not selectable', () {
      click(const Offset(1250, 150));
      expect(session.selection, slideSel);
    });

    test(
      'click on group selects the group; double click selects the child',
      () {
        click(const Offset(550, 650));
        expect(session.selection, objs({'gr'}));
        // The gap between the children is not a hit.
        click(const Offset(650, 650));
        expect(session.selection, slideSel);
        click(const Offset(550, 650));
        c.pointerDown(const Offset(550, 650), none, clickCount: 2);
        c.pointerUp(const Offset(550, 650), none);
        expect(session.selection, objs({'c1'}));
      },
    );

    test('while inside a group a click selects a sibling; outside exits', () {
      session.select(objs({'c1'}));
      click(const Offset(750, 650));
      expect(session.selection, objs({'c2'}));
      click(const Offset(150, 150));
      expect(session.selection, objs({'a'}));
    });

    test('click on empty space selects the slide', () {
      session.select(objs({'a', 'b'}));
      click(const Offset(1800, 1000));
      expect(session.selection, slideSel);
    });

    test('shift or command click toggles membership', () {
      click(const Offset(150, 150));
      click(const Offset(350, 350), shift);
      expect(session.selection, objs({'a', 'b'}));
      click(const Offset(150, 150), command);
      expect(session.selection, objs({'b'}));
      // Removing the last one never leaves an empty object selection.
      click(const Offset(350, 350), shift);
      expect(session.selection, slideSel);
    });

    test('press on an already selected object collapses on pointer up', () {
      session.select(objs({'a', 'b'}));
      c.pointerDown(const Offset(150, 150), none);
      expect(session.selection, objs({'a', 'b'}));
      c.pointerUp(const Offset(150, 150), none);
      expect(session.selection, objs({'a'}));
    });

    test('press on an unselected object selects it at once', () {
      c.pointerDown(const Offset(150, 150), none);
      expect(session.selection, objs({'a'}));
      c.cancel();
    });

    test('locked object is selectable but does not move', () {
      final rev = session.revision;
      click(const Offset(1050, 150));
      expect(session.selection, objs({'lk'}));
      c.pointerDown(const Offset(1050, 150), none);
      c.pointerMove(const Offset(1150, 250), none);
      expect(c.dragging, isFalse);
      expect(c.preview, isEmpty);
      expect(c.marquee, isNull);
      c.pointerUp(const Offset(1150, 250), none);
      expect(posOf('lk'), const Offset(1000, 100));
      expect(session.revision, rev);
    });

    test('child of a locked group selects the group and does not move', () {
      final rev = session.revision;
      drag(const Offset(1450, 650), const Offset(1550, 750));
      expect(session.selection, objs({'lg'}));
      expect(posOf('lc'), const Offset(1400, 600));
      expect(session.revision, rev);
    });
  });

  group('drag', () {
    test('drag below 3 screen pixels is a click, above is a move', () {
      for (final s in [0.5, 2.0]) {
        scale = s;
        c.pointerDown(const Offset(150, 150), none);
        c.pointerMove(Offset(150 + 2.9 / s, 150), none);
        expect(c.dragging, isFalse, reason: 'scale $s');
        c.pointerMove(Offset(150 + 3.1 / s, 150), none);
        expect(c.dragging, isTrue, reason: 'scale $s');
        c.cancel();
      }
    });

    test('drag moves the selection and previews without editing until '
        'pointer up', () {
      session.select(objs({'a', 'lk'}));
      final rev = session.revision;
      c.pointerDown(const Offset(150, 150), none);
      c.pointerMove(const Offset(160, 170), none);
      c.pointerMove(const Offset(200, 250), none);
      expect(c.dragging, isTrue);
      expect(session.revision, rev);
      expect(c.preview.keys, {'a'}); // Locked lk stays.
      expect(c.preview['a']!.position, (x: 150.0, y: 200.0));
      expect(posOf('a'), const Offset(100, 100));
      c.pointerUp(const Offset(200, 250), none);
      expect(c.preview, isEmpty);
      expect(c.dragging, isFalse);
      expect(posOf('a'), const Offset(150, 200));
      expect(posOf('lk'), const Offset(1000, 100));
      expect(session.selection, objs({'a', 'lk'}));
    });

    test('pointer up commits one undo step labelled Move', () {
      final rev = session.revision;
      drag(const Offset(150, 150), const Offset(170, 180));
      expect(session.revision, rev + 1);
      expect(session.undo.undoLabel, 'Move');
      session.undoLast();
      expect(posOf('a'), const Offset(100, 100));
    });

    test('zero net move makes no edit', () {
      final rev = session.revision;
      c.pointerDown(const Offset(150, 150), none);
      c.pointerMove(const Offset(180, 150), none);
      c.pointerMove(const Offset(150, 150), none);
      c.pointerUp(const Offset(150, 150), none);
      expect(session.revision, rev);
    });

    test('group drag previews the group and its descendants', () {
      c.pointerDown(const Offset(550, 650), none);
      c.pointerMove(const Offset(560, 660), none);
      expect(c.preview.keys.toSet(), {'gr', 'c1', 'c2'});
      expect(c.preview['c2']!.position, (x: 710.0, y: 610.0));
      c.pointerUp(const Offset(560, 660), none);
      expect(posOf('c1'), const Offset(510, 610));
      expect(posOf('gr'), const Offset(510, 610));
    });

    test('a selected group wins over its selected child', () {
      session.select(objs({'gr', 'c1'}));
      drag(const Offset(550, 650), const Offset(560, 650));
      expect(posOf('c1'), const Offset(510, 600));
      expect(posOf('c2'), const Offset(710, 600));
    });

    test('alt-drag duplicates and moves the copies in one undo step', () {
      final rev = session.revision;
      c.pointerDown(const Offset(150, 150), alt);
      c.pointerMove(const Offset(200, 150), alt);
      expect(c.preview['a']!.position, (x: 150.0, y: 100.0));
      expect(session.revision, rev);
      c.pointerUp(const Offset(200, 150), alt);
      expect(session.revision, rev + 1);
      expect(session.undo.undoLabel, 'Duplicate');
      expect(posOf('a'), const Offset(100, 100));
      final sel = session.selection as ObjectSelection;
      expect(sel.objects, hasLength(1));
      final copy = sel.objects.single;
      expect(copy, isNot('a'));
      expect(posOf(copy), const Offset(150, 100));
      session.undoLast();
      expect(core.locateObject(session.presentation, copy), isNull);
    });

    test('alt press without moving duplicates nothing', () {
      final rev = session.revision;
      click(const Offset(150, 150), alt);
      expect(session.revision, rev);
    });
  });

  group('marquee', () {
    test('marquee selects intersecting rotated bounds; shift adds', () {
      final rev = session.revision;
      // Touches rot's rotated bounds (1600..1700) but not its unrotated box
      // (1500..1800 x 100..200 would also hit), so use a strip only the
      // rotated bounds reach: y 250..280.
      c.pointerDown(const Offset(1550, 250), none);
      c.pointerMove(const Offset(1650, 280), none);
      expect(c.marquee, Rect.fromLTRB(1550, 250, 1650, 280));
      expect(c.dragging, isTrue);
      expect(session.revision, rev);
      c.pointerUp(const Offset(1650, 280), none);
      expect(c.marquee, isNull);
      expect(session.selection, objs({'rot'}));
      // Shift adds; locked objects are included; unknown and hidden are not.
      drag(const Offset(950, 50), const Offset(1290, 160), shift);
      expect(session.selection, objs({'rot', 'lk'}));
      expect(session.revision, rev);
    });

    test('marquee over nothing selects the slide', () {
      session.select(objs({'a'}));
      drag(const Offset(1800, 900), const Offset(1900, 1000));
      expect(session.selection, slideSel);
    });

    test('marquee selects the group, not its children', () {
      drag(const Offset(480, 580), const Offset(560, 660));
      expect(session.selection, objs({'gr'}));
    });
  });

  group('cancel', () {
    test('esc cancels a drag', () {
      final rev = session.revision;
      final dirty = session.isDirty;
      c.pointerDown(const Offset(150, 150), none);
      c.pointerMove(const Offset(250, 250), none);
      expect(c.preview, isNotEmpty);
      var notified = 0;
      c.addListener(() => notified++);
      c.cancel();
      expect(notified, greaterThan(0));
      expect(c.preview, isEmpty);
      expect(c.dragging, isFalse);
      c.pointerUp(const Offset(250, 250), none);
      expect(session.revision, rev);
      expect(session.isDirty, dirty);
      expect(posOf('a'), const Offset(100, 100));
      // The press's own selection change stays.
      expect(session.selection, objs({'a'}));
    });

    test('cancel ends a marquee without selecting', () {
      session.select(objs({'a'}));
      c.pointerDown(const Offset(1800, 900), shift);
      c.pointerMove(const Offset(1900, 1000), shift);
      c.cancel();
      expect(c.marquee, isNull);
      c.pointerUp(const Offset(1900, 1000), shift);
      expect(session.selection, objs({'a'}));
    });

    test('cancel and dispose are safe in any state, repeatedly', () {
      c.cancel();
      c.cancel();
      c.pointerDown(const Offset(150, 150), none);
      c.cancel();
      c.pointerDown(const Offset(150, 150), none);
      c.pointerMove(const Offset(250, 250), none);
      c.dispose();
      c.dispose();
      c.cancel();
      c.pointerMove(const Offset(300, 300), none);
      c.pointerUp(const Offset(300, 300), none);
      expect(posOf('a'), const Offset(100, 100));
    });

    test('a document change during a drag cancels it', () {
      c.pointerDown(const Offset(150, 150), none);
      c.pointerMove(const Offset(250, 250), none);
      session.edit('Other', (tx) => tx.set('b', core.Prop.locked, true));
      final rev = session.revision;
      c.pointerMove(const Offset(260, 260), none);
      expect(c.preview, isEmpty);
      c.pointerUp(const Offset(260, 260), none);
      expect(session.revision, rev);
      expect(posOf('a'), const Offset(100, 100));
    });
  });

  group('zero-size objects', () {
    /// A zero-height line `ln` (100,800 300x0) beside `a`.
    void useLine() {
      c.dispose();
      session.dispose();
      session = sessionWith(
        oneSlide([
          rect('a', geo(x: 100, y: 100, w: 200, h: 200)),
          rect('ln', geo(x: 100, y: 800, w: 300, h: 0)),
        ]),
      );
      c = CanvasController(session: session, scale: () => scale);
    }

    test('dragging a zero-height line commits a Move with the height '
        'clamped', () {
      useLine();
      session.select(objs({'ln'}));
      final rev = session.revision;
      c.pointerDown(const Offset(200, 800), none);
      c.pointerMove(const Offset(220, 830), none);
      expect(c.preview['ln']!.position, (x: 120.0, y: 830.0));
      c.pointerUp(const Offset(220, 830), none);
      expect(session.revision, rev + 1);
      expect(session.undo.undoLabel, 'Move');
      expect(geoOf('ln').position, (x: 120.0, y: 830.0));
      expect(geoOf('ln').size, (width: 300.0, height: kMinObjectSize));
      expect(c.gesture, isA<IdleGesture>());
    });

    test('a marquee selection with a zero-height line moves both', () {
      useLine();
      drag(const Offset(50, 50), const Offset(450, 850));
      expect(session.selection, objs({'a', 'ln'}));
      drag(const Offset(150, 150), const Offset(160, 150));
      expect(posOf('a'), const Offset(110, 100));
      expect(posOf('ln'), const Offset(110, 800));
      expect(geoOf('ln').size.height, kMinObjectSize);
      expect(session.undo.undoLabel, 'Move');
    });
  });

  test('repairedSize clamps sizes <= 0 and rejects non-finite', () {
    expect(repairedSize(geo(x: 1, y: 2, w: 0, h: -3))!.size, (
      width: kMinObjectSize,
      height: kMinObjectSize,
    ));
    expect(repairedSize(geo(w: 50, h: 2))!.size, (width: 50.0, height: 2.0));
    expect(repairedSize(geo(x: double.nan)), isNull);
    expect(repairedSize(geo(w: double.infinity)), isNull);
  });

  test('canDragAt reports selectable unlocked objects', () {
    expect(c.canDragAt(const Offset(150, 150)), isTrue);
    expect(c.canDragAt(const Offset(1050, 150)), isFalse); // Locked.
    expect(c.canDragAt(const Offset(1250, 150)), isFalse); // Unknown.
    expect(c.canDragAt(const Offset(1800, 1000)), isFalse); // Empty.
    expect(c.canDragAt(const Offset(550, 650)), isTrue); // Group child.
  });
}
