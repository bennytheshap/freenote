import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/icons.dart';
import 'package:freenote/commands/commands.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/slide_commands.dart';
import 'package:freenote/shell/editor_window.dart';
import 'package:freenote/shell/macos_shell.dart';
import 'package:freenote/shell/toolbar.dart';
import 'package:freenote/shell/start_view.dart';
import 'package:macos_ui/macos_ui.dart';

void useWindow(WidgetTester t) {
  t.view.physicalSize = const Size(1200, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  // The menu bar goes native on macOS; keep tests on the in-window bar.
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
}

/// macos_window_utils schedules zero-length timers while building the
/// sidebar; fire them so none is pending when the test ends.
Future<void> settle(WidgetTester t) async {
  await t.pumpAndSettle();
  await t.pump(const Duration(milliseconds: 1));
}

Future<AppState> pumpApp(WidgetTester t, {DocumentSession? session}) async {
  useWindow(t);
  final app = AppState.forTest(session ?? DocumentSession.untitled());
  await t.pumpWidget(
    FreenoteApp(
      state: app,
      home: const EditorWindow(shell: MacosShell()),
    ),
  );
  await settle(t);
  return app;
}

MacosWindowScope windowScope(WidgetTester t) {
  final ctx = t.element(find.byKey(const Key('canvas')));
  return ctx.getInheritedWidgetOfExactType<MacosWindowScope>()!;
}

void main() {
  testWidgets('window shows navigator, canvas, inspector; notes hidden by '
      'default', (t) async {
    await pumpApp(t);
    expect(find.byKey(const Key('navigator')), findsOneWidget);
    expect(find.byKey(const Key('canvas')), findsOneWidget);
    expect(find.byKey(const Key('inspector')), findsOneWidget);
    expect(find.byKey(const Key('notes')), findsNothing);
    final s = windowScope(t);
    expect(s.isSidebarShown, isTrue);
    expect(s.isEndSidebarShown, isTrue);
  });

  testWidgets('toggling inspector via View menu command hides end sidebar', (
    t,
  ) async {
    final app = await pumpApp(t);
    FreenoteCommands(app).run(CommandId.toggleInspector);
    await settle(t);
    expect(app.panels.inspector, isFalse);
    expect(windowScope(t).isEndSidebarShown, isFalse);
    expect(t.getTopLeft(find.byKey(const Key('inspector'))).dx, 1200);
    FreenoteCommands(app).run(CommandId.toggleInspector);
    await settle(t);
    expect(windowScope(t).isEndSidebarShown, isTrue);
    expect(t.getTopLeft(find.byKey(const Key('inspector'))).dx, 940);
  });

  testWidgets('toggling navigator via command hides the sidebar', (t) async {
    final app = await pumpApp(t);
    FreenoteCommands(app).run(CommandId.toggleNavigator);
    await settle(t);
    expect(windowScope(t).isSidebarShown, isFalse);
    expect(app.panels.navigator, isFalse);
  });

  testWidgets('dragging the navigator closed updates PanelState', (t) async {
    final app = await pumpApp(t);
    await t.dragFrom(const Offset(180, 400), const Offset(-200, 0));
    await settle(t);
    expect(windowScope(t).isSidebarShown, isFalse);
    expect(app.panels.navigator, isFalse);
  });

  testWidgets('clicking the active inspector mode hides the inspector', (
    t,
  ) async {
    final app = await pumpApp(t);
    expect(app.panels.mode, InspectorMode.format);
    await t.tap(find.byKey(const Key('mode_format')));
    await settle(t);
    expect(app.panels.inspector, isFalse);
    expect(windowScope(t).isEndSidebarShown, isFalse);
    // Clicking another mode shows it again with that mode.
    await t.tap(find.byKey(const Key('mode_animate')));
    await settle(t);
    expect(app.panels.inspector, isTrue);
    expect(app.panels.mode, InspectorMode.animate);
    expect(windowScope(t).isEndSidebarShown, isTrue);
    // Clicking a different mode while visible only switches it.
    await t.tap(find.byKey(const Key('mode_document')));
    await settle(t);
    expect(app.panels.inspector, isTrue);
    expect(app.panels.mode, InspectorMode.document);
  });

  testWidgets('Add Slide toolbar button adds a slide', (t) async {
    final s = DocumentSession.untitled();
    await pumpApp(t, session: s);
    await t.tap(
      find.byWidgetPredicate(
        (w) => w is MacosIcon && w.icon == FreenoteIcons.addSlide,
      ),
    );
    await settle(t);
    expect(s.presentation.slides, hasLength(2));
  });

  testWidgets('title shows Untitled — Edited after an edit', (t) async {
    final s = DocumentSession.untitled();
    await pumpApp(t, session: s);
    expect(find.text('Untitled'), findsOneWidget);
    s.newSlide();
    await settle(t);
    expect(find.text('Untitled — Edited'), findsOneWidget);
  });

  testWidgets('hiding the toolbar removes it', (t) async {
    final app = await pumpApp(t);
    expect(find.byType(FreenoteToolBar), findsOneWidget);
    FreenoteCommands(app).run(CommandId.toggleToolbar);
    await settle(t);
    expect(find.byType(FreenoteToolBar), findsNothing);
  });

  testWidgets('no session shows StartView with New and Open', (t) async {
    useWindow(t);
    final app = AppState.forTest(null);
    await t.pumpWidget(FreenoteApp(state: app));
    await settle(t);
    expect(find.byType(StartView), findsOneWidget);
    expect(find.byType(EditorWindow), findsNothing);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Open…'), findsOneWidget);
    await t.tap(find.text('New'));
    await settle(t);
    expect(find.byType(EditorWindow), findsOneWidget);
    expect(find.byType(StartView), findsNothing);
  });

  testWidgets('StartView shows recents from the builder seam', (t) async {
    useWindow(t);
    await t.pumpWidget(
      FreenoteApp(
        state: AppState.forTest(null),
        home: StartView(recentsBuilder: (_) => const Text('recent-1')),
      ),
    );
    await settle(t);
    expect(find.text('recent-1'), findsOneWidget);
  });

  group('notes divider', () {
    Future<double> contentHeight(WidgetTester t) async =>
        t.getSize(find.byKey(const Key('content_column'))).height;

    testWidgets('default 140, drag up clamps to 50%, down to 80', (t) async {
      final app = await pumpApp(t);
      app.setPanels(app.panels.copyWith(notes: true));
      await settle(t);
      expect(t.getSize(find.byKey(const Key('notes'))).height, 140);

      final divider = find.byKey(const Key('notes_divider'));
      await t.drag(divider, const Offset(0, -1000));
      await settle(t);
      expect(
        t.getSize(find.byKey(const Key('notes'))).height,
        await contentHeight(t) / 2,
      );

      await t.drag(divider, const Offset(0, 2000));
      await settle(t);
      expect(t.getSize(find.byKey(const Key('notes'))).height, 80);

      // Part of the drag is eaten by the touch slop.
      await t.drag(divider, const Offset(0, -100));
      await settle(t);
      final h = t.getSize(find.byKey(const Key('notes'))).height;
      expect(h, greaterThan(80));
      expect(h, lessThan(180));
    });
  });
}
