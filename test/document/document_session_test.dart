import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:freenote_core/freenote_core.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/selection.dart';

DocumentSession threeSlides() {
  final s = DocumentSession.untitled();
  s.edit('Add', (tx) {
    seedSlide(tx, Slide(id: 'x'));
    seedSlide(tx, Slide(id: 'y'));
  });
  return s;
}

final _geo = Geometry(position: (x: 0, y: 0), size: (width: 10, height: 10));

SlideObject box(ObjectId id) => SlideObject(
  id: id,
  object: ShapeObject(geometry: _geo, path: ShapePath('rectangle', const {})),
);

void deleteSlide(DocumentSession s, ObjectId id) =>
    s.edit('Delete Slide', (tx) => tx.delete(id));

void main() {
  test('untitled has one slide, is clean, nothing to undo', () {
    final s = DocumentSession.untitled();
    expect(s.presentation.slides, hasLength(1));
    expect(s.isDirty, isFalse);
    expect(s.revision, 0);
    expect(s.undo.canUndo, isFalse);
    expect(s.displayName, 'Untitled');
    expect(s.selection, SlideSelection([s.presentation.slides[0].id]));
    expect(s.focusedSlide, s.presentation.slides[0].id);
  });

  test('edit makes dirty, notifies once, undo restores', () {
    final s = DocumentSession.untitled();
    var n = 0;
    s.addListener(() => n++);
    final id = s.presentation.slides[0].id;
    s.edit('Skip Slide', (tx) => tx.set(id, Prop.isSkipped, true));
    expect(n, 1);
    expect(s.isDirty, isTrue);
    expect(s.presentation.slides[0].isSkipped, isTrue);
    expect(s.undoLast(), isTrue);
    expect(n, 2);
    expect(s.presentation.slides[0].isSkipped, isFalse);
    expect(s.undo.redoLabel, 'Skip Slide');
    expect(s.redoLast(), isTrue);
    expect(s.presentation.slides[0].isSkipped, isTrue);
    expect(s.undoLast(), isTrue);
    expect(s.undoLast(), isFalse);
  });

  test('empty edit does not bump revision or notify', () {
    final s = DocumentSession.untitled();
    var n = 0;
    s.addListener(() => n++);
    s.edit('Nothing', (tx) {});
    expect(s.revision, 0);
    expect(n, 0);
  });

  test('markSaved with an older revision stays dirty', () {
    final s = DocumentSession.untitled();
    final r = s.revision;
    final id = s.presentation.slides[0].id;
    s.edit('Skip', (tx) => tx.set(id, Prop.isSkipped, true));
    s.markSaved(path: '/x.freenote', revision: r);
    expect(s.isDirty, isTrue);
    expect(s.displayName, 'x');
    expect(s.path, '/x.freenote');
    s.markSaved(path: '/y/z.freenote', revision: s.revision);
    expect(s.isDirty, isFalse);
    expect(s.displayName, 'z');
  });

  test('selection falls back when selected slide disappears', () {
    final s = threeSlides();
    final ids = [for (final sl in s.presentation.slides) sl.id];
    s.select(SlideSelection([ids[2]]));
    deleteSlide(s, ids[2]);
    expect(s.selection, SlideSelection([ids[1]]));
    s.undoLast();
    expect(s.presentation.slides, hasLength(3));
    expect(s.selection, SlideSelection([ids[1]]));
    deleteSlide(s, ids[0]);
    deleteSlide(s, ids[1]);
    deleteSlide(s, ids[2]);
    expect(s.selection, isA<NoSelection>());
    expect(s.focusedSlide, isNull);
  });

  test('multi selection drops dead ids, keeps focus when live', () {
    final s = threeSlides();
    final ids = [for (final sl in s.presentation.slides) sl.id];
    s.select(SlideSelection([ids[0], ids[2]], focus: ids[0]));
    deleteSlide(s, ids[2]);
    expect(s.selection, SlideSelection([ids[0]]));
  });

  test('focus index used when selection empties in the middle', () {
    final s = threeSlides();
    final ids = [for (final sl in s.presentation.slides) sl.id];
    s.select(SlideSelection([ids[1]]));
    deleteSlide(s, ids[1]);
    expect(s.selection, SlideSelection([ids[2]]));
  });

  test('undoing a delete of every slide selects a slide again', () {
    final s = threeSlides();
    final ids = [for (final sl in s.presentation.slides) sl.id];
    s.select(SlideSelection(ids, focus: ids[0]));
    s.edit('Delete Slides', (tx) {
      for (final id in ids) {
        tx.delete(id);
      }
    });
    expect(s.selection, const NoSelection());
    s.undoLast();
    expect(s.presentation.slides, hasLength(3));
    expect(s.selection, SlideSelection([ids[0]]));
    expect(s.focusedSlide, ids[0]);
  });

  test('remote ops reconcile selection too', () {
    final s = threeSlides();
    final ids = [for (final sl in s.presentation.slides) sl.id];
    s.select(SlideSelection([ids[2]]));
    final other = DocumentEditor(s.editor.store, LamportClock(newActorId()));
    final t = other.transact('Del', (tx) => tx.delete(ids[2]));
    // Re-apply through the session's editor as a remote op set.
    s.editor.applyRemote(t.ops);
    expect(s.selection, SlideSelection([ids[1]]));
  });

  test('ObjectSelection on a vanished slide reconciles', () {
    final s = threeSlides();
    final ids = [for (final sl in s.presentation.slides) sl.id];
    s.select(ObjectSelection(ids[2], {'o'}));
    expect(s.focusedSlide, ids[2]);
    deleteSlide(s, ids[2]);
    expect(s.selection, SlideSelection([ids[1]]));
  });

  test('ObjectSelection on a live slide with live objects is kept', () {
    final s = threeSlides();
    final id = s.presentation.slides[0].id;
    late ObjectId o;
    s.edit('Add', (tx) => o = seedObject(tx, id, ListName.contents, box('')));
    s.select(ObjectSelection(id, {o}));
    s.edit('Skip', (tx) => tx.set(id, Prop.isSkipped, true));
    expect(s.selection, ObjectSelection(id, {o}));
  });

  test('ObjectSelection drops missing, deleted and off-slide ids', () {
    final s = threeSlides();
    final [a, b, _] = [for (final sl in s.presentation.slides) sl.id];
    late ObjectId x, y, z;
    s.edit('Add', (tx) {
      x = seedObject(tx, a, ListName.contents, box(''));
      y = seedObject(tx, a, ListName.contents, box(''));
      z = seedObject(tx, b, ListName.contents, box(''));
    });
    s.select(ObjectSelection(a, {x, y, z, 'missing'}));
    s.edit('Delete', (tx) => tx.delete(y));
    expect(s.selection, ObjectSelection(a, {x}));
    s.edit('Delete', (tx) => tx.delete(x));
    expect(s.selection, SlideSelection([a]));
    // Undo brings x back but does not reselect it.
    s.undoLast();
    expect(s.selection, SlideSelection([a]));
  });

  test('ObjectSelection pruning sees objects inside groups', () {
    final s = threeSlides();
    final a = s.presentation.slides[0].id;
    s.edit('Add', (tx) {
      seedObject(
        tx,
        a,
        ListName.contents,
        SlideObject(
          id: 'g',
          object: Group(geometry: _geo, children: [box('c1'), box('c2')]),
        ),
        freshIds: false,
      );
    });
    s.select(ObjectSelection(a, {'c1', 'c2'}));
    s.edit('Delete', (tx) => tx.delete('c2'));
    expect(s.selection, ObjectSelection(a, {'c1'}));
    s.edit('Delete', (tx) => tx.delete('g'));
    expect(s.selection, SlideSelection([a]));
  });

  test('constructor selects first slide; toDocument and media', () {
    final a = threeSlides();
    final b = DocumentSession(a.toDocument(), path: '/p/q.freenote');
    expect(b.presentation, a.presentation);
    expect(b.selection, SlideSelection([b.presentation.slides[0].id]));
    expect(b.displayName, 'q');
    expect(b.isDirty, isFalse);
    final c = DocumentSession(
      FreenoteDocument(store: a.editor.store, media: {'m.bin': Uint8List(1)}),
    );
    expect(c.media.keys, ['m.bin']);
    expect(c.toDocument().media.keys, ['m.bin']);
    expect(c.extraEntries, isEmpty);
  });

  test('dispose removes the store listener', () {
    final s = DocumentSession.untitled();
    final id = s.presentation.slides[0].id;
    s.dispose();
    // Would throw (notify after dispose / stale write) if still attached.
    s.editor.applyRemote([
      SetProp(OpStamp(1000, 'z'), id, Prop.isSkipped, true),
    ]);
  });

  test('SlideSelection equality and invariants', () {
    expect(SlideSelection(['a', 'b']).focus, 'b');
    expect(SlideSelection(['a', 'b']), SlideSelection(['a', 'b'], focus: 'b'));
    expect(
      SlideSelection(['a', 'b']) == SlideSelection(['a', 'b'], focus: 'a'),
      isFalse,
    );
    expect(() => SlideSelection([]), throwsArgumentError);
    expect(() => SlideSelection(['a'], focus: 'b'), throwsArgumentError);
  });
}
