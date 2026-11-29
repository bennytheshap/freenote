# Freenote Themes, Layouts, Placeholders & Styles Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver Keynote-grade themes, slide layouts, placeholders, bundled open fonts, and diff-propagated object/paragraph styles with accessible templates across macOS, Windows, and Linux.

**Architecture:** `packages/freenote_core` adds a typed `Stylesheet` value model inside `Presentation.stylesheet` (preserving `{}` byte-identity when empty and tagging nested values in `snapshot_json.dart`) plus optional `presetIdentifier`/`shrinkToFit` fields. A pure-Dart theme catalog (`lib/themes/`) defines 8 original themes backed by 5 bundled SIL OFL fonts and 9 accessible layouts parameterized for 16:9 and 4:3. `SlideView` composes layout backgrounds, `ExcludeSemantics` decorative chrome, live slide numbers, and semantic placeholder prompts; `DocumentSession` extensions implement atomic layout/theme/style/placeholder commands; and the Theme Chooser, Slide Inspector, `StylePanel`, `TextPanel`, and `ColorField` surface them across both `MacosShell` and `PlainShell`.

**Tech Stack:** Flutter 3.50.1 / Dart `^3.14.0`, `macos_ui` (controls & macOS chrome), `desktop_drop` (`^0.8.4`), pure-Dart `freenote_core`, 5 SIL OFL font families (`Inter`, `Source Serif 4`, `Plus Jakarta Sans`, `Playfair Display`, `JetBrains Mono`).

**Spec:** `docs/superpowers/specs/2026-11-29-freenote-themes-styles-design.md` (extending `docs/superpowers/specs/2026-11-28-freenote-requirements-design.md`, `P0.3`, `P0.8–P0.11`, placeholder parts of `P0.12`/`P0.15`, and template accessibility `P1.28` groundwork).

## Global Constraints

- Flutter stable 3.50.x, Dart `^3.14.0`. `packages/freenote_core` must not import `package:flutter` or `dart:ui`.
- Apache-2.0. All bundled fonts must be **SIL OFL 1.1** or **Apache-2.0** with license files checked into `assets/fonts/<Family>/OFL.txt`. No SF Pro, no SF Symbols, no Apple theme artwork. No new dependency requiring Rust, Swift-package, or other extra build toolchains.
- **Look: classic flat Keynote** (opaque), not macOS 26 "Liquid Glass".
- **Prefer existing widgets** (`macos_ui` controls, `widgets`, Cupertino). Zero `package:flutter/material.dart` / `material_ui` / `package:flutter/src/material` imports in `lib/` (`test/app/no_material_test.dart` enforces it). Icons exclusively via `FreenoteIcons`.
- **Cross-platform parity:** All new UI (Theme Chooser, Change Layout popover, swatches, pickers) must work on both `MacosShell` and `PlainShell` with zero native-plugin leaks (`test/app/native_plugin_isolation_test.dart` and `test/app/portability_test.dart` stay green).
- **Format 1.0 compatibility:** All new core fields (`Textbox.presetIdentifier`, `Textbox.shrinkToFit`, `ImageObject.presetIdentifier`, and `Stylesheet` keys) are optional and omitted when default/empty so pre-Plan-4 files round-trip byte-identically, unknown keys are preserved everywhere, and older 1.x readers can still open Plan-4 files cleanly.
- **Single-step undo & flush contract:** Every edit (`Change Layout`, `Change Theme`, `Change Slide Size`, `Apply Style`, `Update Style`, `Apply Paragraph Style`, `Update Paragraph Style`, `Show/Hide Placeholder`, `Replace Image`, `Change Background`) flushes active editors synchronously and commits in **one** `DocumentSession.edit` transaction.
- **Accessible templates:** Every built-in theme meets WCAG AA contrast (`>= 4.5:1` body/caption/slide-number, `>= 3.0:1` large headings/titles), decorative `SourceKind.layout` objects are wrapped in `ExcludeSemantics`, and all non-decorative placeholders, swatches, and pickers carry semantic alt-text/labels in natural reading order.
- **Verification before every commit:** `dart format --set-exit-if-changed lib test integration_test packages`, `flutter analyze` clean, `flutter test` green, and `cd packages/freenote_core && dart analyze && dart test` green when core changed.

## Review Focus

1. **Content preservation on layout/theme/size switch:** Switching layouts (e.g., `Title & Bullets` → `Blank` or `Photo`), switching themes (`Change Theme`), or switching `Slide Size` (`16:9` ↔ `4:3`) must never silently delete user-typed text or dropped images, must keep user overrides intact, and must undo cleanly in one step. *(Task 7 `changeLayout promotes non-empty unmatched placeholder to user object`; Task 9 `changeTheme preserves user text, images and custom background`, `changeSlideSize rebuilds layouts and keeps user objects on slide`.)*
2. **Update Style override isolation & locked-object safety:** `Update Style` and `Update Paragraph Style` must propagate only changed properties to matching unlocked objects/paragraphs whose values still matched the old preset, never clobbering unrelated local overrides (e.g., a bolded word or custom fill) and never mutating locked objects or locked-group children. *(Task 10 `updateObjectStyle propagates diff while preserving local overrides and skipping locked`, `updateParagraphStyle preserves inline bold word and skips locked`.)*
3. **Empty placeholder lifecycle & shrink-to-fit stability:** Clearing all text in a `SourceKind.placeholder` textbox must keep the placeholder (never auto-delete it like a free textbox) with its `styleName` prompt intact; double-clicking a `Slide Number` placeholder must never open text editing; huge text in a `shrinkToFit` placeholder must converge monotonically to `>= 0.25` without mutating stored `fontSize` or looping infinitely on zero/tiny box dimensions. *(Task 6 `clearing placeholder text keeps placeholder with styleName`, `double-click on slide number does not open editor`, `computeShrinkScale handles overflow, tiny box and zero height`.)*
4. **Media placeholder bad-file & race safety:** Dropping a bad/corrupt/oversized file or switching slides mid-read when targeting a media placeholder must show an alert and leave the placeholder and media store completely untouched (no blanking of an already-filled placeholder, no orphan media). *(Task 8 `dropping bad file onto filled media placeholder leaves it untouched`, `switching slides mid-read cancels media placeholder replace`.)*
5. **Backward compatibility & accessibility guarantees:** Bare pre-Plan-4 `.freenote` files (`stylesheet: {}`, `layouts: []`) must open, edit, and round-trip byte-identically without crashing any new UI; every built-in theme × layout must pass WCAG AA contrast, semantic alt-text, and `ExcludeSemantics` checks. *(Task 1 `empty stylesheet round-trips byte-identically`, `unknown keys inside stylesheet preserved`; Task 4 `every theme meets WCAG AA contrast, semantic alt text and reading order`; Task 5 `decorative layout objects are excluded from semantics while placeholders expose labels`.)*

---

## File Structure

