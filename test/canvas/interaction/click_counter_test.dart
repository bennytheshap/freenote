import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/canvas/interaction/click_counter.dart';

void main() {
  test('counts quick clicks close together', () {
    final k = ClickCounter();
    expect(k.register(Duration.zero, Offset.zero), 1);
    expect(
      k.register(const Duration(milliseconds: 200), const Offset(3, 3)),
      2,
    );
    expect(k.register(const Duration(milliseconds: 400), Offset.zero), 3);
  });

  test('resets after 300 ms or 6 px, and on reset', () {
    final k = ClickCounter();
    expect(k.register(Duration.zero, Offset.zero), 1);
    expect(k.register(const Duration(milliseconds: 301), Offset.zero), 1);
    expect(
      k.register(const Duration(milliseconds: 400), const Offset(7, 0)),
      1,
    );
    expect(
      k.register(const Duration(milliseconds: 500), const Offset(7, 0)),
      2,
    );
    k.reset();
    expect(
      k.register(const Duration(milliseconds: 550), const Offset(7, 0)),
      1,
    );
  });

  test('exactly 300 ms and 6 px still count', () {
    final k = ClickCounter();
    expect(k.register(Duration.zero, Offset.zero), 1);
    expect(
      k.register(const Duration(milliseconds: 300), const Offset(6, 0)),
      2,
    );
  });
}
