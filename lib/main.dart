import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

import 'app/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isMacOS) {
    await const MacosWindowUtilsConfig(
      toolbarStyle: NSWindowToolbarStyle.unified,
    ).apply();
  }
  runApp(
    const FreenoteApp(
      home: MacosWindow(child: Center(child: Text('Freenote'))),
    ),
  );
}
