# Freenote — Themes, Layouts, Placeholders & Styles Design (Plan 4)

*Date: 2026-11-29 · Builds on: [2026-11-28-freenote-requirements-design.md](2026-11-28-freenote-requirements-design.md) (`P0.3`, `P0.8–P0.11`, and placeholder behaviors from `P0.12`, `P0.15`)*

## 1. Intent & Why

Plans 1–3 built the pure-Dart document core, app shell, and canvas/inspector editing, but every new presentation starts as a single blank white 16:9 slide with only `Inter`, no slide layouts, no placeholders, and no style presets. Plan 4 delivers Keynote's theme, layout, placeholder, and style workflow so a user can open Freenote, pick a cohesive theme, add structured slides, drop in photos, and apply or update consistent styles across a whole deck with zero manual design work.

## 2. Goals, Non-Goals, Anti-Goals

### Goals
- **Theme Chooser & Original Themes (`P0.3`):** At least 8 original, Keynote-spirit themes in both Wide (`1920×1080`, 16:9) and Standard (`1024×768`, 4:3), selectable from a live-preview Theme Chooser on New Document and via **Change Theme** in the Document inspector.
- **Bundled Multi-Font Library (§5.5, `P0.10`):** Bundle a curated set of 5 open-licensed (SIL OFL) font families alongside `Inter` so themes have genuine typographic variety and the Text inspector's Font picker offers real choices on every platform.
- **Slide Layouts & Layout Composition (`P0.8`):** A consistent 9-layout set per theme (`Title`, `Title & Subtitle`, `Title & Bullets`, `Title Only`, `Photo`, `Photo & Bullets`, `Quote`, `Section`, `Blank`), rendered dynamically with layout backgrounds and non-selectable decorative layout elements, with a visual **Change Layout** picker in the Slide inspector.
- **Placeholders (`P0.9`, `P0.12`, `P0.15`):** Title, Body, Slide Number, and Media placeholders with per-slide Show/Hide toggles, dynamic slide numbering, translucent editor-only prompts, **shrink-to-fit** text in placeholders, and **drag-drop / click-to-fill** image replacement on media placeholders.
- **Theme Colors, Paragraph Styles & Object Style Swatches (`P0.10`, `P0.11`):** Typed stylesheet inside `.freenote`, theme color row in the color picker, named paragraph styles with **Apply** and **Update Style**, and 6 themed object style swatches per object type (`text`, `shape`, `line`, `image`) with **Apply** and **Update Style**.
- **Accessible Templates & Semantic Descriptions (`P1.28` groundwork, owner requirement):** Every theme, layout, placeholder, and style swatch supports accessibility out of the box — WCAG AA contrast ratios across all 8 themes × 9 layouts, logical reading order, explicit semantic alt-text descriptions on all non-decorative template elements (`ImageObject.description`, descriptive `ObjectStyleDef.name`, role-aware `Semantics` on placeholders and pickers), and `ExcludeSemantics` on decorative `SourceKind.layout` chrome.

### Non-Goals (explicitly out of Plan 4)
- **Edit Slide Layouts (master editing mode):** `P1.17`. Layouts are provided by themes in Plan 4.
- **Save custom themes:** `P1.19`.
- **Character styles and custom image-bullet list styles:** `P1.18`.
- **Embedded fonts inside `.freenote` (`Fonts/`):** `P2`. Documents reference font family names; missing non-bundled fonts continue to fall back to `Inter` with the `(not bundled)` label in `TextPanel`.
- **Animations (`P0.21–P0.22`), Presenting (`P0.23–P0.26`), PDF export (`P0.27–P0.28`):** Plans 5–7.

### Anti-Goals
- Themes that look like generic gray templates or differ only by background hex color — each theme must have a deliberate typographic pairing, palette, layout accents, and cohesive 24-swatch object style set.
- Breaking format 1.0 backward compatibility or existing Plan 1–3 tests on bare `Presentation()` documents with an empty `stylesheet: {}` and no `layouts`.
- Silently deleting user-typed text or dropped images when switching slide layouts or themes.
- Destroying user-applied local overrides on an object when **Update Style** only changed a different property.

## 3. Constraints

- **Flutter 3.50.x / Dart `^3.14.0`.** `packages/freenote_core` remains pure Dart (no `package:flutter` or `dart:ui`).
- **Licensing:** Apache-2.0 repo. All bundled fonts must be **SIL OFL 1.1** or **Apache-2.0** with license files checked into `assets/fonts/<Family>/OFL.txt`. No SF Pro, no SF Symbols, no Apple theme artwork.
- **UI constraints:** Classic flat Keynote look (opaque); `macos_ui` / `widgets` / Cupertino only; zero `material.dart` imports in `lib/` (`no_material_test.dart`); icons exclusively via `FreenoteIcons`; cross-platform parity across `MacosShell` and `PlainShell` (`native_plugin_isolation_test.dart` and `portability_test.dart` stay green).
- **Format 1.0 compatibility:** All new core fields (`Textbox.presetIdentifier`, `Textbox.shrinkToFit`, `ImageObject.presetIdentifier`, and `Stylesheet` entries) are optional and omitted when default/empty so pre-Plan-4 files round-trip byte-identically, unknown keys are preserved everywhere, and older 1.x readers can still open Plan-4 files cleanly.
- **Single-step undo & flush contract:** Every command (`Change Layout`, `Change Theme`, `Apply Style`, `Update Style`, `Apply Paragraph Style`, `Update Paragraph Style`, `Show/Hide Placeholder`, `Replace Image`, `Change Slide Background`) flushes active editors synchronously and commits in **one** `DocumentSession.edit` transaction.
- **Testing:** Every new module, core field, command, renderer behavior, and inspector control is covered by unit/widget tests, plus a macOS `integration_test` covering the end-to-end theme/layout/placeholder/style flow.

