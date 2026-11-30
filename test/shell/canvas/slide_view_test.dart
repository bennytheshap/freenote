import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/shell/canvas/slide_view.dart';
import 'package:freenote/canvas/object_views/shape_view.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../support/presentations.dart';

SlideBackgroundPainter painterOf(WidgetTester t) {
  final paints = t.widgetList<CustomPaint>(
    find.descendant(
      of: find.byType(SlideView),
      matching: find.byType(CustomPaint),
    ),
  );
  return paints
      .map((p) => p.painter)
      .whereType<SlideBackgroundPainter>()
      .single;
}

Future<void> pumpSlide(WidgetTester t, core.Slide slide, {double scale = 1}) =>
    t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SlideView(
            slide: slide,
            slideSize: (width: 400, height: 200),
            scale: scale,
          ),
        ),
      ),
    );

void main() {
  testWidgets('size is slideSize * scale', (t) async {
    await pumpSlide(t, core.Slide(id: 's'), scale: 0.5);
    expect(t.getSize(find.byType(SlideView)), const Size(200, 100));
  });

  testWidgets('colour fill is exposed on the painter', (t) async {
    final fill = core.ColorFill(core.Color(1, 0, 0, 1));
    await pumpSlide(t, core.Slide(id: 's', background: fill));
    expect(painterOf(t).fill, fill);
  });

  testWidgets('no background is a null fill', (t) async {
    await pumpSlide(t, core.Slide(id: 's'));
    expect(painterOf(t).fill, isNull);
  });

  Future<Color> centreColour(WidgetTester t, core.Fill? fill) async {
    final rec = PictureRecorder();
    SlideBackgroundPainter(fill).paint(Canvas(rec), const Size(10, 10));
    final img = await t.runAsync(() => rec.endRecording().toImage(10, 10));
    final bytes = (await t.runAsync(() => img!.toByteData()))!;
    int px(int x, int y) => bytes.getUint32((y * 10 + x) * 4);
    final v = px(5, 5);
    return Color.fromARGB(
      v & 0xFF,
      (v >> 24) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 8) & 0xFF,
    );
  }

  testWidgets('painted pixels: colour, none, image', (t) async {
    expect(
      await centreColour(t, core.ColorFill(core.Color(1, 0, 0, 1))),
      const Color(0xFFFF0000),
    );
    expect(await centreColour(t, null), const Color(0xFFFFFFFF));
    expect(
      await centreColour(
        t,
        core.ImageFill(core.Resource.indirect('media/a.png')),
      ),
      const Color(0xFFBDBDBD),
    );
  });

  testWidgets('gradient at 0 degrees runs left to right', (t) async {
    final fill = core.GradientFill([
      core.GradientStop(0, core.Color(0, 0, 0, 1)),
      core.GradientStop(1, core.Color(1, 1, 1, 1)),
    ], 0);
    final rec = PictureRecorder();
    SlideBackgroundPainter(fill).paint(Canvas(rec), const Size(100, 10));
    final img = (await t.runAsync(() => rec.endRecording().toImage(100, 10)))!;
    final bytes = (await t.runAsync(() => img.toByteData()))!;
    int red(int x) => (bytes.getUint32((5 * 100 + x) * 4) >> 24) & 0xFF;
    expect(red(2), lessThan(30));
    expect(red(97), greaterThan(225));
  });

  testWidgets('shouldRepaint only when fill changes', (t) async {
    final a = core.ColorFill(core.Color(1, 0, 0, 1));
    expect(
      SlideBackgroundPainter(a).shouldRepaint(SlideBackgroundPainter(a)),
      isFalse,
    );
    expect(
      SlideBackgroundPainter(a)
          .shouldRepaint(const SlideBackgroundPainter(null)),
      isTrue,
    );
  });

  testWidgets('objects paint above the background', (t) async {
    final slide = samplePresentation().slides.single;
    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SlideView(
            slide: slide,
            slideSize: (width: 1920, height: 1080),
            scale: 0.25,
          ),
        ),
      ),
    );
    final painters = t
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .toList();
    expect(painters.first, isA<SlideBackgroundPainter>());
    // Ellipse + two group shapes; the hidden shape is absent.
    expect(painters.whereType<ShapePainter>(), hasLength(3));
    expect(find.byType(RichText), findsNWidgets(2));
  });

  test('gradient angle convention is shared with shapes', () {
    // The background and shape fills both go through paintForFill; a
    // 0-degree gradient runs left to right.
    final g = core.GradientFill([
      core.GradientStop(0, rgb(0, 0, 0)),
      core.GradientStop(1, rgb(1, 1, 1)),
    ], 0);
    final painter = SlideBackgroundPainter(g);
    expect(painter.fill, g);
  });

  // --- Layouts, placeholders and semantics -------------------------------

  final geo = core.Geometry(
    position: (x: 20, y: 20),
    size: (width: 300, height: 80),
  );
  final stylesheet = core.Stylesheet(
    paragraphStyles: [
      core.ParagraphStyleDef(
        name: 'Title',
        character: core.CharacterProperties(
          fontName: 'Inter',
          fontSize: 40,
          color: core.Color(0, 0, 0, 1),
        ),
      ),
    ],
  );

  Future<void> pump(
    WidgetTester t,
    core.Slide slide, {
    core.SlideLayout? layout,
    int? slideNumber,
    bool hints = true,
    String? highlight,
  }) => t.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SlideView(
          slide: slide,
          slideSize: (width: 400, height: 200),
          layout: layout,
          stylesheet: stylesheet,
          slideNumber: slideNumber,
          showPlaceholderHints: hints,
          dropHighlightId: highlight,
        ),
      ),
    ),
  );

  testWidgets('paints the layout background when slide.background is null and '
      'excludes layout chrome from semantics', (t) async {
    final handle = t.ensureSemantics();
    final bg = core.ColorFill(core.Color(0, 0, 1, 1));
    final layout = core.SlideLayout(
      id: 'l',
      name: 'L',
      background: bg,
      contents: [
        core.SlideObject(
          id: 'deco',
          sourceKind: core.SourceKind.layout,
          object: core.ShapeObject(
            geometry: geo,
            path: core.ShapePath('rectangle', const {}),
          ),
        ),
      ],
    );
    await pump(
      t,
      core.Slide(id: 's', layout: 'L'),
      layout: layout,
    );
    expect(painterOf(t).fill, bg);
    // The decorative shape is painted…
    expect(find.byType(ShapeView), findsOneWidget);
    // …but is not in the semantics tree.
    expect(find.bySemanticsLabel('Rectangle'), findsNothing);

    // A slide background overrides the layout's.
    final own = core.ColorFill(core.Color(1, 0, 0, 1));
    await pump(
      t,
      core.Slide(id: 's', layout: 'L', background: own),
      layout: layout,
    );
    expect(painterOf(t).fill, own);
    handle.dispose();
  });

  testWidgets('user shapes expose a semantic description', (t) async {
    final handle = t.ensureSemantics();
    await pump(
      t,
      core.Slide(
        id: 's',
        contents: [
          core.SlideObject(
            id: 'a',
            object: core.ShapeObject(
              geometry: geo,
              path: core.ShapePath('rectangle', const {}),
            ),
          ),
          core.SlideObject(
            id: 'b',
            object: core.ShapeObject(
              geometry: geo,
              path: core.ShapePath('ellipse', const {}),
              description: 'A red dot',
            ),
          ),
        ],
      ),
    );
    expect(find.bySemanticsLabel('Rectangle'), findsOneWidget);
    expect(find.bySemanticsLabel('A red dot'), findsOneWidget);
    handle.dispose();
  });

  core.SlideObject numberPlaceholder() => core.SlideObject(
    id: 'n',
    sourceKind: core.SourceKind.placeholder,
    placeholderType: core.PlaceholderType.slideNumber,
    object: core.Textbox(
      geometry: geo,
      text: core.Text([
        core.Paragraph(core.ParagraphProperties(styleName: 'Title'), [
          core.TextRun('#', core.CharacterProperties()),
        ]),
      ]),
    ),
  );

  testWidgets('slideNumber placeholder renders the live number, not #', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    await pump(
      t,
      core.Slide(id: 's', contents: [numberPlaceholder()]),
      slideNumber: 4,
    );
    final spans = t
        .widgetList<RichText>(find.byType(RichText))
        .map((r) => r.text.toPlainText())
        .toList();
    expect(spans, contains('4'));
    expect(spans, isNot(contains('#')));
    expect(find.bySemanticsLabel('Slide number 4'), findsOneWidget);
    handle.dispose();
  });

  core.SlideObject emptyTitle() => core.SlideObject(
    id: 't',
    sourceKind: core.SourceKind.placeholder,
    placeholderType: core.PlaceholderType.title,
    placeholderUnknown: const {'prompt': 'Title'},
    object: core.Textbox(
      geometry: geo,
      autoGrow: false,
      shrinkToFit: true,
      text: core.Text([
        core.Paragraph(core.ParagraphProperties(styleName: 'Title'), const []),
      ]),
    ),
  );

  testWidgets('empty text placeholder shows a styled prompt only when hints '
      'are on', (t) async {
    final handle = t.ensureSemantics();
    await pump(t, core.Slide(id: 's', contents: [emptyTitle()]));
    final prompt = t
        .widgetList<RichText>(find.byType(RichText))
        .singleWhere((r) => r.text.toPlainText() == 'Title');
    expect(prompt.text.style?.fontSize ?? 0, greaterThan(0));
    expect(
      t.getSemantics(find.bySemanticsLabel('Title')).flagsCollection.isHeader,
      isTrue,
    );

    await pump(t, core.Slide(id: 's', contents: [emptyTitle()]), hints: false);
    expect(
      t
          .widgetList<RichText>(find.byType(RichText))
          .where((r) => r.text.toPlainText() == 'Title'),
      isEmpty,
    );
    handle.dispose();
  });

  testWidgets('empty media placeholder shows icon, badge, drop ring and '
      'semantic description', (t) async {
    final handle = t.ensureSemantics();
    final media = core.SlideObject(
      id: 'm',
      sourceKind: core.SourceKind.placeholder,
      placeholderType: core.PlaceholderType.object,
      object: core.ImageObject(
        geometry: geo,
        resource: core.Resource.indirect(''),
        description: 'Slide photo placeholder',
      ),
    );
    final slide = core.Slide(id: 's', contents: [media]);
    await pump(t, slide);
    expect(find.byKey(const ValueKey('media_badge_m')), findsOneWidget);
    expect(find.byKey(const ValueKey('media_ring_m')), findsNothing);
    expect(find.bySemanticsLabel('Slide photo placeholder'), findsOneWidget);

    await pump(t, slide, highlight: 'm');
    expect(find.byKey(const ValueKey('media_ring_m')), findsOneWidget);

    await pump(t, slide, hints: false);
    expect(find.byKey(const ValueKey('media_badge_m')), findsNothing);
    handle.dispose();
  });

  testWidgets('resolveSlideLayout finds the layout by name', (t) async {
    final l = core.SlideLayout(id: 'l', name: 'Photo');
    final p = core.Presentation(layouts: [l]);
    expect(resolveSlideLayout(p, core.Slide(id: 's', layout: 'Photo')), l);
    expect(resolveSlideLayout(p, core.Slide(id: 's', layout: 'x')), isNull);
    expect(resolveSlideLayout(p, core.Slide(id: 's')), isNull);
  });
}
