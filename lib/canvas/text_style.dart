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
TextStyle runStyle(core.CharacterProperties c, {double scale = 1}) => TextStyle(
  fontFamily: c.fontName,
  fontSize: c.fontSize == null ? null : c.fontSize! * scale,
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
List<TextSpan> runSpans(core.Paragraph p, {double scale = 1}) => [
  for (final r in p.runs)
    TextSpan(
      text: r.text,
      style: runStyle(r.properties, scale: scale),
    ),
];

/// The whole text as one span tree: one child per run, with a `\n` child
/// between paragraphs.
TextSpan buildSpan(core.Text t, {TextStyle? base, double fontScale = 1.0}) {
  final children = <TextSpan>[];
  for (var i = 0; i < t.paragraphs.length; i++) {
    if (i > 0) children.add(const TextSpan(text: '\n'));
    children.addAll(runSpans(t.paragraphs[i], scale: fontScale));
  }
  return TextSpan(
    style: _scaledBase(base ?? baseTextStyle(), fontScale),
    children: children,
  );
}

TextStyle _scaledBase(TextStyle base, double scale) => scale == 1.0
    ? base
    : base.copyWith(fontSize: (base.fontSize ?? kDefaultTextSize) * scale);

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

TextStyle _paragraphBase(
  core.Paragraph p,
  TextStyle base, [
  double scale = 1,
]) => _scaledBase(
  base,
  scale,
).copyWith(height: kLineHeight * p.properties.lineSpacing);

/// [base] is already scaled; [scale] scales the runs' own sizes.
StrutStyle _strut(core.Paragraph p, TextStyle base, [double scale = 1]) {
  var size = base.fontSize ?? kDefaultTextSize;
  for (final r in p.runs) {
    size = math.max(size, (r.properties.fontSize ?? 0) * scale);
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

/// Height of [t] laid out [width] wide with every font size scaled by
/// [scale], without insets. Empty text is one line.
double _contentHeight(core.Text t, double width, double scale, TextStyle base) {
  var h = 0.0;
  for (final p in _paragraphsOf(t)) {
    final pb = _paragraphBase(p, base, scale);
    final tp = TextPainter(
      text: TextSpan(
        style: pb,
        children: runSpans(p, scale: scale),
      ),
      textDirection: TextDirection.ltr,
      textAlign: alignOf(p.properties.alignment),
      strutStyle: _strut(p, pb, scale),
    )..layout(maxWidth: math.max(0.0, width - paragraphIndent(p)));
    h += tp.height;
    tp.dispose();
  }
  return h;
}

/// Total height of [t] laid out in a box [width] wide, including the
/// [kTextInset] on top and bottom. Empty text is one line.
double measureTextHeight(core.Text t, double width) {
  final inner = math.max(0.0, width - 2 * kTextInset);
  return _contentHeight(t, inner, 1.0, baseTextStyle()) + 2 * kTextInset;
}

/// The font scale in [minScale]..1 at which [text] fits [innerBox] (the box
/// less its insets): 1.0 when it already fits, the largest scale that fits
/// (to within 0.5%) when it overflows, [minScale] when even that overflows.
/// A box that is empty or not finite returns 1.0. Stored sizes are never
/// changed: the caller scales when painting.
double computeShrinkScale(
  core.Text text,
  Size innerBox, {
  double minScale = 0.25,
  TextStyle? base,
}) {
  final w = innerBox.width, h = innerBox.height;
  if (!w.isFinite || !h.isFinite || w <= 0 || h <= 0) return 1.0;
  final b = base ?? baseTextStyle();
  bool fits(double s) => _contentHeight(text, w, s, b) <= h;
  if (fits(1.0)) return 1.0;
  if (!fits(minScale)) return minScale;
  var lo = minScale, hi = 1.0;
  for (var i = 0; i < 10; i++) {
    final mid = (lo + hi) / 2;
    if (fits(mid)) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return lo;
}

/// The paragraphs of a text stacked top to bottom, each its own [RichText]
/// (so alignment, spacing and list indentation are per paragraph). It
/// lays out exactly as [measureTextHeight] measures, minus the insets.
class TextBlock extends StatelessWidget {
  const TextBlock({
    super.key,
    required this.text,
    this.base,
    this.fontScale = 1.0,
  });

  final core.Text text;
  final TextStyle? base;

  /// Multiplies every font size (shrink-to-fit); stored sizes are untouched.
  final double fontScale;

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
    final pb = _paragraphBase(p, base, fontScale);
    final body = RichText(
      text: TextSpan(
        style: pb,
        children: runSpans(p, scale: fontScale),
      ),
      textDirection: TextDirection.ltr,
      textAlign: alignOf(p.properties.alignment),
      strutStyle: _strut(p, pb, fontScale),
    );
    if (!_isList(p)) return body;
    final markerStyle = p.runs.isEmpty
        ? pb
        : pb.merge(runStyle(p.runs.first.properties, scale: fontScale));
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
              strutStyle: _strut(p, pb, fontScale),
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}