## 4. Approaches Considered

### Stylesheet & "Update Style" Model
- **Approach A (Chosen) — Typed `Stylesheet` + concrete values on objects with diff-propagated Update Style:**
  - `Presentation.stylesheet` holds typed theme palette, paragraph styles, and 6-per-type object styles.
  - Applying a style stamps concrete properties onto the object/paragraph and tags it with `presetIdentifier` / `styleName`.
  - **Update Style** compares the selected object/paragraph's current properties against the old style definition, updates the stylesheet entry, and propagates only the changed properties to all matching unlocked objects/paragraphs across the presentation in one undoable transaction.
  - *Why chosen:* Keeps `.freenote` snapshots self-contained for older 1.0 readers, avoids 3-state (`inherit` / explicit `none` / explicit value) complexity across every renderer and inspector, and matches Keynote's preservation of unrelated local overrides on Update Style.
- **Approach B (Rejected) — Runtime CSS-style inheritance:**
  - Objects store only diffs against the stylesheet and resolve effective fill/stroke/font at paint/read time.
  - *Why rejected:* Requires breaking nullable properties into 3-state override wrappers across core, renderers, commands, and inspectors, and produces snapshots that older 1.0 readers cannot render accurately.

### Theme & Layout Definitions
- **Approach 1 (Chosen) — Pure-Dart theme catalog with parameterized 16:9 / 4:3 layout builders:**
  - Themes and their 9 layouts are defined in pure Dart, taking a `Size2` (`1920×1080` or `1024×768`) and producing a full `Presentation` (`stylesheet`, `layouts`, initial `Title` slide).
  - *Why chosen:* Readable, diffable, easy to tune, and directly unit-testable for contrast, bounds, schema compliance, and 16:9 vs 4:3 layout parity without binary ZIP asset churn.
- **Approach 2 (Rejected) — Pre-baked `.freenote` ZIP archives in `assets/themes/`:**
  - 16 static binary archives (8 themes × 2 aspect ratios).
  - *Why rejected:* Opaque in diffs and expensive to keep synchronized across 16 files whenever a layout or style changes.

## 5. Detailed Design

### 5.1 Core Model Additions (`packages/freenote_core`)

#### `Stylesheet` (typed model for `Presentation.stylesheet`)
Replace `Presentation.stylesheet`'s untyped `Map<String, Object?>` with a typed `Stylesheet` value class (default `Stylesheet.empty`), stored in `Prop.stylesheet` as a single register and serialized in `main.json` under `"stylesheet"`. When `Stylesheet` is empty and has no `unknown` keys, `toJson()` returns `{}` — identical to pre-Plan-4 snapshots.

- **`Stylesheet`** fields (each key omitted from JSON when empty; extra keys preserved in `unknown`):
  - `palette`: `List<Color>` — JSON `"palette"`. Ordered theme colors (typically 6) shown in the color picker's Theme Colors row.
  - `paragraphStyles`: `List<ParagraphStyleDef>` — JSON `"paragraph_styles"`.
  - `objectStyles`: `Map<ObjectStyleKind, List<ObjectStyleDef>>` — JSON `"object_styles"` keyed by `"text"`, `"shape"`, `"line"`, `"image"`.
  - Helper lookup methods: `paragraphStyle(String name)`, `objectStyle(ObjectStyleKind kind, String id)`, `objectStylesFor(ObjectStyleKind kind)`.
  - Helper `copyWith(...)` / replacement helpers for updating a single paragraph style or object style while preserving order and `unknown`.
- **`ParagraphStyleDef`**:
  - `name`: `String` (required, unique display/lookup name such as `"Title"`, `"Subtitle"`, `"Heading"`, `"Body"`, `"Caption"`, `"Quote"`, `"Bullet"`).
  - `character`: `CharacterProperties` (JSON `"character"`).
  - `paragraph`: `ParagraphProperties` (JSON `"paragraph"`). Note: `paragraph.styleName` on the definition itself is omitted/null; paragraphs using the style carry `ParagraphProperties(styleName: def.name, ...)`.
  - `unknown`: `Map<String, Object?>`.
- **`enum ObjectStyleKind { text, shape, line, image }`** (JSON names `"text"`, `"shape"`, `"line"`, `"image"`).
- **`ObjectStyleDef`**:
  - `id`: `String` (required, stable preset identifier such as `"text_1"` .. `"text_6"`, `"shape_1"` .. `"shape_6"`, `"line_1"` .. `"line_6"`, `"image_1"` .. `"image_6"`).
  - `name`: `String` (optional display/accessibility label, default `''`, omitted when empty).
  - `fill`: `Fill?` (optional, omitted when null).
  - `stroke`: `Stroke?` (optional, omitted when null).
  - `shadow`: `Shadow?` (optional, omitted when null).
  - `opacity`: `double` (default `1.0`, finite `0..1`, omitted when `1.0`).
  - `textColor`: `Color?` (JSON `"text_color"`, optional contrast-safe text color for `text` and `shape` swatches that carry a dark or light box fill, omitted when null). *(Design call: Object Style swatches and Paragraph Styles are orthogonal like Keynote — swatches own box appearance plus optional `textColor`, never `fontName`, `fontSize`, or `ParagraphProperties.styleName`.)*
  - `mask`: `ShapePath?` (optional mask for `image` swatches, omitted when null).
  - `unknown`: `Map<String, Object?>`.
