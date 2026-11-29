import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/themes/font_catalog.dart';
import 'package:freenote/themes/theme_catalog.dart';
import 'package:freenote_core/freenote_core.dart' as core;

List<core.Color> _colorsOf(core.Fill? fill) => switch (fill) {
  core.ColorFill(:final color) => [color],
  core.GradientFill(:final stops) => [for (final s in stops) s.color],
  _ => const [],
};

int _group(core.PlaceholderType t) => switch (t) {
  core.PlaceholderType.title => 0,
  core.PlaceholderType.body || core.PlaceholderType.object => 1,
  core.PlaceholderType.slideNumber => 2,
};

void main() {
  test('catalog has 8 distinct themes with canonical layouts, styles and 24 '
      'named swatches each', () {
    expect(kThemes.length, 8);
    expect(kThemes.map((t) => t.id).toSet().length, 8);
    expect(kThemes.map((t) => t.name).toSet().length, 8);
    expect(kThemes.map((t) => t.id), [
      'basic_white',
      'basic_black',
      'editorial',
      'warm_paper',
      'slate',
      'cobalt',
      'botanical',
      'blueprint',
    ]);
    for (final theme in kThemes) {
      final ss = theme.buildStylesheet();
      expect(ss.palette.length, 6);
      expect(ss.paragraphStyles.map((s) => s.name), kCanonicalParagraphStyles);
      for (final kind in core.ObjectStyleKind.values) {
        final list = ss.objectStylesFor(kind);
        expect(list.length, 6);
        expect(list.map((d) => d.id), [
          for (var i = 1; i <= 6; i++) '${kind.jsonName}_$i',
        ]);
        for (final def in list) {
          expect(
            def.name.trim(),
            isNotEmpty,
            reason: '${theme.name} ${def.id} needs accessible name',
          );
        }
      }
      for (final size in [kWideSlideSize, kStandardSlideSize]) {
        final p = theme.buildPresentation(size);
        expect(p.slideSize, size);
        expect(p.themeName, theme.name);
        expect(p.layouts.map((l) => l.name), kCanonicalLayoutNames);
        expect(p.slides.length, 1);
        expect(p.slides.first.layout, 'Title');
        expect(
          core.presentationFromSnapshot(core.presentationToSnapshot(p)),
          equals(p),
        );
        final preview = theme.buildPreviewSlide(size);
        expect(preview.layout, 'Title');
      }
    }
  });

  test('themeById, themeByName and kDefaultTheme', () {
    expect(themeById('cobalt')?.name, 'Cobalt');
    expect(themeById('nope'), isNull);
    expect(themeByName('Warm Paper')?.id, 'warm_paper');
    expect(themeByName('nope'), isNull);
    expect(kDefaultTheme.name, 'Basic White');
  });

  test('contrastRatio follows WCAG 2.1', () {
    final black = core.Color(0, 0, 0, 1);
    final white = core.Color(1, 1, 1, 1);
    expect(contrastRatio(black, white), closeTo(21, 1e-9));
    expect(contrastRatio(white, white), closeTo(1, 1e-9));
    expect(contrastRatio(white, black), closeTo(21, 1e-9));
  });

  test('every theme meets WCAG AA contrast, semantic alt text and natural '
      'reading order', () {
    for (final theme in kThemes) {
      final ss = theme.buildStylesheet();

      // Object swatches: a fill with a text colour must read at 4.5:1.
      for (final kind in core.ObjectStyleKind.values) {
        for (final def in ss.objectStylesFor(kind)) {
          final text = def.textColor;
          if (text == null) continue;
          for (final bg in _colorsOf(def.fill)) {
            expect(
              contrastRatio(text, bg),
              greaterThanOrEqualTo(4.5),
              reason: '${theme.name} ${def.id}',
            );
          }
        }
      }

      for (final size in [kWideSlideSize, kStandardSlideSize]) {
        final layouts = theme.buildLayouts(size);
        for (final layout in layouts) {
          final tag = '${theme.name} ${layout.name} ${size.width}';
          final bgs = _colorsOf(layout.background);
          expect(bgs, isNotEmpty, reason: '$tag has a background');
          var lastGroup = 0;
          for (final so in layout.contents) {
            final g = so.object.geometry;
            if (so.sourceKind == core.SourceKind.layout) {
              expect(so.placeholderType, isNull);
              continue;
            }
            expect(so.sourceKind, core.SourceKind.placeholder, reason: tag);
            final type = so.placeholderType!;
            expect(_group(type), greaterThanOrEqualTo(lastGroup), reason: tag);
            lastGroup = _group(type);

            // Bounds.
            expect(g.position.x, greaterThanOrEqualTo(0), reason: tag);
            expect(g.position.y, greaterThanOrEqualTo(0), reason: tag);
            expect(
              g.position.x + g.size.width,
              lessThanOrEqualTo(size.width),
              reason: tag,
            );
            expect(
              g.position.y + g.size.height,
              lessThanOrEqualTo(size.height),
              reason: tag,
            );

            final object = so.object;
            if (type == core.PlaceholderType.object) {
              expect(object, isA<core.ImageObject>(), reason: tag);
              expect(
                (object as core.ImageObject).description?.trim(),
                isNotEmpty,
                reason: '$tag media alt text',
              );
              continue;
            }
            final tb = object as core.Textbox;
            expect(tb.autoGrow, isFalse, reason: tag);
            expect(tb.shrinkToFit, isTrue, reason: tag);
            expect(so.placeholderUnknown['prompt'], isA<String>(), reason: tag);
            if (type == core.PlaceholderType.slideNumber) {
              expect(so.isVisible, isFalse, reason: tag);
              expect(tb.text.paragraphs.single.runs.single.text, '#');
            }
            for (final para in tb.text.paragraphs) {
              final style = ss.paragraphStyle(para.properties.styleName ?? '');
              expect(style, isNotNull, reason: '$tag style');
              final run = para.runs.isEmpty ? null : para.runs.first;
              final ink = run?.properties.color ?? style!.character.color!;
              final fontSize = style!.character.fontSize!;
              final large =
                  fontSize >= 36 ||
                  (fontSize >= 24 && style.character.bold == true);
              final min = large ? 3.0 : 4.5;
              for (final bg in bgs) {
                expect(
                  contrastRatio(ink, bg),
                  greaterThanOrEqualTo(min),
                  reason: '$tag ${para.properties.styleName}',
                );
              }
              final font = style.character.fontName!;
              expect(kBundledFonts, contains(font), reason: tag);
            }
          }
        }
      }
    }
  });
}