```
packages/freenote_core/
  lib/src/model/stylesheet.dart        (create: Stylesheet, ParagraphStyleDef, ObjectStyleKind, ObjectStyleDef)
  lib/src/model/model.dart             (modify: Presentation.stylesheet typed; Textbox.presetIdentifier/shrinkToFit; ImageObject.presetIdentifier)
  lib/src/model/schema.dart            (modify: Prop.shrinkToFit)
  lib/src/model/projection.dart        (modify: project Stylesheet, shrinkToFit, presetIdentifier)
  lib/src/model/seed.dart              (modify: seed Stylesheet, shrinkToFit, presetIdentifier)
  lib/src/format/snapshot_json.dart    (modify: walk untagged stylesheet map & tag nested stylesheet values)
  lib/freenote_core.dart               (modify: export stylesheet.dart)
  schema/freenote-1.0.schema.json      (modify: optional stylesheet structure, shrink_to_fit, preset_identifier)
  FORMAT.md                            (modify: document stylesheet, shrink_to_fit, preset_identifier)
assets/fonts/
  SourceSerif4/                        (create: Regular, Italic, SemiBold, Bold, BoldItalic + OFL.txt)
  PlusJakartaSans/                     (create: Regular, Medium, SemiBold, Bold, Italic + OFL.txt)
  PlayfairDisplay/                     (create: Regular, Bold, Italic + OFL.txt)
  JetBrainsMono/                       (create: Regular, Bold, Italic + OFL.txt)
lib/themes/
  font_catalog.dart                    (create: kBundledFonts, isBundledFont)
  theme_catalog.dart                   (create: ThemeDefinition, kThemes, themeById, themeByName)
  theme_presets.dart                   (create: 8 theme color/font/swatch specs + contrast helpers)
  theme_layouts.dart                   (create: 9 parameterized 16:9 & 4:3 layout builders)
lib/canvas/
  geometry_math.dart                   (modify: aspectFillCrop)
  text_style.dart                      (modify: computeShrinkScale, scaled TextBlock/buildSpan)
  object_views/objects_layer.dart      (modify: placeholder hints, live slideNumber, ExcludeSemantics, semantics labels, dropHighlightId)
  object_views/textbox_view.dart       (modify: shrinkToFit scale, empty placeholder prompt)
  object_views/image_view.dart         (modify: empty media placeholder UI, drop highlight, Semantics image label)
  text_edit/text_edit_session.dart     (modify: placeholder non-deletion, stylesheet pending typing style)
  text_edit/text_editor_overlay.dart   (modify: live shrinkToFit scale while editing)
  interaction/canvas_interaction.dart  (modify: block slideNumber text edit, double-click/badge empty media placeholder)
lib/document/
  document_session.dart                (modify: DocumentSession.fromTheme factory)
  slide_commands.dart                  (modify: layout-aware newSlide, changeLayout, setPlaceholderVisible, setSlideBackground)
  object_commands.dart                 (modify: replaceMediaPlaceholder, theme-aware insertion defaults)
  image_inserter.dart                  (modify: targetPlaceholder routing in insertFiles)
  theme_commands.dart                  (create: changeTheme, changeSlideSize)
  style_commands.dart                  (create: applyObjectStyle, updateObjectStyle, applyParagraphStyle, updateParagraphStyle, dirty checks)
lib/app/
  app_state.dart                       (modify: newDocument(theme, slideSize), themeChooserRequest/changeTheme, replaceMediaPlaceholderFromPicker)
lib/shell/
  canvas/file_drop.dart                (modify: onHoverPosition callback on FileDropSource / FileDropController / DesktopFileDropSource)
  canvas/slide_view.dart               (modify: layout background, ExcludeSemantics layout chrome, stylesheet, slideNumber, showPlaceholderHints, dropHighlightId)
  canvas/canvas_viewport.dart          (modify: pass layout/stylesheet/slideNumber; hover hit-test media placeholders; targeted drop)
  navigator/slide_thumbnail.dart       (modify: pass layout/stylesheet/slideNumber to SlideView)
  navigator/slide_navigator.dart       (modify: resolve layout + pass stylesheet)
  theme_chooser.dart                   (create: cross-platform ThemeChooserDialog / ThemeChooserView)
  start_view.dart                      (modify: New… opens Theme Chooser)
  inspector/fields.dart                (modify: ColorField theme palette row with Semantics)
  inspector/document_inspector.dart    (modify: Change Theme… button + changeSlideSize)
  inspector/slide_inspector.dart       (modify: Change Layout thumbnail popover, Title/Body/Slide Number toggles, Slide Background)
  inspector/style_panel.dart           (modify: 2x3 Object Style swatches, * dirty indicator, Update button, theme palette)
  inspector/text_panel.dart            (modify: Paragraph Style dropdown, * dirty indicator, Update button, shrinkToFit toggle, 5 bundled fonts, empty-placeholder read, theme palette)
integration_test/
  themes_styles_flow_test.dart         (create: end-to-end Plan 4 macOS integration test)
```

---

### Task 1: Core — Typed `Stylesheet`, Snapshot Tagging & JSON Schema

**Files:**
- Create: `packages/freenote_core/lib/src/model/stylesheet.dart`
- Modify: `packages/freenote_core/lib/src/model/model.dart`, `projection.dart`, `seed.dart`, `packages/freenote_core/lib/freenote_core.dart`, `packages/freenote_core/lib/src/format/snapshot_json.dart`, `packages/freenote_core/schema/freenote-1.0.schema.json`, `packages/freenote_core/FORMAT.md`
- Test: `packages/freenote_core/test/model/stylesheet_test.dart`, extend `test/fixtures/full_presentation.dart`, `test/format/snapshot_json_test.dart`, `test/model/projection_test.dart`

**Interfaces:**
- Produces:
  - `enum ObjectStyleKind { text, shape, line, image }` (JSON names `'text'`, `'shape'`, `'line'`, `'image'`).
  - `final class ParagraphStyleDef { ParagraphStyleDef({required this.name, CharacterProperties? character, ParagraphProperties? paragraph, Map<String, Object?> unknown = const {}}); final String name; final CharacterProperties character; final ParagraphProperties paragraph; final Map<String, Object?> unknown; }` (`character` defaults to `CharacterProperties()`, `paragraph` defaults to `ParagraphProperties()`) with `fromJson`/`toJson`/`==`/`hashCode`/`copyWith`. JSON: `{"name", "character", "paragraph", ...unknown}`.
  - `final class ObjectStyleDef { ObjectStyleDef({required this.id, this.name = '', this.fill, this.stroke, this.shadow, this.opacity = 1.0, this.textColor, this.mask, Map<String, Object?> unknown = const {}}); }` with `fromJson`/`toJson`/`==`/`hashCode`/`copyWith`. Optional fields (`name` when empty, `opacity` when `1.0`, nullable fields when null) omitted from JSON. `opacity` must be finite and in `0..1` (else `FormatException`, owner keeps raw in `unknown`).
  - `final class Stylesheet { Stylesheet({List<Color> palette = const [], List<ParagraphStyleDef> paragraphStyles = const [], Map<ObjectStyleKind, List<ObjectStyleDef>> objectStyles = const {}, Map<String, Object?> unknown = const {}}); static final empty = Stylesheet(); }`
  - Methods on `Stylesheet`: `bool get isEmpty`, `ParagraphStyleDef? paragraphStyle(String name)`, `List<ObjectStyleDef> objectStylesFor(ObjectStyleKind kind)`, `ObjectStyleDef? objectStyle(ObjectStyleKind kind, String id)`, `Stylesheet withParagraphStyle(ParagraphStyleDef def)`, `Stylesheet withObjectStyle(ObjectStyleKind kind, ObjectStyleDef def)`.
  - `Presentation.stylesheet` typed as `Stylesheet` (default `Stylesheet.empty`); `toJson()` writes `'stylesheet': stylesheet.toJson()` which is `{}` when empty.
  - `snapshot_json.dart`: walks `stylesheet` as an untagged object (so `{}` has no `type_identifier`, keeping pre-Plan-4 snapshots byte-identical) and tags/untags `palette[*]` (`color`), `paragraph_styles[*]` (`paragraph-style` → `character`, `paragraph`), and `object_styles.{text,shape,line,image}[*]` (`object-style` → `fill`, `stroke`, `shadow`, `mask`, `text_color`).

- [ ] **Step 1: Write failing tests in `packages/freenote_core/test/model/stylesheet_test.dart`**

```dart
test('empty stylesheet serializes to empty map and round-trips byte-identically', () {
  expect(Stylesheet.empty.toJson(), isEmpty);
  final p = Presentation();
  final snap = presentationToSnapshot(p);
  expect(snap['stylesheet'], equals(<String, Object?>{}));
  expect((snap['stylesheet'] as Map).containsKey('type_identifier'), isFalse);
  expect(presentationFromSnapshot(snap), equals(p));
});

test('palette, paragraph styles and object styles round-trip through JSON, snapshot and store', () {
  final ss = Stylesheet(
    palette: [Color(0.1, 0.2, 0.8, 1)],
    paragraphStyles: [
      ParagraphStyleDef(
        name: 'Title',
        character: CharacterProperties(fontName: 'Inter', fontSize: 64, bold: true, color: Color(0, 0, 0, 1)),
        paragraph: ParagraphProperties(alignment: ParagraphAlignment.center),
      ),
    ],
    objectStyles: {
      ObjectStyleKind.shape: [
        ObjectStyleDef(
          id: 'shape_1',
          name: 'Blue filled shape',
          fill: ColorFill(Color(0.1, 0.2, 0.8, 1)),
          textColor: Color(1, 1, 1, 1),
        ),
      ],
    },
  );
  final p = Presentation(stylesheet: ss);
  final snap = presentationToSnapshot(p);
  expect(presentationFromSnapshot(snap), equals(p));
  final store = DocStore();
  Editor(store: store, actor: 'a').transact((tx) => seedPresentation(tx, p));
  expect(projectPresentation(store), equals(p));
});

test('unknown keys inside stylesheet, paragraph style and object style are preserved', () { /* extra keys at all 3 levels round-trip untouched */ });
test('malformed stylesheet entries stay raw in unknown without throwing on open', () { /* bad opacity / non-list palette kept in unknown */ });
test('withParagraphStyle and withObjectStyle replace in place preserving order and unknown', () {});
```

- [ ] **Step 2: Run test to verify it fails**
Run: `cd packages/freenote_core && dart test test/model/stylesheet_test.dart`
Expected: FAIL (missing `Stylesheet` / type mismatch on `Presentation.stylesheet`).

- [ ] **Step 3: Implement `stylesheet.dart`, update `model.dart`, `projection.dart`, `seed.dart`, `freenote_core.dart`, `snapshot_json.dart`, `freenote-1.0.schema.json`, `FORMAT.md`, and `full_presentation.dart`**
Add `_UntaggedObj` (or a `tagSelf: false` flag on `_Obj`) in `snapshot_json.dart` for `stylesheet` and `object_styles` so empty `{}` stays untagged while nested value objects reuse existing `$defs` in `freenote-1.0.schema.json`. Update any existing tests in `packages/freenote_core/test/` that passed a raw `Map` to `Presentation(stylesheet: ...)` to pass `Stylesheet(unknown: ...)` or typed `Stylesheet`.

- [ ] **Step 4: Run core & app tests to verify**
Run: `cd packages/freenote_core && dart format --set-exit-if-changed . && dart analyze && dart test`
Expected: PASS (all core tests green, including `snapshot_json_test.dart` JSON Schema validation).

