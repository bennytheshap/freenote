import 'dart:ui' show Offset;

/// Counts consecutive clicks (1 = single, 2 = double, ...) from pointer-down
/// timestamps and positions, since a raw `Listener` reports no click count.
///
/// A press continues the run when it comes at most [interval] after the
/// previous one and at most [slop] logical pixels from it; otherwise it
/// starts a new run at 1.
final class ClickCounter {
  ClickCounter({
    this.interval = const Duration(milliseconds: 300),
    this.slop = 6,
  });

  final Duration interval;
  final double slop;

  Duration? _last;
  Offset _lastPosition = Offset.zero;
  int _count = 0;

  /// Records a press at [timestamp] and [position]; returns its click count.
  int register(Duration timestamp, Offset position) {
    final last = _last;
    final continues =
        last != null &&
        timestamp - last <= interval &&
        timestamp >= last &&
        (position - _lastPosition).distance <= slop;
    _count = continues ? _count + 1 : 1;
    _last = timestamp;
    _lastPosition = position;
    return _count;
  }

  /// Forgets the run, so the next press counts 1.
  void reset() {
    _last = null;
    _count = 0;
  }
}
