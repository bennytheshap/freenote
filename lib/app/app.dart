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
      debugShowCheckedModeBanner: false,
      title: 'Freenote',
      // Menus go inside the route: the in-window bar needs its Overlay.
      home: state == null
          ? (home ?? const SizedBox.shrink())
          : buildMenus(
              commands: FreenoteCommands(state),
              platform: defaultTargetPlatform,
              child: home ?? const _Root(),
            ),
    );
    if (state == null) return app;
    return FreenoteScope(state: state, child: app);
  }
}

/// Picks the editor or the start view from the current session.
class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) =>
      FreenoteScope.of(context).session == null
      ? const StartView()
      : const EditorWindow();
}
