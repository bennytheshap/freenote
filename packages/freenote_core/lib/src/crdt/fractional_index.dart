const _digits =
    '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';

/// Returns a key strictly between [before] and [after] by [String.compareTo].
///
/// A `null` bound is an open end. Keys use the base-62 alphabet `0-9A-Za-z`
/// and never end in `'0'`, so a key always fits between any two keys.
/// Throws [ArgumentError] if [before] is not less than [after].
String keyBetween(String? before, String? after) {
  if (before != null && after != null && before.compareTo(after) >= 0) {
    throw ArgumentError('before ($before) must sort before after ($after)');
  }
  return _midpoint(before ?? '', after);
}

/// Midpoint of fractions [a] < [b] (b null = unbounded), no trailing zeros.
String _midpoint(String a, String? b) {
  if (b != null) {
    // Common prefix, treating missing digits of a as '0'.
    var n = 0;
    while (n < b.length && (n < a.length ? a[n] : '0') == b[n]) {
      n++;
    }
    if (n > 0) {
      return b.substring(0, n) +
          _midpoint(n < a.length ? a.substring(n) : '', b.substring(n));
    }
  }
  final digitA = a.isEmpty ? 0 : _digits.indexOf(a[0]);
  final digitB = b == null ? _digits.length : _digits.indexOf(b[0]);
  if (digitB - digitA > 1) {
    return _digits[(digitA + digitB) ~/ 2];
  }
  if (b != null && b.length > 1) {
    return b[0];
  }
  return _digits[digitA] + _midpoint(a.isEmpty ? '' : a.substring(1), null);
}
