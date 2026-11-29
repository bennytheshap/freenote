import 'dart:convert';
import 'dart:typed_data';

import 'package:freenote_core/freenote_core.dart';
import 'package:test/test.dart';

import '../fixtures/full_presentation.dart';

final _png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0, 255, 1, 2]);

/// A JSON-only deep copy, as a file read back with `jsonDecode` gives.
Map<String, Object?> _copy(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

List<Map<String, Object?>> _slides(Map<String, Object?> p) => [
  for (final s in p['slides']! as List) s as Map<String, Object?>,
];

Map<String, Object?> _slide(Map<String, Object?> p, String id) =>
    _slides(p).firstWhere((s) => s['id'] == id);

/// The projection of [store] equals [expected], and so do its snapshot
/// round-trip and a fresh store seeded from it.
void _check(DocStore store, Map<String, Object?> expected, String step) {
  final want = Presentation.fromJson(_copy(expected));
  final projected = projectPresentation(store);
  expect(projected.toJson(), want.toJson(), reason: step);
  expect(projected, want, reason: step);

  final snapshot = _copy(presentationToSnapshot(projected));
  final reread = presentationFromSnapshot(snapshot);
  expect(reread, want, reason: '$step: snapshot round-trip');
  expect(_copy(presentationToSnapshot(reread)), snapshot, reason: step);

  final reseeded = DocumentEditor(DocStore(), LamportClock('S'));
  reseeded.transact('Import', (tx) => seedPresentation(tx, reread));
  expect(
    projectPresentation(reseeded.store),
    want,
    reason: '$step: seed round-trip',
  );
}

void main() {
  test('seed, edit, undo, redo, save, reopen, edit, undo', () {
    // Seed the full fixture; the import itself is not undoable.
    final store = DocStore();
    final editor = DocumentEditor(store, LamportClock('A'));
    editor.transact('Import', (tx) => seedPresentation(tx, fullPresentation()));
    final undo = UndoManager(editor);
    editor.attachUndo(undo);

    final seeded = _copy(fullPresentation().toJson());
    _check(store, seeded, 'seed');

    // Skip a slide.
    editor.transact('Skip', (tx) => tx.set('slide-3', Prop.isSkipped, true));
    final skipped = _copy(seeded);
    _slide(skipped, 'slide-3')['is_skipped'] = true;
    _check(store, skipped, 'skip');

    // Delete an object.
    editor.transact('Delete', (tx) => tx.delete('slide-1-shape'));
    final deleted = _copy(skipped);
    (_slide(deleted, 'slide-1')['contents']! as List).removeWhere(
      (o) => (o as Map)['id'] == 'slide-1-shape',
    );
    _check(store, deleted, 'delete');

    // Move the last slide to the front.
    editor.transact(
      'Move',
      (tx) => tx.move(
        'slide-3',
        parent: kPresentationId,
        list: ListName.slides,
        index: 0,
      ),
    );
    final moved = _copy(deleted);
    final slides = moved['slides']! as List;
    slides.insert(0, slides.removeLast());
    _check(store, moved, 'move');

    // Create a textbox on slide 2.
    final text = Text([
      Paragraph(ParagraphProperties(), [TextRun('New', CharacterProperties())]),
    ]);
    editor.transact(
      'Create',
      (tx) => tx.create(
        NodeType.textbox,
        id: 'new-box',
        parent: 'slide-2',
        list: ListName.contents,
        props: {
          Prop.position: {'x': 10, 'y': 20},
          Prop.size: {'width': 300, 'height': 40},
          Prop.text: text.toJson(),
        },
      ),
    );
    final created = _copy(moved);
    (_slide(created, 'slide-2')['contents']! as List).add(
      SlideObject(
        id: 'new-box',
        object: Textbox(
          geometry: Geometry(
            position: (x: 10, y: 20),
            size: (width: 300, height: 40),
          ),
          text: text,
        ),
      ).toJson(),
    );
    _check(store, created, 'create');

    // Undo, undo, redo.
    expect(undo.undo()!.label, 'Undo Create');
    _check(store, moved, 'undo create');
    expect(undo.undo()!.label, 'Undo Move');
    _check(store, deleted, 'undo move');
    expect(undo.redo()!.label, 'Redo Move');
    _check(store, moved, 'redo move');

    // Save, and reopen under a new actor.
    final doc = FreenoteDocument(store: store, media: {'image-1.png': _png});
    final reopened = decodeFreenote(encodeFreenote(doc), importActor: 'I');
    expect(reopened.media, {'image-1.png': _png});
    expect(
      [for (final op in reopened.store.log) op.toJson()],
      [for (final op in store.log) op.toJson()],
    );
    _check(reopened.store, moved, 'reopen');

    final editorC = DocumentEditor(reopened.store, LamportClock('C'));
    final undoC = UndoManager(editorC);
    editorC.attachUndo(undoC);
    expect(undoC.canUndo, isFalse);

    // Edit, then undo, under the new actor.
    editorC.transact('Rename', (tx) => tx.set('layout-blank', Prop.name, 'B'));
    final renamed = _copy(moved);
    ((renamed['layouts']! as List)[1] as Map)['name'] = 'B';
    _check(reopened.store, renamed, 'edit after reopen');
    expect(undoC.undo()!.label, 'Undo Rename');
    _check(reopened.store, moved, 'undo after reopen');

    // The reopened document, saved and opened again, equals the in-memory
    // one.
    final again = decodeFreenote(
      encodeFreenote(
        FreenoteDocument(store: reopened.store, media: reopened.media),
      ),
      importActor: 'J',
    );
    expect(
      projectPresentation(again.store),
      projectPresentation(reopened.store),
    );
    expect(
      [for (final op in again.store.log) op.toJson()],
      [for (final op in reopened.store.log) op.toJson()],
    );
    expect(again.media, reopened.media);
    _check(again.store, moved, 'reopen again');
  });
}
