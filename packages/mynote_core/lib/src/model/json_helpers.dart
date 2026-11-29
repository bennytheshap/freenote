// Internal JSON reading helpers for the model classes. Not exported.
//
// Every helper throws [FormatException] (never a TypeError) on a value of the
// wrong shape, so callers can treat malformed input uniformly.
import 'package:collection/collection.dart';

const deepEquality = DeepCollectionEquality();

Never badShape(String what, Object? value) =>
    throw FormatException('Expected $what, got ${value.runtimeType}: $value');

Map<String, Object?> asMap(Object? v, String what) =>
    v is Map<String, Object?> ? v : badShape(what, v);

List<Object?> asList(Object? v, String what) =>
    v is List<Object?> ? v : badShape(what, v);

String asString(Object? v, String what) => v is String ? v : badShape(what, v);

bool asBool(Object? v, String what) => v is bool ? v : badShape(what, v);

double asDouble(Object? v, String what) =>
    v is num ? v.toDouble() : badShape(what, v);

int asInt(Object? v, String what) => switch (v) {
  int() => v,
  double() when v == v.truncateToDouble() && v.isFinite => v.toInt(),
  _ => badShape(what, v),
};

/// The value at [key], which must be present.
Object? field(Map<String, Object?> json, String key, String what) =>
    json.containsKey(key)
    ? json[key]
    : throw FormatException('Missing "$key" in $what: $json');

/// [parse] of the value at [key], or null when it is absent or null.
T? optional<T>(
  Map<String, Object?> json,
  String key,
  T Function(Object?) parse,
) {
  final v = json[key];
  return v == null ? null : parse(v);
}

/// The entries of [json] whose keys are not in [known].
Map<String, Object?> unknownOf(Map<String, Object?> json, Set<String> known) =>
    {
      for (final MapEntry(:key, :value) in json.entries)
        if (!known.contains(key)) key: value,
    };

/// Splits a one-key union `{"<variant>": value}` into its key and value.
(String, Object?) oneKeyUnion(Object? v, String what) {
  final m = asMap(v, what);
  if (m.length != 1) {
    throw FormatException('Expected exactly one variant key in $what: $m');
  }
  final MapEntry(:key, :value) = m.entries.single;
  return (key, value);
}

/// The enum value whose JSON name is [v].
T enumByName<T extends Enum>(
  List<T> values,
  String Function(T) name,
  Object? v,
  String what,
) {
  for (final e in values) {
    if (name(e) == v) return e;
  }
  return badShape(what, v);
}

int unknownHash(Map<String, Object?> unknown) => deepEquality.hash(unknown);

bool sameUnknown(Map<String, Object?> a, Map<String, Object?> b) =>
    deepEquality.equals(a, b);
