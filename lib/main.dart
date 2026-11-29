import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

import 'app/app.dart';
import 'app/app_state.dart';
import 'app/scope.dart';
import 'shell/alerts.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isMacOS) {
    await const MacosWindowUtilsConfig(
      toolbarStyle: NSWindowToolbarStyle.unified,
    ).apply();
  }
  // Services are built in one place; Task 14 turns this into createServices.
  final navigatorKey = GlobalKey<NavigatorState>();
  final services = AppServices(alerts: MacosAlertPresenter(navigatorKey));
  // No session: the start view shows until New or Open creates one.
  runApp(
    FreenoteApp(
      navigatorKey: navigatorKey,
      state: AppState(services: services),
    ),
  );
}
