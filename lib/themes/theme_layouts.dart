// The nine canonical layouts, parameterised by theme and slide size. Pure
// Dart (no Flutter).

import 'package:freenote_core/freenote_core.dart' as core;

import 'theme_presets.dart';

/// The canonical layout names every theme defines, in order.
const List<String> kCanonicalLayoutNames = [
  'Title',
  'Title & Subtitle',
  'Title & Bullets',
  'Title Only',
  'Photo',
  'Photo & Bullets',
  'Quote',
  'Section',
  'Blank',
];

/// Font scale for [size]: 1 for 16:9, smaller for 4:3 (whose slide units are
/// narrower).
double fontScaleFor(core.Size2 size) =>
    size.width / size.height > 1.5 ? 1 : 0.72;

typedef _Rect = (double x, double y, double w, double h);

final class _Builder {
  _Builder(this.t, this.size)
    : wide = size.width / size.height > 1.5,
      styles = buildThemeStylesheet(t, fontScale: fontScaleFor(size));

  final ThemeSpec t;
  final core.Size2 size;
  final bool wide;
  final core.Stylesheet styles;

  core.Geometry geo(_Rect r) => core.Geometry(
    position: (x: r.$1 * size.width, y: r.$2 * size.height),
    size: (width: r.$3 * size.width, height: r.$4 * size.height),
  );

  core.SlideObject text({
    required String id,
    required core.PlaceholderType type,
    required String prompt,
    required String style,
    required _Rect rect,
    bool visible = true,
    core.Color? ink,
    String? sentinel,
  }) {
    final def = styles.paragraphStyle(style)!;
    final props = core.ParagraphProperties(
      alignment: def.paragraph.alignment,
      listStyle: def.paragraph.listStyle,
      lineSpacing: def.paragraph.lineSpacing,
      styleName: style,
    );
    return core.SlideObject(
      id: id,
      sourceKind: core.SourceKind.placeholder,
      placeholderType: type,
      placeholderUnknown: {'prompt': prompt},
      isVisible: visible,
      object: core.Textbox(
        geometry: geo(rect),
        autoGrow: false,
        shrinkToFit: true,
        text: core.Text([
          core.Paragraph(props, [
            if (sentinel != null)
              core.TextRun(sentinel, core.CharacterProperties(color: ink)),
          ]),
        ]),
      ),
    );
  }

  core.SlideObject slideNumber(String layout, core.Color ink) => text(
    id: 'ph-$layout-number',
    type: core.PlaceholderType.slideNumber,
    prompt: 'Slide Number',
    style: 'Slide Number',
    rect: wide ? (0.86, 0.915, 0.08, 0.05) : (0.84, 0.92, 0.10, 0.05),
    visible: false,
    ink: ink,
    sentinel: '#',
  );

  core.SlideObject media(String layout, _Rect rect, String description) =>
      core.SlideObject(
        id: 'ph-$layout-media',
        sourceKind: core.SourceKind.placeholder,
        placeholderType: core.PlaceholderType.object,
        placeholderUnknown: const {'prompt': 'Image'},
        object: core.ImageObject(
          geometry: geo(rect),
          resource: core.Resource.indirect(''),
          description: description,
          presetIdentifier: 'image_1',
        ),
      );

  core.SlideObject decorBar(String id, _Rect rect) => core.SlideObject(
    id: id,
    sourceKind: core.SourceKind.layout,
    object: core.ShapeObject(
      geometry: geo(rect),
      path: core.ShapePath('rectangle', const {}),
      fill: core.ColorFill(t.accent),
      stroke: core.Stroke.empty(),
    ),
  );

  core.SlideObject decorFrame(String id) => core.SlideObject(
    id: id,
    sourceKind: core.SourceKind.layout,
    object: core.ShapeObject(
      geometry: geo((0.04, 0.06, 0.92, 0.88)),
      path: core.ShapePath('rectangle', const {}),
      fill: core.ColorFill(core.Color(0, 0, 0, 0)),
      stroke: core.Stroke(color: t.accent, width: 3),
    ),
  );