- **Snapshot `type_identifier` & JSON Schema *(Design call)*:** In `snapshot_json.dart`, the `stylesheet` map itself remains untagged (so pre-Plan-4 `"stylesheet": {}` stays byte-identical), while nested entries inside `stylesheet` are walked and tagged/untagged (`palette[*]` as `color`, `paragraph_styles[*]` as `paragraph-style` with `character`/`paragraph`, `object_styles.*[*]` as `object-style` with `fill`/`stroke`/`shadow`/`mask`/`text_color`). That lets `freenote-1.0.schema.json` reuse its existing `$defs/color`, `$defs/fill`, `$defs/stroke`, `$defs/shadow`, `$defs/path`, `$defs/paragraph_properties`, and `$defs/character_properties` without duplication.
- Malformed entries inside `stylesheet` follow the existing `PropReader` rule: malformed top-level keys stay raw in `Stylesheet.unknown` rather than failing document open.

#### Optional Fields on `Textbox`, `ShapeObject`, and `ImageObject`
- **`Textbox`:**
  - `presetIdentifier`: `String?` — JSON `"preset_identifier"`, store `Prop.presetIdentifier`, omitted when null (same key and behavior as `ShapeObject.presetIdentifier`).
  - `shrinkToFit`: `bool` (default `false`) — JSON `"shrink_to_fit"`, store `Prop.shrinkToFit = 'shrink_to_fit'`, omitted when `false`.
- **`ShapeObject`:**
  - `description`: `String?` — JSON `"description"`, store `Prop.description`, omitted when null (optional user-authored alt text overriding the automatic shape description, matching `ImageObject.description`).
- **`ImageObject`:**
  - `presetIdentifier`: `String?` — JSON `"preset_identifier"`, store `Prop.presetIdentifier`, omitted when null. (`ImageObject.description` already exists and is editable in `ImagePanel`.)
- Update `seed.dart`, `projection.dart`, `schema.dart`, `snapshot_json.dart`, `freenote-1.0.schema.json`, `FORMAT.md`, and `fullPresentation()` fixture.

#### Layout & Placeholder Representation (using existing core fields)
No new node types are required; Plan 4 uses the existing `freenote_core` fields:
- **`SlideLayout`** nodes live under `Presentation.layouts` (`ListName.layouts`). Each layout holds:
  - `name`: canonical layout name (`"Title"`, `"Title & Subtitle"`, etc.).
  - `background`: `Fill?` (layout background).
  - `contents`:
    - Decorative layout graphics: `SlideObject(sourceKind: SourceKind.layout, isVisible: true, object: ShapeObject/ImageObject/...)`. Painted behind slide contents; not copied onto slides and not selectable on the slide canvas.
    - Placeholder templates: `SlideObject(sourceKind: SourceKind.placeholder, placeholderType: title | body | object | slideNumber, isVisible: ..., object: Textbox | ImageObject)`.
- **`Slide`** nodes reference a layout by `Slide.layout` (matching `SlideLayout.name`).
  - `Slide.background`: `null` means inherit `layout.background`; non-null overrides it for that slide.
  - `Slide.contents` holds instantiated placeholders (`sourceKind: SourceKind.placeholder`, copied from the layout when the slide is created or its layout is changed) and user-added objects (`sourceKind: SourceKind.user`).
  - **Empty text placeholder:** `Textbox` with `text: Text([Paragraph(ParagraphProperties(styleName: ..., alignment: ..., listStyle: ...), const [])])` (no text characters, `ParagraphProperties.styleName` pointing to its paragraph style in `stylesheet`, `autoGrow: false`, `shrinkToFit: true`). Because `ParagraphProperties` is non-default (`styleName != null`), `RichBuffer` preserves the paragraph and its style reference cleanly even when empty.
  - **Empty media placeholder:** `SlideObject(sourceKind: SourceKind.placeholder, placeholderType: PlaceholderType.object, object: ImageObject(resource: IndirectResource(''), ...))`. Filling it sets `resource` to the imported media id and computes an aspect-preserving center-fill `CropRect` (preserving `sourceKind: SourceKind.placeholder` and `placeholderType: PlaceholderType.object` so dragging another image onto it replaces the image in place).
  - **Slide number placeholder *(Design call)*:** `SlideObject(sourceKind: SourceKind.placeholder, placeholderType: PlaceholderType.slideNumber, isVisible: false, object: Textbox(autoGrow: false, text: Text([Paragraph(ParagraphProperties(styleName: 'Slide Number', ...), [TextRun('#', properties: ...)])])))`. Storing a single `'#'` sentinel run lets `TextPanel` read and edit font, size, weight, and color per-slide with zero `RichBuffer` special cases (and lets dark `Section` layouts carry light ink directly on their slide number run), while `SlideView` always substitutes the live 1-based slide index `'${slideNumber}'` when rendering. Hidden by default on new slides; toggling "Slide Number" in the Slide inspector sets `isVisible`.

### 5.2 Bundled Open-Licensed Fonts

Bundle **5 SIL OFL font families** under `assets/fonts/<Family>/` (each with its `OFL.txt`) and register them in `pubspec.yaml`:
1. **`Inter`** (already bundled — Regular, Medium, SemiBold, Bold; add Italic and BoldItalic if available, else synthesize/use bundled weights). Also remains the app UI chrome font (`FreenoteTheme.fontFamily`).
2. **`Source Serif 4`** (editorial serif — Regular, Italic, SemiBold, Bold, BoldItalic).
3. **`Plus Jakarta Sans`** (modern geometric display sans — Regular, Medium, SemiBold, Bold, Italic).
4. **`Playfair Display`** (high-contrast display serif for titles & quotes — Regular, Bold, Italic).
5. **`JetBrains Mono`** (technical monospace — Regular, Bold, Italic).

Define a central `lib/themes/font_catalog.dart` exporting `kBundledFonts` (replacing the single-item constant in `text_panel.dart`), and update `TextPanel`'s Font dropdown to list all 5 families. Non-bundled fonts in imported files continue to display as `"<Family> (not bundled)"` and fall back to `Inter` for rendering/measurement.

### 5.3 Original Theme Catalog (`lib/themes/`)

