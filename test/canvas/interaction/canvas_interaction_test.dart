import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/canvas/interaction/canvas_interaction.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/object_commands.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/shell/alerts.dart';
import 'package:freenote/shell/canvas/canvas_viewport.dart';
import 'package:freenote/shell/canvas/slide_view.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../support/fakes.dart';
import '../../support/presentations.dart';

/// `a` at 100,100 200x200 and locked `lk` at 1000,100 100x100.
DocumentSession fixtureSession() => sessionWith(
  oneSlide([
    rect('a', geo(x: 100, y: 100, w: 200, h: 200)),
    rect('lk', geo(x: 1000, y: 100), locked: true),
  ]),
);

Future<AppState> pumpCanvas(
  WidgetTester t,
  DocumentSession session, {
  CanvasZoom zoom = const ZoomFit(),
  Size size = const Size(1040, 700),
  AppServices? services,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final app = AppState.forTest(session, services: services)..zoom = zoom;
  await t.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: FreenoteScope(state: app, child: const CanvasViewport()),
    ),
  );
  await t.pump();
  return app;
}

core.Geometry geoOf(DocumentSession s, String id) =>
    core.locateObject(s.presentation, id)!.object.object.geometry;

Offset posOf(DocumentSession s, String id) {
  final g = geoOf(s, id);
  return Offset(g.position.x, g.position.y);
}

/// The global screen point of slide point [p].
Offset screenOf(WidgetTester t, Offset p) {
  final view = t.widget<SlideView>(find.byType(SlideView));
  return t.getTopLeft(find.byType(SlideView)) + p * view.scale;
}

/// A mouse press at [screen], time-stamped with the test clock so the
/// canvas's click counter sees real intervals.
Future<TestGesture> press(WidgetTester t, Offset screen) async {
  final g = await t.createGesture(
    kind: PointerDeviceKind.mouse,
    buttons: kPrimaryMouseButton,
  );
  final now = t.binding.clock.now().microsecondsSinceEpoch;
  await g.down(screen, timeStamp: Duration(microseconds: now));
  return g;
}

/// Drags from slide point [from] by [screenDelta] in screen pixels.
Future<void> dragObject(WidgetTester t, Offset from, Offset screenDelta) async {
  final g = await press(t, screenOf(t, from));
  await t.pump();
  await g.moveBy(screenDelta / 2);
  await t.pump();
  await g.moveBy(screenDelta / 2);
  await t.pump();
  await g.up();
  await t.pump();
}

