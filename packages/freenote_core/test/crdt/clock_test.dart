import 'package:freenote_core/freenote_core.dart';
import 'package:test/test.dart';

void main() {
  test('tick increments; observe jumps past remote', () {
    final c = LamportClock('A');
    expect(c.tick(), OpStamp(1, 'A'));
    c.observe(OpStamp(10, 'B'));
    expect(c.tick(), OpStamp(11, 'A'));
  });

  test('observe of an older stamp does not move the clock back', () {
    final c = LamportClock('A', counter: 5);
    c.observe(OpStamp(2, 'B'));
    expect(c.tick(), OpStamp(6, 'A'));
  });

  test('OpStamp orders by counter then actor', () {
    expect(OpStamp(2, 'A').compareTo(OpStamp(1, 'Z')), greaterThan(0));
    expect(OpStamp(1, 'B').compareTo(OpStamp(1, 'A')), greaterThan(0));
  });

  test('OpStamp equality and hashCode', () {
    expect(OpStamp(1, 'A'), OpStamp(1, 'A'));
    expect(OpStamp(1, 'A').hashCode, OpStamp(1, 'A').hashCode);
    expect(OpStamp(1, 'A'), isNot(OpStamp(1, 'B')));
  });

  test('OpStamp json round-trip', () {
    expect(OpStamp.fromJson(OpStamp(5, 'X').toJson()), OpStamp(5, 'X'));
    expect(OpStamp(5, 'X').toJson(), [5, 'X']);
  });
}
