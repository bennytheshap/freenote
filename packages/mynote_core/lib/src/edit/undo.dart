import 'dart:collection';

import 'editor.dart';

/// Per-user undo and redo of a [DocumentEditor]'s local transactions.
///
/// Undo is a new transaction, labelled `"Undo <label>"`, that writes each
/// prior value back with fresh stamps, skipping any `(id, key)` whose current
/// stamp belongs to another actor (someone else changed it since). This
/// user's own writes, including earlier undos and redos, never block. Redo
/// reverts the undo the same way, labelled `"Redo <label>"`.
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
    _redo.add((label, reverted));
    return reverted;
  }

  /// Re-applies the latest undone transaction; returns the redo
  /// transaction, or null if there is nothing to redo.
  Transaction? redo() {
    if (_redo.isEmpty) return null;
    final (label, t) = _redo.removeLast();
    final reapplied = _revert(t, 'Redo $label');
    _push(label, reapplied);
    return reapplied;
  }

  void _push(String label, Transaction t) {
    _undo.addLast((label, t));
    while (_undo.length > limit) {
      _undo.removeFirst();
    }
  }

  Transaction _revert(Transaction t, String label) {
    _applying = true;
    try {
      return _editor.transact(label, (tx) {
        for (final (id, key, value, _) in t.priorValues) {
          final current = _editor.store.stampOf(id, key);
          if (current != null && current.actor != _editor.actor) continue;
          tx.set(id, key, value);
        }
      });
    } finally {
      _applying = false;
    }
  }
}
