import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/canvas/media_images.dart';
import 'package:freenote/canvas/object_views/image_view.dart';
import 'package:freenote/canvas/object_views/shape_view.dart';
import 'package:freenote/canvas/text_style.dart' hide kDefaultFontSize;
import 'package:freenote/shell/canvas/slide_view.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../support/images.dart';
import '../../support/presentations.dart';

const slideSize = (width: 1920.0, height: 1080.0);

Future<void> pumpObjects(
  WidgetTester t,
  List<core.SlideObject> objects, {
  MediaLookup? media,
  MediaImages? images,
  Map<String, core.Geometry> overrides = const {},
  String? hiddenText,
  double scale = 1,
}) => t.pumpWidget(
  Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SlideView(
        slide: core.Slide(id: 's', contents: objects),
        slideSize: slideSize,
        scale: scale,
        media: media,
        images: images,
        overrides: overrides,
        hiddenText: hiddenText,
      ),
    ),
  ),
);

List<ShapePainter> shapePainters(WidgetTester t) => t
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((c) => c.painter)
    .whereType<ShapePainter>()
    .toList();

List<ImagePainter> imagePainters(WidgetTester t) => t
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((c) => c.painter)
    .whereType<ImagePainter>()
    .toList();

core.SlideObject shape(
  String id, {
  core.Geometry? g,
  double opacity = 1,
  core.Fill? fill,
  core.Stroke? stroke,
  core.Shadow? shadow,
}) => slideObject(
  id,
  core.ShapeObject(
    geometry: g ?? geo(),
    opacity: opacity,
    path: core.ShapePath('rectangle', const {}),
    fill: fill,
    stroke: stroke,
    shadow: shadow,
  ),
);