- [ ] **Step 5: Commit**
```bash
git add packages/freenote_core
git commit -m "feat(core): typed Stylesheet model with snapshot tagging and schema"
```

---

### Task 2: Core — `Textbox.presetIdentifier`, `Textbox.shrinkToFit`, `ShapeObject.description`, `ImageObject.presetIdentifier`

**Files:**
- Modify: `packages/freenote_core/lib/src/model/model.dart`, `schema.dart`, `projection.dart`, `seed.dart`, `packages/freenote_core/schema/freenote-1.0.schema.json`, `packages/freenote_core/FORMAT.md`
- Test: `packages/freenote_core/test/model/text_fields_test.dart`, `test/fixtures/full_presentation.dart`, `test/format/snapshot_json_test.dart`

**Interfaces:**
- Produces:
  - `Prop.shrinkToFit = 'shrink_to_fit'` in `schema.dart`.
  - `Textbox(..., String? presetIdentifier, bool shrinkToFit = false)`: JSON `'preset_identifier'` omitted when null; JSON `'shrink_to_fit'` omitted when `false`. Store uses `Prop.presetIdentifier` and `Prop.shrinkToFit` (written only when non-default).
  - `ShapeObject(..., String? description)`: JSON `'description'` omitted when null; store uses existing `Prop.description` (same as `ImageObject.description`).
  - `ImageObject(..., String? presetIdentifier)`: JSON `'preset_identifier'` omitted when null; store uses `Prop.presetIdentifier`.

- [ ] **Step 1: Write failing tests in `packages/freenote_core/test/model/text_fields_test.dart`**

```dart
test('Textbox presetIdentifier and shrinkToFit omit defaults and round-trip when set', () {
  final def = Textbox(geometry: g, text: Text(const []));
  final defJson = def.toJson()['textbox'] as Map<String, Object?>;
  expect(defJson.containsKey('preset_identifier'), isFalse);
  expect(defJson.containsKey('shrink_to_fit'), isFalse);

  final custom = Textbox(geometry: g, text: Text(const []), presetIdentifier: 'text_2', shrinkToFit: true);
  final p = Presentation(slides: [Slide(id: 's1', contents: [SlideObject(id: 'o1', object: custom)])]);
  final store = DocStore();
  Editor(store: store, actor: 'a').transact((tx) => seedPresentation(tx, p));
  expect(projectPresentation(store), equals(p));
});

test('ShapeObject description and ImageObject presetIdentifier omit null and round-trip when set', () { /* null omitted; non-null survives JSON + store */ });
test('malformed shrink_to_fit is kept raw in unknown and defaults to false', () {});
```

- [ ] **Step 2: Run test to verify it fails**
Run: `cd packages/freenote_core && dart test test/model/text_fields_test.dart`
Expected: FAIL (`presetIdentifier` / `shrinkToFit` not defined).

- [ ] **Step 3: Implement the fields in `model.dart`, `schema.dart`, `seed.dart`, `projection.dart`, schema, `FORMAT.md`, and `full_presentation.dart`**
Keep existing `Prop.presetIdentifier` shared across `Textbox`, `ShapeObject`, and `ImageObject`.

- [ ] **Step 4: Run core tests & analyze**
Run: `cd packages/freenote_core && dart format --set-exit-if-changed . && dart analyze && dart test`
Expected: PASS.

- [ ] **Step 5: Commit**
```bash
git add packages/freenote_core
git commit -m "feat(core): add shrinkToFit and presetIdentifier on Textbox and ImageObject"
```

---

### Task 3: Bundled SIL OFL Fonts & `FontCatalog`

**Files:**
- Create: `assets/fonts/SourceSerif4/{SourceSerif4-Regular.ttf,SourceSerif4-Italic.ttf,SourceSerif4-SemiBold.ttf,SourceSerif4-Bold.ttf,SourceSerif4-BoldItalic.ttf,OFL.txt}`
- Create: `assets/fonts/PlusJakartaSans/{PlusJakartaSans-Regular.ttf,PlusJakartaSans-Medium.ttf,PlusJakartaSans-SemiBold.ttf,PlusJakartaSans-Bold.ttf,PlusJakartaSans-Italic.ttf,OFL.txt}`
- Create: `assets/fonts/PlayfairDisplay/{PlayfairDisplay-Regular.ttf,PlayfairDisplay-Bold.ttf,PlayfairDisplay-Italic.ttf,OFL.txt}`
- Create: `assets/fonts/JetBrainsMono/{JetBrainsMono-Regular.ttf,JetBrainsMono-Bold.ttf,JetBrainsMono-Italic.ttf,OFL.txt}`
- Create: `lib/themes/font_catalog.dart`
- Modify: `pubspec.yaml`, `lib/shell/inspector/text_panel.dart` (re-export / import `kBundledFonts`)
- Test: `test/themes/font_catalog_test.dart`

**Interfaces:**
- Produces:
  - `const List<String> kBundledFonts = ['Inter', 'Source Serif 4', 'Plus Jakarta Sans', 'Playfair Display', 'JetBrains Mono'];`
  - `bool isBundledFont(String family)`
  - `String fallbackFontFamily(String? family)` (returns `family` if bundled, else `'Inter'`).

- [ ] **Step 1: Write failing test in `test/themes/font_catalog_test.dart`**

```dart
test('every bundled font family has registered assets and an OFL.txt license file', () {
  expect(kBundledFonts, ['Inter', 'Source Serif 4', 'Plus Jakarta Sans', 'Playfair Display', 'JetBrains Mono']);
  // Reads pubspec.yaml; asserts every family in kBundledFonts is declared under flutter.fonts,
  // every referenced .ttf asset file exists on disk and is non-empty, and its folder contains OFL.txt.
});

test('isBundledFont and fallbackFontFamily handle bundled and unknown fonts', () {
  expect(isBundledFont('Source Serif 4'), isTrue);
  expect(isBundledFont('Comic Sans MS'), isFalse);
  expect(fallbackFontFamily('Playfair Display'), 'Playfair Display');
  expect(fallbackFontFamily('Unknown Font'), 'Inter');
});
```

- [ ] **Step 2: Run test to verify it fails**
Run: `flutter test test/themes/font_catalog_test.dart`
Expected: FAIL (`lib/themes/font_catalog.dart` missing).

- [ ] **Step 3: Fetch/bundle the 4 SIL OFL font families + `OFL.txt` licenses under `assets/fonts/`, register in `pubspec.yaml`, create `lib/themes/font_catalog.dart`, and wire `text_panel.dart`**
Verify each downloaded `.ttf` is a valid TrueType/OpenType static font (not a variable-only file if Flutter weight mapping requires static weights, or verify weight rendering) and each directory includes its official `OFL.txt`. Use `package:path` in `font_catalog_test.dart` so `portability_test.dart` stays green.

- [ ] **Step 4: Run verification**
Run: `flutter pub get && flutter analyze && flutter test test/themes/font_catalog_test.dart test/app/portability_test.dart test/shell/inspector/text_panel_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**
```bash
git add assets/fonts pubspec.yaml lib/themes/font_catalog.dart lib/shell/inspector/text_panel.dart test/themes/font_catalog_test.dart
git commit -m "feat(themes): bundle 5 SIL OFL font families and FontCatalog"
```

---

### Task 4: Pure-Dart Theme Catalog — 8 Original Themes × 9 Accessible Layouts (16:9 & 4:3)

**Files:**
- Create: `lib/themes/theme_presets.dart`, `lib/themes/theme_layouts.dart`, `lib/themes/theme_catalog.dart`
- Modify: `lib/shell/inspector/document_inspector.dart` (import & re-export `kWideSlideSize` / `kStandardSlideSize` from `lib/themes/theme_catalog.dart` so `lib/themes/` stays pure Dart)
- Test: `test/themes/theme_catalog_test.dart`

**Interfaces:**
- Consumes: `core.Stylesheet`, `core.SlideLayout`, `core.Slide`, `core.Presentation`, `kBundledFonts`.
- Produces:
  - `const core.Size2 kWideSlideSize = (width: 1920, height: 1080);` and `const core.Size2 kStandardSlideSize = (width: 1024, height: 768);` (defined in `theme_catalog.dart`, re-exported by `document_inspector.dart` for existing callers).
  - `const List<String> kCanonicalLayoutNames = ['Title', 'Title & Subtitle', 'Title & Bullets', 'Title Only', 'Photo', 'Photo & Bullets', 'Quote', 'Section', 'Blank'];`
  - `const List<String> kCanonicalParagraphStyles = ['Title', 'Subtitle', 'Section Title', 'Heading', 'Body', 'Body Small', 'Bullet', 'Quote', 'Caption', 'Slide Number'];`
  - `final class ThemeDefinition { final String id; final String name; final String description; core.Stylesheet buildStylesheet(); List<core.SlideLayout> buildLayouts(core.Size2 slideSize); core.Presentation buildPresentation(core.Size2 slideSize); core.Slide buildPreviewSlide(core.Size2 slideSize); }`
  - `final List<ThemeDefinition> kThemes` (8 themes: `basic_white` Basic White, `basic_black` Basic Black, `editorial` Editorial, `warm_paper` Warm Paper, `slate` Slate, `cobalt` Cobalt, `botanical` Botanical, `blueprint` Blueprint).
  - `ThemeDefinition? themeById(String id)`, `ThemeDefinition? themeByName(String name)`, `ThemeDefinition get kDefaultTheme` (Basic White).
  - `double contrastRatio(core.Color a, core.Color b)` (WCAG 2.1 relative luminance contrast ratio, exported for tests).

- [ ] **Step 1: Write failing tests in `test/themes/theme_catalog_test.dart`**

```dart
test('catalog has 8 distinct themes with canonical layouts, styles and 24 named swatches each', () {
  expect(kThemes.length, 8);
  for (final theme in kThemes) {
    final ss = theme.buildStylesheet();
    expect(ss.palette.length, 6);
    expect(ss.paragraphStyles.map((s) => s.name), kCanonicalParagraphStyles);
    for (final kind in core.ObjectStyleKind.values) {
      final list = ss.objectStylesFor(kind);
      expect(list.length, 6);
      for (final def in list) {
        expect(def.name.trim(), isNotEmpty, reason: '${theme.name} ${def.id} needs accessible name');
      }
    }
    for (final size in [kWideSlideSize, kStandardSlideSize]) {
      final p = theme.buildPresentation(size);
      expect(p.layouts.map((l) => l.name), kCanonicalLayoutNames);
      expect(p.slides.length, 1);
      expect(p.slides.first.layout, 'Title');
      // Full snapshot round-trip
      expect(core.presentationFromSnapshot(core.presentationToSnapshot(p)), equals(p));
    }
  }
});

