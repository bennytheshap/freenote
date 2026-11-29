import '../ids.dart';
import 'clock.dart';
import 'ops.dart';

/// A read-only snapshot of one node.
final class NodeView {
  const NodeView({
    required this.id,
    required this.type,
    required this.props,
    required this.deleted,
    this.parent,
    this.list,
    this.orderKey,
  });

  final ObjectId id;
  final String type;

  /// Non-reserved properties; unmodifiable.
  final Map<String, Object?> props;
  final bool deleted;
  final ObjectId? parent;
  final String? list;
  final String? orderKey;
}

typedef _Position = ({ObjectId parent, String list, String key});
typedef _Bucket = (ObjectId parent, String list);

/// An op-based CRDT store: nodes with last-writer-wins property registers.
///
/// Ops may arrive in any order and any number of times; replicas that have
/// seen the same set of ops hold the same state.
final class DocStore {
  final _types = <ObjectId, String>{};
  final _registers = <ObjectId, Map<String, (OpStamp, Object?)>>{};
  final _pending = <ObjectId, List<SetProp>>{};
  final _seen = <(OpStamp, ObjectId, String?)>{};
  final _log = <Op>[];
  final _listeners = <void Function(List<Op> applied)>[];
  OpStamp? _maxStamp;

  // Parent→children index over created, non-deleted nodes with a position.
  final _index = <_Bucket, Set<ObjectId>>{};
  final _bucketOf = <ObjectId, _Bucket>{};

  /// Every distinct op applied, in arrival order. Unmodifiable.
  List<Op> get log => List.unmodifiable(_log);

  /// The greatest stamp of any op seen, or null if none.
  OpStamp? get maxStamp => _maxStamp;

  void apply(Op op) => applyAll([op]);

  void applyAll(Iterable<Op> ops) {
    final effective = <Op>[];
    for (final op in ops) {
      _apply(op, effective);
    }
    if (effective.isEmpty) return;
    final applied = List<Op>.unmodifiable(effective);
    for (final l in List.of(_listeners)) {
      l(applied);
    }
  }

  void addListener(void Function(List<Op> applied) l) => _listeners.add(l);

  void removeListener(void Function(List<Op> applied) l) =>
      _listeners.remove(l);

  NodeView? node(ObjectId id) {
    final type = _types[id];
    if (type == null) return null;
    final regs = _registers[id]!;
    final position = _positionOf(id);
    return NodeView(
      id: id,
      type: type,
      props: Map.unmodifiable({
        for (final MapEntry(:key, :value) in regs.entries)
          if (key != kDeleted && key != kPosition) key: value.$2,
      }),
      deleted: _isDeleted(id),
      parent: position?.parent,
      list: position?.list,
      orderKey: position?.key,
    );
  }

  /// Visible children of [parent] in [list], sorted by `(orderKey, id)`.
  ///
  /// Excludes deleted nodes and nodes whose ancestor chain has a cycle.
  List<ObjectId> children(ObjectId parent, String list) {
    final ids = _index[(parent, list)];
    if (ids == null) return const [];
    final entries =
        [
          for (final id in ids)
            if (!_inCycle(id)) (_positionOf(id)!.key, id),
        ]..sort((a, b) {
          final c = a.$1.compareTo(b.$1);
          return c != 0 ? c : a.$2.compareTo(b.$2);
        });
    return [for (final (_, id) in entries) id];
  }

  OpStamp? stampOf(ObjectId id, String key) => _registers[id]?[key]?.$1;

  /// The stored value; nested lists and maps are unmodifiable.
  Object? valueOf(ObjectId id, String key) => _registers[id]?[key]?.$2;

  void _apply(Op op, List<Op> effective) {
    final dedupKey = (
      op.stamp,
      op.target,
      switch (op) {
        CreateNode() => null,
        SetProp(:final key) => key,
      },
    );
    if (!_seen.add(dedupKey)) return;
    _log.add(op);
    final max = _maxStamp;
    if (max == null || op.stamp.compareTo(max) > 0) _maxStamp = op.stamp;

    switch (op) {
      case CreateNode(:final target, :final type):
        if (_types.containsKey(target)) return;
        _types[target] = type;
        _registers[target] = {};
        effective.add(op);
        for (final set in _pending.remove(target) ?? const <SetProp>[]) {
          if (_set(set)) effective.add(set);
        }
      case SetProp(:final target):
        if (!_types.containsKey(target)) {
          (_pending[target] ??= []).add(op);
        } else if (_set(op)) {
          effective.add(op);
        }
    }
  }

  /// Applies [op] to a created node's register; returns whether it won.
  bool _set(SetProp op) {
    final regs = _registers[op.target]!;
    final current = regs[op.key];
    if (current != null && op.stamp.compareTo(current.$1) <= 0) return false;
    regs[op.key] = (op.stamp, op.value);
    if (op.key == kPosition || op.key == kDeleted) _reindex(op.target);
    return true;
  }

  void _reindex(ObjectId id) {
    final old = _bucketOf.remove(id);
    if (old != null) {
      final set = _index[old]!..remove(id);
      if (set.isEmpty) _index.remove(old);
    }
    final position = _positionOf(id);
    if (position == null || _isDeleted(id)) return;
    final bucket = (position.parent, position.list);
    _bucketOf[id] = bucket;
    (_index[bucket] ??= {}).add(id);
  }

  bool _isDeleted(ObjectId id) => valueOf(id, kDeleted) == true;

  /// The node's position, or null for a root (or a malformed position).
  _Position? _positionOf(ObjectId id) => switch (valueOf(id, kPosition)) {
    {
      'parent': final ObjectId parent,
      'list': final String list,
      'key': final String key,
    } =>
      (parent: parent, list: list, key: key),
    _ => null,
  };

  /// Whether walking up from [id] ever revisits a node.
  bool _inCycle(ObjectId id) {
    final visited = <ObjectId>{id};
    ObjectId? current = _positionOf(id)?.parent;
    while (current != null) {
      if (!visited.add(current)) return true;
      current = _positionOf(current)?.parent;
    }
    return false;
  }
}
