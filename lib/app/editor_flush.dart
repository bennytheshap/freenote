import 'package:flutter/foundation.dart';

/// Lets the app commit text held by in-progress editors (the presenter-notes
/// pane registers `'notes'`, the canvas text editor `'canvas_text'`) before
/// undo, save, close, quit and session swaps.
///
/// An editor registers a flusher while it is mounted; [flushAll] runs them
/// all, synchronously.
final class EditorFlush {
  final _flushers = <String, void Function()>{};
  bool _flushing = false;

  /// Registers [flush] under [key], replacing any flusher already there.
  void register(String key, void Function() flush) => _flushers[key] = flush;

  /// Removes the flusher under [key]. With [ifCurrent], only when that is
  /// the registered flusher (compared with `==`, so a method tear-off
  /// matches), so a stale editor cannot remove its replacement's.
  void unregister(String key, {void Function()? ifCurrent}) {
    if (ifCurrent != null && _flushers[key] != ifCurrent) return;
    _flushers.remove(key);
  }

  bool isRegistered(String key) => _flushers.containsKey(key);

  /// Runs every registered flusher now. Never throws: a flusher that throws
  /// is reported to [FlutterError.reportError] and the others still run. A
  /// call made from inside a flusher does nothing (the outer call is already
  /// flushing). Flushers unregistered by an earlier one in the same pass are
  /// skipped; ones registered during the pass run next time.
  void flushAll() {
    if (_flushing) return;
    _flushing = true;
    try {
      for (final MapEntry(:key, value: flush) in [..._flushers.entries]) {
        if (_flushers[key] != flush) continue;
        try {
          flush();
        } on Object catch (e, st) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: e,
              stack: st,
              library: 'freenote',
              context: ErrorDescription('while flushing editor "$key"'),
            ),
          );
        }
      }
    } finally {
      _flushing = false;
    }
  }
}
