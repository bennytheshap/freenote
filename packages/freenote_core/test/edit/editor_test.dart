import 'package:freenote_core/freenote_core.dart';
import 'package:test/test.dart';

DocumentEditor newEditor([String actor = 'A']) =>
    DocumentEditor(DocStore(), LamportClock(actor));

void main() {
  test('transact applies ops atomically and notifies once', () {
    final editor = newEditor();
    final notifications = <List<Op>>[];
    editor.store.addListener(notifications.add);

    late ObjectId deck, slide;
    final t = editor.transact('Add Slide', (tx) {
      deck = tx.create('deck');
      slide = tx.create(
        'slide',
        parent: deck,
        list: 'slides',
        props: {'title': 'Hello'},
      );
      tx.set(slide, 'opacity', 0.5);
      // Nothing is visible to the store until the body returns.
      expect(editor.store.node(deck), isNull);
    });

    expect(notifications, hasLength(1));
    expect(notifications.single, t.ops);
    expect(t.label, 'Add Slide');
    expect(editor.store.node(slide)!.props, {'title': 'Hello', 'opacity': 0.5});
    expect(editor.store.children(deck, 'slides'), [slide]);

    // A throwing body applies nothing and notifies nobody.
    expect(
      () => editor.transact('Broken', (tx) {
        tx.set(slide, 'opacity', 1.0);
        throw StateError('boom');
      }),
      throwsStateError,
    );
    expect(notifications, hasLength(1));
    expect(editor.store.valueOf(slide, 'opacity'), 0.5);
  });

  test('create stamps CreateNode then props and position as SetProps', () {
    final editor = newEditor();
    late ObjectId deck, slide;
    final t = editor.transact('Add', (tx) {
      deck = tx.create('deck');
      slide = tx.create('slide', parent: deck, list: 'slides', props: {'a': 1});
    });
    final slideOps = t.ops.where((op) => op.target == slide).toList();
    expect(slideOps.first, isA<CreateNode>());
    expect(
      slideOps.skip(1).map((op) => (op as SetProp).key),
      containsAll(['a', kPosition]),
    );
    final stamps = t.ops.map((op) => op.stamp).toList();
    expect(stamps, orderedEquals([...stamps]..sort()));
    expect(stamps.toSet(), hasLength(stamps.length));
  });

  test('create with index inserts between live siblings', () {
    final editor = newEditor();
    late ObjectId deck;
    final s = <ObjectId>[];
    editor.transact('Setup', (tx) {
      deck = tx.create('deck');
      for (var i = 0; i < 3; i++) {
        s.add(tx.create('slide', parent: deck, list: 'slides'));
      }
    });
    late ObjectId inserted;
    editor.transact('Insert', (tx) {
      inserted = tx.create('slide', parent: deck, list: 'slides', index: 1);
    });
    expect(editor.store.children(deck, 'slides'), [s[0], inserted, s[1], s[2]]);
  });

  test('index positions see nodes created earlier in the same transaction', () {
    final editor = newEditor();
    late ObjectId deck, a, b, c;
    editor.transact('Setup', (tx) {
      deck = tx.create('deck');
      a = tx.create('slide', parent: deck, list: 'slides');
      b = tx.create('slide', parent: deck, list: 'slides', index: 0);
      c = tx.create('slide', parent: deck, list: 'slides', index: 1);
    });
    expect(editor.store.children(deck, 'slides'), [b, c, a]);
  });

  test('move reorders and reparents; delete hides', () {
    final editor = newEditor();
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
    expect(editor.store.children(deck, 'slides'), [s2, s0, s1]);
    editor.transact('Move', (tx) => tx.move(s0, parent: deck, list: 'slides'));
    expect(editor.store.children(deck, 'slides'), [s2, s1, s0]);
    editor.transact(
      'Reparent',
      (tx) => tx.move(s1, parent: other, list: 'slides'),
    );
    expect(editor.store.children(deck, 'slides'), [s2, s0]);
    expect(editor.store.children(other, 'slides'), [s1]);
    editor.transact('Delete', (tx) => tx.delete(s2));
    expect(editor.store.children(deck, 'slides'), [s0]);
    expect(editor.store.node(s2)!.deleted, isTrue);
  });

  test('transaction records prior values once per key', () {
    final editor = newEditor();
    late ObjectId n;
    editor.transact('Create', (tx) => n = tx.create('shape', props: {'x': 1}));
    final before = editor.store.stampOf(n, 'x');
    final t = editor.transact('Change', (tx) {
      tx.set(n, 'x', 2);
      tx.set(n, 'x', 3);
    });
    expect(t.priorValues, [(n, 'x', 1, before)]);
    expect(editor.store.valueOf(n, 'x'), 3);
  });

  test('applyRemote advances the clock past remote stamps', () {
    final editor = newEditor('A');
    editor.applyRemote([CreateNode(OpStamp(41, 'B'), 'n1', 'shape')]);
    final t = editor.transact('Set', (tx) => tx.set('n1', 'x', 1));
    expect(t.ops.single.stamp, OpStamp(42, 'A'));
    expect(editor.store.valueOf('n1', 'x'), 1);
  });

  test('create can take a fixed id', () {
    final editor = newEditor();
    editor.transact('Add', (tx) {
      expect(tx.create('deck', id: 'root'), 'root');
      tx.create('slide', id: 's1', parent: 'root', list: 'slides');
    });
    expect(editor.store.node('root')!.type, 'deck');
    expect(editor.store.children('root', 'slides'), ['s1']);

    // An id already in the store (live or deleted), or already created in
    // the same transaction, is rejected and nothing is applied.
    editor.transact('Delete', (tx) => tx.delete('s1'));
    final before = editor.store.log.length;
    expect(
      () => editor.transact('Dup', (tx) => tx.create('slide', id: 'root')),
      throwsArgumentError,
    );
    expect(
      () => editor.transact('Dup', (tx) => tx.create('slide', id: 's1')),
      throwsArgumentError,
    );
    expect(
      () => editor.transact('Dup', (tx) {
        tx.create('slide', id: 'fresh');
        tx.create('slide', id: 'fresh');
      }),
      throwsArgumentError,
    );
    expect(editor.store.log, hasLength(before));
    expect(editor.store.node('fresh'), isNull);
  });
}
