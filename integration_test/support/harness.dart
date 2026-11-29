import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/document/recent_files.dart';
import 'package:freenote/main.dart' as app_main;
import 'package:shared_preferences/shared_preferences.dart';

import '../../test/support/fakes.dart';

/// Starts the app the way `main` does, against a throwaway support directory,
/// in-memory preferences and plain-path bookmarks (a temp path needs no
/// user-granted access, so the real security-scoped store is not involved).
///
/// The app is pinned to the resumed lifecycle state first (see
/// [pinAppResumed]), so the synthetic key events the tests send reach it
/// whether or not its window is frontmost.
Future<AppState> launch(
  WidgetTester t, {
  required Directory support,
  required FakeFileDialogs dialogs,
  Size? surfaceSize,
}) async {
  _applySimulatedPlatform();
  pinAppResumed(t.binding);
  final key = GlobalKey<NavigatorState>();
  final services = await app_main.createServices(
    dialogs: dialogs,
    supportDirectory: support,
    prefs: SharedPreferencesAsync(),
    bookmarks: const PlainPathBookmarkStore(),
    navigatorKey: key,
  );
  final state = await app_main.createAppState(services);
  if (surfaceSize != null) {
    await t.binding.setSurfaceSize(surfaceSize);
    addTearDown(() => t.binding.setSurfaceSize(null));
  }
  await t.pumpWidget(FreenoteApp(navigatorKey: key, state: state));
  await t.pump(const Duration(milliseconds: 150));
  return state;
}

/// `--dart-define=FREENOTE_TEST_PLATFORM=linux|windows` runs the flows with
/// the Windows / Linux UI (PlainShell, in-window menu bar, Ctrl shortcuts,
/// plain start view) on whatever host the tests run on, e.g. to rehearse the
/// Linux CI smoke job on a Mac. Native services (file writer, bookmarks)
/// still follow the real host. Without the define nothing changes.
const _simulated = String.fromEnvironment('FREENOTE_TEST_PLATFORM');

void _applySimulatedPlatform() {
  final platform = switch (_simulated) {
    '' => null,
    'linux' => TargetPlatform.linux,
    'windows' => TargetPlatform.windows,
    'macos' => TargetPlatform.macOS,
    _ => throw ArgumentError.value(_simulated, 'FREENOTE_TEST_PLATFORM'),
  };
  if (platform == null) return;
  debugDefaultTargetPlatformOverride = platform;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
}

/// Makes the app behave as the active app for the rest of the test run.
///
/// On desktop, Flutter's [FocusManager] parks primary focus on its root
/// scope whenever the app goes inactive (its window stops being key: the
/// test runner could not bring it to the front, or the user or another
/// process activated a different app mid-run), and restores it on resume.
/// While parked, key events dispatch to the root scope, which has no
/// ancestors: the app's [Shortcuts] never see them, so a synthetic Cmd+S or
/// Cmd+W is silently dropped and the test times out waiting for its effect.
/// Real keystrokes can't reach an inactive window, so this only bites
/// synthetic events.
///
/// The tests don't exercise lifecycle behaviour, so this stops the binding
/// from hearing the platform's lifecycle messages and moves it to resumed.
void pinAppResumed(WidgetsBinding binding) {
  SystemChannels.lifecycle.setMessageHandler((_) async => null);
  // Step through the states a real resume would, so lifecycle listeners
  // (the app's exit guard) see only valid transitions.
  const toResumed = [
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ];
  final current = binding.lifecycleState;
  final from = current == null || current == AppLifecycleState.detached
      ? toResumed.length - 1
      : toResumed.indexOf(current) + 1;
  for (var i = from; i < toResumed.length; i++) {
    binding.handleAppLifecycleStateChanged(toResumed[i]);
  }
}

/// Presses [key] with Cmd on macOS or Ctrl elsewhere (and optionally Shift
/// or Alt), through the real key event path, so the app's Shortcuts map
/// dispatches it. The modifier follows [defaultTargetPlatform], the same
/// source the app's shortcut table is built from.
Future<void> chord(
  WidgetTester t,
  LogicalKeyboardKey key, {
  bool shift = false,
  bool alt = false,
}) async {
  // Fail here, with the reason, rather than as a timeout further on.
  expect(
    FocusManager.instance.primaryFocus,
    isNot(same(FocusManager.instance.rootScope)),
    reason:
        'focus is parked on the root scope, so no Shortcuts would see the '
        'key; is the app lifecycle pinned (pinAppResumed)?',
  );
  final primary = defaultTargetPlatform == TargetPlatform.macOS
      ? LogicalKeyboardKey.meta
      : LogicalKeyboardKey.control;
  await t.sendKeyDownEvent(primary);
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shift);
  if (alt) await t.sendKeyDownEvent(LogicalKeyboardKey.alt);
  await t.sendKeyEvent(key);
  if (alt) await t.sendKeyUpEvent(LogicalKeyboardKey.alt);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shift);
  await t.sendKeyUpEvent(primary);
  await t.pump(const Duration(milliseconds: 200));
}

/// Pumps until [done] holds, for up to about ten seconds.
Future<void> waitFor(WidgetTester t, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  expect(done(), isTrue, reason: 'condition not reached in time');
}
