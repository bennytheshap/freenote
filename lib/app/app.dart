import 'package:flutter/widgets.dart';
// ThemeMode lives in the material library and macos_ui does not re-export it.
// Import just the enum so the app never pulls in material.dart.
// ignore: implementation_imports
import 'package:flutter/src/material/app.dart' show ThemeMode;
import 'package:macos_ui/macos_ui.dart';

import 'theme.dart';

class FreenoteApp extends StatelessWidget {
  const FreenoteApp({super.key, required this.home});

  final Widget home;

  @override
  Widget build(BuildContext context) {
    return MacosApp(
      theme: FreenoteTheme.light(),
      themeMode: ThemeMode.light,
      debugShowCheckedModeBanner: false,
      title: 'Freenote',
      home: home,
    );
  }
}
