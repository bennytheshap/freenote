import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/canvas/text_style.dart';
import 'package:freenote_core/freenote_core.dart' as core;

core.Paragraph para(
  String s, {
  int level = 0,
  core.ListStyle style = core.ListStyle.none,
  double spacing = 1,
}) => core.Paragraph(
  core.ParagraphProperties(
    listLevel: level,
    listStyle: style,
    lineSpacing: spacing,
  ),
  [core.TextRun(s, core.CharacterProperties())],
);

void main() {
  test('listMarker counts numbers over consecutive same-level paragraphs and '
      'restarts', () {
    const n = core.ListStyle.number;
    final t = core.Text([
      para('a', style: n),
      para('b', style: n),
      para('c', level: 1, style: n),
      para('d', level: 1, style: n),
      para('e', style: n),
      para('plain'),
      para('f', style: n),
    ]);
    expect(
      [for (var i = 0; i < 7; i++) listMarker(t, i)],
      [
        '1.', '2.', '1.', '2.', '3.', '', '1.', //
      ],
    );
  });

  test('bullets by level and letters', () {
    final t = core.Text([
      para('a', style: core.ListStyle.bullet),
      para('b', level: 1, style: core.ListStyle.bullet),
      para('c', level: 2, style: core.ListStyle.bullet),
      para('d', style: core.ListStyle.letter),
      para('e', style: core.ListStyle.letter),
    ]);
    expect(
      [for (var i = 0; i < 5; i++) listMarker(t, i)],
      [
        '•', '–', '·', 'a.', 'b.', //
      ],
    );
  });

  test('measureTextHeight grows with narrower width and line spacing', () {
    final t = core.Text([para('word ' * 30)]);
    expect(measureTextHeight(t, 200), greaterThan(measureTextHeight(t, 800)));
    final spaced = core.Text([para('word ' * 30, spacing: 2)]);
    expect(
      measureTextHeight(spaced, 400),
      greaterThan(measureTextHeight(t, 400)),
    );
  });

  test('empty text measures one line plus insets', () {
    final h = measureTextHeight(core.Text(const []), 300);
    expect(h, greaterThan(2 * kTextInset + 10));
  });

  test('buildSpan applies run properties over the base', () {
    final t = core.Text([
      core.Paragraph(core.ParagraphProperties(), [
        core.TextRun('a', core.CharacterProperties(bold: true, fontSize: 20)),
        core.TextRun('b', core.CharacterProperties(underline: true)),
      ]),
      core.Paragraph(core.ParagraphProperties(), [
        core.TextRun('c', core.CharacterProperties()),
      ]),
    ]);
    final span = buildSpan(t);
    final kids = span.children!.cast<TextSpan>();
    expect(kids.map((k) => k.text), ['a', 'b', '\n', 'c']);
    expect(kids[0].style!.fontWeight, FontWeight.w700);
    expect(kids[0].style!.fontSize, 20);
    expect(kids[1].style!.decoration, TextDecoration.underline);
    expect(span.style!.fontFamily, 'Inter');
    expect(span.style!.fontSize, kDefaultTextSize);
  });

  test('alignOf maps all alignments', () {
    expect(alignOf(core.ParagraphAlignment.justified), TextAlign.justify);
    expect(alignOf(core.ParagraphAlignment.center), TextAlign.center);
  });

  group('computeShrinkScale', () {
    core.Text sized(String s, double size) => core.Text([
      core.Paragraph(core.ParagraphProperties(), [
        core.TextRun(s, core.CharacterProperties(fontSize: size)),
      ]),
    ]);

    Future<double> blockHeight(
      WidgetTester t,
      core.Text text,
      double width,
      double scale,
    ) async {
      await t.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: TextBlock(text: text, fontScale: scale),
            ),
          ),
        ),
      );
      return t.getSize(find.byType(TextBlock)).height;
    }

    test('text that fits is not shrunk', () {
      expect(computeShrinkScale(sized('Hi', 24), const Size(400, 200)), 1.0);
    });

    testWidgets('overflowing text shrinks until it fits', (t) async {
      final text = sized('word ' * 12, 48);
      const box = Size(400, 100);
      final s = computeShrinkScale(text, box);
      expect(s, lessThan(1.0));
      expect(s, greaterThan(0.25));
      // Painted at that scale it fits; noticeably larger it does not.
      expect(
        await blockHeight(t, text, box.width, s),
        lessThanOrEqualTo(box.height),
      );
      expect(
        await blockHeight(t, text, box.width, math.min(1.0, s * 1.05)),
        greaterThan(box.height),
      );
    });

    test('a tiny box clamps at minScale', () {
      final t = sized('word ' * 400, 120);
      expect(computeShrinkScale(t, const Size(40, 10)), 0.25);
      expect(computeShrinkScale(t, const Size(40, 10), minScale: 0.5), 0.5);
    });

    test('zero, negative and non-finite boxes return 1.0', () {
      final t = sized('word ' * 100, 48);
      for (final box in [
        const Size(400, 0),
        const Size(0, 100),
        const Size(-5, 100),
        const Size(400, -1),
        const Size(double.infinity, 100),
        const Size(400, double.nan),
      ]) {
        expect(computeShrinkScale(t, box), 1.0, reason: '$box');
      }
    });

    test('shrinking is monotonic in the amount of text', () {
      const box = Size(400, 100);
      var last = 1.0;
      for (final n in [10, 30, 60, 120, 240]) {
        final s = computeShrinkScale(sized('word ' * n, 48), box);
        expect(s, lessThanOrEqualTo(last + 1e-9));
        last = s;
      }
    });
  });
}
