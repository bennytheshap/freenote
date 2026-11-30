import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/shell/canvas/slide_view.dart';
import 'package:freenote/shell/navigator/slide_thumbnail.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../support/presentations.dart';

void main() {
  testWidgets('thumbnail shows objects and stays non-interactive', (t) async {
    final slide = samplePresentation().slides.single;
    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            child: SlideThumbnail(
              slide: slide,
              number: 1,
              slideSize: (width: 1920, height: 1080),
              width: 200,
              selected: false,
              focused: false,
            ),
          ),
        ),
      ),
    );
    expect(find.byType(RichText), findsWidgets);
    expect(
      find.descendant(
        of: find.byType(SlideThumbnail),
        matching: find.byType(IgnorePointer),
      ),
      findsWidgets,
    );
    expect(find.byType(RepaintBoundary), findsWidgets);
  });

  testWidgets('thumbnail uses the layout background and hides prompts', (
    t,
  ) async {
    final bg = core.ColorFill(core.Color(0, 0.2, 0.6, 1));
    final layout = core.SlideLayout(id: 'l', name: 'L', background: bg);
    final slide = core.Slide(
      id: 's',
      layout: 'L',
      contents: [
        core.SlideObject(
          id: 't',
          sourceKind: core.SourceKind.placeholder,
          placeholderType: core.PlaceholderType.title,
          placeholderUnknown: const {'prompt': 'Title'},
          object: core.Textbox(
            geometry: core.Geometry(
              position: (x: 0, y: 0),
              size: (width: 400, height: 100),
            ),
            text: core.Text([
              core.Paragraph(core.ParagraphProperties(), const []),
            ]),
          ),
        ),
      ],
    );
    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            child: SlideThumbnail(
              slide: slide,
              number: 1,
              slideSize: (width: 1920, height: 1080),
              width: 200,
              selected: false,
              focused: false,
              layout: layout,
              stylesheet: core.Stylesheet.empty,
            ),
          ),
        ),
      ),
    );
    final painter = t
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<SlideBackgroundPainter>()
        .single;
    expect(painter.fill, bg);
    expect(find.text('Title'), findsNothing);
  });
}
