import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
// ThemeMode lives in the material library and macos_ui does not re-export it.
// Import just the enum so the app never pulls in material.dart.
// ignore: implementation_imports
import 'package:flutter/src/material/app.dart' show ThemeMode;
import 'package:macos_ui/macos_ui.dart';

import '../commands/commands.dart';
import '../commands/menus.dart';
import '../shell/editor_window.dart';
import '../shell/recents_list.dart';
import '../shell/start_view.dart';
import 'app_state.dart';
import 'scope.dart';
import 'theme.dart';

class FreenoteApp extends StatelessWidget {
  const FreenoteApp({super.key, this.home, this.state, this.navigatorKey});

  /// The root widget. Defaults to the editor window when the state has a
  /// session, else the start view.
  final Widget? home;

  /// When given, [home] gets the scope, menus and shortcuts.
  final AppState? state;

  /// The root navigator's key; the alert presenter shows its dialogs here.
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  Widget build(BuildContext context) {
    final state = this.state;
    final app = MacosApp(
      theme: FreenoteTheme.light(),
      themeMode: ThemeMode.light,
      navigatorKey: navigatorKey,
      navigatorObservers: [?_modalObserver(state)],
      debugShowCheckedModeBanner: false,
      title: 'Freenote',
      builder: state == null
          ? null
          : (context, child) => FreenoteShortcuts(
              commands: FreenoteCommands(state),
              platform: defaultTargetPlatform,
              autofocus: false,
              child: child ?? const SizedBox.shrink(),
            ),
      // Menus go inside the route: the in-window bar needs its Overlay.
      home: state == null
          ? (home ?? const SizedBox.shrink())
          : buildMenus(
              commands: FreenoteCommands(state),
              platform: defaultTargetPlatform,
              shortcuts: false, // installed above the Navigator, below
              child: home ?? const _Root(),
            ),
    );
    if (state == null) return app;
    return FreenoteScope(
      state: state,
      child: _ExitGuard(state: state, child: app),
    );
  }
}

final _observers = Expando<NavigatorObserver>();

/// One observer per state, so rebuilding the app does not swap it.
NavigatorObserver? _modalObserver(AppState? state) =>
    state == null ? null : _observers[state] ??= _ModalObserver(state);

/// Tells [AppState] when a dialog, sheet or popup menu covers the window
/// (any [PopupRoute] on the root navigator: the alert presenter's dialogs
/// and widget tests' dialogs alike), so commands can stand down meanwhile.
class _ModalObserver extends NavigatorObserver {
  _ModalObserver(this.state);

  final AppState state;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) state.modalShown();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) state.modalHidden();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) state.modalHidden();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute is PopupRoute) state.modalHidden();
    if (newRoute is PopupRoute) state.modalShown();
  }
}

/// Runs the quit flow when the platform asks the app to exit (Cmd+Q, the
/// app menu, logout), cancelling the exit if the user cancels.
class _ExitGuard extends StatefulWidget {
  const _ExitGuard({required this.state, required this.child});

  final AppState state;
  final Widget child;

  @override
  State<_ExitGuard> createState() => _ExitGuardState();
}

class _ExitGuardState extends State<_ExitGuard> {
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(
      onExitRequested: () async => await widget.state.prepareToQuit()
          ? AppExitResponse.exit
          : AppExitResponse.cancel,
    );
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Picks the editor or the start view from the current session.
class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) =>
      FreenoteScope.of(context).session == null
      ? StartView(recentsBuilder: (_) => const RecentsList())
      : const EditorWindow();
}
