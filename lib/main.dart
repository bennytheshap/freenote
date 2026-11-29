import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' show writeFileAtomically;
import 'package:macos_ui/macos_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/app_state.dart';
import 'app/scope.dart';
import 'document/autosave.dart';
import 'document/document_io.dart';
import 'document/file_dialogs.dart';
import 'document/mac_atomic_writer.dart';
import 'document/mac_bookmark_store.dart';
import 'document/recent_files.dart';
import 'shell/alerts.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isMacOS) {
    await const MacosWindowUtilsConfig(
      toolbarStyle: NSWindowToolbarStyle.unified,
    ).apply();
  }
  final navigatorKey = GlobalKey<NavigatorState>();
  final services = await createServices(navigatorKey: navigatorKey);
  runApp(
    FreenoteApp(
      navigatorKey: navigatorKey,
      state: await createAppState(services),
    ),
  );
}

/// Builds every service in one place. The optional arguments let tests
/// substitute the file dialogs and point storage somewhere disposable:
/// [supportDirectory] holds the `Autosave` recovery folder (default: the app
/// support directory, inside the container when sandboxed), [prefs] and
/// [bookmarks] back the recent files list, and [navigatorKey] must be the
/// key given to [FreenoteApp] so alerts can find the navigator.
Future<AppServices> createServices({
  FileDialogs? dialogs,
  Directory? supportDirectory,
  SharedPreferencesAsync? prefs,
  BookmarkStore? bookmarks,
  GlobalKey<NavigatorState>? navigatorKey,
}) async {
  final support = supportDirectory ?? await getApplicationSupportDirectory();
  final recovery = RecoveryStore(Directory(p.join(support.path, 'Autosave')));
  // Sandboxed macOS needs security-scoped bookmarks to reopen recent files.
  final recents = RecentFiles(
    prefs: prefs ?? SharedPreferencesAsync(),
    bookmarks:
        bookmarks ??
        (Platform.isMacOS
            ? MacBookmarkStore()
            : const PlainPathBookmarkStore()),
  );
  await recents.load();
  return AppServices(
    // Sandboxed macOS can't create the sibling temp file the Dart writer
    // uses next to a user-chosen document; the native writer can.
    io: DocumentIo(
      write: Platform.isMacOS ? MacAtomicWriter().write : writeFileAtomically,
    ),
    dialogs: dialogs ?? const FileSelectorDialogs(),
    alerts: navigatorKey == null
        ? const SilentAlertPresenter()
        : MacosAlertPresenter(navigatorKey),
    recovery: recovery,
    recents: recents,
  );
}

/// After a crash, reopens the newest autosaved untitled document; otherwise
/// there is no session, and the start view shows until New or Open creates
/// one.
Future<AppState> createAppState(AppServices services) async {
  final recovered = await recoverSession(services.recovery!, services.io);
  return AppState(session: recovered, services: services);
}
