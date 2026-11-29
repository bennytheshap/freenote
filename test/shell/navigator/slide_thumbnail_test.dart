import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/shell/navigator/slide_thumbnail.dart';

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
}