void main() {
  final sample = samplePresentation().slides.single.contents;

  testWidgets('textbox paints its text with run properties', (t) async {
    await pumpObjects(t, [sample.first]);
    final rich = t.widget<RichText>(find.byType(RichText));
    final runs = <TextSpan>[];
    rich.text.visitChildren((s) {
      if (s is TextSpan && s.text != null) runs.add(s);
      return true;
    });
    expect(runs.map((r) => r.text), ['Hel', 'lo']);
    expect(runs[1].style!.fontWeight, FontWeight.w700);
  });

  testWidgets('shape paints fill, stroke and respects opacity', (t) async {
    await pumpObjects(t, [
      shape(
        'a',
        opacity: 0.5,
        fill: core.ColorFill(rgb(1, 0, 0)),
        stroke: core.Stroke(color: rgb(0, 0, 1), width: 3),
      ),
    ]);
    final p = shapePainters(t).single;
    expect(p.fill, isA<core.ColorFill>());
    expect(p.stroke!.width, 3);
    expect(p.path.preset, 'rectangle');
    expect(t.widget<Opacity>(find.byType(Opacity)).opacity, 0.5);
  });

  testWidgets('shadow painter field present only when set', (t) async {
    await pumpObjects(t, [
      shape(
        'a',
        shadow: core.Shadow(
          offset: 4,
          blur: 6,
          opacity: 0.5,
          angle: 315,
          color: rgb(0, 0, 0),
        ),
      ),
      shape('b', shadow: core.Shadow.none()),
    ]);
    final ps = shapePainters(t);
    expect(ps[0].shadow, isNotNull);
    expect(ps[1].shadow?.isNone ?? true, isTrue);
  });

  testWidgets('rotation is counter-clockwise: 90 moves top edge to the left', (
    t,
  ) async {
    await pumpObjects(t, [
      shape('a', g: geo(x: 100, y: 100, w: 200, h: 100, rotation: 90)),
    ]);
    final box = t.renderObject<RenderBox>(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is ShapePainter,
      ),
    );
    // Box centre is (200, 150); the top-edge midpoint starts 50 above it.
    final top = box.localToGlobal(const Offset(100, 0));
    expect(top.dx, closeTo(150, 1e-6));
    expect(top.dy, closeTo(150, 1e-6));
  });

  testWidgets('flips mirror content about the centre', (t) async {
    await pumpObjects(t, [
      shape('a', g: geo(x: 0, y: 0, w: 100, h: 50, flipH: true)),
    ]);
    final box = t.renderObject<RenderBox>(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is ShapePainter,
      ),
    );
    final left = box.localToGlobal(Offset.zero);
    expect(left.dx, closeTo(100, 1e-6));
    expect(left.dy, closeTo(0, 1e-6));
  });

  testWidgets('hidden object is not painted', (t) async {
    await pumpObjects(t, [
      shape('a', fill: core.ColorFill(rgb(1, 0, 0))),
      core.SlideObject(
        id: 'b',
        isVisible: false,
        object: core.ShapeObject(
          geometry: geo(),
          path: core.ShapePath('rectangle', const {}),
        ),
      ),
    ]);
    expect(shapePainters(t), hasLength(1));
  });

  testWidgets('group paints children in slide coordinates', (t) async {
    await pumpObjects(t, [sample[3]]);
    final rects = [
      for (final f
          in find
              .byWidgetPredicate(
                (w) => w is CustomPaint && w.painter is ShapePainter,
              )
              .evaluate())
        t.getRect(find.byElementPredicate((e) => e == f)),
    ];
    expect(rects, [
      const Rect.fromLTWH(500, 500, 100, 100),
      const Rect.fromLTWH(700, 500, 100, 100),
    ]);
  });

  testWidgets('group opacity multiplies children', (t) async {
    await pumpObjects(t, [
      slideObject(
        'g',
        core.Group(
          geometry: geo(),
          opacity: 0.4,
          children: [shape('c', g: geo(x: 10, y: 10))],
        ),
      ),
    ]);
    expect(t.widget<Opacity>(find.byType(Opacity).first).opacity, 0.4);
  });

  testWidgets('unknown object paints a placeholder only if it has a size', (
    t,
  ) async {
    final sized = core.UnknownObject(
      variant: 'hologram',
      raw: {'geometry': geo(w: 50, h: 40).toJson()},
    );
    final sizeless = core.UnknownObject(variant: 'hologram', raw: 7);
    await pumpObjects(t, [slideObject('u', sized)]);
    expect(find.byKey(const ValueKey('unknown_u')), findsOneWidget);
    await pumpObjects(t, [slideObject('v', sizeless)]);
    expect(find.byKey(const ValueKey('unknown_v')), findsNothing);
  });

  testWidgets('image without media is a grey box', (t) async {
    await pumpObjects(t, [sample[2]]);
    await t.pump();
    expect(imagePainters(t).single.image, isNull);
  });

  testWidgets('image with media paints the crop rect', (t) async {
    final images = MediaImages();
    await pumpObjects(
      t,
      [
        slideObject(
          'i',
          core.ImageObject(
            geometry: geo(w: 80, h: 40),
            resource: core.Resource.indirect('a.png'),
            crop: const core.CropRect(left: 0, top: 0, width: 1, height: 0.5),
          ),
        ),
      ],
      media: (id) => id == 'a.png' ? kTinyPng : null,
      images: images,
    );
    await t.runAsync(() async {
      await images.load(core.Resource.indirect('a.png'), (_) => kTinyPng);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pump();
    final p = imagePainters(t).single;
    expect(p.image, isA<ui.Image>());
    expect(p.crop.height, 0.5);
  });

  testWidgets('unresolvable media identifier is a grey box', (t) async {
    await pumpObjects(t, [sample[2]], media: (_) => null);
    await t.pump();
    expect(imagePainters(t).single.image, isNull);
  });

  testWidgets('SlideView scale scales every object uniformly', (t) async {
    await pumpObjects(t, [
      shape('a', g: geo(x: 100, y: 60, w: 200, h: 100)),
    ], scale: 0.5);
    final r = t.getRect(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is ShapePainter,
      ),
    );
    expect(r, const Rect.fromLTWH(50, 30, 100, 50));
  });

  testWidgets('overrides replace geometry', (t) async {
    await pumpObjects(
      t,
      [shape('a', g: geo(x: 0, y: 0, w: 10, h: 10))],
      overrides: {'a': geo(x: 30, y: 40, w: 20, h: 20)},
    );
    final r = t.getRect(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is ShapePainter,
      ),
    );
    expect(r, const Rect.fromLTWH(30, 40, 20, 20));
  });

  testWidgets('hiddenText suppresses text of that object only', (t) async {
    final a = slideObject(
      'a',
      core.Textbox(geometry: geo(), text: plainText('One')),
    );
    final b = slideObject(
      'b',
      core.Textbox(geometry: geo(y: 200), text: plainText('Two')),
    );
    await pumpObjects(t, [a, b], hiddenText: 'a');
    final texts = t
        .widgetList<RichText>(find.byType(RichText))
        .map((r) => r.text.toPlainText());
    expect(texts, ['Two']);
  });

  testWidgets('painted text height agrees with measureTextHeight', (t) async {
    final text = core.Text([
      core.Paragraph(core.ParagraphProperties(), [
        core.TextRun('word ' * 20, core.CharacterProperties()),
      ]),
      core.Paragraph(
        core.ParagraphProperties(
          listStyle: core.ListStyle.bullet,
          lineSpacing: 1.5,
        ),
        [core.TextRun('item ' * 15, core.CharacterProperties(fontSize: 24))],
      ),
      core.Paragraph(core.ParagraphProperties(), [
        core.TextRun('', core.CharacterProperties()),
      ]),
    ]);
    await pumpObjects(t, [
      slideObject('x', core.Textbox(geometry: geo(w: 500, h: 50), text: text)),
    ]);
    final block = t.getSize(find.byKey(const ValueKey('text_block_x')));
    expect(
      block.height + 2 * kTextInset,
      closeTo(measureTextHeight(text, 500), 1),
    );
  });
}
