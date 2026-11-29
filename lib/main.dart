import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'app/app_state.dart';
import 'app/scope.dart';
import 'document/autosave.dart';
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
  // Under the macOS sandbox this resolves inside the app container.
  final support = await getApplicationSupportDirectory();
  final recovery = RecoveryStore(Directory(p.join(support.path, 'Autosave')));
  final services = AppServices(
    alerts: MacosAlertPresenter(navigatorKey),
    recovery: recovery,
  );
  // After a crash, reopen the newest autosaved untitled document; otherwise
  // no session, and the start view shows until New or Open creates one.
  final recovered = await recoverSession(recovery, services.io);
  runApp(
    FreenoteApp(
      navigatorKey: navigatorKey,
      state: AppState(session: recovered, services: services),
    ),
  );
}