  /// Decoration for the Title (`hero`) and Section layouts.
  List<core.SlideObject> chrome(String layout, _Rect ruleRect) =>
      switch (t.accentStyle) {
        ThemeAccent.none => const [],
        ThemeAccent.hairline => [decorBar('deco-$layout-rule', ruleRect)],
        ThemeAccent.bar => [
          decorBar('deco-$layout-bar', (0.0, 0.0, 0.014, 1.0)),
        ],
        ThemeAccent.frame => [decorFrame('deco-$layout-frame')],
      };

  core.SlideLayout layout(
    String name,
    core.Fill background,
    List<core.SlideObject> contents,
  ) => core.SlideLayout(
    id: 'layout-${_slug(name)}',
    name: name,
    background: background,
    contents: contents,
  );

  List<core.SlideLayout> all() {
    final c = t.contentBackground;
    String slug(String n) => _slug(n);
    final hero = 'title', section = 'section';
    return [
      layout('Title', t.heroBackground, [
        ...chrome(
          hero,
          wide ? (0.08, 0.545, 0.12, 0.005) : (0.09, 0.535, 0.14, 0.006),
        ),
        text(
          id: 'ph-title-title',
          type: core.PlaceholderType.title,
          prompt: 'Title',
          style: 'Title',
          rect: wide ? (0.08, 0.28, 0.84, 0.24) : (0.09, 0.27, 0.82, 0.24),
        ),
        text(
          id: 'ph-title-body',
          type: core.PlaceholderType.body,
          prompt: 'Subtitle',
          style: 'Subtitle',
          rect: wide ? (0.08, 0.58, 0.84, 0.16) : (0.09, 0.57, 0.82, 0.16),
        ),
        slideNumber(hero, t.heroInk),
      ]),
      layout('Title & Subtitle', c, [
        text(
          id: 'ph-${slug('Title & Subtitle')}-title',
          type: core.PlaceholderType.title,
          prompt: 'Title',
          style: 'Heading',
          rect: wide ? (0.08, 0.14, 0.84, 0.20) : (0.09, 0.14, 0.82, 0.20),
        ),
        text(
          id: 'ph-${slug('Title & Subtitle')}-body',
          type: core.PlaceholderType.body,
          prompt: 'Subtitle',
          style: 'Body',
          rect: wide ? (0.08, 0.40, 0.84, 0.40) : (0.09, 0.40, 0.82, 0.40),
        ),
        slideNumber(slug('Title & Subtitle'), t.mutedInk),
      ]),
      layout('Title & Bullets', c, [
        text(
          id: 'ph-${slug('Title & Bullets')}-title',
          type: core.PlaceholderType.title,
          prompt: 'Title',
          style: 'Heading',
          rect: wide ? (0.08, 0.07, 0.84, 0.16) : (0.09, 0.07, 0.82, 0.15),
        ),
        text(
          id: 'ph-${slug('Title & Bullets')}-body',
          type: core.PlaceholderType.body,
          prompt: 'Bullets',
          style: 'Bullet',
          rect: wide ? (0.08, 0.28, 0.84, 0.60) : (0.09, 0.27, 0.82, 0.62),
        ),
        slideNumber(slug('Title & Bullets'), t.mutedInk),
      ]),
      layout('Title Only', c, [
        text(
          id: 'ph-${slug('Title Only')}-title',
          type: core.PlaceholderType.title,
          prompt: 'Title',
          style: 'Heading',
          rect: wide ? (0.08, 0.07, 0.84, 0.16) : (0.09, 0.07, 0.82, 0.15),
        ),
        slideNumber(slug('Title Only'), t.mutedInk),
      ]),
      layout('Photo', c, [
        text(
          id: 'ph-photo-title',
          type: core.PlaceholderType.title,
          prompt: 'Caption',
          style: 'Caption',
          rect: wide ? (0.06, 0.82, 0.84, 0.09) : (0.07, 0.82, 0.78, 0.09),
        ),
        media(
          'photo',
          wide ? (0.06, 0.07, 0.88, 0.70) : (0.07, 0.07, 0.86, 0.70),
          'Slide photo placeholder',
        ),
        slideNumber('photo', t.mutedInk),
      ]),
      layout('Photo & Bullets', c, [
        text(
          id: 'ph-${slug('Photo & Bullets')}-title',
          type: core.PlaceholderType.title,
          prompt: 'Title',
          style: 'Heading',
          rect: wide ? (0.54, 0.08, 0.40, 0.20) : (0.52, 0.08, 0.41, 0.20),
        ),
        media(
          slug('Photo & Bullets'),
          wide ? (0.06, 0.08, 0.42, 0.84) : (0.07, 0.08, 0.40, 0.84),
          'Side photo placeholder',
        ),
        text(
          id: 'ph-${slug('Photo & Bullets')}-body',
          type: core.PlaceholderType.body,
          prompt: 'Bullets',
          style: 'Bullet',
          rect: wide ? (0.54, 0.32, 0.40, 0.56) : (0.52, 0.32, 0.41, 0.56),
        ),
        slideNumber(slug('Photo & Bullets'), t.mutedInk),
      ]),
      layout('Quote', c, [
        decorBar(
          'deco-quote-bar',
          wide ? (0.08, 0.27, 0.006, 0.34) : (0.09, 0.27, 0.008, 0.34),
        ),
        if (t.accentStyle == ThemeAccent.frame) decorFrame('deco-quote-frame'),
        text(
          id: 'ph-quote-body',
          type: core.PlaceholderType.body,
          prompt: 'Quote',
          style: 'Quote',
          rect: wide ? (0.12, 0.25, 0.76, 0.36) : (0.13, 0.25, 0.74, 0.36),
        ),
        text(
          id: 'ph-quote-attribution',
          type: core.PlaceholderType.body,
          prompt: 'Attribution',
          style: 'Caption',
          rect: wide ? (0.12, 0.66, 0.76, 0.08) : (0.13, 0.66, 0.74, 0.08),
        ),
        slideNumber('quote', t.mutedInk),
      ]),
      layout('Section', t.sectionBackground, [
        ...chrome(
          section,
          wide ? (0.08, 0.34, 0.12, 0.005) : (0.09, 0.34, 0.14, 0.006),
        ),
        text(
          id: 'ph-section-title',
          type: core.PlaceholderType.title,
          prompt: 'Section Title',
          style: 'Section Title',
          rect: wide ? (0.08, 0.38, 0.84, 0.26) : (0.09, 0.38, 0.82, 0.26),
        ),
        slideNumber(section, t.sectionInk),
      ]),
      layout('Blank', c, [slideNumber('blank', t.mutedInk)]),
    ];
  }
}

String _slug(String name) => name
    .toLowerCase()
    .replaceAll('&', 'and')
    .replaceAll(RegExp('[^a-z]+'), '-');

/// The nine canonical layouts of [theme] for a slide of [size].
List<core.SlideLayout> buildThemeLayouts(ThemeSpec theme, core.Size2 size) =>
    _Builder(theme, size).all();

/// The stylesheet of [theme] with font sizes scaled for [size].
core.Stylesheet buildThemeStylesheetFor(ThemeSpec theme, core.Size2 size) =>
    buildThemeStylesheet(theme, fontScale: fontScaleFor(size));

/// A slide on [layout] with fresh copies of its placeholders (ids prefixed
/// by [slideId]).
core.Slide instantiateSlide(String slideId, core.SlideLayout layout) =>
    core.Slide(
      id: slideId,
      layout: layout.name,
      contents: [
        for (final o in layout.contents)
          if (o.sourceKind == core.SourceKind.placeholder)
            core.SlideObject(
              id: '$slideId-${o.id}',
              sourceKind: core.SourceKind.placeholder,
              placeholderType: o.placeholderType,
              placeholderUnknown: o.placeholderUnknown,
              isVisible: o.isVisible,
              object: o.object,
            ),
      ],
    );
