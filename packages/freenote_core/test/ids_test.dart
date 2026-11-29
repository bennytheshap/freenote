import 'package:freenote_core/freenote_core.dart';
import 'package:test/test.dart';

void main() {
  test('newObjectId is 26 base32 chars and unique', () {
    final ids = {for (var i = 0; i < 10000; i++) newObjectId()};
    expect(ids.length, 10000);
    expect(
      ids.every((s) => RegExp(r'^[0-9A-HJKMNP-TV-Z]{26}$').hasMatch(s)),
      isTrue,
    );
  });

  test('newActorId uses the same format', () {
    expect(newActorId(), matches(RegExp(r'^[0-9A-HJKMNP-TV-Z]{26}$')));
  });
}
