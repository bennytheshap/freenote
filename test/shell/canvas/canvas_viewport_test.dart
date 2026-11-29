import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/app/theme.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/document/slide_commands.dart';
import 'package:freenote/shell/canvas/canvas_viewport.dart';
import 'package:freenote/shell/canvas/slide_view.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../support/presentations.dart';

Future<AppState> pumpViewport(
  WidgetTester t, {
  DocumentSession? session,
  Size size = const Size(1040, 700),
  CanvasZoom zoom = const ZoomFit(),
  bool empty = false,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final app = AppState.forTest(
    empty ? null : (session ?? DocumentSession.untitled()),
  )..zoom = zoom;
  await t.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: FreenoteScope(state: app, child: const CanvasViewport()),
    ),
  );
  await t.pump();
  return app;
}

void main() {
  test('fitScale', () {
    expect(
      fitScale((width: 1920, height: 1080), const Size(1040, 1000)),
      closeTo(0.5, 1e-9),
    );
    expect(fitScale((width: 1920, height: 1080), const Size(10, 10)), 0.05);
  });

  testWidgets('fit centres slide at fit scale', (t) async {
    final app = await pumpViewport(t);
    expect(t.getSize(find.byType(SlideView)), const Size(960, 540));
    expect(t.getCenter(find.byType(SlideView)), const Offset(520, 350));
    expect(app.fitScale, closeTo(0.5, 1e-9));
    expect(
      t.widget<ColoredBox>(find.byType(ColoredBox).first).color,
      FreenoteTheme.canvasBackground,
    );
  });

  testWidgets('200% zoom scrolls and keeps size', (t) async {
    await pumpViewport(t, zoom: const ZoomPercent(2));
    expect(t.getSize(find.byType(SlideView)), const Size(3840, 2160));
    expect(find.byType(Scrollable), findsNWidgets(2));
    final top = t.getTopLeft(find.byType(SlideView));
    expect(top, const Offset(40, 40));
  });

  testWidgets('small zoom keeps the slide centred', (t) async {
    await pumpViewport(t, zoom: const ZoomPercent(0.25));
    expect(t.getSize(find.byType(SlideView)), const Size(480, 270));
    expect(t.getCenter(find.byType(SlideView)), const Offset(520, 350));
  });

  testWidgets('colour background reaches the painter; none is null', (t) async {
    await pumpViewport(t);
    SlideBackgroundPainter painter() => t
        .widgetList<CustomPaint>(
          find.descendant(
            of: find.byType(SlideView),
            matching: find.byType(CustomPaint),
          ),
        )
        .map((p) => p.painter)
        .whereType<SlideBackgroundPainter>()
        .single;
    expect(painter().fill, isNull);

    final session = DocumentSession.untitled();
    final fill = core.ColorFill(core.Color(0, 0, 1, 1));
    session.edit(
      'bg',
      (tx) => tx.set(
        session.presentation.slides.single.id,
        core.Prop.background,
        fill.toJson(),
      ),
    );
    await pumpViewport(t, session: session);
    expect(painter().fill, fill);
  });

  testWidgets('empty deck shows hint', (t) async {
    await pumpViewport(t);
    final session = DocumentSession.untitled();
    session.select(const NoSelection());
    await pumpViewport(t, session: session);
    expect(find.text('Click + to add a slide.'), findsOneWidget);
    expect(find.byType(SlideView), findsNothing);
  });

  testWidgets('no document shows hint', (t) async {
    await pumpViewport(t, empty: true);
    expect(find.text('Click + to add a slide.'), findsOneWidget);
  });

  testWidgets('skipped focused slide still displays', (t) async {
    final session = DocumentSession.untitled();
    session.toggleSkip();
    expect(session.presentation.slides.single.isSkipped, isTrue);
    await pumpViewport(t, session: session);
    expect(find.byType(SlideView), findsOneWidget);
  });

  testWidgets('resizing the viewport updates the fit scale', (t) async {
    final app = await pumpViewport(t);
    expect(app.fitScale, closeTo(0.5, 1e-9));
    t.view.physicalSize = const Size(2000, 1160);
    await t.pump();
    await t.pump();
    expect(app.fitScale, closeTo(1.0, 1e-9));
  });

  testWidgets('reporting fit scale does not loop frames', (t) async {
    final app = await pumpViewport(t);
    var notifications = 0;
    app.addListener(() => notifications++);
    for (var i = 0; i < 5; i++) {
      await t.pump();
    }
    expect(notifications, 0);
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('viewport shows the focused slide objects', (t) async {
    await pumpViewport(t, session: sessionWith(samplePresentation()));
    expect(find.byType(RichText), findsNWidgets(2));
    final view = t.widget<SlideView>(find.byType(SlideView));
    expect(view.media, isNotNull);
    expect(view.media!('missing'), isNull);
  });
}