Pure-Dart theme definitions in `lib/themes/` (usable by both core tests and Flutter UI, with no Flutter widget dependencies inside the catalog builders):

#### 8 Original Themes
Each theme supports both **Wide (`1920×1080`)** and **Standard (`1024×768`)** with aspect-appropriate margins and proportions (not naive horizontal stretching):
1. **Basic White** — Crisp white slides, dark charcoal ink, `Inter` throughout, classic Keynote blue/slate/teal/amber/coral/graphite swatches.
2. **Basic Black** — Deep matte charcoal/black slides (`#141416`), crisp white ink, `Inter` throughout, vibrant high-contrast swatches tuned for dark backgrounds.
3. **Editorial** — Warm ivory (`#FAF7F2`), `Playfair Display` titles + `Source Serif 4` body, terracotta & deep ink accents, subtle horizontal hairline rules on Title/Quote/Section layouts.
4. **Warm Paper** — Soft cream/sandstone (`#F4EFE6`), `Source Serif 4` titles + `Inter` body, espresso/ochre/sage/rust palette, refined thin border accents.
5. **Slate** — Deep slate-navy subtle gradient (`#1B2432` → `#111822`), `Plus Jakarta Sans` headlines + `Inter` body, ice-blue & warm-amber accent bars.
6. **Cobalt** — Bold royal-cobalt (`#1746A2`) Title & Section hero slides paired with crisp light content slides (`#F7F9FC`), `Plus Jakarta Sans` bold display + `Inter` body.
7. **Botanical** — Soft sage-tinted off-white (`#F3F6F2`), `Source Serif 4` titles + `Inter` body, deep forest green (`#1F4E3D`) Section dividers, moss/clay/ochre swatches.
8. **Blueprint** — Dark technical navy (`#0E1B2A`), `JetBrains Mono` headings & slide numbers + `Inter` body, crisp cyan/mint hairline framing and technical swatches.

#### Standard 9 Slide Layouts per Theme
Consistent canonical layout names across all 8 themes so `Change Layout` and `Change Theme` map cleanly:
1. `Title` — Hero title + subtitle (body placeholder).
2. `Title & Subtitle` — Upper title + lower subtitle/lead body.
3. `Title & Bullets` — Top title + bulleted body placeholder (`ListStyle.bullet`).
4. `Title Only` — Top title + open canvas.
5. `Photo` — Large media placeholder (`PlaceholderType.object`) + caption/title.
6. `Photo & Bullets` — Two-column split: media placeholder on one side, title + bulleted body on the other.
7. `Quote` — Centered expressive quote body placeholder + attribution title/caption + decorative accent bar/quote rule (`SourceKind.layout`).
8. `Section` — Full-bleed accent/contrasting section divider background + bold title placeholder.
9. `Blank` — Clean layout background + hidden slide-number placeholder only.

Every theme defines:
- 6 `palette` colors (light/dark contrast verified).
- **10 canonical `paragraphStyles` *(Design call for mixed light/dark layouts)*:** `Title`, `Subtitle`, `Section Title`, `Heading`, `Body`, `Body Small`, `Bullet`, `Quote`, `Caption`, and `Slide Number`.
  - `Title` and `Subtitle` style the `Title` hero layout (so on `Cobalt`, where `Title` is a royal-blue hero slide, `Title`/`Subtitle` use crisp white ink).
  - `Section Title` styles the `Section` divider layout (so on `Cobalt` and `Botanical`, where `Section` has a dark accent background, `Section Title` uses crisp white ink).
  - `Heading`, `Body`, `Bullet`, `Quote`, `Caption` style content layouts (`Title & Subtitle`, `Title & Bullets`, `Title Only`, `Photo`, `Photo & Bullets`, `Quote`), matching the content background's ink color.
  - Because every theme defines the exact same 10 canonical style names, every empty placeholder has guaranteed readable contrast on its layout and `Change Theme` remaps every style cleanly.
- 6 `objectStyles` for each of `text`, `shape`, `line`, `image` (24 swatches per theme), using stable ids (`text_1`..`text_6`, `shape_1`..`shape_6`, `line_1`..`line_6`, `image_1`..`image_6`).

### 5.4 Theme Chooser & Change Theme

