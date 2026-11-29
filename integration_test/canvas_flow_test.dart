import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/icons.dart';
import 'package:freenote/canvas/geometry_math.dart';
import 'package:freenote/canvas/interaction/canvas_interaction.dart';
import 'package:freenote/commands/commands.dart';
import 'package:freenote/document/file_dialogs.dart';
import 'package:freenote/document/object_commands.dart';
import 'package:freenote/document/recent_files.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/main.dart' as app_main;
import 'package:freenote/shell/toolbar.dart';
import 'package:freenote_core/freenote_core.dart' as core;
import 'package:integration_test/integration_test.dart';
import 'package:macos_ui/macos_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../test/support/fakes.dart';
import '../test/support/images.dart';

Future<AppState> _launch(
  WidgetTester t, {
  required Directory support,
  required FakeFileDialogs dialogs,
}) async {
  final key = GlobalKey<NavigatorState>();
  final services = await app_main.createServices(
    dialogs: dialogs,
    supportDirectory: support,
    prefs: SharedPreferencesAsync(),
    bookmarks: const PlainPathBookmarkStore(),
    navigatorKey: key,
  );
  final state = await app_main.createAppState(services);
  await t.binding.setSurfaceSize(const Size(1280, 800));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(FreenoteApp(navigatorKey: key, state: state));
  await t.pump(const Duration(milliseconds: 150));
  return state;
}

Future<void> _chord(
  WidgetTester t,
  LogicalKeyboardKey key, {
  bool shift = false,
  bool alt = false,
}) async {
  final primary = Platform.isMacOS
      ? LogicalKeyboardKey.meta
      : LogicalKeyboardKey.control;
  await t.sendKeyDownEvent(primary);
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shift);
  if (alt) await t.sendKeyDownEvent(LogicalKeyboardKey.alt);
  await t.sendKeyEvent(key);
  if (alt) await t.sendKeyUpEvent(LogicalKeyboardKey.alt);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shift);
  await t.sendKeyUpEvent(primary);
  await t.pump(const Duration(milliseconds: 200));
}

Future<void> _waitFor(WidgetTester t, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  expect(done(), isTrue, reason: 'condition not reached in time');
}

