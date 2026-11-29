// Colour, font and swatch specs for the built-in themes, plus the stylesheet
// each one builds. Pure Dart (no Flutter): see `theme_catalog.dart`.

import 'dart:math' as math;

import 'package:freenote_core/freenote_core.dart' as core;

/// The canonical paragraph style names every theme defines, in order.
const List<String> kCanonicalParagraphStyles = [
  'Title',
  'Subtitle',
  'Section Title',
  'Heading',
  'Body',
  'Body Small',
  'Bullet',
  'Quote',
  'Caption',
  'Slide Number',
];

/// An opaque-by-default sRGB colour from `0xRRGGBB`.
core.Color rgb(int hex, [double alpha = 1]) => core.Color(
  ((hex >> 16) & 0xFF) / 255,
  ((hex >> 8) & 0xFF) / 255,
  (hex & 0xFF) / 255,
  alpha,
);

double _linear(double c) =>
    c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

double _luminance(core.Color c) =>
    0.2126 * _linear(c.red) +
    0.7152 * _linear(c.green) +
    0.0722 * _linear(c.blue);

/// The WCAG 2.1 contrast ratio between [a] and [b] (1 to 21), ignoring alpha.
double contrastRatio(core.Color a, core.Color b) {
  final la = _luminance(a), lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

final _white = rgb(0xFFFFFF);
final _nearBlack = rgb(0x000000);

/// White or black, whichever reads better on [background]. Always at
/// least 4.5:1.
core.Color bestInk(core.Color background) =>
    contrastRatio(_white, background) >= contrastRatio(_nearBlack, background)
    ? _white
    : _nearBlack;

/// How a theme decorates its Title, Quote and Section layouts.
enum ThemeAccent { none, hairline, bar, frame }

/// Everything that distinguishes one built-in theme.
final class ThemeSpec {
  const ThemeSpec({
    required this.id,
    required this.name,
    required this.description,
    required this.contentBackground,
    required this.heroBackground,
    required this.sectionBackground,
    required this.ink,
    required this.mutedInk,
    required this.heroInk,
    required this.sectionInk,
    required this.accent,
    required this.accentStyle,
    required this.palette,
    required this.titleFont,
    required this.bodyFont,
    required this.numberFont,
    this.titleBold = true,
    this.quoteItalic = true,
  });

  final String id;
  final String name;
  final String description;

  /// Backgrounds of content layouts, the Title layout and the Section layout.
  final core.Fill contentBackground;
  final core.Fill heroBackground;
  final core.Fill sectionBackground;

  /// Text colours on the content, hero (Title) and section backgrounds.
  /// [mutedInk] is for captions and slide numbers on content layouts.
  final core.Color ink;
  final core.Color mutedInk;
  final core.Color heroInk;
  final core.Color sectionInk;

  /// Decorative accent (rules, bars, frames); never used for text.
  final core.Color accent;
  final ThemeAccent accentStyle;

  /// Six theme colours.
  final List<core.Color> palette;
  final String titleFont;
  final String bodyFont;
  final String numberFont;
  final bool titleBold;
  final bool quoteItalic;
}

final _kBlack = rgb(0x000000);

core.CharacterProperties _char(
  String font,
  double size,
  core.Color color, {
  bool bold = false,
  bool italic = false,
}) => core.CharacterProperties(
  fontName: font,
  fontSize: size,
  bold: bold,
  italic: italic,
  color: color,
);

/// The theme's stylesheet: palette, the 10 canonical paragraph styles and 24
/// object swatches. [fontScale] scales every font size (1 for 16:9).
core.Stylesheet buildThemeStylesheet(ThemeSpec t, {double fontScale = 1}) {
  double s(double v) => (v * fontScale).roundToDouble();
  core.ParagraphStyleDef para(
    String name,
    core.CharacterProperties character, {
    core.ParagraphAlignment alignment = core.ParagraphAlignment.left,
    core.ListStyle listStyle = core.ListStyle.none,
    double lineSpacing = 1.0,
  }) => core.ParagraphStyleDef(
    name: name,
    character: character,
    paragraph: core.ParagraphProperties(
      alignment: alignment,
      listStyle: listStyle,
      lineSpacing: lineSpacing,
    ),
  );

  final styles = [
    para(
      'Title',
      _char(t.titleFont, s(112), t.heroInk, bold: t.titleBold),
      lineSpacing: 1.05,
    ),
    para('Subtitle', _char(t.bodyFont, s(52), t.heroInk), lineSpacing: 1.15),
    para(
      'Section Title',
      _char(t.titleFont, s(96), t.sectionInk, bold: t.titleBold),
      lineSpacing: 1.05,
    ),
    para(
      'Heading',
      _char(t.titleFont, s(68), t.ink, bold: t.titleBold),
      lineSpacing: 1.1,
    ),
    para('Body', _char(t.bodyFont, s(44), t.ink), lineSpacing: 1.2),
    para('Body Small', _char(t.bodyFont, s(32), t.ink), lineSpacing: 1.2),
    para(
      'Bullet',
      _char(t.bodyFont, s(44), t.ink),
      listStyle: core.ListStyle.bullet,
      lineSpacing: 1.2,
    ),
    para(
      'Quote',
      _char(t.titleFont, s(60), t.ink, italic: t.quoteItalic),
      lineSpacing: 1.2,
    ),
    para('Caption', _char(t.bodyFont, s(28), t.mutedInk)),
    para(
      'Slide Number',
      _char(t.numberFont, s(24), t.mutedInk),
      alignment: core.ParagraphAlignment.right,
    ),
  ];

  return core.Stylesheet(
    palette: t.palette,
    paragraphStyles: styles,
    objectStyles: {
      core.ObjectStyleKind.text: _textSwatches(t),
      core.ObjectStyleKind.shape: _shapeSwatches(t),
      core.ObjectStyleKind.line: _lineSwatches(t),
      core.ObjectStyleKind.image: _imageSwatches(t),
    },
  );
}

core.Shadow _softShadow() =>
    core.Shadow(offset: 8, blur: 24, opacity: 0.28, angle: 270, color: _kBlack);

core.Stroke _stroke(core.Color c, double w, [core.StrokePattern? p]) =>
    core.Stroke(color: c, width: w, pattern: p ?? core.StrokePattern.solid);

List<core.ObjectStyleDef> _textSwatches(ThemeSpec t) {
  final p = t.palette;
  core.ObjectStyleDef filled(String id, String name, core.Color c) =>
      core.ObjectStyleDef(
        id: id,
        name: name,
        fill: core.ColorFill(c),
        stroke: core.Stroke.empty(),
        textColor: bestInk(c),
      );
  return [
    core.ObjectStyleDef(
      id: 'text_1',
      name: 'Plain text box',
      stroke: core.Stroke.empty(),
    ),
    core.ObjectStyleDef(
      id: 'text_2',
      name: 'Hairline outlined text box',
      stroke: _stroke(t.mutedInk, 2),
    ),
    core.ObjectStyleDef(
      id: 'text_3',
      name: 'Accent outlined text box',
      stroke: _stroke(p[0], 4),
    ),
    filled('text_4', 'Accent filled text box', p[0]),
    filled('text_5', 'Contrast filled text box', t.ink),
    filled('text_6', 'Highlight filled text box', p[3]),
  ];
}

List<core.ObjectStyleDef> _shapeSwatches(ThemeSpec t) {
  final p = t.palette;
  core.ObjectStyleDef filled(
    String id,
    String name,
    core.Color c, [
    core.Shadow? shadow,
  ]) => core.ObjectStyleDef(
    id: id,
    name: name,
    fill: core.ColorFill(c),
    stroke: core.Stroke.empty(),
    shadow: shadow,
    textColor: bestInk(c),
  );
  return [
    filled('shape_1', 'Primary filled shape', p[0]),
    filled('shape_2', 'Secondary filled shape', p[1]),
    filled('shape_3', 'Tertiary filled shape', p[2]),
    filled('shape_4', 'Highlight filled shape', p[3]),
    core.ObjectStyleDef(
      id: 'shape_5',
      name: 'Outlined shape',
      stroke: _stroke(p[0], 6),
    ),
    filled('shape_6', 'Soft shadow shape', p[5], _softShadow()),
  ];
}

List<core.ObjectStyleDef> _lineSwatches(ThemeSpec t) {
  final p = t.palette;
  return [
    core.ObjectStyleDef(
      id: 'line_1',
      name: 'Thin solid line',
      stroke: _stroke(t.ink, 2),
    ),
    core.ObjectStyleDef(
      id: 'line_2',
      name: 'Medium solid line',
      stroke: _stroke(t.ink, 6),
    ),
    core.ObjectStyleDef(
      id: 'line_3',
      name: 'Thick accent line',
      stroke: _stroke(p[0], 12),
    ),
    core.ObjectStyleDef(
      id: 'line_4',
      name: 'Dashed accent line',
      stroke: _stroke(p[0], 6, core.StrokePattern.dash),
    ),
    core.ObjectStyleDef(
      id: 'line_5',
      name: 'Dotted line',
      stroke: _stroke(t.mutedInk, 6, core.StrokePattern.dot),
    ),
    core.ObjectStyleDef(
      id: 'line_6',
      name: 'Secondary accent line',
      stroke: _stroke(p[1], 8),
    ),
  ];
}

List<core.ObjectStyleDef> _imageSwatches(ThemeSpec t) {
  final p = t.palette;
  return [
    core.ObjectStyleDef(
      id: 'image_1',
      name: 'Plain image',
      stroke: core.Stroke.empty(),
    ),
    core.ObjectStyleDef(
      id: 'image_2',
      name: 'Thin frame image',
      stroke: _stroke(t.ink, 4),
    ),
    core.ObjectStyleDef(
      id: 'image_3',
      name: 'Accent frame image',
      stroke: _stroke(p[0], 12),
    ),
    core.ObjectStyleDef(
      id: 'image_4',
      name: 'Soft shadow photo frame',
      stroke: core.Stroke.empty(),
      shadow: _softShadow(),
    ),
    core.ObjectStyleDef(
      id: 'image_5',
      name: 'Rounded image',
      mask: core.ShapePath('rounded_rectangle', const {'corner_radius': 32}),
    ),
    core.ObjectStyleDef(
      id: 'image_6',
      name: 'Circle image',
      mask: core.ShapePath('ellipse', const {}),
    ),
  ];
}

core.Fill solid(int hex) => core.ColorFill(rgb(hex));

/// The 8 built-in theme specs.
final List<ThemeSpec> kThemeSpecs = [
  ThemeSpec(
    id: 'basic_white',
    name: 'Basic White',
    description: 'Crisp white slides with charcoal text.',
    contentBackground: solid(0xFFFFFF),
    heroBackground: solid(0xFFFFFF),
    sectionBackground: solid(0xFFFFFF),
    ink: rgb(0x1F2328),
    mutedInk: rgb(0x4A5058),
    heroInk: rgb(0x1F2328),
    sectionInk: rgb(0x1F2328),
    accent: rgb(0x2F6FDE),
    accentStyle: ThemeAccent.none,
    palette: [
      rgb(0x2F6FDE),
      rgb(0x5B6B7F),
      rgb(0x12877A),
      rgb(0xB9770E),
      rgb(0xD2553F),
      rgb(0x3D4248),
    ],
    titleFont: 'Inter',
    bodyFont: 'Inter',
    numberFont: 'Inter',
    quoteItalic: false,
  ),
  ThemeSpec(
    id: 'basic_black',
    name: 'Basic Black',
    description: 'Deep matte black slides with white text.',
    contentBackground: solid(0x141416),
    heroBackground: solid(0x141416),
    sectionBackground: solid(0x141416),
    ink: rgb(0xF5F5F7),
    mutedInk: rgb(0xB8BCC4),
    heroInk: rgb(0xF5F5F7),
    sectionInk: rgb(0xF5F5F7),
    accent: rgb(0x5AA2FF),
    accentStyle: ThemeAccent.none,
    palette: [
      rgb(0x5AA2FF),
      rgb(0xA5B0C2),
      rgb(0x4CD2B6),
      rgb(0xFFB547),
      rgb(0xFF7A66),
      rgb(0xE5E7EB),
    ],
    titleFont: 'Inter',
    bodyFont: 'Inter',
    numberFont: 'Inter',
    quoteItalic: false,
  ),
  ThemeSpec(
    id: 'editorial',
    name: 'Editorial',
    description: 'Warm ivory pages, high-contrast serif titles, fine rules.',
    contentBackground: solid(0xFAF7F2),
    heroBackground: solid(0xFAF7F2),
    sectionBackground: solid(0xFAF7F2),
    ink: rgb(0x1E1B18),
    mutedInk: rgb(0x5A524A),
    heroInk: rgb(0x1E1B18),
    sectionInk: rgb(0x1E1B18),
    accent: rgb(0xB4513A),
    accentStyle: ThemeAccent.hairline,
    palette: [
      rgb(0xB4513A),
      rgb(0x1E1B18),
      rgb(0x7A6A58),
      rgb(0x2F5D62),
      rgb(0xC58B2A),
      rgb(0x8A9A5B),
    ],
    titleFont: 'Playfair Display',
    bodyFont: 'Source Serif 4',
    numberFont: 'Source Serif 4',
    titleBold: false,
  ),
  ThemeSpec(
    id: 'warm_paper',
    name: 'Warm Paper',
    description: 'Soft cream stock with espresso text and thin borders.',
    contentBackground: solid(0xF4EFE6),
    heroBackground: solid(0xF4EFE6),
    sectionBackground: solid(0xF4EFE6),
    ink: rgb(0x2B2118),
    mutedInk: rgb(0x5B4A3A),
    heroInk: rgb(0x2B2118),
    sectionInk: rgb(0x2B2118),
    accent: rgb(0xB7791F),
    accentStyle: ThemeAccent.frame,
    palette: [
      rgb(0x4A3321),
      rgb(0xB7791F),
      rgb(0x7C8F63),
      rgb(0xA4472A),
      rgb(0x8C7B6B),
      rgb(0x2B2118),
    ],
    titleFont: 'Source Serif 4',
    bodyFont: 'Inter',
    numberFont: 'Inter',
  ),
  ThemeSpec(
    id: 'slate',
    name: 'Slate',
    description: 'Deep slate-navy gradient with ice-blue and amber accents.',
    contentBackground: core.GradientFill([
      core.GradientStop(0, rgb(0x1B2432)),
      core.GradientStop(1, rgb(0x111822)),
    ], 270),
    heroBackground: core.GradientFill([
      core.GradientStop(0, rgb(0x1B2432)),
      core.GradientStop(1, rgb(0x111822)),
    ], 270),
    sectionBackground: core.GradientFill([
      core.GradientStop(0, rgb(0x1B2432)),
      core.GradientStop(1, rgb(0x111822)),
    ], 270),
    ink: rgb(0xF2F5FA),
    mutedInk: rgb(0xB4C0D0),
    heroInk: rgb(0xF2F5FA),
    sectionInk: rgb(0xF2F5FA),
    accent: rgb(0x8EC5FF),
    accentStyle: ThemeAccent.bar,
    palette: [
      rgb(0x8EC5FF),
      rgb(0xF2B14C),
      rgb(0x6FD0C0),
      rgb(0xC9D3E3),
      rgb(0xFF8E7A),
      rgb(0x5E7391),
    ],
    titleFont: 'Plus Jakarta Sans',
    bodyFont: 'Inter',
    numberFont: 'Inter',
    quoteItalic: false,
  ),
  ThemeSpec(
    id: 'cobalt',
    name: 'Cobalt',
    description: 'Bold cobalt title and section slides over clean light pages.',
    contentBackground: solid(0xF7F9FC),
    heroBackground: solid(0x1746A2),
    sectionBackground: solid(0x0F2F73),
    ink: rgb(0x14213D),
    mutedInk: rgb(0x4A5568),
    heroInk: rgb(0xFFFFFF),
    sectionInk: rgb(0xFFFFFF),
    accent: rgb(0x2D7FF9),
    accentStyle: ThemeAccent.bar,
    palette: [
      rgb(0x1746A2),
      rgb(0x2D7FF9),
      rgb(0x0E9F8E),
      rgb(0xF5A524),
      rgb(0xE5484D),
      rgb(0x14213D),
    ],
    titleFont: 'Plus Jakarta Sans',
    bodyFont: 'Inter',
    numberFont: 'Inter',
    quoteItalic: false,
  ),
  ThemeSpec(
    id: 'botanical',
    name: 'Botanical',
    description: 'Sage-tinted pages with forest green section dividers.',
    contentBackground: solid(0xF3F6F2),
    heroBackground: solid(0xF3F6F2),
    sectionBackground: solid(0x1F4E3D),
    ink: rgb(0x1B2A22),
    mutedInk: rgb(0x485A4F),
    heroInk: rgb(0x1B2A22),
    sectionInk: rgb(0xFFFFFF),
    accent: rgb(0x6B8E4E),
    accentStyle: ThemeAccent.hairline,
    palette: [
      rgb(0x1F4E3D),
      rgb(0x6B8E4E),
      rgb(0xB5653A),
      rgb(0xC9962B),
      rgb(0x3E6B8A),
      rgb(0x2B2B2B),
    ],
    titleFont: 'Source Serif 4',
    bodyFont: 'Inter',
    numberFont: 'Inter',
  ),
  ThemeSpec(
    id: 'blueprint',
    name: 'Blueprint',
    description: 'Dark technical navy with monospace headings and cyan frames.',
    contentBackground: solid(0x0E1B2A),
    heroBackground: solid(0x0E1B2A),
    sectionBackground: solid(0x0E1B2A),
    ink: rgb(0xE8F1F8),
    mutedInk: rgb(0xA9BFD1),
    heroInk: rgb(0xE8F1F8),
    sectionInk: rgb(0xE8F1F8),
    accent: rgb(0x4FD8F0),
    accentStyle: ThemeAccent.frame,
    palette: [
      rgb(0x4FD8F0),
      rgb(0x5EEAD4),
      rgb(0xA9BFD1),
      rgb(0xFFC857),
      rgb(0xFF7B7B),
      rgb(0xE8F1F8),
    ],
    titleFont: 'JetBrains Mono',
    bodyFont: 'Inter',
    numberFont: 'JetBrains Mono',
    quoteItalic: false,
  ),
];
