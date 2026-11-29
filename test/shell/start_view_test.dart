import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/document/document_io.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/recent_files.dart';
import 'package:freenote/shell/start_view.dart';
import 'package:macos_ui/macos_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/fakes.dart';

void main() {
  late Directory dir;
  late FakeFileDialogs dialogs;
  late RecentFiles recents;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    dir = Directory.systemTemp.createTempSync('freenote_start_view');
    dialogs = FakeFileDialogs();
    recents = RecentFiles(
      prefs: SharedPreferencesAsync(),
      bookmarks: FakeBookmarkStore(),
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter/menu'),
          (_) async => null,
        );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  AppState makeApp() => AppState.forTest(
    null,
    services: AppServices(
      dialogs: dialogs,
      alerts: RecordingAlerts(),
      recents: recents,
    ),
  );

  Future<String> makeFile(String name) async {
    final path = p.join(dir.path, name);
    final s = DocumentSession.untitled();
    await DocumentIo().save(s.toDocument(), path);
    s.dispose();
    return path;
  }

  /// Real file IO needs real time; its continuations need pumps.
  Future<void> until(WidgetTester t, bool Function() done) async {
    for (var i = 0; i < 80 && !done(); i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump(const Duration(milliseconds: 1));
    }
  }

  /// macos_window_utils schedules zero-length timers; fire them.
  Future<void> settle(WidgetTester t) async {
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 1));
  }

  Future<AppState> pumpStart(WidgetTester t) async {
    t.view.physicalSize = const Size(1200, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = makeApp();
    addTearDown(app.dispose);
    await t.pumpWidget(FreenoteApp(state: app));
    await settle(t);
    expect(find.byType(StartView), findsOneWidget);
    return app;
  }

  final plain = TargetPlatformVariant({
    TargetPlatform.linux,
    TargetPlatform.windows,
  });

  group('plain start view (Windows / Linux)', () {
    testWidgets('uses no macOS window chrome', (t) async {
      await pumpStart(t);
      expect(find.byKey(const Key('plain_start_view')), findsOneWidget);
      expect(find.byType(MacosWindow), findsNothing);
      expect(find.byType(MacosScaffold), findsNothing);
      expect(find.byType(ContentArea), findsNothing);
      expect(find.byType(MacosWindowScope), findsNothing);
    }, variant: plain);

    testWidgets('fills the window with the theme canvas colour', (t) async {
      await pumpStart(t);
      final box = t.widget<ColoredBox>(
        find.byKey(const Key('plain_start_view')),
      );
      final context = t.element(find.byType(StartView));
      expect(box.color, MacosTheme.of(context).canvasColor);
      // Below the in-window menu bar, edge to edge.
      final size = t.getSize(find.byKey(const Key('plain_start_view')));
      expect(size.width, 1200);
      expect(size.height, greaterThan(700));
    }, variant: plain);

    testWidgets('New creates a document', (t) async {
      final app = await pumpStart(t);
      await t.tap(find.text('New'));
      await settle(t);
      expect(app.session, isNotNull);
      expect(find.byType(StartView), findsNothing);
    }, variant: plain);

    testWidgets('Open… opens the chosen file', (t) async {
      final path = (await t.runAsync(() => makeFile('Deck.freenote')))!;
      dialogs.openAnswers.add(path);
      final app = await pumpStart(t);
      await t.tap(find.text('Open…'));
      await until(t, () => app.session != null);
      await settle(t);
      expect(app.session?.path, path);
    }, variant: plain);

    testWidgets('lists recents and opens one on tap', (t) async {
      final path = (await t.runAsync(() => makeFile('Talk.freenote')))!;
      await t.runAsync(() => recents.add(path));
      final app = await pumpStart(t);
      expect(find.text('Recent'), findsOneWidget);
      await t.tap(find.text('Talk'));
      await until(t, () => app.session != null);
      await settle(t);
      expect(app.session?.path, path);
    }, variant: plain);
  });

  group('macOS start view', () {
    testWidgets('keeps the MacosWindow / MacosScaffold chrome', (t) async {
      final app = await pumpStart(t);
      expect(find.byKey(const Key('plain_start_view')), findsNothing);
      expect(find.byType(MacosWindow), findsOneWidget);
      expect(find.byType(MacosScaffold), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
      expect(find.text('Open…'), findsOneWidget);
      await t.tap(find.text('New'));
      await settle(t);
      expect(app.session, isNotNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  });
}