test('every theme meets WCAG AA contrast, semantic alt text and natural reading order', () {
  // For every theme x both sizes x every layout:
  // 1. Every placeholder text style ink meets >= 4.5:1 (normal) or >= 3.0:1 (large >= 36pt or >= 24pt bold) against its layout background.
  // 2. Every ObjectStyleDef with ColorFill + textColor meets >= 4.5:1 contrast.
  // 3. Every PlaceholderType.object (ImageObject) has non-empty semantic description.
  // 4. Every PlaceholderType.slideNumber has sentinel '#' run and isVisible == false by default.
  // 5. All placeholder geometries lie strictly within (0, 0, size.width, size.height) and follow reading order: title before body/media before slideNumber.
  // 6. All fonts used are in kBundledFonts.
});
```

- [ ] **Step 2: Run test to verify it fails**
Run: `flutter test test/themes/theme_catalog_test.dart`
Expected: FAIL (`lib/themes/theme_catalog.dart` missing).

- [ ] **Step 3: Implement `theme_presets.dart`, `theme_layouts.dart`, and `theme_catalog.dart`**
Design each of the 8 themes with genuine visual identity (font pairings, curated 6-color palette, subtle `SourceKind.layout` hairline/bar accents on editorial/quote/section/blueprint layouts, dark hero `Title`/`Section` on `Cobalt`, dark `Section` on `Botanical`, crisp light/dark ink contrast). Parameterize 9 layouts cleanly for `1920×1080` and `1024×768` (aspect-appropriate margins and font scaling for 4:3, e.g., ~0.72× font scale on `1024×768` so titles fit comfortably!). Set `autoGrow: false, shrinkToFit: true` on text placeholders and semantic `placeholderUnknown` hint labels (e.g., `'prompt': 'Title'` or derive role prompt cleanly from `styleName`/`placeholderType`).

- [ ] **Step 4: Run tests & analyze**
Run: `flutter analyze && flutter test test/themes/theme_catalog_test.dart`
Expected: PASS (all 8 themes × 9 layouts × 2 sizes pass contrast, alt text, bounds, reading order, and snapshot round-trip).

- [ ] **Step 5: Commit**
```bash
git add lib/themes test/themes/theme_catalog_test.dart
git commit -m "feat(themes): add 8 original accessible themes with 9 layouts in 16:9 and 4:3"
```

---

### Task 5: Layout & Placeholder Rendering + Accessibility Semantics (`SlideView`, `ObjectsLayer`, `ImageView`, `TextboxView`)

**Files:**
- Modify: `lib/canvas/shape_geometry.dart`, `lib/shell/canvas/slide_view.dart`, `lib/canvas/object_views/objects_layer.dart`, `lib/canvas/object_views/textbox_view.dart`, `lib/canvas/object_views/image_view.dart`, `lib/shell/canvas/canvas_viewport.dart`, `lib/shell/navigator/slide_thumbnail.dart`, `lib/shell/navigator/slide_navigator.dart`
- Test: `test/canvas/shape_geometry_test.dart`, `test/shell/canvas/slide_view_test.dart`, `test/canvas/object_views/objects_layer_test.dart`, `test/shell/navigator/slide_thumbnail_test.dart`

**Interfaces:**
- Consumes: `core.SlideLayout`, `core.Stylesheet`, `core.PlaceholderType`, `core.SourceKind`, `ShapeObject.description`.
- Produces:
  - `String defaultShapeDescription(core.ShapePath path, core.Size2 size)` in `lib/canvas/shape_geometry.dart` (returns `'Square'` for square rectangle, `'Rectangle'` otherwise, `'Circle'` for equal-axis ellipse, `'Ellipse'` otherwise, `'Rounded square'` / `'Rounded rectangle'`, `'Triangle'`, `'Right triangle'`, `'Arrow'`, `'Double arrow'`, `'Star'`, `'Polygon'`, `'Callout'`, `'Arrow line'` / `'Line'`, fallback `'Shape'`).
  - `SlideView({..., core.SlideLayout? layout, core.Stylesheet? stylesheet, int? slideNumber, bool showPlaceholderHints = true, core.ObjectId? dropHighlightId})`.
  - `core.SlideLayout? resolveSlideLayout(core.Presentation p, core.Slide s)` helper.
  - `ObjectsLayer({..., core.Stylesheet? stylesheet, int? slideNumber, bool showPlaceholderHints = true, core.ObjectId? dropHighlightId})`.
  - Empty media placeholder renders a themed frame + centered `FreenoteIcons.image` icon + subtle bottom-right replace badge (keyed `ValueKey('media_badge_$id')`), with `dropHighlightId` drawing a highlighted border ring.
  - `ExcludeSemantics` wraps decorative `SourceKind.layout` objects painted behind `slide.contents`; non-decorative `ImageView` exposes `Semantics(image: true, label: ...)`; non-decorative `ShapeObject` exposes `Semantics(label: o.description ?? defaultShapeDescription(o.path, o.geometry.size))`; `PlaceholderType.title` sets `Semantics(header: true, ...)`; `PlaceholderType.slideNumber` substitutes `'${slideNumber ?? 1}'` and exposes `Semantics(label: 'Slide number $n')`.

- [ ] **Step 1: Write failing tests in `test/shell/canvas/slide_view_test.dart` and `test/canvas/object_views/objects_layer_test.dart`**

```dart
testWidgets('SlideView paints layout background when slide.background is null and excludes layout chrome from semantics', (t) async {
  // Layout with ColorFill background + decorative SourceKind.layout shape; slide with background: null.
  // Verify SlideBackgroundPainter gets layout background; decorative shape paints behind slide contents and has no semantic node.
});

testWidgets('slideNumber placeholder renders live 1-based number instead of sentinel # and exposes semantics', (t) async {
  // Slide with PlaceholderType.slideNumber carrying TextRun('#', ...), rendered with slideNumber: 4.
  // Verify rendered text is '4' (never '#') and Semantics label is 'Slide number 4'.
});

testWidgets('empty text placeholder renders styled prompt when showPlaceholderHints is true and nothing when false', (t) async {
  // Empty title placeholder with styleName: 'Title' + stylesheet -> renders prompt with Title style + header Semantics when true; hidden when false.
});

testWidgets('empty media placeholder renders icon, badge, drop highlight and semantic description', (t) async {
  // PlaceholderType.object ImageObject(resource: IndirectResource(''), description: 'Slide photo placeholder').
  // Verify ValueKey('media_badge_...'), Semantics(image: true, label: 'Slide photo placeholder'), and dropHighlightId ring.
});
```

- [ ] **Step 2: Run tests to verify they fail**
Run: `flutter test test/shell/canvas/slide_view_test.dart test/canvas/object_views/objects_layer_test.dart`
Expected: FAIL (`layout`, `stylesheet`, `slideNumber`, `showPlaceholderHints`, `dropHighlightId` not defined).

- [ ] **Step 3: Implement layout/placeholder composition and semantics in `slide_view.dart`, `objects_layer.dart`, `textbox_view.dart`, `image_view.dart`, and pass `layout`/`stylesheet`/`slideNumber` from `canvas_viewport.dart`, `slide_navigator.dart`, and `slide_thumbnail.dart`**
Keep every new parameter optional so all Plan 2/3 tests calling `SlideView(slide: ..., slideSize: ...)` keep compiling and passing.

- [ ] **Step 4: Run tests & analyze**
Run: `flutter analyze && flutter test test/shell/canvas/slide_view_test.dart test/canvas/object_views/objects_layer_test.dart test/shell/navigator/slide_thumbnail_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**
```bash
git add lib/shell/canvas lib/canvas/object_views lib/shell/navigator test/shell/canvas/slide_view_test.dart test/canvas/object_views/objects_layer_test.dart test/shell/navigator/slide_thumbnail_test.dart
git commit -m "feat(canvas): render layout chrome, live slide numbers, placeholders and semantics"
```

