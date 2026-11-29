import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/icons.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/canvas/geometry_math.dart';
import 'package:freenote/canvas/interaction/selection_overlay.dart';
import 'package:freenote/canvas/selection_frame.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/shell/canvas/canvas_viewport.dart';
import 'package:freenote/shell/canvas/slide_view.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../support/presentations.dart';

/// `a` (100,100 200x100), rotated `rot` (800,400 200x100 at 90 degrees),
/// locked `lk` (1000,100 100x100).
DocumentSession fixtureSession() => sessionWith(
  oneSlide([
    rect('a', geo(x: 100, y: 100, w: 200, h: 100)),
    rect('rot', geo(x: 800, y: 400, w: 200, h: 100, rotation: 90)),
    rect('lk', geo(x: 1000, y: 100), locked: true),
  ]),
);

Future<AppState> pumpCanvas(
  WidgetTester t,
  DocumentSession session, {
  CanvasZoom zoom = const ZoomFit(),
}) async {
  t.view.physicalSize = const Size(1040, 700);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final app = AppState.forTest(session)..zoom = zoom;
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

double viewScale(WidgetTester t) =>
    t.widget<SlideView>(find.byType(SlideView)).scale;

Offset screenOf(WidgetTester t, Offset p) =>
    t.getTopLeft(find.byType(SlideView)) + p * viewScale(t);

SelectionOverlayPainter painter(WidgetTester t) =>
    t
            .widget<CustomPaint>(
              find.descendant(
                of: find.byType(CanvasSelectionOverlay),
                matching: find.byType(CustomPaint),
              ),
            )
            .painter!
        as SelectionOverlayPainter;

Future<void> select(WidgetTester t, DocumentSession s, Set<String> ids) async {
  s.select(ObjectSelection('s1', ids));
  await t.pump();
}

Future<TestGesture> press(WidgetTester t, Offset screen) async {
  final g = await t.createGesture(
    kind: PointerDeviceKind.mouse,
    buttons: kPrimaryMouseButton,
  );
  await g.down(screen);
  await t.pump();
  return g;
}

void expectGeo(core.Geometry a, core.Geometry b) {
  expect(a.position.x, closeTo(b.position.x, 1e-6));
  expect(a.position.y, closeTo(b.position.y, 1e-6));
  expect(a.size.width, closeTo(b.size.width, 1e-6));
  expect(a.size.height, closeTo(b.size.height, 1e-6));
  expect(a.rotation, closeTo(b.rotation, 1e-6));
}

MouseCursor cursor() =>
    RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1)!;

