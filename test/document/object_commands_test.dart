import 'package:flutter/painting.dart' show Axis;
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/canvas/geometry_math.dart';
import 'package:freenote/canvas/shape_geometry.dart';
import 'package:freenote/canvas/text_style.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/image_import.dart';
import 'package:freenote/document/object_commands.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../support/presentations.dart';

core.SlideObject? obj(DocumentSession s, core.ObjectId id) =>
    core.locateObject(s.presentation, id)?.object;

core.Geometry geoOf(DocumentSession s, core.ObjectId id) =>
    obj(s, id)!.object.geometry;

List<core.SlideObject> contents(DocumentSession s) =>
    s.presentation.slides.single.contents;

List<core.ObjectId> order(DocumentSession s, [core.ObjectId? group]) => [
  for (final o
      in group == null
          ? contents(s)
          : (obj(s, group)!.object as core.Group).children)
    o.id,
];

void sel(DocumentSession s, Iterable<core.ObjectId> ids) =>
    s.select(ObjectSelection('s1', ids.toSet()));

/// Four 100x100 rectangles `a`..`d` side by side.
DocumentSession abcd() => sessionWith(
  oneSlide([
    rect('a', geo(x: 0)),
    rect('b', geo(x: 200)),
    rect('c', geo(x: 400)),
    rect('d', geo(x: 600)),
  ]),
);

/// Outer group `og` of an inner group `ig` (`i1`, `i2`) and a shape `o1`.
DocumentSession nested() => sessionWith(
  oneSlide([
    rect('before', geo(x: 0, y: 0, w: 10, h: 10)),
    groupOf('og', [
      groupOf('ig', [
        rect('i1', geo(x: 100, y: 100)),
        rect('i2', geo(x: 300, y: 100)),
      ]),
      rect('o1', geo(x: 100, y: 300, w: 300, h: 100)),
    ]),
  ]),
);

/// Asserts [s] made exactly one undo step labelled [label] from [before]:
/// one undo restores [before].
void expectOneStep(DocumentSession s, core.Presentation before, String label) {
  expect(s.undo.undoLabel, label);
  s.undoLast();
  expect(s.presentation, before);
}

