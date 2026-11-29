import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/app/theme.dart';
import 'package:freenote/commands/commands.dart';
import 'package:freenote/commands/menus.dart';
import 'package:freenote/document/document_io.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/recent_files.dart';
import 'package:freenote/shell/alerts.dart';
import 'package:freenote_core/freenote_core.dart' hide Text;
import 'package:macos_ui/macos_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/fakes.dart';

void main() {
  late Directory dir;
  late FakeBookmarkStore store;
  late FakeFileDialogs dialogs;
  late RecordingAlerts alerts;
  late RecentFiles recents;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    dir = Directory.systemTemp.createTempSync('freenote_open_recent');
    store = FakeBookmarkStore();
    dialogs = FakeFileDialogs();
    alerts = RecordingAlerts();
    recents = RecentFiles(prefs: SharedPreferencesAsync(), bookmarks: store);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter/menu'),
          (_) async => null,
        );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  AppState makeApp([DocumentSession? s]) => AppState.forTest(
    s,
    services: AppServices(dialogs: dialogs, alerts: alerts, recents: recents),
  );

  Future<String> makeFile(String rel) async {
    final path = p.join(dir.path, rel);
    File(path).parent.createSync(recursive: true);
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

  void useWindow(WidgetTester t) {
    t.view.physicalSize = const Size(1200, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  void setPlatform(TargetPlatform p) {
    debugDefaultTargetPlatformOverride = p;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
  }

  group('AppState', () {
    test('openPath, saveAs and duplicate record recents', () async {
      final a = await makeFile('a.freenote');
      final app = makeApp();
      await app.openPath(a);
      expect(recents.items.map((f) => f.path), [a]);

      dialogs.saveAnswers.add(p.join(dir.path, 'b.freenote'));
      await app.saveAs();
      expect(recents.items.first.path, p.join(dir.path, 'b.freenote'));

      dialogs.saveAnswers.add(p.join(dir.path, 'c.freenote'));
      await app.duplicate();
      expect(recents.items.first.path, p.join(dir.path, 'c.freenote'));
      expect(recents.items, hasLength(3));
      app.dispose();
    });

    test('a failed or no-op open does not record', () async {
      final a = await makeFile('a.freenote');
      final app = makeApp();
      await app.openPath(p.join(dir.path, 'missing.freenote'));
      expect(recents.items, isEmpty);
      await app.openPath(a);
      await recents.clear();
      await app.openPath(a); // same file: no-op
      expect(recents.items, isEmpty);
      app.dispose();
    });

    test('closing the session releases its security scope', () async {
      final a = await makeFile('a.freenote');
      final app = makeApp();
      await app.openPath(a);
      expect(store.released, isEmpty);
      await app.close();
      expect(store.released, [a]);
      app.dispose();
    });

    test('swapping to another file releases the old scope', () async {
      final a = await makeFile('a.freenote');
      final b = await makeFile('b.freenote');
      final app = makeApp();
      await app.openPath(a);
      await app.openPath(b);
      expect(store.released, [a]);
      app.dispose();
    });

    test('openRecent resolves, opens and keeps the scope', () async {
      final a = await makeFile('a.freenote');
      final b = await makeFile('b.freenote');
      await recents.add(b);
      final app = makeApp();
      await app.openPath(a);
      await app.openRecent(recents.items.firstWhere((f) => f.path == b));
      expect(app.session!.path, b);
      expect(store.resolved, [b]);
      expect(store.released, [a]);
      app.dispose();
    });

    test('missing recent file is reported and removed', () async {
      final a = await makeFile('a.freenote');
      final talk = await makeFile('Talk.freenote');
      final app = makeApp();
      await app.openPath(a);
      await app.openPath(talk);
      await app.openPath(a);
      final session = app.session;
      final entry = recents.items.firstWhere((f) => f.path == talk);
      File(talk).deleteSync();
      await app.openRecent(entry);
      expect(alerts.notFounds, ['Talk']);
      expect(recents.items.map((f) => f.path), [a]);
      expect(identical(app.session, session), isTrue);
      expect(app.session!.path, a);
      app.dispose();
    });

    test('openRecent of the open file is a no-op', () async {
      final a = await makeFile('a.freenote');
      final app = makeApp();
      await app.openPath(a);
      final session = app.session;
      await app.openRecent(recents.items.first);
      expect(identical(app.session, session), isTrue);
      expect(store.released, isEmpty);
      app.dispose();
    });

    test('a refused swap releases the scope taken to resolve', () async {
      final b = await makeFile('b.freenote');
      await recents.add(b);
      final app = makeApp(DocumentSession.untitled());
      app.session!.edit('Add', (tx) => seedSlide(tx, Slide(id: '')));
      alerts.keepAnswers.add(KeepChoice.cancel);
      await app.openRecent(recents.items.first);
      expect(app.session!.path, isNull);
      expect(store.released, [b]);
      app.dispose();
    });

    test(
      'Save As onto the same file spelled differently keeps its scope',
      () async {
        final a = await makeFile('a.freenote');
        Directory(p.join(dir.path, 'sub')).createSync();
        final r = await DocumentIo().open(a, actor: newActorId());
        final app = makeApp(
          DocumentSession(
            r.document,
            path: p.join(dir.path, 'sub', '..', 'a.freenote'),
          ),
        );
        dialogs.saveAnswers.add(a);
        await app.saveAs();
        await Future<void>.delayed(Duration.zero);
        expect(app.session!.path, a);
        expect(store.released, isEmpty);
        app.dispose();
      },
    );
  });

  group('menus', () {
    Widget harness(AppState app, TargetPlatform p) => MacosApp(
      theme: FreenoteTheme.light(),
      home: buildMenus(
        commands: FreenoteCommands(app),
        platform: p,
        child: const Text('body'),
      ),
    );

    PlatformMenu? recentMenu(WidgetTester t) {
      PlatformMenu? found;
      void walk(List<PlatformMenuItem> items) {
        for (final i in items) {
          if (i is PlatformMenu) {
            if (i.label == 'Open Recent') found = i;
            walk(i.menus);
          } else if (i is PlatformMenuItemGroup) {
            walk(i.members);
          }
        }
      }

      walk(t.widget<PlatformMenuBar>(find.byType(PlatformMenuBar)).menus);
      return found;
    }

    List<PlatformMenuItem> flat(PlatformMenu m) => [
      for (final g in m.menus)
        if (g is PlatformMenuItemGroup) ...g.members else g,
    ];

    testWidgets('native menu lists recents, follows changes, clears', (
      t,
    ) async {
      setPlatform(TargetPlatform.macOS);
      final app = makeApp();
      await t.pumpWidget(harness(app, TargetPlatform.macOS));
      var items = flat(recentMenu(t)!);
      expect(items.map((i) => i.label), ['Clear Menu']);
      expect(items.single.onSelected, isNull); // disabled when empty

      await t.runAsync(() => recents.add(p.join(dir.path, 'Talk.freenote')));
      await t.runAsync(() => recents.add(p.join(dir.path, 'Plan.freenote')));
      await t.pump();
      items = flat(recentMenu(t)!);
      expect(items.map((i) => i.label), ['Plan', 'Talk', 'Clear Menu']);
      expect(items.last.onSelected, isNotNull);

      items.last.onSelected!();
      await t.runAsync(() => Future<void>.delayed(Duration.zero));
      await t.pump();
      expect(recents.items, isEmpty);
      expect(flat(recentMenu(t)!).map((i) => i.label), ['Clear Menu']);
      app.dispose();
    });

    testWidgets('native menu entry opens the file', (t) async {
      setPlatform(TargetPlatform.macOS);
      final a = (await t.runAsync(() => makeFile('a.freenote')))!;
      await t.runAsync(() => recents.add(a));
      final app = makeApp();
      await t.pumpWidget(harness(app, TargetPlatform.macOS));
      flat(recentMenu(t)!).first.onSelected!();
      await until(t, () => app.session != null);
      expect(app.session?.path, a);
      app.dispose();
    });

    testWidgets('same-named files are told apart by folder', (t) async {
      setPlatform(TargetPlatform.macOS);
      final app = makeApp();
      await t.runAsync(
        () => recents.add(p.join(dir.path, 'work', 'Talk.freenote')),
      );
      await t.runAsync(
        () => recents.add(p.join(dir.path, 'home', 'Talk.freenote')),
      );
      await t.pumpWidget(harness(app, TargetPlatform.macOS));
      expect(flat(recentMenu(t)!).map((i) => i.label), [
        'Talk (home)',
        'Talk (work)',
        'Clear Menu',
      ]);
      app.dispose();
    });

    testWidgets('in-window submenu lists recents and Clear Menu', (t) async {
      setPlatform(TargetPlatform.linux);
      final app = makeApp();
      await t.runAsync(() => recents.add(p.join(dir.path, 'Talk.freenote')));
      await t.pumpWidget(harness(app, TargetPlatform.linux));
      await t.tap(find.text('File'));
      await t.pumpAndSettle();
      expect(find.text('Open Recent'), findsOneWidget);
      await t.tap(find.text('Open Recent'));
      await t.pumpAndSettle();
      expect(find.text('Talk'), findsOneWidget);
      expect(find.text('Clear Menu'), findsOneWidget);
      await t.tap(find.text('Clear Menu'));
      await t.pumpAndSettle();
      expect(recents.items, isEmpty);
      expect(find.text('Talk'), findsNothing);
      app.dispose();
    });

    testWidgets('in-window entry opens the file', (t) async {
      setPlatform(TargetPlatform.linux);
      final a = (await t.runAsync(() => makeFile('Talk.freenote')))!;
      await t.runAsync(() => recents.add(a));
      final app = makeApp();
      await t.pumpWidget(harness(app, TargetPlatform.linux));
      await t.tap(find.text('File'));
      await t.pumpAndSettle();
      await t.tap(find.text('Open Recent'));
      await t.pumpAndSettle();
      await t.tap(find.text('Talk'));
      await until(t, () => app.session != null);
      expect(app.session?.path, a);
      app.dispose();
    });
  });

  group('start view', () {
    testWidgets('lists recents and opens one on tap', (t) async {
      setPlatform(TargetPlatform.linux);
      useWindow(t);
      final a = (await t.runAsync(() => makeFile('Talk.freenote')))!;
      await t.runAsync(() => recents.add(a));
      final app = makeApp();
      await t.pumpWidget(FreenoteApp(state: app));
      await settle(t);
      expect(find.text('Talk'), findsOneWidget);
      await t.tap(find.text('Talk'));
      await until(t, () => app.session != null);
      await settle(t);
      expect(app.session?.path, a);
      app.dispose();
    });

    testWidgets('shows no list when empty', (t) async {
      setPlatform(TargetPlatform.linux);
      useWindow(t);
      final app = makeApp();
      await t.pumpWidget(FreenoteApp(state: app));
      await settle(t);
      expect(find.text('Recent'), findsNothing);
      app.dispose();
    });
  });
}