- **Theme Chooser dialog/view (`lib/shell/theme_chooser.dart`):**
  - Opened from:
    1. `StartView` **New…** button (replaces direct blank-slide creation; `StartView` keeps **New…**, **Open…**, and **Recents**).
    2. `File > New` (`⌘N` / `Ctrl+N`) — retires current document (with Save/Don't Save/Cancel prompt if dirty, existing contract) then opens the Theme Chooser, or opens Theme Chooser and only retires the current document when the user clicks **Create** (preferred: cancelling the Theme Chooser leaves the current open document untouched!).
    3. `Document` inspector **Change Theme…** button (opens in "Change Theme" mode with **Choose** CTA and aspect ratio locked to or defaulting to current deck's aspect ratio).
  - UI structure (flat Keynote style, works on both `MacosShell` and `PlainShell` with zero native-only calls):
    - Header with title ("Choose a Theme"), aspect ratio segmented control (**Wide (16:9)** / **Standard (4:3)** — hidden or disabled in Change Theme mode unless user wants to keep current size), and **Cancel** / **Create** (or **Choose**) buttons.
    - Responsive grid of 8 live-rendered preview cards using `SlideView` rendering each theme's `Title` layout preview (populated with sample title/subtitle preview text) and theme name label underneath.
    - Keyboard support: arrow keys move selection, `Enter` confirms, `Esc` cancels; double-click on a card confirms immediately.
  - Note for existing Plan 2/3 tests: keep `AppState.newDocument({ThemeId? theme, Size2? slideSize})` callable programmatically (defaulting to Basic White 16:9 with full theme/layouts/stylesheet when called directly without UI, or opening the Theme Chooser via `AppState.openThemeChooser()` from UI buttons/menus) — let's make sure we update `start_view_test.dart` and `app_flow_test.dart` cleanly where the UI flow changes from instant-new to Theme Chooser!
- **`Change Theme` command (`DocumentSession.changeTheme(ThemeDefinition theme)`):**
  - Single undoable transaction (`'Change Theme'`), built for the presentation's current `slideSize` (4:3 if `width / height < 1.5`, else 16:9, preserving exact `slideSize`).
  - Replaces `theme_name`, `stylesheet`, and `layouts` nodes with the new theme's layouts.
  - For each slide:
    - Keeps `slide.layout` if the new theme has a layout with the same name; otherwise falls back to `'Blank'`.
    - Keeps custom `slide.background` overrides intact; slides with `slide.background == null` automatically inherit the new layout's background.
    - Updates each `SourceKind.placeholder` object on the slide to the new layout's matching placeholder geometry (and updates empty placeholders' paragraph style/defaults; for non-empty text placeholders, updates runs/paragraphs that matched the old theme's style while preserving user overrides).
    - For `SourceKind.user` objects tagged with a `presetIdentifier` (`shape_1`, `text_2`, etc.) or paragraphs tagged with a `styleName` present in the new theme's stylesheet, diff-updates their properties from the old theme's preset to the new theme's preset (preserving any user overrides and skipping locked objects).
- **`Change Slide Size` on themed decks (`DocumentInspector`, *Design call*):**
  - When switching `Slide Size` (`Wide 16:9` ↔ `Standard 4:3`) in `DocumentInspector`:
    - If `presentation.themeName` matches a theme in the built-in catalog, rebuild `presentation.layouts` for the new `Size2`, reposition matching `SourceKind.placeholder` objects to the rebuilt layouts' placeholder geometry, and uniformly scale & center `SourceKind.user` objects (`scale = min(newW/oldW, newH/oldH)` centered on the new canvas so shapes, images, and text keep their aspect ratios without clipping off-slide) — all in the single `'Change Slide Size'` undo step.
    - If the deck has no matching built-in theme (bare or custom imported file), keep existing Plan 2 behavior (update `Prop.slideSize` only).

### 5.5 Layout Rendering, Switching & Placeholders

#### `SlideView` Layout Composition (`lib/shell/canvas/slide_view.dart`)
Extend `SlideView` with optional parameters (all backward-compatible with Plan 2/3 callers):
- `SlideLayout? layout` — resolved by `CanvasViewport` and `SlideNavigator` from `presentation.layouts` matching `slide.layout`.
- `Stylesheet? stylesheet` — passed from `presentation.stylesheet` so empty text placeholders resolve their paragraph style's font/size/color for prompts.
- `int? slideNumber` — 1-based slide index in `presentation.slides` (matching `SlideThumbnail.number`).
- `bool showPlaceholderHints = true` — `true` in editor canvas and navigator thumbnails; `false` for future slideshow/export.
- `ObjectId? dropHighlightId` — optional media placeholder id to draw an active drop-target highlight ring on while dragging an image over it.

Rendering stack (back to front):
1. **Background:** `slide.background ?? layout?.background` (solid white if both null).
2. **Layout decorative objects:** `layout.contents` where `sourceKind == SourceKind.layout && isVisible` (rendered via `ObjectsLayer`, non-interactive).
3. **Slide objects:** `slide.contents` where `isVisible`, with three placeholder-specific rendering rules:
   - **`PlaceholderType.slideNumber`:** Renders `'${slideNumber ?? 1}'` using the textbox's paragraph/character style (resolved through `stylesheet` if runs are empty).
   - **Empty text placeholder** (`sourceKind == placeholder`, `placeholderType` in `{title, body}`, `text.plainText.isEmpty`, and `id != hiddenText`): when `showPlaceholderHints` is true, renders a subtle dashed border + translucent prompt (`"Double-click to edit"` or role label from placeholder metadata, e.g., `"Title"`, `"Subtitle"`, `"Body"`, `"Quote"`) styled in its paragraph style (`ParagraphStyleDef`). When `showPlaceholderHints` is false, renders nothing.
   - **Empty media placeholder** (`sourceKind == placeholder`, `placeholderType == object`, `ImageObject` with empty `IndirectResource('')`): renders a themed placeholder frame with subtle dashed/inset styling, centered photo icon, and a small clickable bottom-right photo-picker badge (on the canvas interaction layer).

#### Placeholder Editing & Lifecycle
- **Clearing all text in a placeholder:** Unlike user-inserted free textboxes (which delete on ending commit when empty), a `SourceKind.placeholder` textbox is **never deleted** when emptied — it remains on the slide with its empty styled paragraph (`ParagraphProperties(styleName: ...)`) so the prompt reappears and the user can type again or hide it via Slide Inspector.
- **Opening text edit on an empty placeholder:** `TextEditSession` seeds its initial `RichTextController` pending typing style from `stylesheet.paragraphStyle(paragraph.properties.styleName)?.character` so the first character typed immediately inherits the placeholder's theme font, size, weight, and color! While selected but not yet edited (`runs.isEmpty`), `TextPanel` reads its displayed font/size/weight/color from `stylesheet.paragraphStyle(styleName)?.character` (instead of defaulting to Inter 36pt black); choosing a different Paragraph Style or alignment updates the empty placeholder immediately, while inline character formatting applies once the user enters text edit mode or types text *(Design call: avoids adding a special empty-run override field to `RichBuffer`/`Textbox`)*.
- **Slide number placeholder:** Cannot enter text edit mode on double-click (it is auto-numbered). Because it carries a sentinel `'#'` run that `SlideView` replaces with the live slide number, selecting an unlocked slide number lets `TextPanel` read and edit its font, size, bold/italic/underline, color, and alignment per slide, and `StylePanel` edit its box fill/border. Can also be shown/hidden via Slide Inspector's "Slide Number" checkbox.
- **Deleting a placeholder on the canvas:** Pressing `Delete`/`Backspace` on a selected `SourceKind.placeholder` object removes it (or hides it — Keynote removes/hides it so re-checking Title/Body/Slide Number in the Slide Inspector restores it from the layout!). Specifically: toggling a placeholder OFF in Slide Inspector sets `isVisible = false` (preserving any text/image if toggled back on); deleting a placeholder deletes it as usual, and toggling its checkbox ON in Slide Inspector re-instantiates it from the layout if missing!

#### Shrink-to-Fit Text (`P0.12`)
- Controlled by `Textbox.shrinkToFit` (`bool`, default `false`; `true` on layout `title`/`body` placeholders, `false` on user-inserted free textboxes).
- Mutually exclusive with `autoGrow` in the UI (`TextPanel` shows **Auto-grow** and **Shrink text to fit** — enabling Shrink to Fit sets `autoGrow = false, shrinkToFit = true`; enabling Auto-grow sets `autoGrow = true, shrinkToFit = false`).
- **Pure-Dart layout computation (`lib/canvas/text_style.dart`):**
  - `double computeShrinkScale(core.Text text, Size innerBox, {double minScale = 0.25, TextStyle? base})`:
    - If text measured at scale `1.0` fits within `innerBox.height`, returns `1.0`.
    - Otherwise binary-searches `s ∈ [minScale, 1.0]` (8–10 iterations, precision `< 0.5%`) scaling every run's `fontSize` (and paragraph base size / strut) uniformly by `s`, returning the largest scale whose laid-out height `<= innerBox.height` (clamped at `minScale`).
  - Applied in both `TextboxView` (`TextBlock`) and `TextEditorOverlay` while editing so text shrinks smoothly live as the user types, and expands back toward `1.0` when text is deleted — **without mutating stored `CharacterProperties.fontSize`**.
  - Respects `kTextInset` on all 4 sides and clips cleanly if text still overflows at `minScale = 0.25`.

#### Dragging Media onto Media Placeholders (`P0.15`)
- Extend `FileDropSource.wrap` / `ImageDropTarget` with an optional `onHoverPosition(Offset? localPosition)` callback (using `desktop_drop`'s `onDragUpdated` + `onDragExited`, plus matching support in `FileDropController` for deterministic widget tests!).
- In `_DroppableCanvas` (`lib/shell/canvas/canvas_viewport.dart`):
  - Convert hover/drop local coordinates to slide coordinates using the existing `kCanvasOutset` + `scale` transform.
  - Hit-test topmost visible, unlocked `SlideObject` with `placeholderType == PlaceholderType.object` and `object is ImageObject`.
  - While hovering over a media placeholder, highlight that placeholder (`dropHighlightId`) instead of the whole-canvas drop outline.
  - On drop over a media placeholder:
    - Run the existing `ImageImport` validation (`inspectImage`, size/extension checks, error alert on bad files).
    - Replace the placeholder's `resource` with the first valid image and compute a center-fill `CropRect` (`aspectFillCrop(imageSize, boxSize)`) so the photo fills the placeholder box cleanly without stretching — in **one** undoable step (`'Replace Image'`).
    - If multiple valid images were dropped at once onto a placeholder, the first fills the placeholder and the rest insert normally onto the slide (offset by 24 pt each) in the same undo step.
  - Clicking a media placeholder's bottom-right replace badge (or double-clicking an empty media placeholder) opens the image picker and calls the same `replaceMediaPlaceholder` command.

#### Slide Commands & Slide Inspector (`P0.8`, `P0.9`)
- **`SlideCommands.newSlide()`:**
  - Picks the layout for the new slide: if the focused slide uses `'Title'` and the presentation has a `'Title & Bullets'` layout, picks `'Title & Bullets'` (Keynote default); otherwise uses the focused slide's layout (or `'Blank'` / first layout if none).
  - Instantiates all `SourceKind.placeholder` objects from that layout onto the new slide (with fresh IDs) in the single `'New Slide'` transaction.
- **`SlideCommands.changeLayout(String layoutName)`:**
  - Applies to all selected slides in one undoable transaction (`'Change Layout'`).
  - For each slide:
    - Sets `Prop.layout` to `layoutName`.
    - Matches existing `SourceKind.placeholder` objects by `placeholderType` (in z-order when a layout has multiple of the same type, e.g., Title & Subtitle's `title` + `body`) to the target layout's placeholder templates:
      - Matched placeholder: updates geometry to the target template's geometry, keeps its user text/image, updates `styleName`/defaults if empty.
      - Unmatched old placeholder with user content (non-empty text or non-empty image resource): converts `sourceKind` to `SourceKind.user` and clears `placeholderType` so user content is never lost.
      - Unmatched old placeholder that is empty (or `slideNumber` absent from target): deletes it.
      - Unmatched target layout placeholder: instantiates it with a fresh ID.
    - Leaves all `SourceKind.user` objects untouched.
- **`SlideCommands.setPlaceholderVisible(PlaceholderType type, bool visible)`:**
  - Applies to all selected slides in one undoable transaction (`'Show Title'` / `'Hide Title'`, `'Show Body'`, `'Show Slide Number'`).
  - If `visible == false`: sets `isVisible = false` on matching placeholders of that type on the slide.
  - If `visible == true`: sets `isVisible = true` on any hidden matching placeholder; if the slide has no placeholder of that type, instantiates it from the slide's layout (or from the theme's `'Title & Bullets'` / `'Blank'` fallback template if the current layout doesn't define one, e.g., enabling Slide Number on a Blank slide!).
- **`SlideCommands.setSlideBackground(Fill? fill)`:**
  - Sets `Prop.background` on all selected slides in one undoable transaction (`'Change Background'`). Passing `null` resets to the slide layout's background.
- **`SlideInspector` (`Format > Slide`):**
  1. **Slide Layout:** Shows current layout name (or `"Multiple"` when mixed) + **Change Layout…** button opening a visual popover grid of all layouts in `presentation.layouts`, each rendered as a live miniature `SlideView` thumbnail with its name.
  2. **Appearance:** Checkboxes for **Title**, **Body**, and **Slide Number** (tri-state mixed support for multi-slide selection).
  3. **Background:** Fill selector (`Default (Layout)` / `Color Fill` / `Gradient Fill`) using `ColorField` with the theme palette.
  4. **Skip Slide:** Existing checkbox.

### 5.6 Theme Colors, Paragraph Styles, Object Style Swatches & "Update Style"

#### Theme Color Palette (`ColorField`)
- Add optional `List<core.Color> palette = const []` to `ColorField` in `lib/shell/inspector/fields.dart`.
- When non-empty, display a labelled **Theme Colors** row of swatches at the top of the `ColorField` popover, above the existing standard palette and hex input.
- Pass `session.presentation.stylesheet.palette` from `StylePanel`, `TextPanel`, and `SlideInspector`.

#### Object Style Swatches & Update Style (`StylePanel`, `P0.11`)
- Determine the selection's homogeneous `ObjectStyleKind?`:
  - All `Textbox` → `ObjectStyleKind.text`
  - All `ShapeObject` with `path.preset == 'line'` → `ObjectStyleKind.line`
  - All `ShapeObject` with `path.preset != 'line'` → `ObjectStyleKind.shape`
  - All `ImageObject` → `ObjectStyleKind.image`
  - Mixed kinds or `Group`/`UnknownObject` → hide swatch strip.
- At the top of `StylePanel`, render a **2×3 grid of 6 live-painted swatch tiles** from `presentation.stylesheet.objectStylesFor(kind)` (hidden when `stylesheet` has no styles for that kind, preserving backward compatibility with bare documents):
  - `text` swatch tile: miniature `"Aa"` box showing the swatch's fill, stroke, and text color/font.
  - `shape` swatch tile: miniature rounded rect showing fill, stroke, shadow, and text color.
  - `line` swatch tile: miniature diagonal line with the swatch's stroke color, width, and dash pattern.
  - `image` swatch tile: miniature framed preview showing stroke, shadow, and mask.
  - Active swatch ring highlights the selection's common `presetIdentifier`.
- **Applying a swatch (`ObjectCommands.applyObjectStyle(ObjectStyleKind kind, String presetId)`):**
  - One undoable step (`'Apply Style'`).
  - For every editable selected object of that kind: writes the swatch's box properties (`fill`, `stroke`, `shadow`, `opacity`, and `mask` for `image`) and sets `Prop.presetIdentifier = presetId`. When `ObjectStyleDef.textColor` is non-null (for `text`/`shape` swatches with a contrasting fill), also sets the text color on the object's runs without altering `fontName`, `fontSize`, or `ParagraphProperties.styleName` *(Design call: keeps Object Style swatches orthogonal to Paragraph Styles, matching Keynote)*.
- **Dirty indicator & "Update Style" (`ObjectCommands.updateObjectStyle(ObjectStyleKind kind, String presetId)`):**
  - When a single editable object (or homogeneous selection sharing one `presetIdentifier`) has box style properties (`fill`, `stroke`, `shadow`, `opacity`, `mask`, and `textColor` if defined) that differ from its stylesheet `ObjectStyleDef`, display an `*` indicator and an **Update** button right beside the swatch grid header. (Changing typography like font size or bold does **not** dirty the object swatch.)
  - Clicking **Update** runs one undoable step (`'Update Style'`):
    1. Computes the new `ObjectStyleDef` from the primary selected object's current box style properties (preserving `textColor` if the swatch defines one and the object has a uniform run color).
    2. Diffs old `ObjectStyleDef` vs new `ObjectStyleDef` per property (`fill`, `stroke`, `shadow`, `opacity`, `mask`, `textColor`).
    3. Updates `Prop.stylesheet` on `kPresentationId`.
    4. Walks every slide in `presentation.slides` (and children of groups): for every unlocked object with the same `presetIdentifier`, updates each property that changed in the diff **if that object's current value still matched the old preset** (preserving unrelated local overrides on other objects; if an object had overridden property X, property X stays overridden while changed property Y updates!).
    5. Also updates the primary selected object's `presetIdentifier` cleanly so the dirty `*` disappears immediately.

#### Paragraph Styles & Update Style (`TextPanel`, `P0.10`)
- At the top of `TextPanel`, render a **Paragraph Style** selector showing the current paragraph's `styleName` (or `"None"` / `"Multiple"` when mixed, plus `*` suffix when the paragraph/run's formatting deviates from the named `ParagraphStyleDef` in `stylesheet`), with an **Update** button visible whenever a single named style is active and modified (`*`).
- Dropdown lists all `presentation.stylesheet.paragraphStyles`, each item previewed in its own font family, weight, and scaled size.
- **Applying a paragraph style (`applyParagraphStyle(String styleName)`):**
  - Works in both modes:
    - **Live text editor open (`app.textEdit != null`):** Applies `ParagraphStyleDef.paragraph` (with `styleName`) to every paragraph intersecting the editor selection, and `ParagraphStyleDef.character` to all runs of those paragraphs (updating pending typing style too).
    - **Whole-object mode:** One undoable step (`'Apply Paragraph Style'`) applying the style's `paragraph` (with `styleName`) and `character` properties across every paragraph of every editable selected `Textbox`/`ShapeObject` (refitting `autoGrow` textboxes & enclosing groups).
- **Updating a paragraph style (`ObjectCommands.updateParagraphStyle(String styleName)`):**
  - Flushes any open text editor first so the current selection's formatting is in the store.
  - One undoable step (`'Update Paragraph Style'`):
    1. Reads the active paragraph's current `ParagraphProperties` and primary `CharacterProperties` as the new `ParagraphStyleDef`.
    2. Diffs old vs new `ParagraphStyleDef` per property (`fontName`, `fontSize`, `bold`, `italic`, `underline`, `color`, `alignment`, `listStyle`, `listLevel`, `lineSpacing`).
    3. Updates `Prop.stylesheet` on `kPresentationId`.
    4. Walks every unlocked `Textbox` and `ShapeObject` across all slides: for every paragraph with `properties.styleName == styleName`, propagates changed paragraph/character properties where the paragraph/run still matched the old definition (preserving local inline overrides like a single bolded word inside a Body paragraph!), and refits `autoGrow` textboxes & enclosing groups.

#### Theme-Aware Insertion Defaults
- Toolbar/menu **Insert Text Box**, **Insert Shape**, **Insert Line**, and **Insert Image** check `presentation.stylesheet`:
  - Text box uses the `Body` paragraph style (`styleName: 'Body'`, plus `Body` character properties) and `text_1` box swatch (`presetIdentifier: 'text_1'`, transparent fill/no stroke by default).
  - Shape uses `shape_1` swatch (fill/stroke/shadow/`textColor`) and stamps `presetIdentifier: 'shape_1'`.
  - Line uses `line_1` swatch (stroke) and stamps `presetIdentifier: 'line_1'`.
  - Image uses `image_1` swatch (stroke/shadow/mask) and stamps `presetIdentifier: 'image_1'`.
  - When `stylesheet` is empty (e.g., bare `Presentation()` in existing tests), falls back to the exact Plan 3 defaults so all 774 existing tests remain unaffected.

### 5.7 Template & UI Accessibility (Owner Requirement)

Every built-in theme, layout, placeholder, swatch, and picker must be accessible out of the box:

- **Decorative vs. non-decorative separation:**
  - Decorative layout chrome (`SourceKind.layout`, such as accent bars, hairlines, and quote rules) is painted inside `ExcludeSemantics` in `SlideView` so screen readers skip decorative shapes.
  - Every non-decorative media placeholder (`PlaceholderType.object`) in every layout carries a non-empty semantic `ImageObject.description` (alt text describing its role, e.g., `"Slide photo placeholder"` / `"Full-bleed photo placeholder"`). When replaced with a user photo via drag-drop or picker, if the description is still the placeholder default, it updates to a clean semantic description derived from the file name (or keeps any user-authored description) and stays editable in `ImagePanel`.
  - Every non-decorative `ImageView` exposes `Semantics(image: true, label: object.description)` when `description` is non-empty (falling back to `"Image"` for user images or `"Image placeholder"` for empty media placeholders). Users can edit image alt text in `ImagePanel` (`Description` field).
  - Every non-decorative `ShapeObject` automatically exposes a semantic description of its shape kind derived from `ShapePath` and dimensions (e.g., `"Square"` vs `"Rectangle"`, `"Circle"` vs `"Ellipse"`, `"Rounded square"` / `"Rounded rectangle"`, `"Triangle"`, `"Right triangle"`, `"Arrow"`, `"Double arrow"`, `"Star"`, `"Polygon"`, `"Callout"`, `"Line"` / `"Arrow line"`), overridden by `ShapeObject.description` when the user sets custom alt text in `StylePanel`'s `Description` field.
  - Non-decorative text placeholders expose role-aware `Semantics` (`header: true` on `PlaceholderType.title`, role labels such as `"Title placeholder"`, `"Subtitle placeholder"`, `"Body placeholder"`, `"Quote placeholder"`, and `"Slide number <N>"` on `PlaceholderType.slideNumber`).
  - Layout templates declare their `contents` in natural reading order (`Title` → `Subtitle`/`Body` → `Media` → `Slide Number`) so both screen readers and keyboard traversal follow visual hierarchy.
- **WCAG AA contrast:** Every built-in theme's foreground ink colors (across all 10 paragraph styles and any `ObjectStyleDef` with `fill` + `textColor`) meet WCAG AA contrast against their layout/swatch backgrounds (`>= 4.5:1` for normal text, `>= 3.0:1` for large headings `>= 24 pt` bold or `>= 36 pt`), enforced by an automated unit test across all 8 themes × 9 layouts.
- **Accessible pickers & swatches:** Every `ObjectStyleDef` in every theme carries a descriptive human-readable `name` (never empty, e.g., `"Cobalt filled shape"`, `"Subtle hairline box"`, `"Dashed accent line"`, `"Soft shadow photo frame"`). Theme Chooser cards, Change Layout thumbnails, Object Style swatch tiles, and Theme Color swatches all provide explicit `Semantics(button: true, selected: ..., label: ...)` and keyboard activation.

## 6. What's Left to the Builder

- Exact hex values for each of the 8 themes' palettes, gradients, and 24 object style swatches, provided every theme is original, cohesive, and meets readable contrast ratios between background and ink.
- Exact slide-coordinate geometry and proportions for the 9 layouts in `1920×1080` and `1024×768` (ensuring zero overlap, clean margins, and comfortable visual hierarchy).
- Exact binary-search tolerance and caching strategy for `computeShrinkScale`.
- Exact helper file organization under `lib/themes/`, `lib/document/`, and `lib/shell/`, plus widget keys and unit/widget/integration test structure.
- Sourcing exact SIL OFL `.ttf` binaries for `Source Serif 4`, `Plus Jakarta Sans`, `Playfair Display`, and `JetBrains Mono` (plus `Inter` italics if adding them) and verifying their `OFL.txt` licenses.
