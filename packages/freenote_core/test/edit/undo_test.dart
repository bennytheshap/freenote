import 'package:freenote_core/freenote_core.dart';
import 'package:test/test.dart';

(DocumentEditor, UndoManager) setup({String actor = 'A', int limit = 500}) {
  final editor = DocumentEditor(DocStore(), LamportClock(actor));
  final undo = UndoManager(editor, limit: limit);
  editor.attachUndo(undo);
  return (editor, undo);
}

void main() {
  test('undo then redo restores values', () {
    final (editor, undo) = setup();
    late ObjectId n;
    editor.transact('Add Shape', (tx) {
      n = tx.create('shape', props: {'opacity': 1.0});
    });
    editor.transact('Change Opacity', (tx) => tx.set(n, 'opacity', 0.3));
    expect(editor.store.valueOf(n, 'opacity'), 0.3);
    expect(undo.canUndo, isTrue);
    expect(undo.canRedo, isFalse);
    expect(undo.undoLabel, 'Change Opacity');

    final u = undo.undo()!;
    expect(u.label, 'Undo Change Opacity');
    expect(editor.store.valueOf(n, 'opacity'), 1.0);
    expect(undo.canRedo, isTrue);
    expect(undo.redoLabel, 'Change Opacity');
    expect(undo.undoLabel, 'Add Shape');

    final r = undo.redo()!;
    expect(r.label, 'Redo Change Opacity');
    expect(editor.store.valueOf(n, 'opacity'), 0.3);
    expect(undo.undoLabel, 'Change Opacity');
    expect(undo.canRedo, isFalse);
    expect(undo.redo(), isNull);

    // Undo/redo transactions are not themselves recorded as new edits.
    undo.undo();
    undo.undo();
    expect(undo.canUndo, isFalse);
    expect(undo.undo(), isNull);
  });

  test('undo skips property changed by another actor', () {
    final (editor, undo) = setup(actor: 'A');
    late ObjectId n;
    editor.transact('Add', (tx) => n = tx.create('shape', props: {'x': 0}));
    editor.transact('Move X', (tx) => tx.set(n, 'x', 10));
    final mine = editor.store.stampOf(n, 'x')!;
    editor.applyRemote([SetProp(OpStamp(mine.counter + 1, 'B'), n, 'x', 20)]);

    final u = undo.undo()!;
    expect(u.ops, isEmpty);
    expect(editor.store.valueOf(n, 'x'), 20);
  });

  test('undo delete restores subtree', () {
    final (editor, undo) = setup();
    late ObjectId slide, group, c1, c2;
    editor.transact('Setup', (tx) {
      slide = tx.create('slide');
      group = tx.create('group', parent: slide, list: 'children');
      c1 = tx.create('shape', parent: group, list: 'children');
      c2 = tx.create('shape', parent: group, list: 'children');
    });
    editor.transact('Delete Group', (tx) => tx.delete(group));
    expect(editor.store.children(slide, 'children'), isEmpty);

    undo.undo();
    expect(editor.store.children(slide, 'children'), [group]);
    expect(editor.store.children(group, 'children'), [c1, c2]);
  });

  test('undo of create deletes the node', () {
    final (editor, undo) = setup();
    late ObjectId deck, slide;
    editor.transact('Add Deck', (tx) => deck = tx.create('deck'));
    editor.transact('Add Slide', (tx) {
      slide = tx.create('slide', parent: deck, list: 'slides');
    });
    expect(editor.store.children(deck, 'slides'), [slide]);

    undo.undo();
    expect(editor.store.node(slide)!.deleted, isTrue);
    expect(editor.store.children(deck, 'slides'), isEmpty);

    undo.redo();
    expect(editor.store.node(slide)!.deleted, isFalse);
    expect(editor.store.children(deck, 'slides'), [slide]);
  });

  test('new transaction clears redo', () {
    final (editor, undo) = setup();
    late ObjectId n;
    editor.transact('Add', (tx) => n = tx.create('shape'));
    editor.transact('Set A', (tx) => tx.set(n, 'a', 1));
    undo.undo();
    expect(undo.canRedo, isTrue);
    editor.transact('Set B', (tx) => tx.set(n, 'b', 2));
    expect(undo.canRedo, isFalse);
    expect(undo.redoLabel, isNull);
    expect(undo.undoLabel, 'Set B');
  });

  test('undo limit drops oldest', () {
    final (editor, undo) = setup(limit: 2);
    late ObjectId n;
    editor.transact('Add', (tx) => n = tx.create('shape'));
    editor.transact('Set 1', (tx) => tx.set(n, 'v', 1));
    editor.transact('Set 2', (tx) => tx.set(n, 'v', 2));
    expect(undo.undo()!.label, 'Undo Set 2');
    expect(editor.store.valueOf(n, 'v'), 1);
    expect(undo.undo()!.label, 'Undo Set 1');
    expect(editor.store.valueOf(n, 'v'), isNull);
    expect(undo.canUndo, isFalse);
    expect(undo.undo(), isNull);
    expect(editor.store.node(n), isNotNull);
    expect(editor.store.node(n)!.deleted, isFalse);
  });

  test('sequential undo of same key restores original', () {
    final (editor, undo) = setup();
    late ObjectId n;
    editor.transact('Add', (tx) => n = tx.create('shape', props: {'v': 0}));
    editor.transact('Set 1', (tx) => tx.set(n, 'v', 1));
    editor.transact('Set 2', (tx) => tx.set(n, 'v', 2));
    undo.undo();
    undo.undo();
    expect(editor.store.valueOf(n, 'v'), 0);
    undo.redo();
    undo.redo();
    expect(editor.store.valueOf(n, 'v'), 2);
  });

  test('undo redo undo values', () {
    final (editor, undo) = setup();
    late ObjectId n;
    editor.transact('Add', (tx) => n = tx.create('shape', props: {'v': 0}));
    editor.transact('Set 1', (tx) => tx.set(n, 'v', 1));
    final values = <Object?>[];
    undo.undo();
    values.add(editor.store.valueOf(n, 'v'));
    undo.redo();
    values.add(editor.store.valueOf(n, 'v'));
    undo.undo();
    values.add(editor.store.valueOf(n, 'v'));
    undo.redo();
    values.add(editor.store.valueOf(n, 'v'));
    expect(values, [0, 1, 0, 1]);
  });

  test('undo of move restores position', () {
    final (editor, undo) = setup();
    late ObjectId deck, other, s0, s1, s2;
    editor.transact('Setup', (tx) {
      deck = tx.create('deck');
      other = tx.create('deck');
      s0 = tx.create('slide', parent: deck, list: 'slides');
      s1 = tx.create('slide', parent: deck, list: 'slides');
      s2 = tx.create('slide', parent: deck, list: 'slides');
    });
    editor.transact(
      'Move',
      (tx) => tx.move(s2, parent: deck, list: 'slides', index: 0),
    );
    editor.transact(
      'Reparent',
      (tx) => tx.move(s0, parent: other, list: 'slides'),
    );
    expect(editor.store.children(deck, 'slides'), [s2, s1]);
    undo.undo();
    expect(editor.store.children(deck, 'slides'), [s2, s0, s1]);
    expect(editor.store.children(other, 'slides'), isEmpty);
    undo.undo();
    expect(editor.store.children(deck, 'slides'), [s0, s1, s2]);
    undo.redo();
    expect(editor.store.children(deck, 'slides'), [s2, s0, s1]);
  });

  test('undo of create only tombstones created nodes', () {
    final (editor, undo) = setup();
    late ObjectId deck, slide;
    editor.transact('Add Deck', (tx) => deck = tx.create('deck'));
    final t = editor.transact('Add Slide', (tx) {
      slide = tx.create(
        'slide',
        parent: deck,
        list: 'slides',
        props: {'title': 'Hi'},
      );
      tx.set(slide, 'opacity', 0.5);
    });
    expect(t.priorValues, [(slide, kDeleted, true, null)]);
    final u = undo.undo()!;
    expect(u.ops, hasLength(1));
    expect((u.ops.single as SetProp).key, kDeleted);
    expect(editor.store.node(slide)!.props, {'title': 'Hi', 'opacity': 0.5});
    undo.redo();
    expect(editor.store.children(deck, 'slides'), [slide]);
    expect(editor.store.node(slide)!.props, {'title': 'Hi', 'opacity': 0.5});
  });

  test('undo after remote write between own writes keeps remote value', () {
    final (editor, undo) = setup(actor: 'A');
    late ObjectId n;
    editor.transact('Add', (tx) => n = tx.create('shape'));
    editor.transact('Set A1', (tx) => tx.set(n, 'x', 'A1'));
    final a1 = editor.store.stampOf(n, 'x')!;
    editor.applyRemote([SetProp(OpStamp(a1.counter + 1, 'B'), n, 'x', 'B')]);
    editor.transact('Set A2', (tx) => tx.set(n, 'x', 'A2'));

    undo.undo();
    expect(editor.store.valueOf(n, 'x'), 'B');
    undo.undo();
    expect(editor.store.valueOf(n, 'x'), 'B');

    // Undoing Set A1 changed nothing, so only Set A2 can be redone.
    expect(undo.undoLabel, 'Add');
    expect(undo.redoLabel, 'Set A2');
    undo.redo();
    expect(editor.store.valueOf(n, 'x'), 'A2');
    expect(undo.canRedo, isFalse);
    undo.undo();
    expect(editor.store.valueOf(n, 'x'), 'B');
  });

  test('undo that skips every key pushes no redo entry', () {
    final (editor, undo) = setup(actor: 'A');
    late ObjectId n;
    editor.transact('Add', (tx) => n = tx.create('shape', props: {'x': 0}));
    editor.transact('Move X', (tx) => tx.set(n, 'x', 10));
    final mine = editor.store.stampOf(n, 'x')!;
    editor.applyRemote([SetProp(OpStamp(mine.counter + 1, 'B'), n, 'x', 20)]);

    final u = undo.undo()!;
    expect(u.ops, isEmpty);
    expect(undo.canRedo, isFalse);
    expect(undo.redoLabel, isNull);
    expect(undo.undoLabel, 'Add');
  });

  test('redo that skips every key pushes no undo entry', () {
    final (editor, undo) = setup(actor: 'A');
    late ObjectId n;
    editor.transact('Add', (tx) => n = tx.create('shape', props: {'x': 0}));
    editor.transact('Move X', (tx) => tx.set(n, 'x', 10));
    undo.undo();
    final mine = editor.store.stampOf(n, 'x')!;
    editor.applyRemote([SetProp(OpStamp(mine.counter + 1, 'B'), n, 'x', 20)]);

    final r = undo.redo()!;
    expect(r.ops, isEmpty);
    expect(editor.store.valueOf(n, 'x'), 20);
    expect(undo.undoLabel, 'Add');
    expect(undo.canRedo, isFalse);
  });
}