---

### Task 6: Shrink-to-Fit Text (`computeShrinkScale`) & Placeholder Text Editing

**Files:**
- Modify: `lib/canvas/text_style.dart`, `lib/canvas/object_views/textbox_view.dart`, `lib/canvas/text_edit/text_edit_session.dart`, `lib/canvas/text_edit/rich_text_controller.dart`, `lib/canvas/text_edit/text_editor_overlay.dart`, `lib/canvas/interaction/canvas_interaction.dart`
- Test: `test/canvas/text_style_test.dart`, `test/canvas/text_edit/text_editor_overlay_test.dart`, `test/canvas/interaction/canvas_interaction_test.dart`

**Interfaces:**
- Consumes: `Textbox.shrinkToFit`, `SlideObject.sourceKind`, `SlideObject.placeholderType`, `Presentation.stylesheet`.
- Produces:
  - `double computeShrinkScale(core.Text text, Size innerBox, {double minScale = 0.25, TextStyle? base})` in `lib/canvas/text_style.dart` (returns `1.0` when text fits; binary-searches `[minScale, 1.0]` in 10 iterations when overflowing; returns `1.0` cleanly if `innerBox.width <= 0 || innerBox.height <= 0` or non-finite).
  - `TextBlock(..., double fontScale = 1.0)` and `buildSpan(core.Text, {TextStyle? base, double fontScale = 1.0})`.
  - `RichTextController(core.Text initial, {core.CharacterProperties? initialTypingStyle})` — sets initial pending typing style when `initial.plainText.isEmpty`.
  - `TextEditSession`: seeds `initialTypingStyle` from `session.presentation.stylesheet.paragraphStyle(styleName)?.character` for empty placeholders; on `commit(ending: true)` NEVER deletes a `SourceKind.placeholder` textbox (preserves its styled empty paragraph instead!).
  - `CanvasInteraction`: ignores double-click text-edit requests on `PlaceholderType.slideNumber`.

- [ ] **Step 1: Write failing tests in `test/canvas/text_style_test.dart`, `test/canvas/text_edit/text_editor_overlay_test.dart`, and `test/canvas/interaction/canvas_interaction_test.dart`**

```dart
test('computeShrinkScale handles overflow, tiny box and zero height', () {
  // Short text in tall box -> 1.0.
  // Long 48pt text in 400x100 box -> 0.25 < s < 1.0, and measured height at scale s <= 100.
  // Extreme text in tiny box -> clamps cleanly at 0.25.
  // Zero/negative/non-finite box -> returns 1.0 without throwing or hanging.
});

testWidgets('clearing placeholder text keeps placeholder with styleName intact', (t) async {
  // Double-click title placeholder, type "Hello", select all & delete, press Esc.
  // Assert placeholder still exists on slide, text.plainText is '', paragraph.properties.styleName == 'Title'.
});

testWidgets('typing into empty placeholder inherits stylesheet paragraph style immediately', (t) async {
  // Empty title placeholder (styleName: 'Title', 64pt bold Playfair Display) -> double-click, type 'Hi', commit.
  // Assert committed run has fontName: 'Playfair Display', fontSize: 64, bold: true.
});

testWidgets('double-click on slide number placeholder does not open text editor', (t) async {
  // Double-click visible unlocked PlaceholderType.slideNumber -> app.textEdit remains null.
});
```

- [ ] **Step 2: Run tests to verify they fail**
Run: `flutter test test/canvas/text_style_test.dart test/canvas/text_edit/text_editor_overlay_test.dart test/canvas/interaction/canvas_interaction_test.dart`
Expected: FAIL (`computeShrinkScale` missing; empty placeholder deleted; slide number opens editor).

- [ ] **Step 3: Implement `computeShrinkScale`, scaled rendering in `TextboxView` & `TextEditorOverlay`, placeholder lifecycle in `TextEditSession`/`RichTextController`, and slide-number edit guard in `CanvasInteraction`**
In `TextboxView`, when `object.shrinkToFit` is true, compute `fontScale` inside `LayoutBuilder` over `(constraints.maxWidth - 2 * kTextInset, constraints.maxHeight - 2 * kTextInset)` and clip inside the box if still overflowing at `minScale`. In `TextEditorOverlay`, apply the same `computeShrinkScale` to `RichTextController` display spans live as the user types without mutating stored `CharacterProperties.fontSize`.

- [ ] **Step 4: Run tests & analyze**
Run: `flutter analyze && flutter test test/canvas/text_style_test.dart test/canvas/text_edit test/canvas/interaction/canvas_interaction_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**
```bash
git add lib/canvas test/canvas
git commit -m "feat(canvas): add shrink-to-fit text and placeholder editing lifecycle"
```

---

### Task 7: Slide Layout & Placeholder Commands (`newSlide`, `changeLayout`, `setPlaceholderVisible`, `setSlideBackground`)

**Files:**
- Modify: `lib/document/slide_commands.dart`
- Test: `test/document/slide_commands_test.dart`

**Interfaces:**
- Consumes: `core.SlideLayout`, `core.PlaceholderType`, `core.SourceKind`, `core.seedSlide`, `core.seedObject`.
- Produces (on `extension SlideCommands on DocumentSession`):
  - Updated `ObjectId newSlide()` — if focused slide's layout is `'Title'` and presentation has `'Title & Bullets'`, uses `'Title & Bullets'`; else copies focused slide's layout; instantiates all `SourceKind.placeholder` objects from that layout with fresh IDs in one `'New Slide'` transaction. (No-op for bare presentations with empty `layouts` — keeps Plan 2 behavior.)
  - `void changeLayout(String layoutName)` — single `'Change Layout'` undo step across selected slides: matches placeholders by `PlaceholderType` in order, updates geometry (and empty-placeholder defaults), promotes non-empty unmatched placeholders to `SourceKind.user` (clearing `placeholderType`), deletes empty unmatched placeholders, instantiates new target placeholders, leaves `SourceKind.user` objects untouched.
  - `void setPlaceholderVisible(core.PlaceholderType type, bool visible)` — single undo step (`'Show Title'` / `'Hide Title'`, `'Show Body'` / `'Hide Body'`, `'Show Slide Number'` / `'Hide Slide Number'`): toggles `Prop.isVisible` on matching placeholders, or instantiates from slide's layout (falling back to `'Title & Bullets'` / `'Blank'` layout template when showing a placeholder not in the current layout, e.g., Slide Number on Blank).
  - `void setSlideBackground(core.Fill? fill)` — single `'Change Background'` undo step across selected slides (`null` resets to layout background).

- [ ] **Step 1: Write failing tests in `test/document/slide_commands_test.dart`**

```dart
test('newSlide after Title uses Title & Bullets and instantiates its placeholders', () {});
test('changeLayout repositions matching placeholders, preserves text/images, and promotes non-empty unmatched placeholder to user object', () {});
test('changeLayout is one undo step and undo restores previous layout and placeholders exactly', () {});
test('setPlaceholderVisible toggles visibility and instantiates missing placeholder from layout fallback', () {});
test('setSlideBackground sets fill and null resets to layout background in one undo step', () {});
```

- [ ] **Step 2: Run test to verify it fails**
Run: `flutter test test/document/slide_commands_test.dart`
Expected: FAIL (`changeLayout` / `setPlaceholderVisible` / `setSlideBackground` not defined).

- [ ] **Step 3: Implement the commands in `lib/document/slide_commands.dart`**
Preserve all existing Plan 2 `newSlide()` behavior when `presentation.layouts` is empty. Ensure `changeLayout` preserves `SlideObject.unknown` / `object.unknown` and never writes to a slide whose `layout` does not exist in `presentation.layouts`.

- [ ] **Step 4: Run tests & analyze**
Run: `flutter analyze && flutter test test/document/slide_commands_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**
```bash
git add lib/document/slide_commands.dart test/document/slide_commands_test.dart
git commit -m "feat(document): layout-aware newSlide, changeLayout, placeholder toggles and slide background"
```

---

### Task 8: Drag-Drop & Click-to-Fill on Media Placeholders (`aspectFillCrop`, `replaceMediaPlaceholder`)

**Files:**
- Modify: `lib/canvas/geometry_math.dart`, `lib/document/object_commands.dart`, `lib/document/image_inserter.dart`, `lib/shell/canvas/file_drop.dart`, `lib/shell/canvas/canvas_viewport.dart`, `lib/canvas/interaction/canvas_interaction.dart`, `lib/app/app_state.dart`
- Test: `test/canvas/geometry_math_test.dart`, `test/document/object_commands_test.dart`, `test/document/insert_image_flow_test.dart`, `test/shell/canvas/file_drop_test.dart`

