import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// The platform requested with `--dart-define=FREENOTE_TEST_PLATFORM=...`
/// (`linux`, `windows` or `macos`); empty when not given.
const _requested = String.fromEnvironment('FREENOTE_TEST_PLATFORM');

/// Maps [name] to a [TargetPlatform], or null when [name] is empty.
///
/// Throws on an unknown name so a typo cannot silently run the host default.
TargetPlatform? simulatedPlatformFor(String name) => switch (name) {
  '' => null,
  'linux' => TargetPlatform.linux,
  'windows' => TargetPlatform.windows,
  'macos' => TargetPlatform.macOS,
  _ => throw ArgumentError.value(
    name,
    'FREENOTE_TEST_PLATFORM',
    'expected linux, windows or macos',
  ),
};

/// The platform the whole suite simulates, or null for the host default.
///
/// Tests that are inherently macOS-only read this to skip themselves with a
/// reason when another platform is simulated.
final TargetPlatform? simulatedPlatform = simulatedPlatformFor(_requested);

/// Opt-in switch so a macOS host can exercise the Windows / Linux code paths
/// (PlainShell, the in-window menu bar, Ctrl shortcuts, the plain start view)
/// for the whole suite:
///
///     flutter test --dart-define=FREENOTE_TEST_PLATFORM=linux
///     flutter test --dart-define=FREENOTE_TEST_PLATFORM=windows
///
/// Without the define nothing changes. With it, every test starts with
/// [debugDefaultTargetPlatformOverride] set to the requested platform; a test
/// that sets its own override still wins, since it assigns later. The
/// override is cleared just before the framework's end-of-test invariant
/// check, which would otherwise report it as leaked.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final platform = simulatedPlatform;
  if (platform != null) {
    _SimulatedPlatformBinding();
    setUp(() => debugDefaultTargetPlatformOverride = platform);
    tearDown(() => debugDefaultTargetPlatformOverride = null);
  }
  await testMain();
}

/// Clears the simulated override before [postTest] verifies that no
/// foundation debug variable leaked out of the test.
class _SimulatedPlatformBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  void postTest() {
    debugDefaultTargetPlatformOverride = null;
    super.postTest();
  }
}
