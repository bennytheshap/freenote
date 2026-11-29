import 'dart:collection';

import '../crdt/clock.dart';
import '../crdt/ops.dart';
import '../ids.dart';
import 'editor.dart';

/// Per-user undo and redo of a [DocumentEditor]'s local transactions.
///
/// Undo is a new transaction, labelled `"Undo <label>"`, that writes each
/// prior value back with fresh stamps. It skips any `(id, key)` whose current
/// stamp is not the one the undone transaction wrote, or a stamp that stands
/// in for it: whenever an undo or redo writes back a value that had stamp
/// `P` with a fresh stamp `N`, `N` stands in for `P` (transitively). So a
/// value someone else wrote since is kept, even when an earlier undo of this
/// user restored it. Redo reverts the undo the same way, labelled
/// `"Redo <label>"`. An undo or redo that skips every key writes nothing and
/// pushes no opposite entry.
final class UndoManager {
  UndoManager(this._editor, {this.limit = 500}) {
    RangeError.checkNotNegative(limit, 'limit');
  }

  final DocumentEditor _editor;

  /// The most transactions kept for undo; older ones are dropped.
  final int limit;

  // Entries pair the user-facing label with the transaction to revert.
  final _undo = ListQueue<(String, Transaction)>();
  final _redo = <(String, Transaction)>[];
  bool _applying = false;

  // Stamp written by an undo or redo → stamp of the value it wrote back.
  final _standsFor = <OpStamp, OpStamp?>{};

  /// Records a new local transaction and clears the redo stack. Ignored
  /// while this manager is applying an undo or redo.
  void record(Transaction t) {
    if (_applying) return;
    _redo.clear();
    _push(t.label, t);
  }

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// Label of the transaction [undo] would revert, or null.
  String? get undoLabel => _undo.isEmpty ? null : _undo.last.$1;

  /// Label of the transaction [redo] would re-apply, or null.
  String? get redoLabel => _redo.isEmpty ? null : _redo.last.$1;

  /// Reverts the latest transaction; returns the undo transaction, or null
  /// if there is nothing to undo.
  Transaction? undo() {
    if (_undo.isEmpty) return null;
    final (label, t) = _undo.removeLast();
    final reverted = _revert(t, 'Undo $label');
    if (reverted.ops.isNotEmpty) _redo.add((label, reverted));
    return reverted;
  }

  /// Re-applies the latest undone transaction; returns the redo
  /// transaction, or null if there is nothing to redo.
  Transaction? redo() {
    if (_redo.isEmpty) return null;
    final (label, t) = _redo.removeLast();
    final reapplied = _revert(t, 'Redo $label');
    if (reapplied.ops.isNotEmpty) _push(label, reapplied);
    return reapplied;
  }

  void _push(String label, Transaction t) {
    _undo.addLast((label, t));
    while (_undo.length > limit) {
      _undo.removeFirst();
    }
  }

  Transaction _revert(Transaction t, String label) {
    // The stamp [t] left on each key it set (its last write wins).
    final wrote = <(ObjectId, String), OpStamp>{
      for (final op in t.ops)
        if (op is SetProp) (op.target, op.key): op.stamp,
    };
    final restored = <(ObjectId, String), OpStamp?>{};
    _applying = true;
    final Transaction result;
    try {
      result = _editor.transact(label, (tx) {
        for (final (id, key, value, stamp) in t.priorValues) {
          final current = _editor.store.stampOf(id, key);
          if (!_standsInFor(current, wrote[(id, key)])) continue;
          tx.set(id, key, value);
          restored[(id, key)] = stamp;
        }
      });
    } finally {
      _applying = false;
    }
    for (final op in result.ops) {
      if (op is SetProp) _standsFor[op.stamp] = restored[(op.target, op.key)];
    }
    return result;
  }

  /// Whether [current] is [expected], or stands in for it.
  bool _standsInFor(OpStamp? current, OpStamp? expected) {
    var s = current;
    while (true) {
      if (s == expected) return true;
      if (s == null || !_standsFor.containsKey(s)) return false;
      s = _standsFor[s];
    }
  }
}
