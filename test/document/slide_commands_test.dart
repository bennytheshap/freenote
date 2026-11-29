import 'package:flutter_test/flutter_test.dart';
import 'package:freenote_core/freenote_core.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/document/slide_commands.dart';

List<ObjectId> ids(DocumentSession s) => [
  for (final x in s.presentation.slides) x.id,
];

/// Deck of [n] slides; returns their ids in order.
(DocumentSession, List<ObjectId>) deck(int n) {
  final s = DocumentSession.untitled();
  s.edit('Add', (tx) {
    for (var i = 1; i < n; i++) {
      seedSlide(tx, Slide(id: ''));
    }
  });
  return (s, ids(s));
}

void main() {
  moveNoOpTests();
  test('newSlide inserts after focus with its layout and selects it', () {
    final (s, l) = deck(2);
    s.edit('L', (tx) => tx.set(l[0], Prop.layout, 'lay'));
    s.select(SlideSelection([l[0]]));
    final id = s.newSlide();
    expect(ids(s), [l[0], id, l[1]]);
    expect(s.presentation.slides[1].layout, 'lay');
    expect(s.selection, SlideSelection([id]));
    expect(s.undo.undoLabel, 'New Slide');
    s.undoLast();
    expect(ids(s), l);
  });

  test('newSlide appends when nothing is selected', () {
    final (s, l) = deck(2);
    s.select(const NoSelection());
    final id = s.newSlide();
    expect(ids(s), [...l, id]);
  });

  test('duplicate of two slides inserts copies after the last, in order', () {
    final (s, l) = deck(3);
    s.select(SlideSelection([l[0], l[2]]));
    final copies = s.duplicateSlides();
    final now = ids(s);
    expect(now, hasLength(5));
    expect(now.sublist(0, 3), l);
    expect(now.sublist(3), copies);
    expect(copies.any(l.contains), isFalse);
    expect(s.selection, SlideSelection(copies));
    expect(s.undo.undoLabel, 'Duplicate Slides');
    s.undoLast();
    expect(ids(s), l);
  });

  test('toggleSkip mixed selection skips all; then unskips all', () {
    final (s, l) = deck(2);
    s.edit('S', (tx) => tx.set(l[0], Prop.isSkipped, true));
    s.select(SlideSelection(l));
    s.toggleSkip();
    expect(s.presentation.slides.every((x) => x.isSkipped), isTrue);
    expect(s.undo.undoLabel, 'Skip Slide');
    s.toggleSkip();
    expect(s.presentation.slides.any((x) => x.isSkipped), isFalse);
    expect(s.undo.undoLabel, "Don't Skip Slide");
  });

  test('moveSlides uses ReorderableList index convention', () {
    final (s, l) = deck(4);
    final [a, b, c, d] = l;
    s.moveSlides([a], 3);
    expect(ids(s), [b, c, a, d]);
    s.moveSlides([d], 0);
    expect(ids(s), [d, b, c, a]);
    s.moveSlides([c, b], 4);
    expect(ids(s), [d, a, b, c]);
    expect(s.undo.undoLabel, 'Move Slides');
    s.undoLast();
    expect(ids(s), [d, b, c, a]);
  });

  test('moveSlides with non-adjacent slides keeps their order', () {
    final (s, l) = deck(5);
    final [a, b, c, d, e] = l;
    s.moveSlides([a, c], 5);
    expect(ids(s), [b, d, e, a, c]);
    s.moveSlides([a, c], 1);
    expect(ids(s), [b, a, c, d, e]);
  });

  test('moveSlides to its own position is stable', () {
    final (s, l) = deck(3);
    s.moveSlides([l[1]], 1);
    s.moveSlides([l[1]], 2);
    expect(ids(s), l);
  });

  test('setNotes is a no-op when text unchanged and null when empty', () {
    final (s, l) = deck(1);
    final r = s.revision;
    s.setNotes(l[0], '');
    expect(s.revision, r);
    s.setNotes(l[0], 'hi\nthere');
    expect(s.presentation.slides[0].presenterNotes!.plainText, 'hi\nthere');
    expect(s.undo.undoLabel, 'Change Presenter Notes');
    final r2 = s.revision;
    s.setNotes(l[0], 'hi\nthere');
    expect(s.revision, r2);
    s.setNotes(l[0], '');
    expect(s.presentation.slides[0].presenterNotes, isNull);
  });

  test('deleting every slide leaves an empty, valid deck', () {
    final (s, l) = deck(3);
    s.select(SlideSelection(l));
    expect(s.canDeleteSlides, isTrue);
    s.deleteSlides();
    expect(s.presentation.slides, isEmpty);
    expect(s.selection, const NoSelection());
    expect(s.canDeleteSlides, isFalse);
    final doc = decodeFreenote(
      encodeFreenote(s.toDocument()),
      importActor: newActorId(),
    );
    expect(projectPresentation(doc.store).slides, isEmpty);
    s.undoLast();
    expect(ids(s), l);
  });

  test('labels pluralise', () {
    final (s, l) = deck(3);
    s.select(SlideSelection([l[0]]));
    s.deleteSlides();
    expect(s.undo.undoLabel, 'Delete Slide');
    s.select(SlideSelection([l[1], l[2]]));
    s.deleteSlides();
    expect(s.undo.undoLabel, 'Delete Slides');
  });
}

void moveNoOpTests() {
  test('moveSlides that leaves the order unchanged records nothing', () {
    final (s, l) = deck(3);
    final rev = s.revision;
    s.moveSlides([l[1]], 1);
    s.moveSlides([l[1]], 2);
    s.moveSlides([l[0], l[1]], 0);
    expect(ids(s), l);
    expect(s.revision, rev);
  });
}