void main() {
  testWidgets(
    'dragging an object in the real canvas moves it at scale 0.5 and 2.0',
    (t) async {
      // Fit: 0.5, centred.
      var s = fixtureSession();
      await pumpCanvas(t, s);
      expect(t.widget<SlideView>(find.byType(SlideView)).scale, 0.5);
      // (Away from every snap candidate: 80, 80 slide points.)
      await dragObject(t, const Offset(150, 150), const Offset(40, 40));
      expect(posOf(s, 'a'), const Offset(180, 180));
      expect(s.undo.undoLabel, 'Move');

      // 200%: in the scroll views, past the 40-pixel padding.
      s = fixtureSession();
      await pumpCanvas(t, s, zoom: const ZoomPercent(2));
      expect(t.getTopLeft(find.byType(SlideView)), const Offset(40, 40));
      await dragObject(t, const Offset(150, 150), const Offset(40, 20));
      expect(posOf(s, 'a'), const Offset(120, 110));
    },
  );

  testWidgets('dragging works with the 200% canvas scrolled', (t) async {
    final s = fixtureSession();
    await pumpCanvas(t, s, zoom: const ZoomPercent(2));
    for (final state in t.stateList<ScrollableState>(find.byType(Scrollable))) {
      state.position.jumpTo(100);
    }
    await t.pump();
    expect(t.getTopLeft(find.byType(SlideView)), const Offset(-60, -60));
    await dragObject(t, const Offset(150, 150), const Offset(-30, 50));
    expect(posOf(s, 'a'), const Offset(85, 125));
  });

  testWidgets('dragging works in a centred small zoom', (t) async {
    final s = fixtureSession();
    await pumpCanvas(t, s, zoom: const ZoomPercent(0.25));
    await dragObject(t, const Offset(150, 150), const Offset(10, 0));
    expect(posOf(s, 'a'), const Offset(140, 100));
  });

  testWidgets('click selects and empty click selects the slide', (t) async {
    final s = fixtureSession();
    await pumpCanvas(t, s);
    final g = await press(t, screenOf(t, const Offset(150, 150)));
    await g.up();
    await t.pump();
    expect(s.selection, ObjectSelection('s1', {'a'}));
    // Wait out the double-click window.
    await t.pump(const Duration(milliseconds: 400));
    final e = await press(t, screenOf(t, const Offset(1800, 1000)));
    await e.up();
    await t.pump();
    expect(s.selection, SlideSelection(['s1']));
  });

  testWidgets('arrow nudges by 1 and shift+arrow by 10', (t) async {
    final s = fixtureSession();
    await pumpCanvas(t, s);
    final g = await press(t, screenOf(t, const Offset(150, 150)));
    await g.up();
    await t.pump();
    final rev = s.revision;
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(posOf(s, 'a'), const Offset(101, 100));
    await t.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shift);
    expect(posOf(s, 'a'), const Offset(91, 110));
    expect(s.revision, rev + 3);
    expect(s.undo.undoLabel, 'Nudge');
  });

  testWidgets('cursor is move over an unlocked object', (t) async {
    final s = fixtureSession();
    await pumpCanvas(t, s);
    MouseCursor cursor() =>
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1)!;
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: screenOf(t, const Offset(150, 150)));
    await t.pump();
    expect(cursor(), SystemMouseCursors.move);
    await mouse.moveTo(screenOf(t, const Offset(1050, 150))); // Locked.
    await t.pump();
    expect(cursor(), SystemMouseCursors.basic);
    await mouse.moveTo(screenOf(t, const Offset(1800, 1000))); // Empty.
    await t.pump();
    expect(cursor(), SystemMouseCursors.basic);
    await mouse.removePointer();
  });

  testWidgets('clicking the canvas focuses it and sets canvasFocused', (
    t,
  ) async {
    final s = fixtureSession();
    final app = await pumpCanvas(t, s);
    expect(app.canvasFocused, isFalse);
    final g = await press(t, screenOf(t, const Offset(1800, 1000)));
    await g.up();
    await t.pump();
    expect(app.canvasFocused, isTrue);
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
    expect(app.canvasFocused, isFalse);
  });

  testWidgets('switching zoom mode keeps canvas focus and arrow nudge', (
    t,
  ) async {
    final s = fixtureSession();
    final app = await pumpCanvas(t, s);
    final g = await press(t, screenOf(t, const Offset(150, 150)));
    await g.up();
    await t.pump();
    expect(app.canvasFocused, isTrue);
    app.zoom = const ZoomPercent(1);
    await t.pump();
    await t.pump();
    expect(app.canvasFocused, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(posOf(s, 'a'), const Offset(101, 100));
    app.zoom = const ZoomFit();
    await t.pump();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(posOf(s, 'a'), const Offset(102, 100));
  });

  testWidgets('a press right after a cancel or a drag is a single click', (
    t,
  ) async {
    final s = sessionWith(
      oneSlide([
        groupOf('gr', [
          rect('c1', geo(x: 500, y: 600)),
          rect('c2', geo(x: 700, y: 600)),
        ]),
      ]),
    );
    await pumpCanvas(t, s);
    final at = screenOf(t, const Offset(550, 650));
    // Press, cancel with Esc, release; then press again at once.
    var g = await press(t, at);
    await t.pump(); // The press focuses the canvas.
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await g.up();
    await t.pump(const Duration(milliseconds: 50));
    g = await press(t, at);
    await g.up();
    await t.pump();
    expect(s.selection, ObjectSelection('s1', {'gr'}));
    // Drag away and back (no net move), then press again at once.
    await t.pump(const Duration(milliseconds: 400));
    g = await press(t, at);
    await g.moveBy(const Offset(30, 0));
    await g.moveBy(const Offset(-30, 0));
    await g.up();
    await t.pump(const Duration(milliseconds: 50));
    g = await press(t, at);
    await g.up();
    await t.pump();
    expect(s.selection, ObjectSelection('s1', {'gr'}));
    // Control: a real double click enters the group.
    await t.pump(const Duration(milliseconds: 400));
    g = await press(t, at);
    await g.up();
    await t.pump(const Duration(milliseconds: 50));
    g = await press(t, at);
    await g.up();
    await t.pump();
    expect(s.selection, ObjectSelection('s1', {'c1'}));
  });

  testWidgets('esc cancels a drag', (t) async {
    final s = fixtureSession();
    await pumpCanvas(t, s);
    final rev = s.revision;
    final dirty = s.isDirty;
    final g = await press(t, screenOf(t, const Offset(150, 150)));
    await t.pump();
    await g.moveBy(const Offset(50, 50));
    await t.pump();
    final view = t.widget<SlideView>(find.byType(SlideView));
    expect(view.overrides, contains('a'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(t.widget<SlideView>(find.byType(SlideView)).overrides, isEmpty);
    await g.moveBy(const Offset(10, 10));
    await g.up();
    await t.pump();
    expect(posOf(s, 'a'), const Offset(100, 100));
    expect(s.revision, rev);
    expect(s.isDirty, dirty);
    // Esc when idle drops the object selection.
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(s.selection, SlideSelection(['s1']));
  });

  testWidgets('pointer cancel ends a drag without edits', (t) async {
    final s = fixtureSession();
    await pumpCanvas(t, s);
    final rev = s.revision;
    final g = await press(t, screenOf(t, const Offset(150, 150)));
    await g.moveBy(const Offset(50, 50));
    await t.pump();
    await g.cancel();
    await t.pump();
    expect(t.widget<SlideView>(find.byType(SlideView)).overrides, isEmpty);
    expect(s.revision, rev);
  });

  testWidgets('modal opening cancels a gesture', (t) async {
    final s = fixtureSession();
    final app = await pumpCanvas(t, s);
    final rev = s.revision;
    final g = await press(t, screenOf(t, const Offset(150, 150)));
    await g.moveBy(const Offset(50, 50));
    await t.pump();
    expect(t.widget<SlideView>(find.byType(SlideView)).overrides, isNotEmpty);
    app.modalShown();
    await t.pump(); // Listeners hear of it in a microtask...
    await t.pump(); // ...and the canvas repaints in the next frame.
    expect(t.widget<SlideView>(find.byType(SlideView)).overrides, isEmpty);
    await g.moveBy(const Offset(10, 10));
    await g.up();
    await t.pump();
    expect(posOf(s, 'a'), const Offset(100, 100));
    expect(s.revision, rev);
    app.modalHidden();
    await t.pump();
  });

  testWidgets('session swap disposes controller without edits', (t) async {
    final s = fixtureSession();
    final alerts = RecordingAlerts()..keepAnswers.add(KeepChoice.delete);
    final app = await pumpCanvas(t, s, services: AppServices(alerts: alerts));
    final rev = s.revision;
    final g = await press(t, screenOf(t, const Offset(150, 150)));
    await g.moveBy(const Offset(50, 50));
    await t.pump();
    final before = t.state(find.byType(CanvasInteraction));
    final swap = app.newDocument();
    await t.pump();
    await swap;
    await t.pump();
    expect(identical(app.session, s), isFalse);
    expect(t.state(find.byType(CanvasInteraction)), same(before));
    await g.moveBy(const Offset(10, 10));
    await g.up();
    await t.pump();
    expect(s.revision, rev);
    expect(posOf(s, 'a'), const Offset(100, 100));
    final next = app.session!;
    expect(next.isDirty, isFalse);
    expect(next.undo.canUndo, isFalse);
    expect(t.widget<SlideView>(find.byType(SlideView)).overrides, isEmpty);
  });

  testWidgets('removing the canvas mid-drag makes no edit', (t) async {
    final s = fixtureSession();
    await pumpCanvas(t, s);
    final rev = s.revision;
    final g = await press(t, screenOf(t, const Offset(150, 150)));
    await g.moveBy(const Offset(50, 50));
    await t.pump();
    await t.pumpWidget(const SizedBox());
    await g.up();
    await t.pump();
    expect(s.revision, rev);
  });

  group('crop mode does not switch itself back on', () {
    /// Image `im` at 100,100 400x400 and shape `b` at 1000,100.
    DocumentSession imageSession() => sessionWith(
      oneSlide([
        slideObject(
          'im',
          core.ImageObject(
            geometry: geo(x: 100, y: 100, w: 400, h: 400),
            resource: core.Resource.indirect('a.png'),
          ),
        ),
        rect('b', geo(x: 1000, y: 100)),
      ]),
    );

    Future<(AppState, DocumentSession)> enterCrop(WidgetTester t) async {
      final s = imageSession();
      final app = await pumpCanvas(t, s);
      s.select(ObjectSelection('s1', {'im'}));
      await t.pump();
      app.setCropObject('im');
      await t.pump();
      expect(app.cropObject, 'im');
      return (app, s);
    }

    Future<void> expectDragMoves(
      WidgetTester t,
      AppState app,
      DocumentSession s,
    ) async {
      expect(app.cropObject, isNull);
      // Away from snap candidates: the image moves by 80,80 slide points.
      await t.pump(const Duration(milliseconds: 400));
      await dragObject(t, const Offset(300, 300), const Offset(40, 40));
      expect(s.undo.undoLabel, 'Move');
      expect(posOf(s, 'im'), const Offset(180, 180));
      expect(app.cropObject, isNull);
    }

    testWidgets('after the selection changes and comes back', (t) async {
      final (app, s) = await enterCrop(t);
      s.select(SlideSelection(const ['s1']));
      await t.pump();
      expect(app.cropObject, isNull);
      s.select(ObjectSelection('s1', {'im'}));
      await t.pump();
      await expectDragMoves(t, app, s);
    });

    testWidgets('after lock and unlock', (t) async {
      final (app, s) = await enterCrop(t);
      s.setLocked(true);
      await t.pump();
      expect(app.cropObject, isNull);
      s.setLocked(false);
      await t.pump();
      await expectDragMoves(t, app, s);
    });

    testWidgets('after a modal opens and closes', (t) async {
      final (app, s) = await enterCrop(t);
      app.modalShown();
      await t.pump();
      await t.pump();
      expect(app.cropObject, isNull);
      app.modalHidden();
      await t.pump();
      await t.pump();
      await expectDragMoves(t, app, s);
    });
  });
}