void main() {
  testWidgets('handles keep constant screen size at 50% and 200% zoom', (
    t,
  ) async {
    for (final zoom in const [ZoomPercent(0.5), ZoomPercent(2)]) {
      final s = fixtureSession();
      await pumpCanvas(t, s, zoom: zoom);
      await select(t, s, {'a'});
      final p = painter(t);
      expect(p.scale, zoom.scale);
      expect(p.handles, hasLength(9));
      for (final h in p.handles) {
        expect(
          h.size * p.scale,
          h.handle is RotateHandle ? kRotateHandleSize : kHandleSize,
        );
      }
      // The rotate handle sits 24 screen px above the top centre.
      final rot = p.handles.firstWhere((h) => h.handle is RotateHandle);
      expect((const Offset(200, 100) - rot.center).dy * p.scale, 24);
    }
  });

  testWidgets('handle hit area is 8px', (t) async {
    final s = fixtureSession();
    await pumpCanvas(t, s, zoom: const ZoomPercent(2));
    await select(t, s, {'a'});
    // 7.5 screen px right of the right-edge handle grabs it.
    var g = await press(
      t,
      screenOf(t, const Offset(300, 150)) + const Offset(7.5, 0),
    );
    await g.moveBy(const Offset(20, 0));
    await t.pump();
    await g.up();
    await t.pump();
    expect(geoOf(s, 'a').size.width, closeTo(210, 1e-9));
    expect(s.undo.undoLabel, 'Resize');
    await t.pump(const Duration(milliseconds: 400));
    // 8.5 screen px right of it misses (a marquee from empty space).
    await select(t, s, {'a'});
    final before = geoOf(s, 'a');
    g = await press(
      t,
      screenOf(t, const Offset(310, 150)) + const Offset(8.5, 0),
    );
    await g.moveBy(const Offset(20, 0));
    await t.pump();
    await g.up();
    await t.pump();
    expect(geoOf(s, 'a'), before);
  });

  testWidgets('rotated object shows rotated outline and frame', (t) async {
    final s = fixtureSession();
    await pumpCanvas(t, s);
    await select(t, s, {'rot'});
    final p = painter(t);
    final g = geoOf(s, 'rot');
    expect(p.frame, g);
    expect(p.outlines, [g]);
    final cs = objectCorners(g);
    final tl = p.handles.firstWhere(
      (h) => h.handle == const ResizeHandle(Handle.topLeft),
    );
    expect((tl.center - cs[0]).distance, lessThan(1e-9));
    expect(tl.rotation, 90);
  });

  testWidgets('cursor over handles follows the handle and frame rotation', (
    t,
  ) async {
    final s = fixtureSession();
    await pumpCanvas(t, s);
    await select(t, s, {'a'});
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: screenOf(t, const Offset(300, 150)));
    await t.pump();
    expect(cursor(), SystemMouseCursors.resizeLeftRight);
    await mouse.moveTo(screenOf(t, const Offset(300, 200)));
    await t.pump();
    expect(cursor(), SystemMouseCursors.resizeUpLeftDownRight);
    // At fit (0.5) the rotate handle is 48 slide units above the top.
    await mouse.moveTo(screenOf(t, const Offset(200, 52)));
    await t.pump();
    expect(cursor(), SystemMouseCursors.grab);
    await mouse.moveTo(screenOf(t, const Offset(200, 150)));
    await t.pump();
    expect(cursor(), SystemMouseCursors.move);
    await mouse.removePointer();

    // The right edge of a quarter-turned object drags up and down.
    await select(t, s, {'rot'});
    final right = handleSpecsFor(
      geoOf(s, 'rot'),
      viewScale(t),
    ).firstWhere((h) => h.handle == const ResizeHandle(Handle.right)).center;
    final m2 = await t.createGesture(kind: PointerDeviceKind.mouse);
    await m2.addPointer(location: screenOf(t, right));
    await t.pump();
    expect(cursor(), SystemMouseCursors.resizeUpDown);
    await m2.removePointer();
  });

  testWidgets('cursor is grabbing while rotating', (t) async {
    final s = fixtureSession();
    await pumpCanvas(t, s);
    await select(t, s, {'a'});
    final g = await press(t, screenOf(t, const Offset(200, 52)));
    await g.moveTo(screenOf(t, const Offset(100, 50)));
    await t.pump();
    expect(cursor(), SystemMouseCursors.grabbing);
    await g.up();
    await t.pump();
    expect(s.undo.undoLabel, 'Rotate');
    expect(geoOf(s, 'a').rotation, closeTo(45, 1e-9));
  });

  testWidgets('lock badge shown for a locked selection, with no handles', (
    t,
  ) async {
    final s = fixtureSession();
    await pumpCanvas(t, s);
    await select(t, s, {'a'});
    expect(find.byIcon(FreenoteIcons.lock), findsNothing);
    await select(t, s, {'lk'});
    expect(find.byIcon(FreenoteIcons.lock), findsOneWidget);
    expect(painter(t).handles, isEmpty);
    expect(painter(t).outlines, [geoOf(s, 'lk')]);
    // At the frame's top-right in screen space.
    final badge = t.getRect(find.byKey(const Key('selection-lock-badge')));
    final tr = screenOf(t, const Offset(1100, 100));
    expect((badge.bottomLeft - tr).distance, lessThan(8));
  });

  testWidgets('overlay follows the live preview during a resize', (t) async {
    final s = fixtureSession();
    await pumpCanvas(t, s);
    await select(t, s, {'a'});
    final g = await press(t, screenOf(t, const Offset(300, 200)));
    await g.moveTo(screenOf(t, const Offset(400, 260)));
    await t.pump();
    final live = geo(x: 100, y: 100, w: 300, h: 160);
    expectGeo(painter(t).frame!, live);
    expect(painter(t).outlines, hasLength(1));
    expectGeo(painter(t).outlines.single, live);
    final br = painter(t).handles
        .firstWhere((h) => h.handle == const ResizeHandle(Handle.bottomRight));
    expect((br.center - const Offset(400, 260)).distance, lessThan(1e-6));
    // Esc cancels: nothing written, the overlay snaps back.
    final rev = s.revision;
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(painter(t).frame, geoOf(s, 'a'));
    await g.up();
    await t.pump();
    expect(s.revision, rev);
    expect(geoOf(s, 'a'), geo(x: 100, y: 100, w: 200, h: 100));
  });

  testWidgets('overlay follows a move', (t) async {
    final s = fixtureSession();
    await pumpCanvas(t, s);
    await select(t, s, {'a'});
    final g = await press(t, screenOf(t, const Offset(150, 150)));
    await g.moveTo(screenOf(t, const Offset(250, 250)));
    await t.pump();
    expectGeo(painter(t).frame!, geo(x: 200, y: 200, w: 200, h: 100));
    expect(painter(t).handles, hasLength(9));
    await g.up();
    await t.pump();
  });

  testWidgets('the outset leaves the visible slide where it was', (t) async {
    final s = fixtureSession();
    await pumpCanvas(t, s);
    // Fit at 0.5 in 1040x700: a 960x540 slide centred.
    expect(t.getTopLeft(find.byType(SlideView)), const Offset(40, 80));
    expect(t.getSize(find.byType(SlideView)), const Size(960, 540));
  });

  testWidgets('rotate handle above an object at the slide top is grabbable', (
    t,
  ) async {
    final s = sessionWith(
      oneSlide([rect('top', geo(x: 500, y: 0, w: 200, h: 100))]),
    );
    await pumpCanvas(t, s);
    await select(t, s, {'top'});
    // 24 screen px above the top edge: 48 slide units above the slide.
    final handle = screenOf(t, const Offset(600, -48));
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: handle);
    await t.pump();
    expect(cursor(), SystemMouseCursors.grab);
    await mouse.removePointer();
    final g = await press(t, handle);
    await g.moveTo(screenOf(t, const Offset(500, 50)));
    await t.pump();
    await g.up();
    await t.pump();
    expect(s.undo.undoLabel, 'Rotate');
    expect(geoOf(s, 'top').rotation, closeTo(90, 1e-9));
  });

  testWidgets('edge handle of a full-bleed object is grabbable off the slide', (
    t,
  ) async {
    final s = sessionWith(
      oneSlide([rect('bg', geo(x: 0, y: 0, w: 1920, h: 1080))]),
    );
    await pumpCanvas(t, s);
    await select(t, s, {'bg'});
    final g = await press(
      t,
      screenOf(t, const Offset(1920, 540)) + const Offset(5, 0),
    );
    await g.moveBy(const Offset(-20, 0));
    await t.pump();
    await g.up();
    await t.pump();
    expect(s.undo.undoLabel, 'Resize');
    expectGeo(geoOf(s, 'bg'), geo(x: 0, y: 0, w: 1880, h: 1080));
    // A press in the outset away from any handle is an empty-canvas press.
    await t.pump(const Duration(milliseconds: 400));
    final e = await press(
      t,
      screenOf(t, const Offset(960, 1080)) + const Offset(0, 20),
    );
    await e.up();
    await t.pump();
    expect(s.selection, SlideSelection(['s1']));
  });
}
