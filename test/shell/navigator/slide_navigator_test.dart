import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/app/theme.dart';
import 'package:macos_ui/macos_ui.dart';
import 'package:freenote/commands/commands.dart';
import 'package:freenote/commands/menus.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/document/slide_commands.dart';
import 'package:freenote/shell/canvas/slide_view.dart';
import 'package:freenote/shell/navigator/slide_navigator.dart';
import 'package:freenote/shell/navigator/slide_thumbnail.dart';
import 'package:freenote_core/freenote_core.dart' as core;

List<core.ObjectId> ids(DocumentSession s) => [
  for (final x in s.presentation.slides) x.id,
];

DocumentSession deck(int n) {
  final s = DocumentSession.untitled();
  s.edit('Add', (tx) {
    for (var i = 1; i < n; i++) {
      core.seedSlide(tx, core.Slide(id: ''));
    }
  });
  return s;
}

Future<DocumentSession> pump(
  WidgetTester t, {
  int slides = 5,
  Size size = const Size(200, 700),
}) async {
  t.view.physicalSize = const Size(1200, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final session = deck(slides);
  final app = AppState.forTest(session);
  final commands = FreenoteCommands(app);
  await t.pumpWidget(
    MacosApp(
      theme: FreenoteTheme.light(),
      home: FreenoteScope(
        state: app,
        // The real shortcut map, so global fall-through is exercised.
        child: buildMenus(
          commands: commands,
          platform: TargetPlatform.linux,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: const SlideNavigator(),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pump();
  return session;
}

Finder tile(core.ObjectId id) => find.byKey(ValueKey('thumb_$id'));

Future<void> tapWith(
  WidgetTester t,
  Finder f, {
  LogicalKeyboardKey? key,
}) async {
  if (key != null) await t.sendKeyDownEvent(key);
  await t.tap(f);
  if (key != null) await t.sendKeyUpEvent(key);
  await t.pump();
}

Future<void> drag(WidgetTester t, Finder from, Offset to) async {
  final start = t.getCenter(from);
  final g = await t.startGesture(start);
  await t.pump();
  for (var i = 1; i <= 10; i++) {
    await g.moveTo(start + (to - start) * (i / 10));
    await t.pump(const Duration(milliseconds: 30));
  }
  await g.up();
  await t.pumpAndSettle();
}

void main() {
  testWidgets('shows one thumbnail per slide with numbers', (t) async {
    await pump(t);
    expect(find.byType(SlideThumbnail), findsNWidgets(5));
    expect(find.byType(SlideView), findsNWidgets(5));
    for (var n = 1; n <= 5; n++) {
      expect(find.text('$n'), findsOneWidget);
    }
    expect(find.byType(RepaintBoundary), findsWidgets);
  });

  testWidgets('click, cmd-click, shift-click selection', (t) async {
    final s = await pump(t);
    final l = ids(s);
    await tapWith(t, tile(l[0]));
    expect(s.selection, SlideSelection([l[0]]));
    // Ctrl is the command key off macOS.
    await tapWith(t, tile(l[2]), key: LogicalKeyboardKey.controlLeft);
    expect(s.selection, SlideSelection([l[0], l[2]], focus: l[2]));
    await tapWith(t, tile(l[3]), key: LogicalKeyboardKey.shiftLeft);
    expect(s.selection, SlideSelection([l[0], l[2], l[3]], focus: l[3]));
    await tapWith(t, tile(l[4]));
    expect(s.selection, SlideSelection([l[4]]));
  });

  testWidgets('arrow keys move focus; Delete deletes selection', (t) async {
    final s = await pump(t);
    final l = ids(s);
    await tapWith(t, tile(l[1]));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(s.selection, SlideSelection([l[2]]));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(s.selection, SlideSelection([l[0]]));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(s.selection, SlideSelection([l[0]]));
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(s.selection, SlideSelection([l[0], l[1], l[2]], focus: l[2]));
    await t.sendKeyEvent(LogicalKeyboardKey.delete);
    await t.pump();
    expect(ids(s), [l[3], l[4]]);
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.pump();
    expect(ids(s).length, 1);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(ids(s).length, 2);
    expect(s.selection, SlideSelection([ids(s)[1]]));
  });

  testWidgets('Select All with navigator focus selects every slide', (t) async {
    final s = await pump(t);
    final l = ids(s);
    await tapWith(t, tile(l[1]));
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyA);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(s.selection, SlideSelection(l, focus: l[1]));
  });

  testWidgets('drag reorders the whole selection, undoable', (t) async {
    final s = await pump(t);
    final l = ids(s);
    s.select(SlideSelection([l[0], l[1]], focus: l[0]));
    await t.pump();
    final below = t.getBottomLeft(tile(l[3])) + const Offset(60, -12);
    await drag(t, tile(l[0]), below);
    expect(ids(s), [l[2], l[3], l[0], l[1], l[4]]);
    s.undoLast();
    await t.pump();
    expect(ids(s), l);
  });

  testWidgets('dragging an unselected slide selects it first', (t) async {
    final s = await pump(t);
    final l = ids(s);
    s.select(SlideSelection([l[0], l[1]], focus: l[0]));
    await t.pump();
    final below = t.getBottomLeft(tile(l[4])) + const Offset(60, 2);
    await drag(t, tile(l[2]), below);
    expect(ids(s), [l[0], l[1], l[3], l[4], l[2]]);
    expect(s.selection, SlideSelection([l[2]]));
  });

  testWidgets('a drop that changes nothing is not an edit', (t) async {
    final s = await pump(t);
    final l = ids(s);
    final rev = s.revision;
    await drag(t, tile(l[1]), t.getCenter(tile(l[1])) + const Offset(0, 6));
    expect(ids(s), l);
    expect(s.revision, rev);
    expect(s.undo.undoLabel, 'Add');
  });

  testWidgets('skipped slide renders as collapsed bar keeping its number', (
    t,
  ) async {
    final s = await pump(t);
    final l = ids(s);
    s.select(SlideSelection([l[1]]));
    s.toggleSkip();
    await t.pump();
    expect(find.byType(SlideView), findsNWidgets(4));
    expect(t.getSize(find.byKey(ValueKey('skipped_bar_${l[1]}'))).height, 8);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('keeps the focused slide visible when it changes', (t) async {
    final s = await pump(t, slides: 30, size: const Size(200, 400));
    final l = ids(s);
    await tapWith(t, tile(l[0]));
    for (var i = 0; i < 12; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
    }
    expect(s.selection, SlideSelection([l[12]]));
    final box = t.getRect(tile(l[12]));
    expect(box.top >= 0 && box.bottom <= 400, isTrue, reason: '$box');
  });
}
