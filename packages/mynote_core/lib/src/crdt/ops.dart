import '../ids.dart';
import 'clock.dart';

/// Reserved key: `true` when the node is deleted (tombstoned).
const kDeleted = r'$deleted';

/// Reserved key: `{"parent": ObjectId, "list": String, "key": String}`, or
/// `null` for a root node.
const kPosition = r'$position';

/// A single CRDT operation on one node.
sealed class Op {
  const Op();

  OpStamp get stamp;
  ObjectId get target;

  Map<String, Object?> toJson();

  /// Parses the form produced by [toJson]. Throws [FormatException] on
  /// unknown or malformed input.
  static Op fromJson(Map<String, Object?> json) {
    try {
      final stamp = OpStamp.fromJson(json['stamp'] as List);
      final id = json['id'] as ObjectId;
      return switch (json['op']) {
        'create' => CreateNode(stamp, id, json['type'] as String),
        'set' => SetProp(stamp, id, json['key'] as String, json['value']),
        final other => throw FormatException('Unknown op: $other'),
      };
    } on FormatException {
      rethrow;
    } catch (e) {
      throw FormatException('Malformed op $json: $e');
    }
  }
}

/// Creates node [target] with a fixed [type].
final class CreateNode extends Op {
  const CreateNode(this.stamp, this.target, this.type);

  @override
  final OpStamp stamp;
  @override
  final ObjectId target;
  final String type;

  @override
  Map<String, Object?> toJson() => {
    'op': 'create',
    'id': target,
    'type': type,
    'stamp': stamp.toJson(),
  };

  @override
  String toString() => 'CreateNode($stamp, $target, $type)';
}

/// Sets property [key] of node [target] to [value] (last writer wins).
final class SetProp extends Op {
  /// [value] must be JSON-compatible (null, bool, finite num, String, List,
  /// Map with String keys); otherwise throws [ArgumentError]. It is stored as a deep,
  /// unmodifiable copy, so later changes to the argument have no effect.
  SetProp(this.stamp, this.target, this.key, Object? value)
    : value = _freeze(value);

  @override
  final OpStamp stamp;
  @override
  final ObjectId target;
  final String key;
  final Object? value;

  @override
  Map<String, Object?> toJson() => {
    'op': 'set',
    'id': target,
    'key': key,
    'value': value,
    'stamp': stamp.toJson(),
  };

  @override
  String toString() => 'SetProp($stamp, $target, $key, $value)';
}

Object? _freeze(Object? v) => switch (v) {
  double() when !v.isFinite => throw ArgumentError.value(
    v,
    'value',
    'not a finite number',
  ),
  null || bool() || num() || String() => v,
  List() => List<Object?>.unmodifiable(v.map(_freeze)),
  Map() => Map<String, Object?>.unmodifiable({
    for (final MapEntry(:key, :value) in v.entries)
      if (key is String)
        key: _freeze(value)
      else
        key: throw ArgumentError.value(key, 'value', 'map keys must be String'),
  }),
  _ => throw ArgumentError.value(v, 'value', 'not JSON-compatible'),
};
