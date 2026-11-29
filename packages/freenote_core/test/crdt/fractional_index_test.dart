import 'package:freenote_core/freenote_core.dart';
import 'package:test/test.dart';

void main() {
  test('between nulls', () => expect(keyBetween(null, null), isNotEmpty));

  test('strictly between', () {
    final a = keyBetween(null, null), b = keyBetween(a, null);
    final m = keyBetween(a, b);
    expect(a.compareTo(m) < 0 && m.compareTo(b) < 0, isTrue);
  });

  test('1000 inserts at front stay ordered', () {
    var first = keyBetween(null, null);
    final keys = [first];
    for (var i = 0; i < 1000; i++) {
      first = keyBetween(null, first);
      keys.insert(0, first);
    }
    expect([...keys]..sort(), keys);
    expect(keys.toSet().length, keys.length);
  });

  test('1000 inserts at end stay ordered', () {
    var last = keyBetween(null, null);
    final keys = [last];
    for (var i = 0; i < 1000; i++) {
      last = keyBetween(last, null);
      keys.add(last);
    }
    expect([...keys]..sort(), keys);
    expect(keys.toSet().length, keys.length);
  });

  test('1000 repeated bisections toward a and toward b stay ordered', () {
    final a = keyBetween(null, null), b = keyBetween(a, null);
    var hi = b;
    for (var i = 0; i < 1000; i++) {
      final m = keyBetween(a, hi);
      expect(a.compareTo(m) < 0 && m.compareTo(hi) < 0, isTrue);
      hi = m;
    }
    var lo = a;
    for (var i = 0; i < 1000; i++) {
      final m = keyBetween(lo, b);
      expect(lo.compareTo(m) < 0 && m.compareTo(b) < 0, isTrue);
      lo = m;
    }
  });

  test('keys never end in 0', () {
    var k = keyBetween(null, null);
    for (var i = 0; i < 200; i++) {
      k = keyBetween(null, k);
      expect(k.endsWith('0'), isFalse);
    }
  });

  test('rejects inverted bounds', () {
    expect(() => keyBetween('b', 'a'), throwsArgumentError);
    expect(() => keyBetween('a', 'a'), throwsArgumentError);
  });
}
