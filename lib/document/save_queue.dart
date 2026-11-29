import 'dart:async';

/// Runs jobs one at a time, in the order they were submitted. Manual saves,
/// autosaves and recovery writes all go through one queue, so a file never
/// sees interleaved writes and a later job observes the effects of earlier
/// ones.
final class SaveQueue {
  Future<void> _tail = Future.value();

  /// Runs [job] after every earlier job has finished. A job that throws
  /// completes its own future with the error and does not block the queue.
  Future<T> run<T>(Future<T> Function() job) {
    final done = Completer<T>();
    final previous = _tail;
    _tail = done.future.then((_) {}, onError: (_) {});
    previous.then((_) async {
      try {
        done.complete(await job());
      } catch (e, st) {
        done.completeError(e, st);
      }
    });
    return done.future;
  }
}
