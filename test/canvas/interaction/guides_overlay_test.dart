import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/app/theme.dart';
import 'package:freenote/canvas/interaction/guides_overlay.dart';
import 'package:freenote/canvas/snap_engine.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/shell/canvas/canvas_viewport.dart';
import 'package:freenote/shell/canvas/slide_view.dart';

import '../../support/presentations.dart';

/// `a` (100,100 200x100) and `b` (700,400 100x100).
DocumentSession fixtureSession() => sessionWith(
  oneSlide([
    rect('a', geo(x: 100, y: 100, w: 200, h: 100)),
    rect('b', geo(x: 700, y: 400)),
  ]),
);

Future<void> pumpCanvas(
  WidgetTester t,
  DocumentSession session,
  CanvasZoom zoom,
) async {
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
}

double viewScale(WidgetTester t) =>
    t.widget<SlideView>(find.byType(SlideView)).scale;

Offset screenOf(WidgetTester t, Offset p) =>
    t.getTopLeft(find.byType(SlideView)) + p * viewScale(t);

Finder get guidePaint => find.descendant(
  of: find.byType(GuidesOverlay),
  matching: find.byType(CustomPaint),
);

GuidesPainter painter(WidgetTester t) =>
    t.widget<CustomPaint>(guidePaint.first).painter! as GuidesPainter;

Future<TestGesture> press(WidgetTester t, Offset screen) async {
  final g = await t.createGesture(
    kind: PointerDeviceKind.mouse,
    buttons: kPrimaryMouseButton,
  );
  await g.down(screen);
  await t.pump();
  return g;
}

String labelText(WidgetTester t) => t
    .widget<Text>(
      find.descendant(
        of: find.byKey(const Key('guide-label')),
        matching: find.byType(Text),
      ),
    )
    .data!;

void main() {
  for (final (name, zoom, scale) in [
    ('fit', const ZoomFit(), 0.5),
    ('100%', const ZoomPercent(1), 1.0),
  ]) {
    testWidgets('guide lines draw in yellow at the snapped screen positions '
        'and the label shows X/Y ($name)', (t) async {
      final s = fixtureSession();
      await pumpCanvas(t, s, zoom);
      expect(viewScale(t), scale);
      // Slide coordinates of a's body; drag it to snap on b's left/top.
      final g = await press(t, screenOf(t, const Offset(150, 150)));
      await g.moveTo(screenOf(t, const Offset(747, 447)));
      await t.pump();
      expect(painter(t).guides, isNotEmpty);
      expect(
        painter(t).guides
            .any((x) => x.axis == GuideAxis.vertical && x.position == 700),
        isTrue,
      );
      final o = t.getTopLeft(guidePaint.first);
      final ro = t.renderObject(guidePaint.first);
      // Vertical guide x = 700 from y 400 to 500; the 400 top line.
      expect(
        ro,
        paints
          ..line(
            color: FreenoteTheme.guideColor,
            p1: Offset(700 * scale, 400 * scale),
            p2: Offset(700 * scale, 500 * scale),
          )
          ..line(
            color: FreenoteTheme.guideColor,
            p1: Offset(700 * scale, 400 * scale),
            p2: Offset(900 * scale, 400 * scale),
          ),
      );
      expect(o, t.getTopLeft(find.byType(SlideView)));
      expect(labelText(t), 'X: 700  Y: 400');
      await g.up();
      await t.pump();
      expect(find.byKey(const Key('guide-label')), findsNothing);
      expect(painter(t).guides, isEmpty);
    });
  }

  testWidgets('labels show W and H while resizing', (t) async {
    final s = fixtureSession();
    await pumpCanvas(t, s, const ZoomFit());
    s.select(ObjectSelection('s1', {'a'}));
    await t.pump();
    final g = await press(t, screenOf(t, const Offset(300, 200)));
    await g.moveTo(screenOf(t, const Offset(697, 397)));
    await t.pump();
    expect(labelText(t), 'W: 600  H: 300');
    expect(painter(t).guides, hasLength(2));
    await g.up();
    await t.pump();
    expect(find.byKey(const Key('guide-label')), findsNothing);
    expect(painter(t).guides, isEmpty);
  });

  testWidgets('the label sits 16 px below-right of the pointer and flips '
      'near the edges', (t) async {
    final s = fixtureSession();
    await pumpCanvas(t, s, const ZoomFit());
    final start = screenOf(t, const Offset(150, 150));
    final g = await press(t, start);
    final p = screenOf(t, const Offset(300, 300));
    await g.moveTo(p);
    await t.pump();
    expect(
      t.getTopLeft(find.byKey(const Key('guide-label'))),
      p + const Offset(kLabelOffset, kLabelOffset),
    );
    final far = screenOf(t, const Offset(2000, 1100));
    await g.moveTo(far);
    await t.pump();
    final r = t.getRect(find.byKey(const Key('guide-label')));
    expect(r.right, lessThanOrEqualTo(far.dx));
    expect(r.bottom, lessThanOrEqualTo(far.dy));
    await g.up();
  });

  testWidgets('equal-spacing guides draw as segments with end ticks', (
    t,
  ) async {
    final s = sessionWith(
      oneSlide([
        rect('l', geo(x: 200, y: 300)),
        rect('r', geo(x: 700, y: 300)),
        rect('m', geo(x: 453, y: 600)),
      ]),
    );
    await pumpCanvas(t, s, const ZoomPercent(1));
    final g = await press(t, screenOf(t, const Offset(500, 650)));
    await g.moveTo(screenOf(t, const Offset(500, 350)));
    await t.pump();
    final eq = painter(t).guides.where((x) => x.equalSpacing).toList();
    expect(eq, hasLength(2));
    await g.up();
  });

  testWidgets('an equal-spacing guide paints a segment with end ticks, '
      'scaled to screen pixels', (t) async {
    await t.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: CustomPaint(
          size: Size(1000, 1000),
          painter: GuidesPainter([
            Guide(
              axis: GuideAxis.horizontal,
              position: 350,
              from: 300,
              to: 450,
              equalSpacing: true,
            ),
          ], 2),
        ),
      ),
    );
    final ro = t.renderObject(find.byType(CustomPaint).last);
    expect(
      ro,
      paints
        ..line(
          color: FreenoteTheme.guideColor,
          p1: const Offset(600, 700),
          p2: const Offset(900, 700),
        )
        ..line(
          color: FreenoteTheme.guideColor,
          p1: const Offset(600, 698),
          p2: const Offset(600, 702),
        )
        ..line(
          color: FreenoteTheme.guideColor,
          p1: const Offset(900, 698),
          p2: const Offset(900, 702),
        ),
    );
  });
}