Offset _globalPointForSlide(WidgetTester t, Offset slidePoint) {
  final canvasFinder = find.byType(CanvasInteraction);
  final interaction = t.widget<CanvasInteraction>(canvasFinder);
  final topLeft = t.getTopLeft(canvasFinder);
  return topLeft +
      const Offset(kCanvasOutset, kCanvasOutset) +
      slidePoint * interaction.scale;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late Directory support;
  late FakeFileDialogs dialogs;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    tmp = Directory.systemTemp.createTempSync('freenote_canvas_flow');
    support = Directory(p.join(tmp.path, 'support'))..createSync();
    dialogs = FakeFileDialogs();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  testWidgets('insert text, type, move, group, undo and redo', (t) async {
    final state = await _launch(t, support: support, dialogs: dialogs);
    await t.tap(find.text('New'));
    await t.pump(const Duration(milliseconds: 300));
    final s = state.session!;

    // Click toolbar Text button → inserts text box and enters edit mode.
    await t.tap(
      find.byWidgetPredicate(
        (w) => w is MacosIcon && w.icon == FreenoteIcons.text,
      ),
    );
    await t.pump(const Duration(milliseconds: 250));
    expect(state.textEdit, isNotNull);

    final canvasEditable = find.descendant(
      of: find.byKey(const Key('canvas')),
      matching: find.byType(EditableText),
    );
    await t.enterText(canvasEditable, 'Hello 👋');
    await t.pump(const Duration(milliseconds: 150));

    // Esc commits text and exits edit mode while keeping the box selected.
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump(const Duration(milliseconds: 250));
    expect(state.textEdit, isNull);

    final tbObj = s.presentation.slides.single.contents.single;
    expect((tbObj.object as core.Textbox).text.plainText, 'Hello 👋');
    final beforePos = tbObj.object.geometry.position;

    // Drag the text box on the canvas.
    final centerGlobal = _globalPointForSlide(
      t,
      objectCenter(tbObj.object.geometry),
    );
    final gesture = await t.startGesture(centerGlobal);
    await t.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(40, 25));
    await t.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await t.pump(const Duration(milliseconds: 200));

    final afterPos = core
        .locateObject(s.presentation, tbObj.id)!
        .object
        .object
        .geometry
        .position;
    expect(afterPos.x, greaterThan(beforePos.x + 10));

    // Insert a shape, select all on canvas (Cmd+A), group (Alt+Cmd+G).
    state.insertShape('rectangle');
    await t.pump(const Duration(milliseconds: 150));
    expect(s.presentation.slides.single.contents, hasLength(2));

    // Ensure canvas has focus for Cmd+A to select objects.
    await t.tapAt(_globalPointForSlide(t, const Offset(10, 10)));
    await t.pump(const Duration(milliseconds: 100));
    await _chord(t, LogicalKeyboardKey.keyA);
    expect(s.selection, isA<ObjectSelection>());
    expect((s.selection as ObjectSelection).objects, hasLength(2));

    await _chord(t, LogicalKeyboardKey.keyG, alt: true);
    expect(s.presentation.slides.single.contents, hasLength(1));
    expect(
      s.presentation.slides.single.contents.single.object,
      isA<core.Group>(),
    );
    expect(FreenoteToolBar.titleFor(state), 'Untitled — Edited');

    // Cmd+Z removes the group; Cmd+Shift+Z restores it.
    await _chord(t, LogicalKeyboardKey.keyZ);
    expect(s.presentation.slides.single.contents, hasLength(2));
    await _chord(t, LogicalKeyboardKey.keyZ, shift: true);
    expect(s.presentation.slides.single.contents, hasLength(1));
    expect(
      s.presentation.slides.single.contents.single.object,
      isA<core.Group>(),
    );

    state.dispose();
  });

  testWidgets('insert image from the picker, save, reopen from recents', (
    t,
  ) async {
    final file = p.join(tmp.path, 'DeckWithImage.freenote');
    dialogs.saveAnswers.add(file);
    dialogs.imageAnswers.add(PickedImage('tiny.png', kTinyPng));

    final state = await _launch(t, support: support, dialogs: dialogs);
    await t.tap(find.text('New'));
    await t.pump(const Duration(milliseconds: 300));

    await t.tap(
      find.byWidgetPredicate(
        (w) => w is MacosIcon && w.icon == FreenoteIcons.image,
      ),
    );
    await _waitFor(
      t,
      () => state.session!.presentation.slides.single.contents.isNotEmpty,
    );

    final imgObj =
        state.session!.presentation.slides.single.contents.single.object
            as core.ImageObject;
    final mediaId = (imgObj.resource as core.IndirectResource).identifier;
    expect(state.session!.media[mediaId], isNotNull);

    // Save (Cmd+S), close (Cmd+W), reopen from Recents.
    await _chord(t, LogicalKeyboardKey.keyS);
    await _waitFor(
      t,
      () =>
          File(file).existsSync() &&
          !state.session!.isDirty &&
          !state.busy &&
          (state.services.recents?.items.any((r) => r.path == file) ?? true),
    );
    await _chord(t, LogicalKeyboardKey.keyW);
    await _waitFor(t, () => state.session == null);

    expect(find.text('DeckWithImage'), findsOneWidget);
    await t.tap(find.text('DeckWithImage'));
    await _waitFor(t, () => state.session != null);

    final reopenedContents = state.session!.presentation.slides.single.contents;
    expect(reopenedContents, hasLength(1));
    expect(reopenedContents.single.object, isA<core.ImageObject>());
    final reopenedId =
        ((reopenedContents.single.object as core.ImageObject).resource
                as core.IndirectResource)
            .identifier;
    expect(state.session!.media[reopenedId], equals(kTinyPng));

    state.dispose();
  });

  testWidgets('interrupted gesture leaves the document untouched', (t) async {
    final state = await _launch(t, support: support, dialogs: dialogs);
    await t.tap(find.text('New'));
    await t.pump(const Duration(milliseconds: 300));
    final s = state.session!;

    final shapeId = s.insertShape('ellipse');
    await t.pump(const Duration(milliseconds: 150));
    final beforeGeo = core
        .locateObject(s.presentation, shapeId)!
        .object
        .object
        .geometry;
    final beforeRev = s.revision;
    final beforeUndo = s.undo.undoLabel;

    final start = _globalPointForSlide(t, objectCenter(beforeGeo));
    final g = await t.startGesture(start);
    await t.pump(const Duration(milliseconds: 50));
    await g.moveBy(const Offset(80, 50));
    await t.pump(const Duration(milliseconds: 50));

    // Press Escape mid-drag, then release pointer.
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump(const Duration(milliseconds: 100));
    await g.up();
    await t.pump(const Duration(milliseconds: 150));

    final afterGeo = core
        .locateObject(s.presentation, shapeId)!
        .object
        .object
        .geometry;
    expect(afterGeo, beforeGeo);
    expect(s.revision, beforeRev);
    expect(s.undo.undoLabel, beforeUndo);

    state.dispose();
  });

  testWidgets('copy and paste between slides and between decks', (t) async {
    final state = await _launch(t, support: support, dialogs: dialogs);
    await t.tap(find.text('New'));
    await t.pump(const Duration(milliseconds: 300));
    final s1 = state.session!;

    final shapeId = s1.insertShape('star');
    await t.pump(const Duration(milliseconds: 150));
    expect(s1.selection, ObjectSelection(s1.focusedSlide!, {shapeId}));

    final cmds = FreenoteCommands(state);
    cmds.run(CommandId.copy);
    await t.pump(const Duration(milliseconds: 100));

    // Add slide 2 and paste onto it.
    cmds.run(CommandId.newSlide);
    await t.pump(const Duration(milliseconds: 150));
    expect(s1.presentation.slides, hasLength(2));
    cmds.run(CommandId.paste);
    await t.pump(const Duration(milliseconds: 150));
    expect(s1.presentation.slides[1].contents, hasLength(1));
    expect(
      (s1.presentation.slides[1].contents.single.object as core.ShapeObject)
          .path
          .preset,
      'star',
    );

    // Save & open a brand-new deck, then paste from the app-wide clipboard.
    final file = p.join(tmp.path, 'Deck1.freenote');
    dialogs.saveAnswers.add(file);
    await state.save();
    await state.newDocument();
    await t.pump(const Duration(milliseconds: 200));

    final s2 = state.session!;
    expect(s2.presentation.slides.single.contents, isEmpty);
    FreenoteCommands(state).run(CommandId.paste);
    await t.pump(const Duration(milliseconds: 150));
    expect(s2.presentation.slides.single.contents, hasLength(1));
    expect(
      (s2.presentation.slides.single.contents.single.object as core.ShapeObject)
          .path
          .preset,
      'star',
    );

    state.dispose();
  });

  testWidgets('crash recovery keeps objects', (t) async {
    final first = await _launch(t, support: support, dialogs: dialogs);
    await t.tap(find.text('New'));
    await t.pump(const Duration(milliseconds: 300));
    final s = first.session!;

    s.insertTextbox(text: 'Survives crash');
    s.insertShape('triangle');
    await t.pump(const Duration(milliseconds: 200));

    final recovery = Directory(p.join(support.path, 'Autosave'));
    await _waitFor(
      t,
      () =>
          recovery.existsSync() &&
          recovery.listSync().any((e) => e.path.endsWith('.freenote')),
    );

    // Tear down without quit flow ("crash") and relaunch.
    await t.pumpWidget(const SizedBox.shrink());
    final second = await _launch(t, support: support, dialogs: dialogs);
    expect(second.session, isNotNull);
    final contents = second.session!.presentation.slides.single.contents;
    expect(contents, hasLength(2));
    expect(
      (contents[0].object as core.Textbox).text.plainText,
      'Survives crash',
    );
    expect((contents[1].object as core.ShapeObject).path.preset, 'triangle');

    second.dispose();
  });
}
