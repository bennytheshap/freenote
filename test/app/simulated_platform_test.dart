import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../flutter_test_config.dart';

/// The opt-in `FREENOTE_TEST_PLATFORM` switch in `flutter_test_config.dart`.
void main() {
  test('maps the define to a platform', () {
    expect(simulatedPlatformFor(''), isNull);
    expect(simulatedPlatformFor('linux'), TargetPlatform.linux);
    expect(simulatedPlatformFor('windows'), TargetPlatform.windows);
    expect(simulatedPlatformFor('macos'), TargetPlatform.macOS);
    expect(() => simulatedPlatformFor('linx'), throwsArgumentError);
  });

  testWidgets('every widget test starts on the simulated platform', (t) async {
    final simulated = simulatedPlatform;
    if (simulated == null) {
      expect(debugDefaultTargetPlatformOverride, isNull);
    } else {
      expect(defaultTargetPlatform, simulated);
    }
  });

  test('plain tests start on the simulated platform too', () {
    expect(debugDefaultTargetPlatformOverride, simulatedPlatform);
  });

  testWidgets('a test that sets its own platform still wins', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.fuchsia;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(defaultTargetPlatform, TargetPlatform.fuchsia);
  });

  testWidgets('a variant still wins', (t) async {
    expect(defaultTargetPlatform, TargetPlatform.android);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('the next test starts on the simulated platform again', (
    t,
  ) async {
    expect(debugDefaultTargetPlatformOverride, simulatedPlatform);
  });
}
