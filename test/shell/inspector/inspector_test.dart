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
import 'package:freenote/shell/inspector/document_inspector.dart';
import 'package:freenote/shell/inspector/inspector.dart';
import 'package:freenote/shell/inspector/style_panel.dart';
import 'package:freenote/shell/inspector/text_panel.dart';
import 'package:freenote_core/freenote_core.dart' as core;
import 'package:macos_ui/macos_ui.dart';

core.Geometry geo() =>
    core.Geometry(position: (x: 0, y: 0), size: (width: 10, height: 10));

core.Presentation presentationWithObjects() => core.Presentation(
  slides: [
    core.Slide(
      id: 's1',
      contents: [
        core.SlideObject(
          id: 'text',
          object: core.Textbox(geometry: geo(), text: core.Text(const [])),
        ),
        core.SlideObject(
          id: 'shape',
          object: core.ShapeObject(
            geometry: geo(),
            path: core.ShapePath('ellipse', const {}),
          ),
        ),
        core.SlideObject(
          id: 'image',
          object: core.ImageObject(
            geometry: geo(),
            resource: core.Resource.indirect('a.png'),
          ),
        ),
        core.SlideObject(
          id: 'group',
          object: core.Group(
            geometry: geo(),
            children: [
              core.SlideObject(
                id: 'inner',
                object: core.ShapeObject(
                  geometry: geo(),
                  path: core.ShapePath('ellipse', const {}),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  ],
);

Future<(AppState, DocumentSession)> pumpInspector(
  WidgetTester t, {
  DocumentSession? session,
  InspectorMode mode = InspectorMode.format,
  bool withCanvas = false,
}) async {
  t.view.physicalSize = const Size(1200, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final s = session ?? DocumentSession.untitled();
  final app = AppState.forTest(s);
  app.setPanels(app.panels.copyWith(mode: mode));
  await t.pumpWidget(
    MacosApp(
      theme: FreenoteTheme.light(),
      home: FreenoteScope(
        state: app,
        child: Row(
          children: [
            if (withCanvas) const Expanded(child: CanvasViewport()),
            const SizedBox(width: 260, child: Inspector()),
          ],
        ),
      ),
    ),
  );
  await t.pump();
  return (app, s);
}

DocumentSession deck(int n) {
  final s = DocumentSession.untitled();
  s.edit('Add', (tx) {
    for (var i = 1; i < n; i++) {
      core.seedSlide(tx, core.Slide(id: ''));
    }
  });
  return s;
}

Finder checkbox() => find.byType(MacosCheckbox);

void main() {
  test('inspectorContextFor maps every selection kind', () {
    final p = presentationWithObjects();
    InspectorContext of(Selection s) => inspectorContextFor(s, p);
    expect(of(const NoSelection()), InspectorContext.none);
    expect(of(SlideSelection(['s1'])), InspectorContext.slide);
    expect(of(ObjectSelection('s1', {'text'})), InspectorContext.text);
    expect(of(ObjectSelection('s1', {'shape'})), InspectorContext.shape);
    expect(of(ObjectSelection('s1', {'image'})), InspectorContext.image);
    expect(of(ObjectSelection('s1', {'group'})), InspectorContext.shape);
    expect(of(ObjectSelection('s1', {'inner'})), InspectorContext.shape);
    expect(
      of(ObjectSelection('s1', {'text', 'shape'})),
      InspectorContext.multiple,
    );
    // Unresolvable selections have nothing to format.
    expect(of(ObjectSelection('s1', {'gone'})), InspectorContext.none);
    expect(of(ObjectSelection('nope', {'text'})), InspectorContext.none);
    expect(of(ObjectSelection('s1', {})), InspectorContext.none);
  });

  test('formatTabsFor matches Keynote tab names', () {
    expect(formatTabsFor(InspectorContext.slide), ['Slide']);
    expect(formatTabsFor(InspectorContext.text), ['Style', 'Text', 'Arrange']);
    expect(formatTabsFor(InspectorContext.shape), ['Style', 'Text', 'Arrange']);
    expect(formatTabsFor(InspectorContext.image), [
      'Style',
      'Image',
      'Arrange',
    ]);
    expect(formatTabsFor(InspectorContext.multiple), ['Style', 'Arrange']);
    expect(formatTabsFor(InspectorContext.none), isEmpty);
  });

  testWidgets('Format with a slide selected shows Slide tab and skip box', (
    t,
  ) async {
    await pumpInspector(t);
    expect(find.byType(MacosSegmentedControl), findsOneWidget);
    expect(find.text('Slide'), findsOneWidget);
    expect(find.text('Skip slide'), findsOneWidget);
    expect(t.widget<MacosCheckbox>(checkbox()).value, isFalse);
  });

  testWidgets('Format with nothing selected says so', (t) async {
    final s = DocumentSession.untitled();
    s.select(const NoSelection());
    await pumpInspector(t, session: s);
    expect(find.text('Nothing selected.'), findsOneWidget);
    expect(find.byType(MacosSegmentedControl), findsNothing);
  });

  testWidgets('Skip slide checkbox toggles skip', (t) async {
    final (_, s) = await pumpInspector(t);
    await t.tap(checkbox());
    await t.pump();
    expect(s.presentation.slides.single.isSkipped, isTrue);
    expect(t.widget<MacosCheckbox>(checkbox()).value, isTrue);
    await t.tap(checkbox());
    await t.pump();
    expect(s.presentation.slides.single.isSkipped, isFalse);
  });

  testWidgets('Skip slide checkbox is mixed for mixed selection', (t) async {
    final s = deck(3);
    final ids = [for (final x in s.presentation.slides) x.id];
    s.select(SlideSelection([ids[0]]));
    s.toggleSkip();
    s.select(SlideSelection([ids[0], ids[1]]));
    await pumpInspector(t, session: s);
    expect(t.widget<MacosCheckbox>(checkbox()).value, isNull);

    // Clicking a mixed box skips them all.
    await t.tap(checkbox());
    await t.pump();
    expect(s.presentation.slides.take(2).every((x) => x.isSkipped), isTrue);
    expect(t.widget<MacosCheckbox>(checkbox()).value, isTrue);
  });

  testWidgets('Animate mode shows placeholder text', (t) async {
    await pumpInspector(t, mode: InspectorMode.animate);
    expect(find.text('Animate'), findsOneWidget);
    expect(
      find.text(
        'Select an object to add an animation, or select a slide to add a '
        'transition.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Document mode changes slide size, undoable', (t) async {
    final (_, s) = await pumpInspector(t, mode: InspectorMode.document);
    expect(find.text('Document'), findsOneWidget);
    expect(find.text('Slide Size'), findsOneWidget);
    expect(s.presentation.slideSize, kWideSlideSize);
    expect(find.text('Wide (16:9)'), findsOneWidget);

    await t.tap(find.byType(MacosPopupButton<core.Size2>));
    await t.pumpAndSettle();
    await t.tap(find.text('Standard (4:3)').last);
    await t.pumpAndSettle();
    expect(s.presentation.slideSize, kStandardSlideSize);
    expect(s.presentation.slideSize, (width: 1024, height: 768));
    expect(find.text('Standard (4:3)'), findsOneWidget);

    s.undoLast();
    await t.pump();
    expect(s.presentation.slideSize, kWideSlideSize);
    expect(find.text('Wide (16:9)'), findsOneWidget);
  });

  testWidgets('Custom slide size is shown read-only', (t) async {
    final s = DocumentSession.untitled();
    s.edit(
      'x',
      (tx) => tx.set(core.kPresentationId, core.Prop.slideSize, {
        'width': 800,
        'height': 600,
      }),
    );
    await pumpInspector(t, session: s, mode: InspectorMode.document);
    expect(find.text('Custom'), findsOneWidget);
  });

  testWidgets('changing slide size keeps unknown keys in slide_size', (
    t,
  ) async {
    final s = DocumentSession.untitled();
    s.edit(
      'x',
      (tx) => tx.set(core.kPresentationId, core.Prop.slideSize, {
        'width': 1920,
        'height': 1080,
        'units': 'px',
      }),
    );
    await pumpInspector(t, session: s, mode: InspectorMode.document);
    await t.tap(find.byType(MacosPopupButton<core.Size2>));
    await t.pumpAndSettle();
    await t.tap(find.text('Standard (4:3)').last);
    await t.pumpAndSettle();
    expect(s.presentation.slideSize, kStandardSlideSize);
    expect(s.presentation.slideSizeUnknown, {'units': 'px'});
  });

  testWidgets('slide size change re-renders the canvas at the new size', (
    t,
  ) async {
    final (app, s) = await pumpInspector(
      t,
      mode: InspectorMode.document,
      withCanvas: true,
    );
    Size slideBox() => t.getSize(find.byType(SlideView));
    SlideView view() => t.widget<SlideView>(find.byType(SlideView));
    expect(view().slideSize, kWideSlideSize);
    final wide = slideBox();
    expect(wide.width / wide.height, closeTo(16 / 9, 1e-6));
    final wideFit = app.fitScale;

    await t.tap(find.byType(MacosPopupButton<core.Size2>));
    await t.pumpAndSettle();
    await t.tap(find.text('Standard (4:3)').last);
    await t.pumpAndSettle();

    expect(view().slideSize, kStandardSlideSize);
    final std = slideBox();
    expect(std.width / std.height, closeTo(4 / 3, 1e-6));
    expect(view().scale, closeTo(app.fitScale, 1e-9));
    expect(app.fitScale, isNot(closeTo(wideFit, 1e-6)));
    expect(std.width, closeTo(1024 * app.fitScale, 1e-6));

    s.undoLast();
    await t.pumpAndSettle();
    expect(view().slideSize, kWideSlideSize);
    expect(app.fitScale, closeTo(wideFit, 1e-9));
  });

  testWidgets('selected tab persists, else falls back to the first', (t) async {
    final s = DocumentSession.untitled();
    s.edit('Add', (tx) {
      core.seedSlide(tx, presentationWithObjects().slides.single);
    });
    final slide = s.presentation.slides.last;
    String idOf(String kind) => slide.contents.firstWhere((o) {
      final x = o.object;
      return switch (kind) {
        'text' => x is core.Textbox,
        'image' => x is core.ImageObject,
        _ => x is core.ShapeObject,
      };
    }).id;
    s.select(ObjectSelection(slide.id, {idOf('text')}));
    await pumpInspector(t, session: s);
    // First tab selected: Style panel shown.
    expect(find.byType(StylePanel), findsOneWidget);
    expect(find.text('Arrange'), findsOneWidget);
    await t.tap(find.text('Text'));
    await t.pump();
    expect(find.byType(TextPanel), findsOneWidget);

    s.select(ObjectSelection(slide.id, {idOf('shape')}));
    await t.pump();
    expect(find.byType(TextPanel), findsOneWidget);

    s.select(ObjectSelection(slide.id, {idOf('image')}));
    await t.pump();
    // 'Text' no longer exists: back to the first tab (Style).
    expect(find.byType(StylePanel), findsOneWidget);
    expect(find.text('Image'), findsOneWidget);
    expect(find.text('Text'), findsNothing);
  });
}
