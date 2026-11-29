import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../app/theme.dart';
import 'fill_paint.dart';

/// Space between a text box's edge and its text, on every side.
const kTextInset = 8.0;

/// The font size of a run that does not say.
const kDefaultTextSize = 36.0;

/// Indent per list level.
const kListIndent = 40.0;

/// Width reserved for the list marker; the paragraph text starts after it.
const kMarkerWidth = 28.0;

/// Line height as a multiple of the font size at line spacing 1.0 (Inter's
/// natural line height).
const kLineHeight = 1.2;

/// Inter at [kDefaultTextSize], black, no line-height override.
TextStyle baseTextStyle() => const TextStyle(
  fontFamily: FreenoteTheme.fontFamily,
  fontSize: kDefaultTextSize,
  color: Color(0xFF000000),
);

TextAlign alignOf(core.ParagraphAlignment a) => switch (a) {
  core.ParagraphAlignment.left => TextAlign.left,
  core.ParagraphAlignment.center => TextAlign.center,
  core.ParagraphAlignment.right => TextAlign.right,
  core.ParagraphAlignment.justified => TextAlign.justify,
};

/// The style a run adds over its surroundings; null properties inherit.
TextStyle runStyle(core.CharacterProperties c) => TextStyle(
  fontFamily: c.fontName,
  fontSize: c.fontSize,
  fontWeight: switch (c.bold) {
    true => FontWeight.w700,
    false => FontWeight.w400,
    null => null,
  },
  fontStyle: switch (c.italic) {
    true => FontStyle.italic,
    false => FontStyle.normal,
    null => null,
  },
  decoration: switch (c.underline) {
    true => TextDecoration.underline,
    false => TextDecoration.none,
    null => null,
  },
  color: c.color == null ? null : uiColor(c.color!),
);

/// The runs of [p] as spans over [base].
List<TextSpan> runSpans(core.Paragraph p) => [
  for (final r in p.runs) TextSpan(text: r.text, style: runStyle(r.properties)),
];

/// The whole text as one span tree: one child per run, with a `\n` child
/// between paragraphs.
TextSpan buildSpan(core.Text t, {TextStyle? base}) {
  final children = <TextSpan>[];
  for (var i = 0; i < t.paragraphs.length; i++) {
    if (i > 0) children.add(const TextSpan(text: '\n'));
    children.addAll(runSpans(t.paragraphs[i]));
  }
  return TextSpan(style: base ?? baseTextStyle(), children: children);
}

/// The marker of paragraph [paragraphIndex]: empty for a non-list paragraph.
/// Numbers and letters count over the preceding paragraphs of the same level
/// and style; a lower level or a non-list paragraph restarts the count
/// (deeper paragraphs in between do not).
String listMarker(core.Text t, int paragraphIndex) {
  final p = t.paragraphs[paragraphIndex].properties;
  final level = p.listLevel;
  switch (p.listStyle) {
    case core.ListStyle.none:
      return '';
    case core.ListStyle.bullet:
      return switch (level) {
        0 => '•',
        1 => '–',
        _ => '·',
      };
    case core.ListStyle.number || core.ListStyle.letter:
      var n = 1;
      for (var j = paragraphIndex - 1; j >= 0; j--) {
        final q = t.paragraphs[j].properties;
        if (q.listStyle == core.ListStyle.none || q.listLevel < level) break;
        if (q.listLevel == level) {
          if (q.listStyle != p.listStyle) break;
          n++;
        }
      }
      if (p.listStyle == core.ListStyle.number) return '$n.';
      return '${String.fromCharCode(0x61 + (n - 1) % 26)}.';
  }
}

bool _isList(core.Paragraph p) => p.properties.listStyle != core.ListStyle.none;

/// Left indent of a paragraph's text column: the level indent plus the
/// marker width for list paragraphs.
double paragraphIndent(core.Paragraph p) => _isList(p)
    ? math.max(0, p.properties.listLevel) * kListIndent + kMarkerWidth
    : 0;

TextStyle _paragraphBase(core.Paragraph p, TextStyle base) =>
    base.copyWith(height: kLineHeight * p.properties.lineSpacing);

StrutStyle _strut(core.Paragraph p, TextStyle base) {
  var size = base.fontSize ?? kDefaultTextSize;
  for (final r in p.runs) {
    size = math.max(size, r.properties.fontSize ?? 0);
  }
  return StrutStyle(
    fontFamily: base.fontFamily,
    fontSize: size,
    height: kLineHeight * p.properties.lineSpacing,
  );
}

core.Paragraph _emptyParagraph() => core.Paragraph(core.ParagraphProperties(), [
  core.TextRun('', core.CharacterProperties()),
]);

List<core.Paragraph> _paragraphsOf(core.Text t) =>
    t.paragraphs.isEmpty ? [_emptyParagraph()] : t.paragraphs;

/// Total height of [t] laid out in a box [width] wide, including the
/// [kTextInset] on top and bottom. Empty text is one line.
double measureTextHeight(core.Text t, double width) {
  final base = baseTextStyle();
  final inner = math.max(0.0, width - 2 * kTextInset);
  var h = 0.0;
  for (final p in _paragraphsOf(t)) {
    final pb = _paragraphBase(p, base);
    final tp = TextPainter(
      text: TextSpan(style: pb, children: runSpans(p)),
      textDirection: TextDirection.ltr,
      textAlign: alignOf(p.properties.alignment),
      strutStyle: _strut(p, pb),
    )..layout(maxWidth: math.max(0.0, inner - paragraphIndent(p)));
    h += tp.height;
    tp.dispose();
  }
  return h + 2 * kTextInset;
}

/// The paragraphs of a text stacked top to bottom, each its own [RichText]
/// (so alignment, spacing and list indentation are per paragraph). It
/// lays out exactly as [measureTextHeight] measures, minus the insets.
class TextBlock extends StatelessWidget {
  const TextBlock({super.key, required this.text, this.base});

  final core.Text text;
  final TextStyle? base;

  @override
  Widget build(BuildContext context) {
    final base = this.base ?? baseTextStyle();
    final paragraphs = _paragraphsOf(text);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < paragraphs.length; i++)
          _paragraph(
            paragraphs[i],
            text.paragraphs.isEmpty ? '' : listMarker(text, i),
            base,
          ),
      ],
    );
  }

  Widget _paragraph(core.Paragraph p, String marker, TextStyle base) {
    final pb = _paragraphBase(p, base);
    final body = RichText(
      text: TextSpan(style: pb, children: runSpans(p)),
      textDirection: TextDirection.ltr,
      textAlign: alignOf(p.properties.alignment),
      strutStyle: _strut(p, pb),
    );
    if (!_isList(p)) return body;
    final markerStyle = p.runs.isEmpty
        ? pb
        : pb.merge(runStyle(p.runs.first.properties));
    return Padding(
      padding: EdgeInsets.only(
        left: math.max(0, p.properties.listLevel) * kListIndent,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: kMarkerWidth,
            child: RichText(
              text: TextSpan(text: marker, style: markerStyle),
              textDirection: TextDirection.ltr,
              strutStyle: _strut(p, pb),
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}
