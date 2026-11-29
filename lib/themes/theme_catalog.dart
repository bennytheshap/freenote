// The built-in theme catalog: 8 original themes, each with a stylesheet and
// the nine canonical layouts in 16:9 and 4:3. Pure Dart (no Flutter).

import 'package:freenote_core/freenote_core.dart' as core;

import 'theme_layouts.dart';
import 'theme_presets.dart';

export 'theme_layouts.dart' show kCanonicalLayoutNames;
export 'theme_presets.dart' show contrastRatio, kCanonicalParagraphStyles;

/// 16:9, the default slide size.
const core.Size2 kWideSlideSize = (width: 1920, height: 1080);

/// 4:3.
const core.Size2 kStandardSlideSize = (width: 1024, height: 768);

/// A built-in theme.
final class ThemeDefinition {
  const ThemeDefinition._(this._spec);

  final ThemeSpec _spec;

  String get id => _spec.id;
  String get name => _spec.name;
  String get description => _spec.description;

  /// The palette, 10 paragraph styles and 24 object swatches, with font
  /// sizes for 16:9.
  core.Stylesheet buildStylesheet() => buildThemeStylesheet(_spec);

  /// The nine canonical layouts, sized for [slideSize].
  List<core.SlideLayout> buildLayouts(core.Size2 slideSize) =>
      buildThemeLayouts(_spec, slideSize);

  /// A one-slide presentation (a `Title` slide) using this theme.
  core.Presentation buildPresentation(core.Size2 slideSize) {
    final layouts = buildLayouts(slideSize);
    return core.Presentation(
      slideSize: slideSize,
      themeName: name,
      stylesheet: buildThemeStylesheetFor(_spec, slideSize),
      layouts: layouts,
      slides: [instantiateSlide('slide-1', layouts.first)],
    );
  }

  /// A `Title` slide with sample text, for the Theme Chooser.
  core.Slide buildPreviewSlide(core.Size2 slideSize) {
    final layout = buildLayouts(slideSize).first;
    final slide = instantiateSlide('preview', layout);
    return core.Slide(
      id: slide.id,
      layout: slide.layout,
      contents: [
        for (final o in slide.contents)
          if (o.object case final core.Textbox tb
              when o.placeholderType != core.PlaceholderType.slideNumber)
            core.SlideObject(
              id: o.id,
              sourceKind: o.sourceKind,
              placeholderType: o.placeholderType,
              placeholderUnknown: o.placeholderUnknown,
              isVisible: o.isVisible,
              object: core.Textbox(
                geometry: tb.geometry,
                autoGrow: false,
                shrinkToFit: true,
                text: core.Text([
                  core.Paragraph(tb.text.paragraphs.single.properties, [
                    core.TextRun(
                      o.placeholderType == core.PlaceholderType.title
                          ? name
                          : 'Freenote theme',
                      core.CharacterProperties(),
                    ),
                  ]),
                ]),
              ),
            )
          else
            o,
      ],
    );
  }
}

/// The 8 built-in themes.
final List<ThemeDefinition> kThemes = [
  for (final spec in kThemeSpecs) ThemeDefinition._(spec),
];

/// The theme new documents use by default (Basic White).
ThemeDefinition get kDefaultTheme => kThemes.first;

ThemeDefinition? themeById(String id) {
  for (final t in kThemes) {
    if (t.id == id) return t;
  }
  return null;
}

ThemeDefinition? themeByName(String name) {
  for (final t in kThemes) {
    if (t.name == name) return t;
  }
  return null;
}
