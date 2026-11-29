import 'dart:math';

import 'package:freenote_core/freenote_core.dart';
import 'package:test/test.dart';

Map<String, Object?> pos(String parent, String list, String key) => {
  'parent': parent,
  'list': list,
  'key': key,
};

void main() {
  test('set is last-writer-wins by stamp', () {
    final s = DocStore()
      ..apply(CreateNode(OpStamp(1, 'A'), 'n1', 'shape'))
      ..apply(SetProp(OpStamp(3, 'B'), 'n1', 'opacity', 0.5))
      ..apply(SetProp(OpStamp(2, 'A'), 'n1', 'opacity', 1.0));
    expect(s.valueOf('n1', 'opacity'), 0.5);
    expect(s.stampOf('n1', 'opacity'), OpStamp(3, 'B'));
  });

  test('equal counters tie-break by actor', () {
    for (final order in [
      ['A', 'B'],
      ['B', 'A'],
    ]) {
      final s = DocStore()..apply(CreateNode(OpStamp(1, 'A'), 'n1', 'shape'));
      for (final actor in order) {
        s.apply(SetProp(OpStamp(2, actor), 'n1', 'fill', actor));
      }
      expect(s.valueOf('n1', 'fill'), 'B');
    }
  });

  test('create is idempotent and the first type wins', () {
    final s = DocStore()
      ..apply(CreateNode(OpStamp(1, 'A'), 'n1', 'shape'))
      ..apply(CreateNode(OpStamp(2, 'B'), 'n1', 'text'));
    expect(s.node('n1')!.type, 'shape');
    expect(s.node('missing'), isNull);
  });

  test('any permutation of ops converges', () {
    final a = LamportClock('A');
    final b = LamportClock('B');
    final k1 = keyBetween(null, null);
    final k2 = keyBetween(k1, null);
    final k3 = keyBetween(k2, null);
    final k0 = keyBetween(null, k1);
    final ops = <Op>[
      CreateNode(a.tick(), 'p', 'presentation'),
      SetProp(a.tick(), 'p', kPosition, null),
      SetProp(a.tick(), 'p', 'title', 'Deck'),
      CreateNode(a.tick(), 's1', 'slide'),
      SetProp(a.tick(), 's1', kPosition, pos('p', 'slides', k1)),
      CreateNode(a.tick(), 's2', 'slide'),
      SetProp(a.tick(), 's2', kPosition, pos('p', 'slides', k2)),
      CreateNode(a.tick(), 's3', 'slide'),
      SetProp(a.tick(), 's3', kPosition, pos('p', 'slides', k3)),
    ];
    b.observe(ops.last.stamp);
    ops.addAll([
      // Concurrent writes to the same register.
      SetProp(a.tick(), 's1', 'bg', 'red'),
      SetProp(b.tick(), 's1', 'bg', 'blue'),
      SetProp(a.tick(), 's1', 'meta', {
        'tags': ['x', 'y'],
        'n': 1,
      }),
      // Delete and a move to the front.
      SetProp(a.tick(), 's2', kDeleted, true),
      SetProp(b.tick(), 's3', kPosition, pos('p', 'slides', k0)),
      SetProp(b.tick(), 's3', 'bg', 'green'),
    ]);

    final keys = <(String, String)>{
      for (final op in ops)
        if (op is SetProp) (op.target, op.key),
    };

    DocStore run(List<Op> order) => DocStore()..applyAll(order);
    final reference = run(ops);
    expect(reference.children('p', 'slides'), ['s3', 's1']);
    expect(reference.valueOf('s1', 'bg'), 'blue');

    final rng = Random(42);
    for (var i = 0; i < 50; i++) {
      final shuffled = [...ops, ...ops]..shuffle(rng);
      final s = DocStore();
      // Mix single applies and batches.
      for (var j = 0; j < shuffled.length; j += 3) {
        s.applyAll(shuffled.skip(j).take(3));
      }
      expect(s.children('p', 'slides'), reference.children('p', 'slides'));
      for (final (id, key) in keys) {
        expect(
          s.valueOf(id, key),
          reference.valueOf(id, key),
          reason: '$id.$key',
        );
        expect(s.stampOf(id, key), reference.stampOf(id, key));
      }
      expect(s.log.length, ops.length, reason: 'duplicates are ignored');
      expect(s.maxStamp, reference.maxStamp);
    }
  });

  test('set before create is buffered', () {
    final s = DocStore()..apply(SetProp(OpStamp(2, 'A'), 'n1', 'x', 7));
    expect(s.node('n1'), isNull);
    expect(s.valueOf('n1', 'x'), isNull);
    s.apply(CreateNode(OpStamp(1, 'A'), 'n1', 'shape'));
    expect(s.valueOf('n1', 'x'), 7);
    expect(s.node('n1')!.props, {'x': 7});
  });

  test('deleted nodes are excluded from children but remain queryable', () {
    final s = DocStore()
      ..apply(CreateNode(OpStamp(1, 'A'), 's1', 'slide'))
      ..apply(
        SetProp(OpStamp(2, 'A'), 's1', kPosition, pos('p', 'slides', 'a')),
      )
      ..apply(SetProp(OpStamp(3, 'A'), 's1', 'title', 'Hi'));
    expect(s.children('p', 'slides'), ['s1']);
    s.apply(SetProp(OpStamp(4, 'A'), 's1', kDeleted, true));
    expect(s.children('p', 'slides'), isEmpty);
    final v = s.node('s1')!;
    expect(v.deleted, isTrue);
    expect(v.props, {'title': 'Hi'});
    expect(v.parent, 'p');
    expect(v.list, 'slides');
    expect(v.orderKey, 'a');
    // Undelete restores it.
    s.apply(SetProp(OpStamp(5, 'A'), 's1', kDeleted, false));
    expect(s.children('p', 'slides'), ['s1']);
  });

  test('children ordered by orderKey then id', () {
    final s = DocStore();
    var c = 0;
    void add(String id, String key) {
      s
        ..apply(CreateNode(OpStamp(++c, 'A'), id, 'slide'))
        ..apply(SetProp(OpStamp(++c, 'A'), id, kPosition, pos('p', 'l', key)));
    }

    add('z', 'b');
    add('y', 'a');
    add('x', 'b');
    expect(s.children('p', 'l'), ['y', 'x', 'z']);
    expect(s.children('p', 'other'), isEmpty);
    // Moving to another list updates both lists.
    s.apply(SetProp(OpStamp(++c, 'A'), 'x', kPosition, pos('p', 'other', 'a')));
    expect(s.children('p', 'l'), ['y', 'z']);
    expect(s.children('p', 'other'), ['x']);
    // Moving to root removes it from every list.
    s.apply(SetProp(OpStamp(++c, 'A'), 'x', kPosition, null));
    expect(s.children('p', 'other'), isEmpty);
    expect(s.node('x')!.parent, isNull);
  });

  test('move cycle hides cycled nodes from children', () {
    final s = DocStore();
    for (final (i, id) in ['a', 'b', 'c'].indexed) {
      s
        ..apply(CreateNode(OpStamp(i + 1, 'A'), id, 'group'))
        ..apply(
          SetProp(OpStamp(i + 10, 'A'), id, kPosition, pos('root', 'kids', id)),
        );
    }
    // c lives inside a.
    s.apply(SetProp(OpStamp(20, 'A'), 'c', kPosition, pos('a', 'kids', 'c')));
    expect(s.children('root', 'kids'), ['a', 'b']);
    expect(s.children('a', 'kids'), ['c']);
    // Concurrent moves: a under b (by A), b under a (by B).
    s
      ..apply(SetProp(OpStamp(30, 'A'), 'a', kPosition, pos('b', 'kids', 'a')))
      ..apply(SetProp(OpStamp(30, 'B'), 'b', kPosition, pos('a', 'kids', 'b')));
    expect(s.children('root', 'kids'), isEmpty);
    expect(s.children('a', 'kids'), isEmpty);
    expect(s.children('b', 'kids'), isEmpty);
    // c's ancestor chain contains the cycle, so it is hidden too.
    expect(s.node('c'), isNotNull);
    // Breaking the cycle restores visibility.
    s.apply(
      SetProp(OpStamp(40, 'A'), 'b', kPosition, pos('root', 'kids', 'b')),
    );
    expect(s.children('root', 'kids'), ['b']);
    expect(s.children('b', 'kids'), ['a']);
    expect(s.children('a', 'kids'), ['c']);
  });

  test('a node under itself is hidden', () {
    final s = DocStore()
      ..apply(CreateNode(OpStamp(1, 'A'), 'a', 'group'))
      ..apply(SetProp(OpStamp(2, 'A'), 'a', kPosition, pos('a', 'kids', 'k')));
    expect(s.children('a', 'kids'), isEmpty);
  });

  test('op json round-trip', () {
    final create = CreateNode(OpStamp(1, 'A'), 'n1', 'shape');
    expect(create.toJson(), {
      'op': 'create',
      'id': 'n1',
      'type': 'shape',
      'stamp': [1, 'A'],
    });
    final c2 = Op.fromJson(create.toJson()) as CreateNode;
    expect((c2.stamp, c2.target, c2.type), (create.stamp, 'n1', 'shape'));

    final value = {
      'a': [
        1,
        {'b': null},
      ],
      'c': true,
    };
    final set = SetProp(OpStamp(2, 'B'), 'n1', 'style', value);
    expect(set.toJson(), {
      'op': 'set',
      'id': 'n1',
      'key': 'style',
      'value': value,
      'stamp': [2, 'B'],
    });
    final s2 = Op.fromJson(set.toJson()) as SetProp;
    expect((s2.stamp, s2.target, s2.key), (set.stamp, 'n1', 'style'));
    expect(s2.value, value);
    expect(() => Op.fromJson({'op': 'nope'}), throwsFormatException);
  });

  test('set value must be JSON-compatible and is frozen', () {
    expect(
      () => SetProp(OpStamp(1, 'A'), 'n', 'k', DateTime(2020)),
      throwsArgumentError,
    );
    // jsonEncode cannot write non-finite doubles, so they are refused.
    for (final bad in [double.nan, double.infinity, double.negativeInfinity]) {
      expect(
        () => SetProp(OpStamp(1, 'A'), 'n', 'k', bad),
        throwsArgumentError,
      );
      expect(
        () => SetProp(OpStamp(1, 'A'), 'n', 'k', {
          'a': [1, bad],
        }),
        throwsArgumentError,
      );
    }
    final input = <String, Object?>{
      'list': [1],
    };
    final op = SetProp(OpStamp(2, 'A'), 'n', 'k', input);
    input['list'] = [2];
    final s = DocStore()
      ..apply(CreateNode(OpStamp(1, 'A'), 'n', 'shape'))
      ..apply(op);
    expect(s.valueOf('n', 'k'), {
      'list': [1],
    });
    final stored = s.valueOf('n', 'k') as Map;
    expect(() => stored['x'] = 1, throwsUnsupportedError);
    expect(() => (stored['list'] as List).add(3), throwsUnsupportedError);
    expect(() => s.node('n')!.props['y'] = 1, throwsUnsupportedError);
  });

  test('listener receives only effective ops', () {
    final s = DocStore();
    final calls = <List<Op>>[];
    void listener(List<Op> applied) => calls.add(applied);
    s.addListener(listener);

    final create = CreateNode(OpStamp(1, 'A'), 'n1', 'shape');
    final fresh = SetProp(OpStamp(3, 'B'), 'n1', 'opacity', 0.5);
    final stale = SetProp(OpStamp(2, 'A'), 'n1', 'opacity', 1.0);
    s.applyAll([create, fresh, stale, fresh]);
    expect(calls, [
      [create, fresh],
    ]);

    // Buffered set is reported when its create arrives.
    final early = SetProp(OpStamp(5, 'A'), 'n2', 'x', 1);
    final create2 = CreateNode(OpStamp(4, 'A'), 'n2', 'shape');
    s.apply(early);
    expect(calls, hasLength(1), reason: 'nothing changed, no call');
    s.apply(create2);
    expect(calls.last, [create2, early]);

    s.removeListener(listener);
    s.apply(SetProp(OpStamp(9, 'A'), 'n1', 'opacity', 0.1));
    expect(calls, hasLength(2));
  });

  test('log keeps distinct ops in arrival order; maxStamp tracks max', () {
    final s = DocStore();
    expect(s.maxStamp, isNull);
    final ops = [
      SetProp(OpStamp(5, 'A'), 'n1', 'x', 1),
      CreateNode(OpStamp(1, 'A'), 'n1', 'shape'),
      SetProp(OpStamp(3, 'A'), 'n1', 'x', 2),
    ];
    s
      ..applyAll(ops)
      ..apply(ops[0]);
    expect(s.log, ops);
    expect(s.maxStamp, OpStamp(5, 'A'));
    expect(() => s.log.add(ops[0]), throwsUnsupportedError);
  });
}
