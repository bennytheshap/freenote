import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/app/theme.dart';
import 'package:freenote/canvas/interaction/canvas_interaction.dart';
import 'package:freenote/document/document_io.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/file_dialogs.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/shell/canvas/canvas_viewport.dart';
import 'package:freenote/shell/canvas/file_drop.dart';
import 'package:freenote/shell/canvas/slide_view.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../support/fakes.dart';
import '../../support/images.dart';

class Harness {
  Harness(this.app, this.session, this.drops, this.alerts);
  final AppState app;
  final DocumentSession session;
  final FileDropController drops;
  final RecordingAlerts alerts;

  List<core.SlideObject> get contents =>
      session.presentation.slides.first.contents;

  core.Geometry geometry(int i) => contents[i].object.geometry;
}

Future<Harness> pump(
  WidgetTester t, {
  CanvasZoom zoom = const ZoomFit(),
  Size size = const Size(1040, 700),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final session = DocumentSession.untitled();
  final alerts = RecordingAlerts();
  final app = AppState.forTest(
    session,
    services: AppServices(
      io: DocumentIo(write: (path, bytes) async {}),
      dialogs: FakeFileDialogs(),
      alerts: alerts,
    ),
  )..zoom = zoom;
  addTearDown(app.dispose);
  final drops = FileDropController();
  await t.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: FileDropScope(
        source: drops,
        child: FreenoteScope(state: app, child: const CanvasViewport()),
      ),
    ),
  );
  await t.pump();
  return Harness(app, session, drops, alerts);
}

PickedImage png(String name, [int extra = 0]) => PickedImage(
  name,
  Uint8List.fromList([...kTinyPng, ...List.filled(extra, 0)]),
);

/// Drops [files] at the screen point [at] (a point over the canvas).
Future<void> dropAt(
  WidgetTester t,
  Harness h,
  List<PickedImage> files,
  Offset at,
) async {
  final box = t.renderObject<RenderBox>(find.byType(CanvasInteraction));
  await t.runAsync(() async {
    h.drops.drop(files, box.globalToLocal(at));
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });
  await t.pump();
}

void main() {
  testWidgets('two images land at the drop point, 24 apart, one undo step', (
    t,
  ) async {
    final h = await pump(t); // fit: scale 0.5, slide at (80, 80) on screen
    final top = t.getTopLeft(find.byType(SlideView));
    // Slide point (800, 500) is at top + (400, 250).
    await dropAt(t, h, [
      png('a.png'),
      png('b.png', 1),
    ], top + const Offset(400, 250));
    expect(h.contents, hasLength(2));
    final g0 = h.geometry(0), g1 = h.geometry(1);
    expect(g0.position.x + g0.size.width / 2, closeTo(800, 1e-6));
    expect(g0.position.y + g0.size.height / 2, closeTo(500, 1e-6));
    expect(g1.position.x - g0.position.x, closeTo(24, 1e-6));
    expect(g1.position.y - g0.position.y, closeTo(24, 1e-6));
    expect(
      (h.contents[0].object as core.ImageObject).resource,
      core.Resource.indirect('a.png'),
    );
    final s = h.session;
    expect(
      s.selection,
      ObjectSelection(s.focusedSlide!, {h.contents[0].id, h.contents[1].id}),
    );
    expect(s.undo.undoLabel, 'Insert Images');
    s.undo.undo();
    expect(h.contents, isEmpty);
  });

  testWidgets('a non-image alerts by name and the valid files still insert', (
    t,
  ) async {
    final h = await pump(t);
    final top = t.getTopLeft(find.byType(SlideView));
    await dropAt(t, h, [
      PickedImage('notes.txt', Uint8List.fromList([1, 2])),
      png('photo.PNG'),
    ], top + const Offset(200, 100));
    expect(h.contents, hasLength(1));
    expect(h.alerts.messages, hasLength(1));
    expect(h.alerts.messages.single.$2, 'notes.txt: Unsupported file type');
  });

  testWidgets('a drop near the edge is clamped inside the slide', (t) async {
    final h = await pump(t);
    final top = t.getTopLeft(find.byType(SlideView));
    await dropAt(t, h, [png('a.png')], top + const Offset(-30, 600));
    final g = h.geometry(0);
    expect(g.position.x, 0);
    expect(g.position.y + g.size.height, closeTo(1080, 1e-6));
  });

  for (final zoom in [0.5, 2.0]) {
    testWidgets('drop point maps through the ${zoom * 100}% zoom', (t) async {
      final h = await pump(t, zoom: ZoomPercent(zoom));
      final top = t.getTopLeft(find.byType(SlideView));
      // Slide point (600, 300).
      await dropAt(t, h, [png('a.png')], top + Offset(600 * zoom, 300 * zoom));
      final g = h.geometry(0);
      expect(g.position.x + g.size.width / 2, closeTo(600, 1e-6));
      expect(g.position.y + g.size.height / 2, closeTo(300, 1e-6));
    });
  }

  testWidgets('the 200% drop accounts for scrolling', (t) async {
    final h = await pump(t, zoom: const ZoomPercent(2));
    for (final (i, d) in [(0, 300.0), (1, 200.0)]) {
      t
          .state<ScrollableState>(find.byType(Scrollable).at(i))
          .position
          .jumpTo(d);
    }
    await t.pump();
    final top = t.getTopLeft(find.byType(SlideView));
    expect(top.dx, lessThan(40));
    await dropAt(t, h, [png('a.png')], const Offset(500, 400));
    final g = h.geometry(0);
    expect(g.position.x + g.size.width / 2, closeTo((500 - top.dx) / 2, 1e-6));
    expect(g.position.y + g.size.height / 2, closeTo((400 - top.dy) / 2, 1e-6));
  });

  testWidgets('dragging a file over shows a 2 px accent outline', (t) async {
    final h = await pump(t);
    Finder outline() => find.byKey(const Key('drop_outline'));
    expect(outline(), findsNothing);
    h.drops.hover(true);
    await t.pump();
    expect(outline(), findsOneWidget);
    final box = t.widget<DecoratedBox>(outline());
    final border = (box.decoration as BoxDecoration).border! as Border;
    expect(border.top.width, 2);
    expect(border.top.color, FreenoteTheme.selectionAccent);
    expect(t.getRect(outline()), t.getRect(find.byType(SlideView)));
    h.drops.hover(false);
    await t.pump();
    expect(outline(), findsNothing);
  });

  testWidgets('a drop clears the outline and with a modal open inserts '
      'nothing', (t) async {
    final h = await pump(t);
    h.drops.hover(true);
    await t.pump();
    h.app.modalShown();
    await dropAt(t, h, [png('a.png')], t.getCenter(find.byType(SlideView)));
    expect(h.contents, isEmpty);
    expect(find.byKey(const Key('drop_outline')), findsNothing);
  });
}
