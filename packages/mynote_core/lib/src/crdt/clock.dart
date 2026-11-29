import 'package:meta/meta.dart';

import '../ids.dart';

/// A Lamport timestamp: orders by [counter], then by [actor].
@immutable
final class OpStamp implements Comparable<OpStamp> {
  const OpStamp(this.counter, this.actor);

  /// Parses the `[counter, actor]` form produced by [toJson].
  factory OpStamp.fromJson(List<dynamic> json) =>
      OpStamp(json[0] as int, json[1] as ActorId);

  final int counter;
  final ActorId actor;

  List<Object> toJson() => [counter, actor];

  @override
  int compareTo(OpStamp other) {
    final c = counter.compareTo(other.counter);
    return c != 0 ? c : actor.compareTo(other.actor);
  }

  @override
  bool operator ==(Object other) =>
      other is OpStamp && other.counter == counter && other.actor == actor;

  @override
  int get hashCode => Object.hash(counter, actor);

  @override
  String toString() => 'OpStamp($counter, $actor)';
}

/// A Lamport clock for a single actor.
final class LamportClock {
  LamportClock(this.actor, {this._counter = 0});

  final ActorId actor;
  int _counter;

  /// Advances the clock and returns the new stamp.
  OpStamp tick() => OpStamp(++_counter, actor);

  /// Moves the clock past a stamp seen from another actor.
  void observe(OpStamp s) {
    if (s.counter > _counter) _counter = s.counter;
  }
}