**Interfaces:**
- Consumes: `ImageInserter`, `ImageImport`, `CanvasInteraction`, `SlideView.dropHighlightId`.
- Produces:
  - `core.CropRect aspectFillCrop(Size imageSize, Size boxSize)` in `lib/canvas/geometry_math.dart` — centered aspect-fill crop (`CropRect.full` if non-finite or `<= 0` or matching aspect).
  - `void replaceMediaPlaceholder(core.ObjectId placeholderId, core.Resource resource, Size imageSize, {String? fileName, List<(core.Resource, ImageInfo)> extraImages = const [], Offset? extraAt})` on `ObjectCommands` — single `'Replace Image'` undo step; updates `Prop.resource`, `Prop.crop` (`aspectFillCrop`), keeps placeholder geometry/mask/stroke/shadow/opacity/`sourceKind`/`placeholderType`, updates `Prop.description` from `fileName` (stripped of extension) only if current description is empty or matches a placeholder default (preserving user-edited alt text), and inserts any `extraImages` beside it (offset by 24 pt each) in the same transaction. Skips locked objects.
  - `FileDropSource.wrap(..., ValueChanged<Offset?>? onHoverPosition)` & `FileDropController.hoverAt(Offset? localPosition)` in `file_drop.dart`.
  - `ImageInserter.insertFiles(..., core.ObjectId? targetPlaceholder)` — first valid file replaces `targetPlaceholder` (with any additional dropped valid files inserted beside it in the same undo step if >1, or replaces cleanly in one `'Replace Image'` step); bad files or slide switch mid-read leave placeholder & media untouched.
  - `AppState.replaceMediaPlaceholderFromPicker(core.ObjectId id)` and `AppState.insertDroppedImages(List<PickedImage> files, Offset at, {core.ObjectId? targetPlaceholder})`.
  - Clicking `ValueKey('media_badge_$id')` or double-clicking an empty `PlaceholderType.object` `ImageObject` invokes `app.replaceMediaPlaceholderFromPicker(id)`.

- [ ] **Step 1: Write failing tests across `geometry_math_test.dart`, `object_commands_test.dart`, `insert_image_flow_test.dart`, and `file_drop_test.dart`**

```dart
test('aspectFillCrop center-crops wide image for square box and tall image for wide box', () {
  final wide = aspectFillCrop(const Size(200, 100), const Size(100, 100));
  expect(wide.left, closeTo(0.25, 1e-6));
  expect(wide.width, closeTo(0.5, 1e-6));
  expect(wide.top, 0);
  expect(wide.height, 1);
});

test('replaceMediaPlaceholder sets resource, aspectFillCrop, and preserves mask/border/user description', () {});
test('dropping bad file onto filled media placeholder leaves it untouched with no orphan media', () {});
test('switching slides mid-read cancels media placeholder replace with no orphan media', () {});
testWidgets('hovering file over media placeholder highlights placeholder and drop replaces it in one undo step', (t) async {});
testWidgets('double-clicking empty media placeholder opens image picker and fills it', (t) async {});
```

- [ ] **Step 2: Run tests to verify they fail**
Run: `flutter test test/canvas/geometry_math_test.dart test/document/object_commands_test.dart test/document/insert_image_flow_test.dart test/shell/canvas/file_drop_test.dart`
Expected: FAIL (`aspectFillCrop`, `replaceMediaPlaceholder`, `onHoverPosition` not defined).

- [ ] **Step 3: Implement `aspectFillCrop`, `replaceMediaPlaceholder`, `FileDropSource.onHoverPosition`, `_DroppableCanvas` hit-testing + highlight, `ImageInserter` placeholder target routing, and double-click/badge picker wiring**
In `DesktopFileDropSource`, wire `DropTarget.onDragUpdated` → `onHoverPosition?.call(details.localPosition)` and `onDragExited` / `onDragDone` → `onHoverPosition?.call(null)`. Verify media placeholder hit-testing uses `objectContains` (respecting rotation and lock).

- [ ] **Step 4: Run tests & analyze**
Run: `flutter analyze && flutter test test/canvas/geometry_math_test.dart test/document/object_commands_test.dart test/document/insert_image_flow_test.dart test/shell/canvas/file_drop_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**
```bash
git add lib/canvas/geometry_math.dart lib/document lib/shell/canvas lib/canvas/interaction/canvas_interaction.dart lib/app/app_state.dart test/canvas/geometry_math_test.dart test/document test/shell/canvas/file_drop_test.dart
git commit -m "feat(canvas): drag-drop and click-to-fill replacement on media placeholders"
```

---

### Task 9: Theme Commands (`fromTheme`, `changeTheme`, `changeSlideSize`) & Theme-Aware Insertion Defaults

**Files:**
- Create: `lib/document/theme_commands.dart`
- Modify: `lib/document/document_session.dart`, `lib/document/object_commands.dart`
- Test: `test/document/theme_commands_test.dart`, `test/document/object_commands_test.dart`

**Interfaces:**
- Consumes: `ThemeDefinition`, `themeByName`, `core.Stylesheet`, `core.seedPresentation`, `core.seedObject`.
- Produces:
  - `DocumentSession.fromTheme(ThemeDefinition theme, {core.Size2 slideSize = kWideSlideSize})` — creates an untitled session seeded from `theme.buildPresentation(slideSize)` with the first slide selected (`isDirty: false`). Existing `DocumentSession.untitled()` stays unchanged for backward compatibility with Plan 2/3 tests.
  - `extension ThemeCommands on DocumentSession`:
    - `void changeTheme(ThemeDefinition theme)` — single `'Change Theme'` undo step: replaces `themeName`, `stylesheet`, and `layouts` (built for current aspect ratio: 4:3 if `width/height < 1.5`, else 16:9), remaps each slide's `layout` by name (fallback `'Blank'`), preserves custom `slide.background`, updates placeholder geometry/empty styles by role while preserving user text & images, and diff-updates unlocked `presetIdentifier`/`styleName` objects & paragraphs from old stylesheet to new stylesheet (preserving user overrides).
    - `void changeSlideSize(core.Size2 size)` — single `'Change Slide Size'` undo step: updates `Prop.slideSize`; if `themeByName(presentation.themeName)` exists, rebuilds layouts for `size`, repositions matching `SourceKind.placeholder` objects to rebuilt layout geometry, and uniformly scales + centers `SourceKind.user` objects (`scale = min(newW/oldW, newH/oldH)` centered on new canvas, repairing degenerate sizes); for bare/unknown-theme decks, updates `Prop.slideSize` only.
  - Theme-aware insertion defaults in `ObjectCommands`:
    - `insertTextBox`: uses `stylesheet.paragraphStyle('Body')` (`styleName: 'Body'` + its `character`/`paragraph`) and `text_1` box swatch (`presetIdentifier: 'text_1'`) when present.
    - `insertShape`: uses `shape_1` (or `line_1` for `'line'`) swatch and stamps `presetIdentifier` when present.
    - `insertImages`: applies `image_1` swatch (`stroke`, `shadow`, `mask`, `opacity`, `presetIdentifier: 'image_1'`) when present.
    - All fall back to exact Plan 3 defaults when `stylesheet` is empty.

- [ ] **Step 1: Write failing tests in `test/document/theme_commands_test.dart` and `test/document/object_commands_test.dart`**

```dart
test('changeTheme swaps theme, layouts and stylesheet while preserving user text, images and custom background in one undo step', () {});
test('changeTheme diff-updates tagged objects and skips locked objects', () {});
test('changeSlideSize rebuilds layouts, repositions placeholders and uniformly scales user objects onto new canvas', () {});
test('changeSlideSize on bare presentation without built-in theme only updates slideSize', () {});
test('insertTextBox, insertShape, insertLine and insertImages apply theme defaults when stylesheet is populated', () {});
```

- [ ] **Step 2: Run tests to verify they fail**
Run: `flutter test test/document/theme_commands_test.dart test/document/object_commands_test.dart`
Expected: FAIL (`theme_commands.dart` / `DocumentSession.fromTheme` missing).

- [ ] **Step 3: Implement `DocumentSession.fromTheme`, `lib/document/theme_commands.dart`, and theme-aware defaults in `lib/document/object_commands.dart`**
Ensure `changeSlideSize` handles groups cleanly (scaling leaf children and refitting group boxes so group invariant holds!). Ensure `changeTheme` deletes old layout nodes and seeds new layout nodes cleanly within the single `TxBuilder` transaction so undo restores the exact prior layouts.

- [ ] **Step 4: Run tests & analyze**
Run: `flutter analyze && flutter test test/document/theme_commands_test.dart test/document/object_commands_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**
```bash
git add lib/document/document_session.dart lib/document/theme_commands.dart lib/document/object_commands.dart test/document/theme_commands_test.dart test/document/object_commands_test.dart
git commit -m "feat(document): add fromTheme, changeTheme, changeSlideSize and theme insertion defaults"
```

---

### Task 10: Style Commands — Apply & Diff-Propagated Update Style (`style_commands.dart`)

**Files:**
- Create: `lib/document/style_commands.dart`
- Test: `test/document/style_commands_test.dart`