void main() {
  group('insert', () {
    test('insertTextbox centres on the focused slide, selects it, is one '
        'undo step', () {
      final s = sessionWith(samplePresentation());
      final before = s.presentation;
      final id = s.insertTextbox();
      final o = contents(s).last;
      expect(o.id, id);
      final tb = o.object as core.Textbox;
      final h = measureTextHeight(core.Text.fromPlainText('Text'), 600);
      expect(tb.geometry, geo(x: 660, y: (1080 - h) / 2, w: 600, h: h));
      expect(tb.text.plainText, 'Text');
      expect(tb.autoGrow, isTrue);
      expect(tb.fill, isNull);
      expect(tb.stroke, isNull);
      expect(o.sourceKind, core.SourceKind.user);
      expect(s.selection, ObjectSelection('s1', {id}));
      expectOneStep(s, before, 'Insert Text');
      // Undo prunes the selection of the object it removed.
      expect(s.selection, SlideSelection(['s1']));
    });

    test('insert without a focused slide throws StateError', () {
      final s = sessionWith(samplePresentation());
      s.select(const NoSelection());
      expect(() => s.insertTextbox(), throwsStateError);
      expect(() => s.insertShape('star'), throwsStateError);
    });

    test('insertShape line gets stroke and no fill; others get fill and no '
        'stroke', () {
      final s = sessionWith(samplePresentation());
      final before = s.presentation;
      final star = s.insertShape('star');
      final so = obj(s, star)!.object as core.ShapeObject;
      expect(so.geometry, geo(x: 810, y: 390, w: 300, h: 300));
      expect(so.fill, core.ColorFill(core.Color(0.18, 0.49, 0.96, 1)));
      expect(so.stroke, core.Stroke.empty());
      expect(so.path, core.ShapePath('star', kShapeDefaults['star']!));
      expect(s.selection, ObjectSelection('s1', {star}));
      expect(contents(s).last.id, star);
      final line = s.insertShape('line');
      final lo = obj(s, line)!.object as core.ShapeObject;
      expect(
        lo.geometry,
        geo(x: 760, y: 540 - kMinObjectSize / 2, w: 400, h: kMinObjectSize),
      );
      expect(lo.fill, isNull);
      expect(lo.stroke, core.Stroke(color: core.Color(0, 0, 0, 1), width: 4));
      expect(lo.path, core.ShapePath('line', kShapeDefaults['line']!));
      s.undoLast();
      expectOneStep(s, before, 'Insert Shape');
      final rev = s.revision;
      expect(() => s.insertShape('nope'), throwsArgumentError);
      expect(s.revision, rev);
    });

    test('insertImage fits within 70% of the slide keeping aspect ratio', () {
      final s = sessionWith(samplePresentation());
      final before = s.presentation;
      final big = s.insertImage(
        'm.png',
        const ImageInfo(width: 4000, height: 1000),
      );
      final io = obj(s, big)!.object as core.ImageObject;
      // 70% box is 1344x756; width limits: scale 0.336.
      expect(io.geometry.size.width, closeTo(1344, 1e-9));
      expect(io.geometry.size.height, closeTo(336, 1e-9));
      expect(io.geometry.position.x, closeTo(288, 1e-9));
      expect(io.geometry.position.y, closeTo(372, 1e-9));
      expect(io.resource, core.Resource.indirect('m.png'));
      expect(s.selection, ObjectSelection('s1', {big}));
      expectOneStep(s, before, 'Insert Image');
      // Small images are never scaled up.
      final small = s.insertImage(
        'm.png',
        const ImageInfo(width: 100, height: 50),
      );
      expect(geoOf(s, small), geo(x: 910, y: 515, w: 100, h: 50));
    });
  });

  group('setGeometry', () {
    test('rejects NaN with ArgumentError and writes nothing', () {
      final s = sessionWith(samplePresentation());
      final before = s.presentation;
      final rev = s.revision;
      expect(
        () => s.setGeometry({'sh': geo(x: 5), 'tb': geo(x: double.nan)}),
        throwsArgumentError,
      );
      expect(() => s.setGeometry({'sh': geo(w: 0)}), throwsArgumentError);
      expect(
        () => s.setGeometry({'sh': geo(rotation: double.infinity)}),
        throwsArgumentError,
      );
      expect(s.revision, rev);
      expect(s.presentation, before);
    });

    test('clamps sizes, preserves position/size unknowns, writes flips', () {
      final s = sessionWith(
        oneSlide([
          slideObject(
            'x',
            core.ShapeObject(
              geometry: core.Geometry(
                position: (x: 0, y: 0),
                size: (width: 10, height: 10),
                positionUnknown: const {'z': 1},
                sizeUnknown: const {'depth': 2},
              ),
              path: core.ShapePath('rectangle', const {}),
            ),
          ),
        ]),
      );
      s.setGeometry({'x': geo(x: 5, y: 6, w: 1, h: 50, flipH: true)});
      final g = geoOf(s, 'x');
      expect(g.position, (x: 5.0, y: 6.0));
      expect(g.size, (width: kMinObjectSize, height: 50.0));
      expect(g.positionUnknown, {'z': 1});
      expect(g.sizeUnknown, {'depth': 2});
      expect(g.flipHorizontal, isTrue);
      expect(s.editor.store.valueOf('x', core.Prop.flip), {
        'horizontal': true,
        'vertical': false,
      });
      expect(s.undo.undoLabel, 'Move');
      s.setGeometry({'x': geo(x: 5, y: 6, w: 4, h: 50)}, label: 'Flip');
      expect(geoOf(s, 'x').flipHorizontal, isFalse);
      expect(s.editor.store.valueOf('x', core.Prop.flip), isNull);
      expect(s.undo.undoLabel, 'Flip');
      // The same geometry again is not an edit.
      final rev = s.revision;
      s.setGeometry({'x': geo(x: 5, y: 6, w: 4, h: 50)});
      expect(s.revision, rev);
      expect(s.undo.undoLabel, 'Flip');
    });

    test('locked object ignores setGeometry', () {
      final s = sessionWith(
        oneSlide([rect('a', geo(), locked: true), rect('b', geo(x: 200))]),
      );
      final rev = s.revision;
      s.setGeometry({'a': geo(x: 50)});
      expect(s.revision, rev);
      expect(geoOf(s, 'a'), geo());
      s.setGeometry({'a': geo(x: 50), 'b': geo(x: 250)});
      expect(geoOf(s, 'a'), geo());
      expect(geoOf(s, 'b'), geo(x: 250));
    });

    test('locked group ignores move', () {
      final s = sessionWith(
        oneSlide([
          groupOf('gr', [
            rect('g1', geo()),
            rect('g2', geo(x: 200)),
          ], locked: true),
        ]),
      );
      final before = s.presentation;
      final rev = s.revision;
      s.setGeometry({'gr': geo(x: 50, w: 300)});
      s.setGeometry({'g1': geo(x: 50)});
      expect(s.revision, rev);
      expect(s.presentation, before);
    });

    test('moving a group moves every descendant, including nested groups', () {
      final s = nested();
      final before = s.presentation;
      // og spans 100,100 .. 400,400. Translate by (+100, +50).
      s.setGeometry({'og': geo(x: 200, y: 150, w: 300, h: 300)});
      expect(geoOf(s, 'og'), geo(x: 200, y: 150, w: 300, h: 300));
      expect(geoOf(s, 'i1'), geo(x: 200, y: 150));
      expect(geoOf(s, 'i2'), geo(x: 400, y: 150));
      expect(geoOf(s, 'o1'), geo(x: 200, y: 350, w: 300, h: 100));
      expect(geoOf(s, 'ig'), geo(x: 200, y: 150, w: 300, h: 100));
      expect(geoOf(s, 'before'), geo(w: 10, h: 10));
      expectOneStep(s, before, 'Move');
      // Scale og to double width about its left edge.
      s.setGeometry({'og': geo(x: 100, y: 100, w: 600, h: 300)});
      expect(geoOf(s, 'i1'), geo(x: 100, y: 100, w: 200));
      expect(geoOf(s, 'i2'), geo(x: 500, y: 100, w: 200));
      expect(geoOf(s, 'ig'), geo(x: 100, y: 100, w: 600, h: 100));
    });

    test('moving a child recomputes every ancestor bounding box', () {
      final s = nested();
      s.setGeometry({'i2': geo(x: 600, y: 0)});
      expect(geoOf(s, 'ig'), geo(x: 100, y: 0, w: 600, h: 200));
      expect(geoOf(s, 'og'), geo(x: 100, y: 0, w: 600, h: 400));
      expect(s.undo.undoLabel, 'Move');
    });

    test('a group and its descendant both given: the group wins', () {
      final s = nested();
      s.setGeometry({
        'og': geo(x: 200, y: 100, w: 300, h: 300),
        'i1': geo(x: 999, y: 999),
      });
      expect(geoOf(s, 'i1'), geo(x: 200, y: 100));
    });
  });

  group('unknown objects', () {
    test('unknown object untouched by setGeometry, align, nudge, setProps '
        'and duplicate', () {
      final s = sessionWith(
        oneSlide([
          unknownObject('u', geo(x: 10, y: 10, w: 50, h: 50)),
          rect('a', geo(x: 300)),
        ]),
      );
      final before = s.presentation;
      final rev = s.revision;
      s.setGeometry({'u': geo(x: 99)});
      sel(s, ['u']);
      s.nudge(const Offset(5, 5));
      s.alignSelected(ObjectAlign.right);
      s.setProps('Opacity', {'u'}, (_) => {core.Prop.opacity: 0.5});
      expect(s.duplicateObjects(), isEmpty);
      s.setLocked(true);
      expect(s.groupSelected(), isNull);
      expect(s.revision, rev);
      expect(s.presentation, before);
      // ...but it can be reordered and deleted.
      s.bringToFront();
      expect(order(s), ['a', 'u']);
      s.deleteObjects();
      expect(order(s), ['a']);
    });
  });

  group('delete', () {
    test('deleting every child of a group deletes the group; undo '
        'restores', () {
      final s = sessionWith(samplePresentation());
      final before = s.presentation;
      sel(s, ['g1', 'g2']);
      s.deleteObjects();
      expect(order(s), ['tb', 'sh', 'im', 'rot', 'hid']);
      expect(s.selection, SlideSelection(['s1']));
      expectOneStep(s, before, 'Delete Objects');
    });

    test('deleting one child recomputes the group; locked are kept', () {
      final s = sessionWith(samplePresentation());
      s.edit('Lock', (tx) => tx.set('sh', core.Prop.locked, true));
      final before = s.presentation;
      sel(s, ['g1', 'sh']);
      s.deleteObjects();
      expect(obj(s, 'sh'), isNotNull);
      expect(obj(s, 'g1'), isNull);
      expect(geoOf(s, 'gr'), geo(x: 700, y: 500));
      expectOneStep(s, before, 'Delete');
      // Only locked: no edit.
      sel(s, ['sh']);
      final rev = s.revision;
      s.deleteObjects();
      expect(s.revision, rev);
    });

    test('undo of delete restores objects and prunes nothing valid', () {
      final s = sessionWith(samplePresentation());
      sel(s, ['tb', 'sh']);
      // Someone else's edit (here a raw edit) deletes `sh`.
      s.edit('Delete', (tx) => tx.delete('sh'));
      expect(s.selection, ObjectSelection('s1', {'tb'}));
      s.undoLast();
      expect(obj(s, 'sh'), isNotNull);
      expect(s.selection, ObjectSelection('s1', {'tb'}));
    });
  });

  group('duplicate', () {
    test('duplicate places copies above originals in the same relative '
        'order, offset by 20', () {
      final s = sessionWith(samplePresentation());
      final before = s.presentation;
      sel(s, ['tb', 'im']);
      final copies = s.duplicateObjects();
      expect(copies, hasLength(2));
      expect(order(s), [
        'tb',
        copies[0],
        'sh',
        'im',
        copies[1],
        'gr',
        'rot',
        'hid',
      ]);
      expect(geoOf(s, copies[0]), geo(x: 120, y: 120, w: 400, h: 100));
      expect(geoOf(s, copies[1]), geo(x: 120, y: 420, w: 300, h: 200));
      final tb = obj(s, 'tb')!.object as core.Textbox;
      final tbc = obj(s, copies[0])!.object as core.Textbox;
      expect(tbc.text, tb.text);
      expect(s.selection, ObjectSelection('s1', copies.toSet()));
      expectOneStep(s, before, 'Duplicate');
    });

    test('duplicating a group copies and shifts its descendants', () {
      final s = sessionWith(samplePresentation());
      sel(s, ['gr', 'g1']);
      final copies = s.duplicateObjects(offset: const Offset(10, -5));
      expect(copies, hasLength(1));
      expect(order(s)[4], copies.single);
      final kids = order(s, copies.single);
      expect(kids, hasLength(2));
      expect(kids.any(['g1', 'g2'].contains), isFalse);
      expect(geoOf(s, kids[0]), geo(x: 510, y: 495));
      expect(geoOf(s, kids[1]), geo(x: 710, y: 495));
      expect(geoOf(s, copies.single), geo(x: 510, y: 495, w: 300, h: 100));
    });
  });

  group('duplicate inside groups', () {
    void expectFitted(DocumentSession s, core.ObjectId g) {
      final kids = (obj(s, g)!.object as core.Group).children;
      expect(
        geoOf(s, g),
        boundingGeometry([for (final c in kids) c.object.geometry]),
      );
    }

    test('duplicating a child inside a group refits the group', () {
      final s = sessionWith(samplePresentation());
      final before = s.presentation;
      sel(s, ['g2']);
      final copy = s.duplicateObjects().single;
      expect(order(s, 'gr'), ['g1', 'g2', copy]);
      expect(geoOf(s, copy), geo(x: 720, y: 520));
      expect(geoOf(s, 'gr'), geo(x: 500, y: 500, w: 320, h: 120));
      expectFitted(s, 'gr');
      expectOneStep(s, before, 'Duplicate');
    });

    test('duplicating a nested child refits every enclosing group', () {
      final s = nested();
      sel(s, ['i2']);
      s.duplicateObjects();
      expect(geoOf(s, 'ig'), geo(x: 100, y: 100, w: 320, h: 120));
      expect(geoOf(s, 'og'), geo(x: 100, y: 100, w: 320, h: 300));
      expectFitted(s, 'ig');
      expectFitted(s, 'og');
    });

    test('a child of a locked group is not duplicated; the locked group '
        'itself is', () {
      final s = sessionWith(
        oneSlide([
          groupOf('gr', [
            rect('g1', geo()),
            rect('g2', geo(x: 200)),
          ], locked: true),
        ]),
      );
      final rev = s.revision;
      sel(s, ['g1']);
      expect(s.duplicateObjects(), isEmpty);
      expect(s.revision, rev);
      expect(order(s, 'gr'), ['g1', 'g2']);
      sel(s, ['gr']);
      final copy = s.duplicateObjects().single;
      expect(order(s), ['gr', copy]);
      expect(obj(s, copy)!.object.locked, isTrue);
      expect(geoOf(s, copy), geo(x: 20, y: 20, w: 300));
    });
  });

  group('z-order', () {
    test('reorder: bring to front keeps relative order of a multi '
        'selection; forward moves one step', () {
      final s = abcd();
      final before = s.presentation;
      sel(s, ['b', 'c']);
      s.bringForward();
      expect(order(s), ['a', 'd', 'b', 'c']);
      expectOneStep(s, before, 'Bring Forward');
      sel(s, ['a', 'c']);
      s.bringForward();
      expect(order(s), ['b', 'a', 'd', 'c']);
      s.undoLast();
      s.bringToFront();
      expect(order(s), ['b', 'd', 'a', 'c']);
      expectOneStep(s, before, 'Bring to Front');
      sel(s, ['b', 'c']);
      s.sendBackward();
      expect(order(s), ['b', 'c', 'a', 'd']);
      expectOneStep(s, before, 'Send Backward');
      sel(s, ['b', 'd']);
      s.sendToBack();
      expect(order(s), ['b', 'd', 'a', 'c']);
      expectOneStep(s, before, 'Send to Back');
    });

    test('a move that changes nothing makes no edit', () {
      final s = abcd();
      final rev = s.revision;
      sel(s, ['c', 'd']);
      s.bringForward();
      s.bringToFront();
      sel(s, ['a', 'b']);
      s.sendBackward();
      s.sendToBack();
      expect(s.revision, rev);
      expect(order(s), ['a', 'b', 'c', 'd']);
    });

    test('locked objects are not reordered; groups reorder within their '
        'children', () {
      final s = sessionWith(
        oneSlide([
          rect('a', geo(), locked: true),
          rect('b', geo()),
          groupOf('gr', [rect('g1', geo()), rect('g2', geo(x: 200))]),
        ]),
      );
      sel(s, ['a', 'b']);
      s.bringToFront();
      expect(order(s), ['a', 'gr', 'b']);
      sel(s, ['g1']);
      s.bringToFront();
      expect(order(s), ['a', 'gr', 'b']);
      expect(order(s, 'gr'), ['g2', 'g1']);
    });
  });

  group('align and distribute', () {
    // r is rotated 90: centre (600,150), rotated bounds 550,50 100x200.
    DocumentSession three() => sessionWith(
      oneSlide([
        rect('a', geo()),
        rect('b', geo(x: 300, y: 200, h: 50)),
        rect('r', geo(x: 500, y: 100, w: 200, h: 100, rotation: 90)),
      ]),
    );

    test('align left uses selection bounds; single object aligns to slide', () {
      final s = three();
      final before = s.presentation;
      sel(s, ['a', 'b', 'r']);
      s.alignSelected(ObjectAlign.left);
      expect(geoOf(s, 'a'), geo());
      expect(geoOf(s, 'b'), geo(y: 200, h: 50));
      expect(rotatedBounds(geoOf(s, 'r')).left, closeTo(0, 1e-9));
      expect(geoOf(s, 'r').position.x, closeTo(-50, 1e-9));
      expect(geoOf(s, 'r').rotation, 90);
      expectOneStep(s, before, 'Align Objects');
      s.alignSelected(ObjectAlign.top);
      expect(geoOf(s, 'b').position.y, 0);
      expect(geoOf(s, 'r').position.y, closeTo(50, 1e-9));
      s.undoLast();
      s.alignSelected(ObjectAlign.right);
      expect(geoOf(s, 'a').position.x, closeTo(550, 1e-9));
      expect(geoOf(s, 'b').position.x, closeTo(550, 1e-9));
      expect(geoOf(s, 'r').position.x, closeTo(500, 1e-9));
      s.undoLast();
      sel(s, ['a']);
      s.alignSelected(ObjectAlign.right);
      expect(geoOf(s, 'a'), geo(x: 1820));
      s.alignSelected(ObjectAlign.centerV);
      expect(geoOf(s, 'a'), geo(x: 1820, y: 490));
      s.alignSelected(ObjectAlign.centerH);
      expect(geoOf(s, 'a'), geo(x: 910, y: 490));
      s.alignSelected(ObjectAlign.bottom);
      expect(geoOf(s, 'a'), geo(x: 910, y: 980));
      // Already aligned: no edit.
      final rev = s.revision;
      s.alignSelected(ObjectAlign.bottom);
      expect(s.revision, rev);
    });

    test('distribute makes equal gaps between rotated bounds', () {
      // r rotated 90 at x 200: rotated bounds 250..350.
      final s = sessionWith(
        oneSlide([
          rect('a', geo()),
          rect('r', geo(x: 200, w: 200, h: 100, rotation: 90)),
          rect('c', geo(x: 900)),
        ]),
      );
      final before = s.presentation;
      sel(s, ['a', 'c']);
      final rev = s.revision;
      s.distributeSelected(Axis.horizontal);
      expect(s.revision, rev);
      sel(s, ['c', 'r', 'a']);
      s.distributeSelected(Axis.horizontal);
      expect(geoOf(s, 'a'), geo());
      expect(geoOf(s, 'c'), geo(x: 900));
      expect(rotatedBounds(geoOf(s, 'r')).left, closeTo(450, 1e-9));
      expect(geoOf(s, 'r').position.x, closeTo(400, 1e-9));
      expectOneStep(s, before, 'Distribute Objects');
    });

    test('vertical distribute', () {
      final s = sessionWith(
        oneSlide([
          rect('a', geo()),
          rect('b', geo(y: 110, h: 50)),
          rect('c', geo(y: 500)),
        ]),
      );
      sel(s, ['a', 'b', 'c']);
      s.distributeSelected(Axis.vertical);
      // span 0..600, heights 250, gap 175.
      expect(geoOf(s, 'b'), geo(y: 275, h: 50));
    });

    test('alignSelected repairs zero-size objects instead of throwing', () {
      final s = sessionWith(
        oneSlide([
          rect('b', geo(x: 0, y: 0, w: 100, h: 100)),
          rect('hLine', geo(x: 100, y: 100, w: 300, h: 0)),
          rect('vLine', geo(x: 250, y: 50, w: 0, h: 200)),
        ]),
      );
      sel(s, ['b', 'hLine']);
      s.alignSelected(ObjectAlign.top);
      expect(geoOf(s, 'hLine').position, (x: 100.0, y: 0.0));
      expect(geoOf(s, 'hLine').size, (width: 300.0, height: kMinObjectSize));

      sel(s, ['vLine']);
      s.alignSelected(ObjectAlign.centerH);
      expect(geoOf(s, 'vLine').position.x, closeTo(960.0, 1e-9));
      expect(geoOf(s, 'vLine').size, (width: kMinObjectSize, height: 200.0));
    });

    test('distributeSelected repairs zero-size objects instead of throwing', () {
      final s = sessionWith(
        oneSlide([
          rect('a', geo(x: 0, y: 0, w: 100, h: 100)),
          rect('hLine', geo(x: 0, y: 120, w: 200, h: 0)),
          rect('c', geo(x: 0, y: 500, w: 100, h: 100)),
        ]),
      );
      sel(s, ['a', 'hLine', 'c']);
      s.distributeSelected(Axis.vertical);
      // span 0..600, heights 100 + 0 + 100 = 200, gap 200 -> hLine top at 300.
      expect(geoOf(s, 'hLine').position, (x: 0.0, y: 300.0));
      expect(geoOf(s, 'hLine').size, (width: 200.0, height: kMinObjectSize));

      final s2 = sessionWith(
        oneSlide([
          rect('a', geo(x: 0, y: 0, w: 100, h: 100)),
          rect('vLine', geo(x: 120, y: 0, w: 0, h: 100)),
          rect('c', geo(x: 500, y: 0, w: 100, h: 100)),
        ]),
      );
      sel(s2, ['a', 'vLine', 'c']);
      s2.distributeSelected(Axis.horizontal);
      expect(geoOf(s2, 'vLine').position, (x: 300.0, y: 0.0));
      expect(geoOf(s2, 'vLine').size, (width: kMinObjectSize, height: 100.0));
    });
  });

  group('group and ungroup', () {
    test('group requires same parent; group geometry is the bounding box', () {
      final s = sessionWith(samplePresentation());
      final before = s.presentation;
      final rev = s.revision;
      sel(s, ['tb', 'g1']);
      expect(s.canGroup, isFalse);
      expect(s.groupSelected(), isNull);
      sel(s, ['tb']);
      expect(s.groupSelected(), isNull);
      expect(s.revision, rev);
      sel(s, ['tb', 'sh']);
      expect(s.canGroup, isTrue);
      final g = s.groupSelected()!;
      expect(order(s), [g, 'im', 'gr', 'rot', 'hid']);
      expect(order(s, g), ['tb', 'sh']);
      expect(geoOf(s, g), geo(x: 100, y: 100, w: 700, h: 200));
      expect(geoOf(s, 'tb'), geo(x: 100, y: 100, w: 400, h: 100));
      expect(s.selection, ObjectSelection('s1', {g}));
      expectOneStep(s, before, 'Group');
    });

    test('group sits at the topmost member and keeps member z-order', () {
      final s = abcd();
      sel(s, ['c', 'a']);
      final g = s.groupSelected()!;
      expect(order(s), ['b', g, 'd']);
      expect(order(s, g), ['a', 'c']);
    });

    test('group refuses locked members', () {
      final s = sessionWith(
        oneSlide([rect('a', geo(), locked: true), rect('b', geo())]),
      );
      sel(s, ['a', 'b']);
      expect(s.canGroup, isFalse);
      expect(s.groupSelected(), isNull);
    });

    test('ungroup restores order and geometry', () {
      final s = sessionWith(samplePresentation());
      final original = contents(s);
      sel(s, ['tb', 'sh']);
      final g = s.groupSelected()!;
      final grouped = s.presentation;
      expect(s.canUngroup, isTrue);
      s.ungroupSelected();
      expect(contents(s), original);
      expect(s.selection, ObjectSelection('s1', {'tb', 'sh'}));
      expect(obj(s, g), isNull);
      expectOneStep(s, grouped, 'Ungroup');
    });

    test('ungroup places children where the group sat', () {
      final s = sessionWith(samplePresentation());
      sel(s, ['gr']);
      s.ungroupSelected();
      expect(order(s), ['tb', 'sh', 'im', 'g1', 'g2', 'rot', 'hid']);
      expect(geoOf(s, 'g2'), geo(x: 700, y: 500));
    });

    test('nested group and ungroup of the outer group keeps inner group', () {
      final s = sessionWith(samplePresentation());
      sel(s, ['sh', 'gr']);
      final outer = s.groupSelected()!;
      expect(order(s), ['tb', 'im', outer, 'rot', 'hid']);
      sel(s, [outer]);
      s.ungroupSelected();
      expect(order(s), ['tb', 'im', 'sh', 'gr', 'rot', 'hid']);
      expect(order(s, 'gr'), ['g1', 'g2']);
      expect(obj(s, 'gr'), samplePresentation().slides.single.contents[3]);
    });

    test('ungrouping a nested group refits the outer group', () {
      // ig's stored box is larger than its children's bounding box.
      final s = sessionWith(
        oneSlide([
          slideObject(
            'og',
            core.Group(
              geometry: geo(w: 1000, h: 1000),
              children: [
                slideObject(
                  'ig',
                  core.Group(
                    geometry: geo(w: 1000, h: 1000),
                    children: [
                      rect('i1', geo(x: 100, y: 100)),
                      rect('i2', geo(x: 300, y: 100)),
                    ],
                  ),
                ),
                rect('o1', geo(x: 100, y: 300, w: 300, h: 100)),
              ],
            ),
          ),
        ]),
      );
      sel(s, ['ig']);
      s.ungroupSelected();
      expect(order(s, 'og'), ['i1', 'i2', 'o1']);
      expect(geoOf(s, 'og'), geo(x: 100, y: 100, w: 300, h: 300));
      expect(s.undo.undoLabel, 'Ungroup');
    });

    test('locked group is not ungrouped', () {
      final s = sessionWith(
        oneSlide([
          groupOf('gr', [
            rect('g1', geo()),
            rect('g2', geo(x: 200)),
          ], locked: true),
        ]),
      );
      sel(s, ['gr']);
      expect(s.canUngroup, isFalse);
      final rev = s.revision;
      s.ungroupSelected();
      expect(s.revision, rev);
    });
  });

  group('setLocked, nudge, setProps', () {
    test('setLocked locks and unlocks; nudge skips locked and NaN', () {
      final s = abcd();
      final before = s.presentation;
      sel(s, ['a', 'b']);
      s.setLocked(true);
      expect((obj(s, 'a')!.object).locked, isTrue);
      expect(s.canReorder, isFalse);
      expectOneStep(s, before, 'Lock');
      s.setLocked(true);
      final locked = s.presentation;
      s.nudge(const Offset(1, 1));
      expect(s.presentation, locked);
      s.setLocked(false);
      expect(s.undo.undoLabel, 'Unlock');
      expect((obj(s, 'a')!.object).locked, isFalse);
      final rev = s.revision;
      s.nudge(const Offset(double.nan, 1));
      s.nudge(Offset.zero);
      expect(s.revision, rev);
      final unlocked = s.presentation;
      s.nudge(const Offset(1, -2));
      expect(geoOf(s, 'a'), geo(x: 1, y: -2));
      expect(geoOf(s, 'b'), geo(x: 201, y: -2));
      expectOneStep(s, unlocked, 'Nudge');
    });

    test('nudge repairs a zero-height line instead of throwing', () {
      final s = sessionWith(
        oneSlide([rect('ln', geo(x: 10, y: 10, w: 300, h: 0))]),
      );
      sel(s, ['ln']);
      s.nudge(const Offset(1, 2));
      expect(geoOf(s, 'ln').position, (x: 11.0, y: 12.0));
      expect(geoOf(s, 'ln').size, (width: 300.0, height: kMinObjectSize));
      expect(s.undo.undoLabel, 'Nudge');
    });

    test('nudging a group moves its children', () {
      final s = sessionWith(samplePresentation());
      sel(s, ['gr']);
      s.nudge(const Offset(0, 10));
      expect(geoOf(s, 'gr'), geo(x: 500, y: 510, w: 300, h: 100));
      expect(geoOf(s, 'g1'), geo(x: 500, y: 510));
    });

    test('setProps skips locked objects and empty maps; rejects non-finite '
        'values', () {
      final s = sessionWith(samplePresentation());
      s.edit('Lock', (tx) => tx.set('tb', core.Prop.locked, true));
      s.edit('Lock', (tx) => tx.set('gr', core.Prop.locked, true));
      final before = s.presentation;
      final seen = <core.ObjectId>[];
      s.setProps('Opacity', {'tb', 'sh', 'im', 'g1', 'missing'}, (o) {
        seen.add(o.id);
        return o.id == 'im' ? const {} : {core.Prop.opacity: 0.5};
      });
      expect(seen, unorderedEquals(['sh', 'im']));
      expect(obj(s, 'sh')!.object.opacity, 0.5);
      expect(obj(s, 'im')!.object.opacity, 1);
      expect(obj(s, 'tb')!.object.opacity, 1);
      expectOneStep(s, before, 'Opacity');
      final rev = s.revision;
      expect(
        () => s.setProps(
          'Bad',
          {'sh', 'im'},
          (o) => o.id == 'sh'
              ? {core.Prop.opacity: 0.5}
              : {
                  core.Prop.fill: {
                    'x': [1, double.nan],
                  },
                },
        ),
        throwsArgumentError,
      );
      s.setProps('Nothing', {'im'}, (_) => const {});
      s.setProps('Same', {'sh'}, (_) => {core.Prop.opacity: 1.0});
      expect(s.revision, rev);
    });
  });

  group('getters', () {
    test('selection-derived getters', () {
      final s = sessionWith(samplePresentation());
      expect(s.hasObjectSelection, isFalse);
      expect(s.canAlign, isFalse);
      sel(s, ['missing']);
      expect(s.hasObjectSelection, isFalse);
      sel(s, ['tb']);
      expect(s.hasObjectSelection, isTrue);
      expect(s.canAlign, isTrue);
      expect(s.canDistribute, isFalse);
      expect(s.canGroup, isFalse);
      expect(s.canUngroup, isFalse);
      expect(s.canReorder, isTrue);
      sel(s, ['tb', 'sh', 'im']);
      expect(s.canDistribute, isTrue);
      expect(s.canGroup, isTrue);
      sel(s, ['gr', 'tb']);
      expect(s.canUngroup, isTrue);
    });
  });

  test('remote delete prunes selection', () {
    final s = sessionWith(samplePresentation());
    sel(s, ['tb', 'g1']);
    final other = core.DocumentEditor(
      s.editor.store,
      core.LamportClock(core.newActorId()),
    );
    // Another actor's transaction on the shared store reaches the session
    // as a non-local change, as remote ops do.
    final t = other.transact('Del', (tx) => tx.delete('gr'));
    s.editor.applyRemote(t.ops);
    expect(s.selection, ObjectSelection('s1', {'tb'}));
    s.edit('Del', (tx) => tx.delete('tb'));
    expect(s.selection, SlideSelection(['s1']));
  });

  group('setPropsAndGeometry', () {
    test('writes props and geometry and refits groups in one edit', () {
      final s = sessionWith(
        oneSlide([
          groupOf('g', [
            rect('a', geo(x: 0, y: 0, w: 100, h: 100)),
            rect('b', geo(x: 200, y: 0, w: 100, h: 100)),
          ]),
        ]),
      );
      final before = s.presentation;
      s.setPropsAndGeometry('Edit Text', 'a', {
        core.Prop.text: plainText('x').toJson(),
      }, geometry: geo(x: 0, y: 0, w: 100, h: 300));
      expect(s.undo.undoLabel, 'Edit Text');
      expect(geoOf(s, 'a').size, (width: 100.0, height: 300.0));
      expect(geoOf(s, 'g').size, (width: 300.0, height: 300.0));
      s.undoLast();
      expect(s.presentation.slides, before.slides);
    });

    test('skips locked objects and rejects non-finite values', () {
      final s = sessionWith(
        oneSlide([rect('a', geo(), locked: true), rect('b', geo())]),
      );
      final rev = s.revision;
      s.setPropsAndGeometry('X', 'a', {core.Prop.opacity: 0.5});
      expect(s.revision, rev);
      expect(
        () => s.setPropsAndGeometry('X', 'b', {core.Prop.opacity: double.nan}),
        throwsArgumentError,
      );
      expect(
        () => s.setPropsAndGeometry(
          'X',
          'b',
          {},
          geometry: geo(w: double.infinity),
        ),
        throwsArgumentError,
      );
      expect(s.revision, rev);
    });
  });

  group('setTextProps', () {
    core.Text sized(double size, [String text = 'Grow me']) => core.Text([
      core.Paragraph(core.ParagraphProperties(), [
        core.TextRun(text, core.CharacterProperties(fontSize: size)),
      ]),
    ]);

    double grown(core.Text text, double width) =>
        measureTextHeight(text, width).clamp(kMinObjectSize, double.infinity);

    test('refits auto-grow textbox and enclosing groups in one undo step; '
        'keeps autoGrow == false and shape geometry unchanged', () {
      final s = sessionWith(
        oneSlide([
          groupOf('og', [
            groupOf('ig', [
              slideObject(
                'tbAuto',
                core.Textbox(
                  geometry: geo(x: 100, y: 100, w: 400, h: 120),
                  text: sized(18),
                ),
              ),
              rect('igSibling', geo(x: 520, y: 100, w: 100, h: 120)),
            ]),
            slideObject(
              'tbFixed',
              core.Textbox(
                geometry: geo(x: 100, y: 300, w: 400, h: 120),
                text: sized(18),
                autoGrow: false,
              ),
            ),
            slideObject(
              'shText',
              core.ShapeObject(
                geometry: geo(x: 600, y: 300, w: 200, h: 120),
                path: core.ShapePath('rectangle', const {}),
                text: sized(18),
              ),
            ),
          ]),
        ]),
      );
      final before = s.presentation;
      final rev = s.revision;
      final big = sized(96);

      s.setTextProps('Font Size', {
        'tbAuto',
        'tbFixed',
        'shText',
      }, (_) => {core.Prop.text: big.toJson()});

      expect(s.revision, rev + 1);
      final expectedH = grown(big, 400);
      expect(expectedH, greaterThan(120));
      expect(geoOf(s, 'tbAuto').position, (x: 100.0, y: 100.0));
      expect(geoOf(s, 'tbAuto').size, (width: 400.0, height: expectedH));
      expect(geoOf(s, 'ig').size.height, closeTo(expectedH, 1e-6));
      expect(geoOf(s, 'og').size.height, closeTo(320.0, 1e-6));
      expect(geoOf(s, 'tbFixed'), geo(x: 100, y: 300, w: 400, h: 120));
      expect(geoOf(s, 'shText'), geo(x: 600, y: 300, w: 200, h: 120));

      expectOneStep(s, before, 'Font Size');
    });

    test('skips locked object and locked-group child', () {
      final s = sessionWith(
        oneSlide([
          slideObject(
            'lockedTb',
            core.Textbox(
              geometry: geo(x: 0, y: 0, w: 400, h: 100),
              locked: true,
              text: sized(18),
            ),
          ),
          groupOf('lockedGrp', [
            slideObject(
              'childTb',
              core.Textbox(
                geometry: geo(x: 100, y: 100, w: 400, h: 100),
                text: sized(18),
              ),
            ),
          ], locked: true),
        ]),
      );
      final before = s.presentation;
      final rev = s.revision;
      s.setTextProps('Font Size', {
        'lockedTb',
        'childTb',
      }, (_) => {core.Prop.text: sized(72).toJson()});
      expect(s.revision, rev);
      expect(s.presentation, before);
    });

    test('rejects non-finite fontSize and lineSpacing without writing', () {
      final s = sessionWith(
        oneSlide([
          slideObject(
            'tb',
            core.Textbox(
              geometry: geo(x: 0, y: 0, w: 400, h: 100),
              text: sized(18),
            ),
          ),
        ]),
      );
      final before = s.presentation;
      final rev = s.revision;

      final badFont = core.Text([
        core.Paragraph(core.ParagraphProperties(), [
          core.TextRun('X', core.CharacterProperties(fontSize: double.nan)),
        ]),
      ]);
      final badSpacing = core.Text([
        core.Paragraph(core.ParagraphProperties(lineSpacing: double.infinity), [
          core.TextRun('X', core.CharacterProperties()),
        ]),
      ]);

      expect(
        () => s.setTextProps('Font Size', {
          'tb',
        }, (_) => {core.Prop.text: badFont.toJson()}),
        throwsArgumentError,
      );
      expect(
        () => s.setTextProps('Line Spacing', {
          'tb',
        }, (_) => {core.Prop.text: badSpacing.toJson()}),
        throwsArgumentError,
      );
      expect(s.revision, rev);
      expect(s.presentation, before);
    });
  });
}
