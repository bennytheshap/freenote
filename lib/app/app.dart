import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
// ThemeMode lives in the material library and macos_ui does not re-export it.
// Import just the enum so the app never pulls in material.dart.
// ignore: implementation_imports
import 'package:flutter/src/material/app.dart' show ThemeMode;
import 'package:macos_ui/macos_ui.dart';

import '../commands/commands.dart';
import '../commands/menus.dart';
import 'app_state.dart';
import 'scope.dart';
import 'theme.dart';

class FreenoteApp extends StatelessWidget {
  const FreenoteApp({
    super.key,
    required this.home,
    this.state,
    this.services = const AppServices(),
  });

  final Widget home;

  /// When given, [home] gets the scope, menus and shortcuts.
  final AppState? state;
  final AppServices services;

  @override
  Widget build(BuildContext context) {
    final state = this.state;
    final app = MacosApp(
      theme: FreenoteTheme.light(),
      themeMode: ThemeMode.light,
      debugShowCheckedModeBanner: false,
      title: 'Freenote',
      // Menus go inside the route: the in-window bar needs its Overlay.
      home: state == null
          ? home
          : buildMenus(
              commands: FreenoteCommands(state),
              platform: defaultTargetPlatform,
              child: home,
            ),
    );
    if (state == null) return app;
    return FreenoteScope(state: state, services: services, child: app);
  }
}
