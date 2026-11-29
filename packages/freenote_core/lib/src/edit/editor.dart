import '../crdt/clock.dart';
import '../crdt/doc_store.dart';
import '../crdt/fractional_index.dart';
import '../crdt/ops.dart';
import '../ids.dart';
import 'undo.dart';

/// A group of local ops applied together, with what they overwrote.
final class Transaction {
  Transaction(
    this.label,
    List<Op> ops,
    List<(ObjectId, String, Object?, OpStamp?)> priorValues,
  ) : ops = List.unmodifiable(ops),
      priorValues = List.unmodifiable(priorValues);

  final String label;

  /// The ops, in stamp order. Unmodifiable.
  final List<Op> ops;

  /// Each `(id, key)` written, with its value and stamp before this
  /// transaction (once per key). A node created by the transaction records
  /// only [kDeleted], as `true` with a null stamp, since it did not exist
  /// before; its initial properties and position are not recorded.
  final List<(ObjectId, String, Object?, OpStamp?)> priorValues;
}

/// Builds the ops of one transaction; obtained from
/// [DocumentEditor.transact].
///
/// Ops are buffered and only reach the store when the transaction body
/// returns. Index-based positions are computed against the store's live
/// children overlaid with this transaction's own creates, moves and deletes.
final class TxBuilder {
  TxBuilder._(this._store, this._clock);

  final DocStore _store;
  final LamportClock _clock;
  final _ops = <Op>[];
  final _prior = <(ObjectId, String), (Object?, OpStamp?)>{};
  final _written = <(ObjectId, String), Object?>{};
  final _created = <ObjectId, String>{};

  /// Creates a node of [type] and returns its id.
  ///
  /// With a [parent], the node goes into its [list] at [index] among the
  /// current live children (null appends). [props] become initial
  /// properties. [id] fixes the new node's id (used when seeding a model
  /// whose ids must be kept); by default a fresh [newObjectId] is used.
  /// Throws [ArgumentError] if a node with [id] already exists in the store
  /// (live or deleted) or was created earlier in this transaction.
  ObjectId create(
    String type, {
    ObjectId? id,
    ObjectId? parent,
    String? list,
    int? index,
    Map<String, Object?> props = const {},
  }) {
    if ((parent == null) != (list == null)) {
      throw ArgumentError('parent and list must be given together');
    }
    if (id != null && (_store.node(id) != null || _created.containsKey(id))) {
      throw ArgumentError.value(id, 'id', 'a node with this id already exists');
    }
    id ??= newObjectId();
    _ops.add(CreateNode(_clock.tick(), id, type));
    _created[id] = type;
    _prior[(id, kDeleted)] = (true, null);
    for (final MapEntry(:key, :value) in props.entries) {
      set(id, key, value);
    }
    if (parent != null) {
      set(id, kPosition, _position(id, parent, list!, index));
    }
    return id;
  }

  /// Sets property [key] of node [id] to [value] (reserved keys included).
  void set(ObjectId id, String key, Object? value) {
    final op = SetProp(_clock.tick(), id, key, value);
    if (!_created.containsKey(id)) {
      _prior.putIfAbsent((
        id,
        key,
      ), () => (_store.valueOf(id, key), _store.stampOf(id, key)));
    }
    _written[(id, key)] = op.value;
    _ops.add(op);
  }

  /// Moves node [id] into [parent]'s [list] at [index] among the other live
  /// children (null appends).
  void move(
    ObjectId id, {
    required ObjectId parent,
    required String list,
    int? index,
  }) => set(id, kPosition, _position(id, parent, list, index));

  /// Marks node [id] deleted. Its children are untouched, so restoring it
  /// restores the subtree.
  void delete(ObjectId id) => set(id, kDeleted, true);

  Map<String, Object?> _position(
    ObjectId self,
    ObjectId parent,
    String list,
    int? index,
  ) {
    final keys = [
      for (final (key, id) in _liveChildren(parent, list))
        if (id != self) key,
    ];
    final at = index ?? keys.length;
    RangeError.checkValueInInterval(at, 0, keys.length, 'index');
    final before = at > 0 ? keys[at - 1] : null;
    // Concurrent inserts can leave siblings with equal keys; skip past ties
    // so the bounds stay strictly ordered.
    var next = at;
    while (next < keys.length &&
        before != null &&
        keys[next].compareTo(before) <= 0) {
      next++;
    }
    final after = next < keys.length ? keys[next] : null;
    return {'parent': parent, 'list': list, 'key': keyBetween(before, after)};
  }

  /// Live `(orderKey, id)` children of [parent]'s [list] as they will be
  /// once this transaction applies, sorted like [DocStore.children].
  List<(String, ObjectId)> _liveChildren(ObjectId parent, String list) {
    final touched = <ObjectId>{
      ..._created.keys,
      for (final (id, key) in _written.keys)
        if (key == kPosition || key == kDeleted) id,
    };
    final entries = [
      for (final id in _store.children(parent, list))
        if (!touched.contains(id)) (_store.node(id)!.orderKey!, id),
    ];
    for (final id in touched) {
      final deleted = _written.containsKey((id, kDeleted))
          ? _written[(id, kDeleted)] == true
          : _store.valueOf(id, kDeleted) == true;
      if (deleted) continue;
      final position = _written.containsKey((id, kPosition))
          ? _written[(id, kPosition)]
          : _store.valueOf(id, kPosition);
      if (position
          case {
            'parent': final ObjectId p,
            'list': final String l,
            'key': final String key,
          }
          when p == parent && l == list) {
        entries.add((key, id));
      }
    }
    entries.sort((a, b) {
      final c = a.$1.compareTo(b.$1);
      return c != 0 ? c : a.$2.compareTo(b.$2);
    });
    return entries;
  }
}

/// The local editing entry point: turns edits into stamped ops on a
/// [DocStore], and records them for undo when an [UndoManager] is attached.
final class DocumentEditor {
  DocumentEditor(this._store, this._clock);

  final DocStore _store;
  final LamportClock _clock;
  UndoManager? _undo;

  DocStore get store => _store;

  /// The actor stamping this editor's ops.
  ActorId get actor => _clock.actor;

  /// Records every subsequent non-empty transaction in [undo].
  void attachUndo(UndoManager undo) => _undo = undo;

  /// Runs [body] and applies its ops in one [DocStore.applyAll] call, so
  /// store listeners are notified once. If [body] throws, nothing is
  /// applied or recorded.
  Transaction transact(String label, void Function(TxBuilder tx) body) {
    // Stay ahead of anything already in the store, so local writes win.
    final max = _store.maxStamp;
    if (max != null) _clock.observe(max);
    final tx = TxBuilder._(_store, _clock);
    body(tx);
    final t = Transaction(label, tx._ops, [
      for (final MapEntry(key: (id, key), value: (value, stamp))
          in tx._prior.entries)
        (id, key, value, stamp),
    ]);
    if (t.ops.isEmpty) return t;
    _store.applyAll(t.ops);
    _undo?.record(t);
    return t;
  }

  /// Applies ops from another replica, advancing the local clock past them.
  void applyRemote(Iterable<Op> ops) {
    final list = ops.toList();
    for (final op in list) {
      _clock.observe(op.stamp);
    }
    _store.applyAll(list);
  }
}
