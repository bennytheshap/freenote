import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/icons.dart';
import 'package:freenote/commands/commands.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/object_commands.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/shell/editor_window.dart';
import 'package:freenote/shell/plain_shell.dart';
import 'package:freenote_core/freenote_core.dart' as core;
import 'package:macos_ui/macos_ui.dart';

Future<AppState> _pumpPlain(
  WidgetTester t, {
  DocumentSession? session,
  TargetPlatform platform = TargetPlatform.linux,
}) async {
  t.view.physicalSize = const Size(1280, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  debugDefaultTargetPlatformOverride = platform;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  final app = AppState.forTest(session ?? DocumentSession.untitled());
  await t.pumpWidget(
    FreenoteApp(
      state: app,
      home: const EditorWindow(shell: PlainShell()),
    ),
  );
  await t.pumpAndSettle();
  return app;
}

void main() {
  testWidgets(
    'plain shell shows navigator, canvas, inspector and toolbar entries',
    (t) async {
      await _pumpPlain(t);
      expect(find.byType(PlainToolbar), findsOneWidget);
      expect(find.byKey(const Key('navigator')), findsOneWidget);
      expect(find.byKey(const Key('canvas')), findsOneWidget);
      expect(find.byKey(const Key('inspector')), findsOneWidget);
      expect(find.text('Untitled'), findsOneWidget);
      expect(find.text('Add Slide'), findsOneWidget);
      expect(find.text('Text'), findsOneWidget);
      expect(find.text('Shape'), findsOneWidget);
      expect(find.text('Image'), findsOneWidget);
    },
  );

  testWidgets(
    'plain shell toolbar runs the same commands and respects disabled state',
    (t) async {
      final s = DocumentSession.untitled();
      final app = await _pumpPlain(t, session: s);

      // Add Slide button adds a slide.
      await t.tap(find.text('Add Slide'));
      await t.pumpAndSettle();
      expect(s.presentation.slides, hasLength(2));

      // Shape pulldown inserts a Star.
      await t.tap(find.text('Shape'));
      await t.pumpAndSettle();
      await t.tap(find.text('Star').last);
      await t.pumpAndSettle();
      final slide = s.presentation.slides.last;
      expect(slide.contents, hasLength(1));
      expect(
        (slide.contents.single.object as core.ShapeObject).path.preset,
        'star',
      );

      // Disabled when no focused slide: tapping Text does nothing.
      s.select(const NoSelection());
      await t.pump();
      final rev = s.revision;
      await t.tap(find.text('Text'));
      await t.pump();
      expect(s.revision, rev);

      // Mode toggle hides inspector when active mode is tapped.
      await t.tap(find.byKey(const Key('mode_format')));
      await t.pump();
      expect(app.panels.inspector, isFalse);
      expect(find.byKey(const Key('inspector')), findsNothing);
    },
  );

  testWidgets(
    'View menu toggles hide and show navigator, inspector, notes in the plain shell',
    (t) async {
      final app = await _pumpPlain(t);
      final cmds = FreenoteCommands(app);

      cmds.run(CommandId.toggleNavigator);
      await t.pump();
      expect(find.byKey(const Key('navigator')), findsNothing);
      cmds.run(CommandId.toggleNavigator);
      await t.pump();
      expect(find.byKey(const Key('navigator')), findsOneWidget);

      cmds.run(CommandId.toggleInspector);
      await t.pump();
      expect(find.byKey(const Key('inspector')), findsNothing);
      cmds.run(CommandId.toggleInspector);
      await t.pump();
      expect(find.byKey(const Key('inspector')), findsOneWidget);

      expect(find.byKey(const Key('notes')), findsNothing);
      cmds.run(CommandId.toggleNotes);
      await t.pump();
      expect(find.byKey(const Key('notes')), findsOneWidget);

      cmds.run(CommandId.toggleToolbar);
      await t.pump();
      expect(find.byType(PlainToolbar), findsNothing);
    },
  );

  testWidgets('navigator divider resizes within 120..320', (t) async {
    await _pumpPlain(t);
    double navWidth() => t.getSize(find.byKey(const Key('navigator'))).width;
    expect(navWidth(), 180);

    final divider = find.byKey(const Key('plain_navigator_divider'));
    await t.drag(divider, const Offset(300, 0));
    await t.pump();
    expect(navWidth(), 320);

    await t.drag(divider, const Offset(-400, 0));
    await t.pump();
    expect(navWidth(), 120);
  });

  for (final platform in const [TargetPlatform.linux, TargetPlatform.windows]) {
    testWidgets(
      'plain shell runs the whole editing flow under $platform platform override',
      (t) async {
        final s = DocumentSession.untitled();
        final app = await _pumpPlain(t, session: s, platform: platform);

        // Insert text via toolbar -> move -> undo.
        await t.tap(
          find.byWidgetPredicate(
            (w) => w is MacosIcon && w.icon == FreenoteIcons.text,
          ),
        );
        await t.pumpAndSettle();
        final slide = s.presentation.slides.single;
        expect(slide.contents, hasLength(1));
        final id = slide.contents.single.id;
        final beforePos = slide.contents.single.object.geometry.position;

        app.editors.flushAll();
        s.nudge(const Offset(40, 20));
        await t.pump();
        final afterPos = core
            .locateObject(s.presentation, id)!
            .object
            .object
            .geometry
            .position;
        expect(afterPos.x, closeTo(beforePos.x + 40, 1e-6));
        expect(afterPos.y, closeTo(beforePos.y + 20, 1e-6));

        FreenoteCommands(app).run(CommandId.undo);
        await t.pump();
        final undonePos = core
            .locateObject(s.presentation, id)!
            .object
            .object
            .geometry
            .position;
        expect(undonePos.x, closeTo(beforePos.x, 1e-6));
        expect(undonePos.y, closeTo(beforePos.y, 1e-6));
      },
    );
  }
}