**Interfaces:**
- Consumes: `core.Stylesheet`, `core.ObjectStyleKind`, `core.ObjectStyleDef`, `core.ParagraphStyleDef`, `ObjectCommands` (`setTextProps`, group refit helpers).
- Produces:
  - `core.ObjectStyleKind? styleKindOf(core.CanvasObject o)` (`Textbox` → `text`, `ShapeObject(line)` → `line`, other `ShapeObject` → `shape`, `ImageObject` → `image`, else `null`).
  - `bool isObjectStyleModified(core.CanvasObject o, core.ObjectStyleDef def)` — compares orthogonal box properties (`fill`, `stroke`, `shadow`, `opacity`, `mask`, plus `textColor` if `def.textColor != null`). Never checks `fontName`/`fontSize`/`bold`/`styleName`.
  - `bool isParagraphStyleModified(core.Paragraph p, core.ParagraphStyleDef def)` — compares `paragraph` properties (excluding `styleName`) and run `character` properties against `def`.
  - `extension StyleCommands on DocumentSession`:
    - `void applyObjectStyle(core.ObjectStyleKind kind, String presetId)` — single `'Apply Style'` undo step; applies box properties + optional `textColor` (preserving `fontName`/`fontSize`/`styleName`) and stamps `Prop.presetIdentifier = presetId` on all editable selected objects of `kind`.
    - `void updateObjectStyle(core.ObjectStyleKind kind, String presetId)` — single `'Update Style'` undo step; captures new `ObjectStyleDef` from primary selected editable object, diffs old vs new per property, updates `Prop.stylesheet`, and propagates changed properties to all unlocked objects across all slides with matching `presetIdentifier` where each property still matched the old preset (preserving unrelated local overrides).
    - `void applyParagraphStyle(String styleName)` — single `'Apply Paragraph Style'` undo step in whole-object mode; stamps `styleName` + `ParagraphStyleDef.paragraph` and `character` across all paragraphs of editable selected `Textbox`/`ShapeObject`s, refitting `autoGrow` boxes & enclosing groups.
    - `void updateParagraphStyle(String styleName, {core.Paragraph? sourceParagraph})` — single `'Update Paragraph Style'` undo step; captures updated `ParagraphStyleDef` from `sourceParagraph` (or primary selected object's first paragraph), diffs old vs new per property, updates `Prop.stylesheet`, and propagates changed paragraph/character properties to all unlocked paragraphs with `styleName` across all slides where each property still matched the old definition (preserving local inline overrides like a bolded word!), refitting `autoGrow` boxes & enclosing groups.

- [ ] **Step 1: Write failing tests in `test/document/style_commands_test.dart`**

```dart
test('applyObjectStyle writes box props and textColor without clobbering fontSize or styleName', () {});
test('isObjectStyleModified ignores font/bold changes and flags fill/stroke/opacity changes', () {});
test('updateObjectStyle propagates diff while preserving local overrides and skipping locked', () {
  // Two shape_1 objects (plus one locked shape_1):
  // Shape B has a local custom stroke; Shape A changes fill -> Update Style.
  // Assert stylesheet updated, Shape B gets new fill while keeping its custom stroke, locked shape unchanged, 1 undo step restores all.
});
test('applyParagraphStyle applies font, size, color, alignment and listStyle and refits autoGrow boxes', () {});
test('updateParagraphStyle preserves inline bold word and skips locked', () {
  // Two Body textboxes across 2 slides; box 2 has one bold word. Change box 1 fontSize -> Update Paragraph Style.
  // Assert box 2 gets new fontSize everywhere while the bold word stays bold; locked box untouched; 1 undo step restores all.
});
```

- [ ] **Step 2: Run test to verify it fails**
Run: `flutter test test/document/style_commands_test.dart`
Expected: FAIL (`lib/document/style_commands.dart` missing).

- [ ] **Step 3: Implement `lib/document/style_commands.dart`**
Reuse `ObjectCommands`'s `autoGrow` height measurement + ancestor group refit logic (extract a shared internal helper if needed rather than duplicating). Guard against non-finite values and unknown objects.

- [ ] **Step 4: Run tests & analyze**
Run: `flutter analyze && flutter test test/document/style_commands_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**
```bash
git add lib/document/style_commands.dart lib/document/object_commands.dart test/document/style_commands_test.dart
git commit -m "feat(document): add Apply and diff-propagated Update Style commands"
```

---

### Task 11: Theme Chooser UI & `StartView` / `File > New` / `DocumentInspector` Wiring

**Files:**
- Create: `lib/shell/theme_chooser.dart`
- Modify: `lib/app/app_state.dart`, `lib/app/app.dart`, `lib/commands/commands.dart`, `lib/shell/start_view.dart`, `lib/shell/inspector/document_inspector.dart`
- Test: `test/shell/theme_chooser_test.dart`, update `test/shell/start_view_test.dart`, `test/shell/inspector/inspector_test.dart`, `integration_test/app_flow_test.dart`

**Interfaces:**
- Consumes: `kThemes`, `ThemeDefinition`, `SlideView`, `DocumentSession.fromTheme`, `ThemeCommands` (`changeTheme`, `changeSlideSize`).
- Produces:
  - `enum ThemeChooserMode { newDocument, changeTheme }`
  - `Future<({ThemeDefinition theme, core.Size2 slideSize})?> showThemeChooser(BuildContext context, {ThemeChooserMode mode = ThemeChooserMode.newDocument, String? initialThemeName, core.Size2 initialSize = kWideSlideSize})` — works identically on `MacosShell` and `PlainShell` (zero native macOS plugin imports), displays Wide (16:9) / Standard (4:3) toggle (hidden/fixed in `changeTheme` mode), 8 live-rendered `SlideView` cards with `Semantics(button: true, selected: ..., label: '${t.name} theme, ...')`, arrow-key navigation, `Enter`/double-click to confirm, `Esc`/Cancel to dismiss.
  - `AppState.newDocument({ThemeDefinition? theme, core.Size2 slideSize = kWideSlideSize})` — programmatic creation (defaults to bare `DocumentSession.untitled()` when `theme == null` so existing Plan 2/3 tests stay green; uses `DocumentSession.fromTheme(theme, slideSize: slideSize)` when provided).
  - `AppState.openThemeChooser` / `AppState.themeChooserHandler` (or dialog service seam on `AppServices` so widget tests can also drive or bypass it cleanly!):
    - From `StartView` **New…** and `File > New` (`⌘N`): opens `showThemeChooser(mode: newDocument)`. Cancelling leaves any open document untouched; confirming retires the current document (prompting Save/Don't Save/Cancel if dirty) and opens `DocumentSession.fromTheme(theme, slideSize: slideSize)`.
    - From `DocumentInspector` **Change Theme…**: opens `showThemeChooser(mode: changeTheme, initialThemeName: presentation.themeName, initialSize: presentation.slideSize)` and calls `session.changeTheme(theme)`.
  - `DocumentInspector` `Slide Size` dropdown calls `session.changeSlideSize(v)`.

- [ ] **Step 1: Write failing widget tests in `test/shell/theme_chooser_test.dart`**

```dart
testWidgets('ThemeChooser shows all 8 themes, switches 16:9/4:3, supports arrow keys, Esc and Create', (t) async {});
testWidgets('ThemeChooser cards expose accessible Semantics labels and selected state', (t) async {});
testWidgets('File > New cancels cleanly without closing open document when ThemeChooser is cancelled', (t) async {});
testWidgets('DocumentInspector Change Theme… updates theme in one undo step and Slide Size uses changeSlideSize', (t) async {});
```

- [ ] **Step 2: Run tests to verify they fail**
Run: `flutter test test/shell/theme_chooser_test.dart`
Expected: FAIL (`lib/shell/theme_chooser.dart` missing).

- [ ] **Step 3: Implement `lib/shell/theme_chooser.dart`, wire `StartView`, `CommandId.newDocument`, `AppState`, and `DocumentInspector`**
Register the Theme Chooser modal with `app.modalShown()` / `app.modalHidden()` (through the existing Navigator observer / `showGeneralDialog`) so document commands are disabled while the chooser is open. Update `start_view_test.dart` and `integration_test/app_flow_test.dart` where clicking `New` / pressing `⌘N` now opens the Theme Chooser (confirming Basic White to proceed). Verify `native_plugin_isolation_test.dart` and `no_material_test.dart` pass!

- [ ] **Step 4: Run tests & analyze**
Run: `flutter analyze && flutter test test/shell/theme_chooser_test.dart test/shell/start_view_test.dart test/shell/inspector/inspector_test.dart test/app/native_plugin_isolation_test.dart test/app/no_material_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**
```bash
git add lib/shell/theme_chooser.dart lib/shell/start_view.dart lib/shell/inspector/document_inspector.dart lib/app lib/commands test/shell integration_test/app_flow_test.dart
git commit -m "feat(shell): add cross-platform Theme Chooser and Change Theme flow"
```

---

### Task 12: Slide Inspector (`Format > Slide`) — Change Layout Popover, Placeholder Toggles & Background

**Files:**
- Modify: `lib/shell/inspector/slide_inspector.dart`
- Test: `test/shell/inspector/slide_inspector_test.dart`

**Interfaces:**
- Consumes: `SlideCommands` (`changeLayout`, `setPlaceholderVisible`, `setSlideBackground`, `toggleSkip`), `SlideView`, `ColorField`.
- Produces:
  - `SlideInspector` sections:
    1. **Slide Layout:** Current layout name (or `'Multiple'` when mixed; `'None'` when null) + **Change Layout…** button opening an overlay popover grid of live miniature `SlideView` thumbnails for `presentation.layouts`, each with `Semantics(button: true, selected: ..., label: '${layout.name} layout')` and keyboard/Esc dismissal. Hidden when `presentation.layouts.isEmpty`.
    2. **Appearance:** Tri-state `MacosCheckbox`es for **Title** (`Key('show_title')`), **Body** (`Key('show_body')`), and **Slide Number** (`Key('show_slide_number')`), calling `session.setPlaceholderVisible(...)`.
    3. **Background:** Fill kind popup (`Default (Layout)` / `Color Fill` / `Gradient Fill`) with `ColorField` (receiving `presentation.stylesheet.palette` once Task 13 adds it, or default `ColorField` now and passing `palette` in Task 13) + gradient angle `NumberField`.
    4. **Skip Slide:** Existing `Key('skip_slide')` checkbox.

- [ ] **Step 1: Write failing widget tests in `test/shell/inspector/slide_inspector_test.dart`**

```dart
testWidgets('Change Layout popover lists theme layouts with semantics and switches selected slide layout', (t) async {});
testWidgets('Title, Body and Slide Number checkboxes toggle placeholders and show mixed state across slides', (t) async {});
testWidgets('Background switches between Default (Layout), Color Fill and Gradient Fill in one undo step', (t) async {});
testWidgets('bare presentation without layouts renders safely and keeps Skip slide working', (t) async {});
```

- [ ] **Step 2: Run test to verify it fails**
Run: `flutter test test/shell/inspector/slide_inspector_test.dart`
Expected: FAIL (`show_title` / `Change Layout…` / `Background` not present).

- [ ] **Step 3: Implement the expanded `SlideInspector` in `lib/shell/inspector/slide_inspector.dart`**
Keep the inspector scrollable (`SingleChildScrollView`) so smaller window heights never overflow. Close the layout popover cleanly on outside tap, selection, Esc, or dispose.

- [ ] **Step 4: Run tests & analyze**
Run: `flutter analyze && flutter test test/shell/inspector/slide_inspector_test.dart test/shell/inspector/inspector_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**
```bash
git add lib/shell/inspector/slide_inspector.dart test/shell/inspector/slide_inspector_test.dart
git commit -m "feat(inspector): add Change Layout picker, placeholder toggles and slide background"
```

---

### Task 13: Theme Colors (`ColorField`), Object Style Swatches (`StylePanel`) & Paragraph Styles (`TextPanel`)

**Files:**
- Modify: `lib/shell/inspector/fields.dart`, `lib/shell/inspector/style_panel.dart`, `lib/shell/inspector/text_panel.dart`, `lib/shell/inspector/slide_inspector.dart`, `lib/canvas/text_edit/text_edit_handle.dart`, `lib/canvas/text_edit/text_edit_session.dart`, `lib/canvas/text_edit/rich_text_controller.dart`
- Test: `test/shell/inspector/fields_test.dart`, `test/shell/inspector/style_panel_test.dart`, `test/shell/inspector/text_panel_test.dart`

**Interfaces:**
- Consumes: `StyleCommands`, `isObjectStyleModified`, `isParagraphStyleModified`, `styleKindOf`, `kBundledFonts`, `presentation.stylesheet`.
- Produces:
  - `TextEditHandle`: adds `void applyParagraphStyle(core.ParagraphStyleDef def)` and `core.Paragraph? get activeParagraph` (implemented by `TextEditSession` / `RichTextController` so `TextPanel` reads/applies paragraph styles cleanly while editing).
  - `ColorField(..., List<core.Color> palette = const [])` — renders a labelled **Theme Colors** row at the top of the popover when `palette` is non-empty, each swatch wrapped in `Semantics(button: true, label: ...)`. Passed `session.presentation.stylesheet.palette` from `StylePanel`, `TextPanel`, and `SlideInspector`.
  - `StylePanel`: 2×3 live-painted swatch grid (`Key('object_style_${def.id}')`, `Semantics(button: true, selected: ..., label: def.name)`) for homogeneous selections (`text`/`shape`/`line`/`image`) when `stylesheet.objectStylesFor(kind)` is non-empty; `*` dirty indicator + **Update** button (`Key('update_object_style')`) when a single tagged style is modified; and an editable **Description** (alt text) field (`Key('shape_description')`, placeholder showing `defaultShapeDescription(shape.path, shape.geometry.size)`) for single editable `ShapeObject` selections (writing `Prop.description` in one `'Change Description'` undo step, matching `ImagePanel`).
  - `TextPanel`:
    - **Paragraph Style** dropdown (`Key('paragraph_style_picker')`) at top listing `stylesheet.paragraphStyles` (previewed in their own font/weight/scaled size), showing `*` when modified, plus **Update** button (`Key('update_paragraph_style')`). Works in both live `TextEditHandle` mode (applies to paragraphs intersecting editor selection and updates pending typing style; Update flushes editor first) and whole-object mode.
    - **Font** dropdown listing all 5 families in `kBundledFonts` (keeping `'<name> (not bundled)'` for unknown fonts).
    - **Shrink text to fit** checkbox (`Key('shrink_to_fit')`, textbox only, mutually exclusive with `auto_grow`).
    - Reads empty placeholder font/size/weight/color from `stylesheet.paragraphStyle(styleName)?.character` when `runs.isEmpty`.

- [ ] **Step 1: Write failing widget tests in `fields_test.dart`, `style_panel_test.dart`, and `text_panel_test.dart`**

```dart
// fields_test.dart
testWidgets('ColorField renders Theme Colors row with semantics when palette is provided', (t) async {});

// style_panel_test.dart
testWidgets('StylePanel renders 6 accessible swatch tiles, applies style, shows * when modified and Update Style propagates', (t) async {});
testWidgets('StylePanel hides swatches for mixed kinds or empty stylesheet', (t) async {});

// text_panel_test.dart
testWidgets('TextPanel Paragraph Style picker applies style in whole-object and live-editor modes and Update Style propagates', (t) async {});
testWidgets('TextPanel Font picker lists all 5 bundled fonts and applies chosen family', (t) async {});
testWidgets('TextPanel Shrink text to fit and Auto-grow are mutually exclusive', (t) async {});
testWidgets('TextPanel displays stylesheet font and size when selecting an empty text placeholder', (t) async {});
```

- [ ] **Step 2: Run tests to verify they fail**
Run: `flutter test test/shell/inspector/fields_test.dart test/shell/inspector/style_panel_test.dart test/shell/inspector/text_panel_test.dart`
Expected: FAIL (missing `palette`, swatches, paragraph style picker, `shrink_to_fit`).

- [ ] **Step 3: Implement `ColorField.palette`, `StylePanel` swatches + Update, `TextPanel` paragraph styles + Update + shrink-to-fit + 5-font picker + empty placeholder reading, and pass `palette` in `SlideInspector`**
Ensure `TextEditHandle` exposes a `applyParagraphStyle(core.ParagraphStyleDef def)` method (and paragraph-style read getter) so live editing in `TextPanel` stays decoupled from `RichTextController` internals.

- [ ] **Step 4: Run tests & analyze**
Run: `flutter analyze && flutter test test/shell/inspector`
Expected: PASS.

- [ ] **Step 5: Commit**
```bash
git add lib/shell/inspector lib/canvas/text_edit test/shell/inspector
git commit -m "feat(inspector): add theme colors, object style swatches, paragraph styles and Update Style"
```

---

### Task 14: End-to-End Integration Tests, Cross-Platform Verification & README

**Files:**
- Create: `integration_test/themes_styles_flow_test.dart`
- Modify: `README.md`

**Interfaces:**
- Consumes: `integration_test/support/harness.dart`, all Plan 4 features.

- [ ] **Step 1: Write `integration_test/themes_styles_flow_test.dart` covering the 4 full user flows**

```dart
// 1. Choose a theme (e.g., Cobalt 16:9) from Theme Chooser -> double-click Title placeholder, type title,
//    add new slide (Title & Bullets), type bullets, verify shrink-to-fit on long text.
// 2. Switch slide layout to Photo & Bullets, drop/fill media placeholder, toggle Slide Number on,
//    verify live slide number renders and undo/redo restores cleanly.
// 3. Apply shape swatch, edit fill, click Update Style -> verify second shape_1 updates while preserving
//    local stroke override; apply & Update Paragraph Style across slides.
// 4. Change Theme (Editorial) and Change Slide Size (Standard 4:3) -> save .freenote -> close -> reopen
//    and verify theme, layouts, styles, text, and image survive round-trip.
```

- [ ] **Step 2: Run full verification suite across core, default macOS, Windows-simulated platform, and macOS E2E**
Run:
1. `dart format --set-exit-if-changed lib test integration_test packages`
2. `flutter analyze`
3. `cd packages/freenote_core && dart analyze && dart test`
4. `flutter test`
5. `flutter test --dart-define=FREENOTE_TEST_PLATFORM=windows`
6. `flutter test integration_test -d macos`
7. `flutter build macos --release`
Expected: All PASS with zero analyzer issues and zero formatting diffs.

- [ ] **Step 3: Update `README.md`**
Update the features / roadmap section to reflect Plan 4 (8 themes, 5 bundled SIL OFL fonts, slide layouts & placeholders, style swatches & Update Style, accessible templates).

- [ ] **Step 4: Commit**
```bash
git add integration_test/themes_styles_flow_test.dart README.md
git commit -m "test: end-to-end themes, layouts, placeholders and styles flow; update README"
```
