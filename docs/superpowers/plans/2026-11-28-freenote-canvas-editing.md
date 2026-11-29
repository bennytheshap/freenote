# Freenote Canvas Editing & Cross-Platform Shell Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make slides editable. Users can add and edit text boxes, shapes,
lines and images on the canvas, select, move, resize, rotate, group, align and
arrange them, edit their formatting in the inspector, and copy between slides
and decks. The same plan makes the window shell run without native macOS
plugins, so Windows and Linux builds are possible, and adds CI that builds both.

**Architecture:** Objects render as widgets inside `SlideView` (a pure paint
layer shared with thumbnails). A separate interaction layer in `CanvasViewport`
owns pointer gestures through a pure, testable `CanvasController` state
machine. Gestures preview through a geometry-override map and commit **one**
transaction at gesture end. Pure Dart modules hold the math (rotated geometry,
snapping, shape paths, rich-text runs), so most logic is unit-tested without
widgets. Every mutation is a `DocumentSession` extension method that is one
undo step. Group children are stored in slide coordinates (see Task 2). The
shell is split into a macOS shell (today's `macos_ui` window) and a plain shell
for other platforms, chosen at one seam.

**Tech Stack:** Flutter 3.50.1 / Dart ^3.14, `macos_ui` (macOS shell and
controls only), `desktop_drop` (MIT, to be verified), existing deps. Pure-Dart
core `freenote_core` for model changes.

**Spec:** `docs/superpowers/specs/2026-11-28-freenote-requirements-design.md`
(§3 constraints, §6 design qualities 3, 4, 6, 9; P0.12–P0.19, P0.20 remainder
is deferred; P1.27 groundwork). Builds on:
`docs/superpowers/plans/2026-11-28-freenote-core-document-model.md` and
`docs/superpowers/plans/2026-11-28-freenote-app-shell.md` (branch
`feat/app-shell`, whose code this plan's branch `feat/canvas-editing` extends).

**This is plan 3 of the P0 series.** Not in this plan, and where each goes:

- Themes, layouts, placeholders, style swatches, "update style", shrink-to-fit
  in placeholders, dragging media onto placeholders: plan 4.
- Animate inspector, builds and transitions: plan 5. Presenting: plan 6. PDF: plan 7.
- **Deferred, needs owner sign-off:** indenting slides into collapsible groups
  (P0.20 remainder, needs a slide property); pasting an *image from the system
  clipboard* (P0.15 "paste": every viable Flutter package needs a Rust
  toolchain; copy/paste of Freenote objects, picker and drag-and-drop files are
  in); drag-to-draw insertion (objects insert centred at a default size);
  persistent per-object "constrain proportions" (it is a UI-only toggle here);
  embedded fonts and a font menu beyond bundled families.
- Windows and Linux are made *buildable and CI-checked*, not hand-tested: this
  environment is macOS-only. Task 19–20 say precisely what is and is not verified.

## Global Constraints

- Flutter stable 3.50.x, Dart `^3.14.0`. `packages/freenote_core` must not import `package:flutter` or `dart:ui`.
- Apache-2.0. Every new dependency must be permissive (MIT/BSD/Apache); no GPL; **no dependency that needs a Rust, Swift-package or other extra toolchain to build**. Check each licence and platform list on pub.dev before adding.
- **Look: classic flat Keynote** (opaque), not macOS 26 "Liquid Glass".
- **Prefer existing widgets** (`macos_ui` controls, `widgets`, Cupertino). Custom widgets only for the canvas, handles, guides and number/colour fields where nothing fits. No `package:flutter/material.dart` / `material_ui` / `package:flutter/src/material` import anywhere in `lib/` (`test/app/no_material_test.dart` enforces it).
- **No SF Symbols, no SF Pro.** Text uses bundled Inter. Icons only through `FreenoteIcons` (the only file importing `lucide_icons_flutter`).
- Units follow `.keyx`: points; origin top-left; Y down; rotation in degrees counter-clockwise about the centre; colour channels and opacity 0–1 sRGB. JSON keys `snake_case`.
- **New model fields are optional and omitted when default**, so files written before this plan are byte-identical after a load/save and files with the new fields still open in older readers (unknown keys are preserved by them). Format stays `1.x`; bump the minor to `1.1` only if Task 2 decides it must (state the reason).
- No value written to the store may be non-finite (`SetProp` throws on NaN/Infinity). Every geometry or numeric input is validated at the command layer and rejected or clamped there.
- Every edit is one `DocumentSession.edit` (one undo step with a Keynote-style label, e.g. `Move`, `Resize`, `Group`). A pointer gesture or text-editing session commits **once**, at its end.
- Typed text and in-progress editors are flushed (synchronously) before undo, save, close, quit and session swap (the Task-10 notes contract, generalised in Task 9 and 13).
- Every feature is tested: a unit or widget test per task, plus the macOS `integration_test` in Task 21. Before every commit: `flutter analyze` clean at the root, `dart format`, `flutter test` green (and `dart test` in `packages/freenote_core` when it changed).
- macOS sandbox: images are read only through user-selected files or dropped files; no new entitlements.

## Review Focus

1. **Interrupted gesture.** Esc, a modal opening, the session being replaced, or pointer-cancel mid-drag/resize/rotate/marquee leaves the document exactly as before: no transaction, no undo step, no dirty flag, preview cleared. *(Task 10 tests `esc cancels a drag`, `modal opening cancels a gesture`, `session swap disposes controller without edits`; Task 11 `cancelled resize restores geometry`.)*
2. **Degenerate or non-finite geometry** from empty/garbled numeric fields, resizing through zero, huge values, a zero-size group, extreme rotation. The store never receives NaN/Infinity/≤0 sizes; the UI reverts the field. *(Task 3 `resize never yields size below minimum`, `non-finite input rejected`; Task 8 `setGeometry rejects NaN`; Task 15 `garbled field reverts`.)*
3. **Bad image files**: undecodable, empty, SVG, truncated, very large, cancelled picker, same file inserted twice, non-ASCII file names. A clear alert, no half-inserted object, no orphan media. *(Task 5 tests `undecodable image is rejected`, `same bytes reuse one media entry`, `unicode file name`; Task 14 `cancelled picker inserts nothing`.)*
4. **Text editing edge cases**: emoji and surrogate pairs, RTL, CJK/IME composition, newline at paragraph boundaries, typing while an undo/remote change arrives, blur/quit mid-edit, pasting very large text, empty text box left behind. *(Task 6 `surrogate pairs never split`, `newline splits paragraph and copies properties`; Task 13 `blur commits once`, `quit flushes open editor`, `empty new textbox is removed`.)*
5. **Group/lock/z-order/undo round trips**: group and ungroup restore z-order and absolute geometry exactly; nested groups; locked objects and locked groups never move or delete; hidden objects are not hit-testable; `UnknownObject` is inert (never transformed or edited); undo/redo of delete or group leaves no dangling selection ids. *(Task 8 tests `ungroup restores order and geometry`, `locked group ignores move`, `unknown object untouched`, `undo prunes selection`.)*

---

## File Structure

```
packages/freenote_core/
  lib/src/model/values.dart        (modify: ListStyle, ParagraphProperties.listStyle/lineSpacing, Geometry flip, CropRect)
  lib/src/model/model.dart         (modify: Textbox.autoGrow, ImageObject.crop)
  lib/src/model/schema.dart        (modify: Prop.autoGrow, flip, crop)
  lib/src/model/projection.dart, seed.dart   (modify: map new props; add public seedObject)
  lib/src/model/queries.dart       (create: locateObject, descendants)
  schema/freenote-1.0.schema.json, FORMAT.md (modify)
lib/canvas/
  geometry_math.dart               pure rotated-geometry math
  shape_geometry.dart              preset → Path, line ends, dashes
  snap_engine.dart                 pure snapping + guides
  canvas_controller.dart           pure gesture state machine
  text_style.dart                  Inter defaults, span building, measuring, list markers
  media_images.dart                MediaLookup, image decode cache
  object_views/                    objects_layer.dart, textbox_view.dart, shape_view.dart, image_view.dart
  interaction/                     canvas_interaction.dart, selection_overlay.dart, guides_overlay.dart
  text_edit/                       rich_buffer.dart, rich_text_controller.dart, text_editor_overlay.dart
lib/document/object_commands.dart  extension ObjectCommands on DocumentSession
lib/document/object_clipboard.dart in-memory clipboard with media
lib/document/image_import.dart     decode check, size limit, ImageImportException
lib/shell/inspector/               fields.dart, arrange_panel.dart, style_panel.dart, text_panel.dart, image_panel.dart
lib/shell/window_shell.dart        seam; macos_shell.dart, plain_shell.dart
.github/workflows/ci.yml
test/...                           mirrors lib/; test/support/presentations.dart
```

---

### Task 1: Core — rich-text model fields (list style, line spacing, auto-grow)

**Files:**
- Modify: `packages/freenote_core/lib/src/model/values.dart`, `model.dart`, `schema.dart`, `projection.dart`, `seed.dart`, `packages/freenote_core/schema/freenote-1.0.schema.json`, `packages/freenote_core/FORMAT.md`
- Test: `packages/freenote_core/test/model/text_fields_test.dart`, extend `test/model/seed_test.dart`, `test/model/projection_test.dart`, `test/format/snapshot_json_test.dart`, `test/fixtures/full_presentation.dart`

**Interfaces:**
- Produces:
  - `enum ListStyle { none, bullet, number, letter }` with JSON names `none|bullet|number|letter`.
  - `ParagraphProperties({alignment, listLevel, ListStyle listStyle = ListStyle.none, double lineSpacing = 1.0, styleName, unknown})`. JSON `list_style` and `line_spacing` are written **only when non-default**. `lineSpacing` must be finite and `> 0`, else `FormatException` on parse (the owner keeps the raw value in `unknown`, as for other bad values).
  - `Textbox.autoGrow` (`bool`, default `true`), JSON `auto_grow` written only when `false`; store prop `Prop.autoGrow = 'auto_grow'` (written only when false).
  - `Prop.autoGrow` constant in `schema.dart`.

- [ ] **Step 1: Write failing tests**

```dart
test('defaults are omitted from JSON', () {
  final j = ParagraphProperties().toJson();
  expect(j.containsKey('list_style'), isFalse);
  expect(j.containsKey('line_spacing'), isFalse);
  expect(Textbox(geometry: g, text: Text(const [])).toJson()['textbox']!.containsKey('auto_grow'), isFalse);
});
test('list style and line spacing round-trip', () {
  final p = ParagraphProperties(listStyle: ListStyle.number, lineSpacing: 1.5, listLevel: 2);
  expect(ParagraphProperties.fromJson(p.toJson()), p);
});
test('bad line spacing is kept raw, not applied', () { /* line_spacing: 0, -1, "x" → default + preserved in unknown */ });
test('autoGrow false round-trips through seed and projection', () {});
test('files without the new keys are byte-identical after snapshot round trip', () { /* fixture from before this plan */ });
test('unknown future list_style value is preserved', () { /* "list_style":"roman" → kept in unknown, style none */ });
```

- [ ] **Step 2:** `cd packages/freenote_core && dart test test/model/text_fields_test.dart` → FAIL.
- [ ] **Step 3:** Implement the fields in `values.dart`/`model.dart` (equality, `toJson`, `fromJson`, `unknown` handling follow the existing classes); map `auto_grow` in seed/projection; extend `fullPresentation()` to use every new field; document the keys and their omit-when-default rule in `FORMAT.md`; the JSON Schema keeps `additionalProperties: true` and adds the three properties as optional with their types.
- [ ] **Step 4:** `dart test`, `dart analyze`, `dart format --set-exit-if-changed .` → PASS.
- [ ] **Step 5:** Commit: `feat(core): list style, line spacing and auto-grow fields`

---

### Task 2: Core — flip, crop, public object seeding, queries, group convention

**Files:**
- Create: `packages/freenote_core/lib/src/model/queries.dart`
- Modify: `values.dart`, `model.dart`, `schema.dart`, `projection.dart`, `seed.dart`, `freenote_core.dart` (export `queries.dart`), JSON Schema, `FORMAT.md`
- Test: `packages/freenote_core/test/model/geometry_fields_test.dart`, `test/model/queries_test.dart`, extend seed/projection/snapshot tests and the fixture

**Interfaces:**
- Produces:
  - `Geometry({position, size, rotation = 0, bool flipHorizontal = false, bool flipVertical = false, ...})`. Store: a new register `Prop.flip = 'flip'` holding `{"horizontal": bool, "vertical": bool}`, **omitted when both false**. JSON in snapshots: `flip_horizontal` / `flip_vertical` inside the geometry object, omitted when false.
  - `final class CropRect { const CropRect({this.left = 0, this.top = 0, this.width = 1, this.height = 1}); }` — fractions 0–1 of the source image; finite, `width, height > 0`, `left + width <= 1`, `top + height <= 1` (else `FormatException`). JSON `{"left","top","width","height"}`. `static const full = CropRect()`.
  - `ImageObject.crop` (`CropRect`, default `CropRect.full`), JSON `crop` and store `Prop.crop = 'crop'`, both omitted when full.
  - `ObjectId seedObject(TxBuilder tx, ObjectId parent, String list, SlideObject o, {int? index, bool freshIds = true})` in `seed.dart` (`seedSlide` and `seedPresentation` call it, so props cannot drift). Returns the node id. Group children are seeded recursively with the same id rule.
  - `queries.dart`:
    - `final class ObjectLocation { final Slide? slide; final SlideLayout? layout; final List<SlideObject> ancestors; final SlideObject object; final int index; }` (`ancestors` are enclosing groups, outermost first; `index` is the position in its immediate parent's list).
    - `ObjectLocation? locateObject(Presentation p, ObjectId id)`.
    - `Iterable<SlideObject> descendants(SlideObject o)` (depth-first, children in z-order, excluding `o`).
    - `Iterable<SlideObject> flattenObjects(List<SlideObject> contents)`.
- **Group convention (decided, documented in FORMAT.md):** the geometry of a group's children is in **slide coordinates**, not group-relative. A group's own `geometry` is the axis-aligned bounding box of its children's rotated bounds and its `rotation` is 0; editors maintain it. Readers must not apply a group's geometry to its children.

- [ ] **Step 1: Write failing tests**

```dart
test('flip and crop round-trip and are omitted when default', () {});
test('invalid crop is rejected: width 0, left+width>1, NaN', () { /* FormatException */ });
test('seedObject appends or inserts at index and renews ids for nested groups', () {});
test('seedSlide still produces identical results after refactor', () { /* existing identity tests */ });
test('locateObject finds nested object with ancestors and index', () {});
test('locateObject returns null for deleted or unknown id', () {});
test('descendants is depth-first in z-order', () {});
test('older file without flip/crop is byte-identical after round trip', () {});
```

- [ ] **Step 2:** `dart test test/model` → FAIL.
- [ ] **Step 3:** Implement. Keep `Geometry`'s separate `position`/`size`/`rotation` registers; `flip` is a fourth independent register so concurrent move and flip never clobber each other.
- [ ] **Step 4:** `dart test`, `dart analyze`, `dart format --set-exit-if-changed .`, then `flutter analyze` at the root → PASS.
- [ ] **Step 5:** Commit: `feat(core): flip, crop, seedObject, object queries; document group coordinates`

---

### Task 3: Geometry math (pure)

**Files:**
- Create: `lib/canvas/geometry_math.dart`
- Test: `test/canvas/geometry_math_test.dart`

**Interfaces:**
- Consumes: `core.Geometry`, `core.Vec2`, `core.Size2`.
- Produces (all top-level, `dart:ui` types `Offset`, `Rect`, `Size`):
  - `enum Handle { topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left }`
  - `const kMinObjectSize = 4.0;`
  - `Offset objectCenter(core.Geometry g)`
  - `List<Offset> objectCorners(core.Geometry g)` — order: top-left, top-right, bottom-right, bottom-left, after rotating CCW about the centre in a y-down space.
  - `Rect rotatedBounds(core.Geometry g)` — axis-aligned bounds of the corners.
  - `Rect unionBounds(Iterable<core.Geometry> gs)` — `Rect.zero` for an empty input.
  - `Offset toObjectSpace(core.Geometry g, Offset slidePoint)` — inverse rotation about the centre, origin at the object's top-left.
  - `bool hitObject(core.Geometry g, Offset slidePoint, {double tolerance = 0})`
  - `core.Geometry resizeByHandle(core.Geometry g, Handle h, Offset slideDelta, {bool keepAspect = false, bool fromCenter = false})` — works in object space so rotated objects resize along their own axes; the opposite edge/corner (or the centre) stays fixed in slide space; the result is never smaller than `kMinObjectSize` in either axis; dragging through the opposite edge clamps at the minimum (it does not flip).
  - `double rotationFromPointer(core.Geometry g, Offset slidePoint, {bool snap = false})` — degrees CCW, normalised to `(-180, 180]`, 0 = handle straight above centre; `snap` rounds to 15°.
  - `core.Geometry applyTransform(core.Geometry child, core.Geometry oldBox, core.Geometry newBox)` — maps a descendant when its enclosing box (a group or a multi-selection box) moves, scales and rotates from `oldBox` to `newBox`: position/size scale about the box, rotation adds `newBox.rotation - oldBox.rotation`, and the child's centre rotates about the box centre by that same angle.
  - `core.Geometry boundingGeometry(Iterable<core.Geometry> gs)` — rotation 0, position/size of `unionBounds`.
  - `bool isFiniteGeometry(core.Geometry g)` and `core.Geometry? sanitizeGeometry(core.Geometry g)` (null when any number is non-finite or a size is `<= 0`; otherwise clamps sizes to `>= kMinObjectSize`).

- [ ] **Step 1: Write failing tests** (exact values)

```dart
test('corners of a 100×50 box at (10,20) with rotation 90 about its centre', () {
  // centre (60,45): corners ≈ (85,-5)... assert each within 1e-9
});
test('rotatedBounds of 100×100 rotated 45° has width ≈ 141.421', () {});
test('hit test honours rotation', () { /* point inside axis box but outside rotated shape → false */ });
test('toObjectSpace is the inverse of rotation', () {});
test('resizeByHandle bottomRight on a rotated box keeps the top-left corner fixed in slide space', () {});
test('keepAspect keeps ratio on corner handles', () {});
test('fromCenter keeps the centre fixed', () {});
test('resize never yields size below minimum', () { /* drag far past the opposite edge → exactly kMinObjectSize */ });
test('rotationFromPointer: pointer straight above is 0, to the left is 90, snap rounds to 15°', () {});
test('applyTransform moves, scales and rotates a child with its box', () {});
test('group box 0 → 0 transform returns the child unchanged', () {});
test('non-finite input rejected', () { /* sanitizeGeometry(NaN) == null; size 0 == null; size 2 clamps to 4 */ });
test('boundingGeometry of rotated children encloses every corner', () {});
```

- [ ] **Step 2:** `flutter test test/canvas/geometry_math_test.dart` → FAIL.
- [ ] **Step 3:** Implement in plain Dart + `dart:ui` types, no widgets.
- [ ] **Step 4:** Run the test, `flutter analyze` → PASS.
- [ ] **Step 5:** Commit: `feat(canvas): rotated geometry math with resize, rotate and group transforms`

---

### Task 4: Shape geometry (pure)

**Files:**
- Create: `lib/canvas/shape_geometry.dart`
- Test: `test/canvas/shape_geometry_test.dart`

**Interfaces:**
- Produces:
  - `abstract final class ShapeParam { static const cornerRadius = 'corner_radius'; sides = 'sides'; points = 'points'; innerRatio = 'inner_ratio'; headRatio = 'head_ratio'; tailX = 'tail_x'; tailY = 'tail_y'; x1 = 'x1'; y1 = 'y1'; x2 = 'x2'; y2 = 'y2'; startEnd = 'start_end'; endEnd = 'end_end'; }`
  - `enum LineEnd { none, arrow, circle, square }`, stored as the numbers 0–3 in params; `LineEnd lineEndOf(core.ShapePath p, String key)` (unknown number → `none`).
  - `const Map<String, Map<String, double>> kShapeDefaults` — defaults per preset: `rounded_rectangle {corner_radius: 0.2}` (fraction of the shorter side), `polygon {sides: 5}`, `star {points: 5, inner_ratio: 0.45}`, `arrow {head_ratio: 0.4}`, `double_arrow {head_ratio: 0.3}`, `callout {corner_radius: 0.1, tail_x: 0.25, tail_y: 1.25}` (tail tip as fractions of the box, so it can lie outside it), `line {x1: 0, y1: 0, x2: 1, y2: 0, start_end: 0, end_end: 0}`; other presets `{}`.
  - `ui.Path shapePath(core.ShapePath p, Size size)` — the outline in object space, origin at the top-left. Missing params use `kShapeDefaults`; non-finite or out-of-range params are clamped (`sides` 3–12, `points` 3–12, ratios 0.05–0.95, `corner_radius` 0–0.5). An unknown preset draws as `rectangle`.
  - `ui.Path strokePathFor(core.ShapePath p, Size size, core.Stroke s)` — the outline with dashes applied for `StrokePattern.dash` (6·width on, 4·width off) and `dot` (1·width on, 2·width off, round caps handled by the painter); `solid` returns the outline unchanged.
  - `List<ui.Path> lineEndPaths(core.ShapePath p, Size size, double strokeWidth)` — the arrow/circle/square marks at both ends of a `line` preset (empty for other presets).
  - `bool isClosedShape(core.ShapePath p)` — false only for `line`.

- [ ] **Step 1: Write failing tests**

```dart
test('rectangle path bounds equal the size', () {});
test('ellipse contains its centre and not its corner', () {});
test('rounded_rectangle radius is a fraction of the shorter side and is clamped', () {});
test('star has 2×points vertices; polygon has sides vertices', () { /* via path metrics / contains checks */ });
test('arrow head occupies head_ratio of the length', () {});
test('callout tail may lie outside the box and bounds include it', () {});
test('line goes from (x1,y1) to (x2,y2) scaled to the box and is not closed', () {});
test('out-of-range and NaN params are clamped, unknown preset falls back to rectangle', () {});
test('dash pattern produces more than one contour; solid produces one', () {});
test('line end marks exist for arrow and circle and none for none', () {});
```

- [ ] **Step 2:** `flutter test test/canvas/shape_geometry_test.dart` → FAIL.
- [ ] **Step 3:** Implement with `dart:ui` `Path` and `PathMetrics` (dashes via `computeMetrics`/`extractPath`). Document the param names in `packages/freenote_core/FORMAT.md` under "Shape presets" in this commit (names only; core stays geometry-free).
- [ ] **Step 4:** Run the test, `flutter analyze` → PASS.
- [ ] **Step 5:** Commit: `feat(canvas): shape preset geometry, dashes and line ends`

---

### Task 5: Media import, image decoding, image picker

**Files:**
- Create: `lib/document/image_import.dart`, `lib/canvas/media_images.dart`
- Modify: `lib/document/document_session.dart`, `lib/document/file_dialogs.dart`, `lib/shell/alerts.dart`, `test/support/fakes.dart`
- Test: `test/document/media_test.dart`, `test/document/image_import_test.dart`, `test/canvas/media_images_test.dart`

**Interfaces:**
- Produces:
  - `DocumentSession.addMedia(String suggestedName, Uint8List bytes) -> String` — returns the media identifier. Identical bytes (compare length then a SHA-256 or full compare) reuse the existing entry; otherwise the name is sanitised (path separators and control characters replaced by `-`, leading dots removed, empty → `image`), made unique by inserting `-2`, `-3` before the extension, and must pass the same safety rules `FreenoteDocument` enforces. Bumps `revision` and notifies once (media is not an op, so the dirty flag needs the explicit bump). `media` becomes a read-only view of the session's own mutable map; `toDocument()` copies it.
  - `final class ImageInfo { final int width, height; }`; `Future<ImageInfo> inspectImage(Uint8List bytes, {int maxBytes = 50 << 20, int maxPixels = 100000000})` — throws `ImageImportException(String reason)` for empty input, over-size, undecodable data (including SVG), or zero/over-limit dimensions.
  - `FileDialogs.pickImage() -> Future<PickedImage?>` where `final class PickedImage { final String name; final Uint8List bytes; }` — `FileSelectorDialogs` uses `openFile` with a `XTypeGroup` for png/jpg/jpeg/gif/webp/bmp (UTIs `public.image`); null on cancel. `FakeFileDialogs` gets a queue `imageAnswers`.
  - `AlertPresenter.message(String title, String detail)` (real: `MacosAlertDialog`; `RecordingAlerts` records it).
  - `typedef MediaLookup = Uint8List? Function(String identifier);`
  - `class MediaImages` (in `media_images.dart`): `Future<ui.Image?> load(core.Resource r, MediaLookup media)`; caches by identifier plus byte length for indirect resources and by data hash for base64; `void evict(String identifier)`; decode failures return null (never throw into widgets).

- [ ] **Step 1: Write failing tests**

```dart
test('addMedia returns an id, marks dirty once, and appears in media and toDocument', () {});
test('same bytes reuse one media entry', () { /* two calls, one entry, same id, second call does not bump revision */ });
test('same name with different bytes gets a unique id', () { /* a.png, a-2.png */ });
test('unicode file name', () { /* 'фото 👋.png' round-trips encode/decode */ });
test('hostile names are sanitised', () { /* '../x.png', 'a/b.png', '', '.hidden' → safe ids; FreenoteDocument accepts them */ });
test('undecodable image is rejected', () { /* random bytes, empty, SVG text, truncated PNG → ImageImportException */ });
test('oversize image is rejected before decoding', () {});
test('1×1 PNG decodes with width and height 1', () {});
test('MediaImages caches and returns null for a missing identifier', () {});
```

- [ ] **Step 2:** `flutter test test/document/media_test.dart test/document/image_import_test.dart test/canvas/media_images_test.dart` → FAIL.
- [ ] **Step 3:** Implement; `inspectImage` uses `ui.instantiateImageCodec` and disposes the codec and frame; decode tests run under `tester.runAsync`. Hold a tiny valid PNG as a `const` list in `test/support/images.dart` for reuse.
- [ ] **Step 4:** Run the tests, `flutter analyze` → PASS.
- [ ] **Step 5:** Commit: `feat(app): media import, image checks and image picker`

---

### Task 6: Rich text buffer (pure)

**Files:**
- Create: `lib/canvas/text_edit/rich_buffer.dart`
- Test: `test/canvas/text_edit/rich_buffer_test.dart`

**Interfaces:**
- Consumes: `core.Text`, `Paragraph`, `TextRun`, `CharacterProperties`, `ParagraphProperties`.
- Produces `final class RichBuffer`:
  - `RichBuffer.fromText(core.Text t)`; `core.Text toText()` — adjacent runs with equal properties are merged; an empty buffer gives `Text([])`; round trip `RichBuffer.fromText(t).toText() == t` for any normalised `t` (runs already merged, no empty runs).
  - `String get plain` — paragraphs joined by `\n`; offsets everywhere are UTF-16 code-unit offsets into `plain`, so they match `TextEditingController` selections.
  - `void replaceRange(int start, int end, String text)` — inserted text takes the character properties of the character just before `start` (the one after it when `start == 0`); a `\n` in `text` splits the paragraph and the new paragraph copies the split paragraph's `ParagraphProperties`; deleting across a paragraph boundary merges paragraphs and keeps the first paragraph's properties. Offsets inside a surrogate pair are moved outward so pairs are never split.
  - `void applyCharacter(int start, int end, CharacterProperties patch)` — every non-null field in `patch` overrides; null fields leave the run alone; `unknown` maps are preserved.
  - `void applyParagraph(int start, int end, ParagraphProperties Function(ParagraphProperties) update)` — for every paragraph intersecting the range (an empty range affects the paragraph containing it).
  - `CharacterProperties characterAt(int start, int end)` — for a caret (`start == end`) the properties of the previous character; for a range the common value of each field, null where the range is mixed.
  - `ParagraphProperties paragraphAt(int offset)`; `List<(int start, int end)> paragraphRanges()`.

- [ ] **Step 1: Write failing tests**

```dart
test('round trip of fromText/toText for a multi-run, multi-paragraph text', () {});
test('typing inherits the previous character style', () {});
test('typing at offset 0 inherits the next character style', () {});
test('newline splits paragraph and copies properties', () {});
test('deleting across paragraphs merges them and keeps the first paragraph properties', () {});
test('surrogate pairs never split', () { /* replaceRange(1,1,..) inside '👋' moves outward */ });
test('applyCharacter bold on a sub-range splits runs and merges equal neighbours', () {});
test('applyCharacter keeps unknown keys', () {});
test('characterAt reports null for mixed fields and the value for uniform ranges', () {});
test('applyParagraph on a caret affects only its paragraph', () {});
test('empty buffer yields Text([])', () {});
test('RTL, CJK and combining marks survive replace and toText', () { /* 'مرحبا 你好 é' */ });
test('very large text (200k chars) edits in under 200 ms', () {}, tags: ['perf']);
```

- [ ] **Step 2:** `flutter test test/canvas/text_edit/rich_buffer_test.dart` → FAIL.
- [ ] **Step 3:** Implement as a list of `(ParagraphProperties, List<Run>)` with a cached `plain`; avoid per-character objects.
- [ ] **Step 4:** Run the test, `flutter analyze` → PASS.
- [ ] **Step 5:** Commit: `feat(canvas): rich text buffer with run-preserving edits`

---

### Task 7: Render objects (text, shapes, images, groups)

**Files:**
- Create: `lib/canvas/text_style.dart`, `lib/canvas/object_views/objects_layer.dart`, `textbox_view.dart`, `shape_view.dart`, `image_view.dart`, `test/support/presentations.dart`
- Modify: `lib/shell/canvas/slide_view.dart`, `lib/shell/canvas/canvas_viewport.dart`, `lib/shell/navigator/slide_thumbnail.dart`
- Test: `test/canvas/text_style_test.dart`, `test/canvas/object_views/*_test.dart`, extend `slide_view_test.dart`, `slide_thumbnail` tests

**Interfaces:**
- Consumes: `shapePath`, `strokePathFor`, `lineEndPaths` (Task 4); `MediaImages`, `MediaLookup` (Task 5); geometry fields (Task 2).
- Produces:
  - `text_style.dart`: `const kTextInset = 8.0`; `const kDefaultFontSize = 36.0`; `const kListIndent = 40.0`; `TextStyle baseTextStyle()` (Inter, black); `TextSpan buildSpan(core.Text t, {TextStyle? base})` (per-run `CharacterProperties` over the base; null fields inherit); `String listMarker(core.Text t, int paragraphIndex)` (`•` level 0, `–` level 1, `·` deeper for bullets; `1.`, `2.` for numbers counted over consecutive paragraphs at the same level, restarting after a lower level or a non-list paragraph; `a.`, `b.` for letters); `double measureTextHeight(core.Text t, double width)` (includes `lineSpacing`, list indent and insets); `TextAlign alignOf(ParagraphAlignment a)`.
  - `class ObjectsLayer extends StatelessWidget { const ObjectsLayer({required List<core.SlideObject> objects, required MediaLookup media, Map<ObjectId, core.Geometry> overrides = const {}, ObjectId? hiddenText}) }` — paints in **unscaled slide coordinates**; each object is a `Positioned` + `Transform` (rotation CCW about the centre, then flips) + `Opacity`; objects with `isVisible == false` are skipped; groups paint only their children (children are in slide coordinates, Task 2); `UnknownObject` paints a dashed grey placeholder rectangle at its geometry if it has a size, else nothing; `hiddenText` suppresses the text of one object (Task 13 draws an editor over it).
  - `SlideView({required slide, required slideSize, double scale = 1, MediaLookup? media, Map<ObjectId, core.Geometry> overrides = const {}, ObjectId? hiddenText})` — stack of the existing background `CustomPaint` and an `ObjectsLayer` scaled by one `Transform.scale(scale, alignment: topLeft)` inside a `SizedBox` of the scaled size, clipped to the slide. `media == null` renders image objects as grey boxes (used by tests).
  - `CanvasViewport` and `SlideThumbnail` pass a `MediaLookup` that reads `session.media[identifier]`; thumbnails stay non-interactive.
  - `test/support/presentations.dart`: `Presentation samplePresentation()` (textbox, shape, image `a.png`, group of two shapes, a rotated and a hidden object), `DocumentSession sessionWith(Presentation p)`, `core.Geometry geo({x, y, w, h, rotation})`.
  - Rendering details (decided): text boxes clip nothing and draw text in the inset box with the list marker at `listLevel * kListIndent`; stroke `empty` draws nothing; `Shadow` draws a blurred offset copy with `angle` degrees CCW; fills: `ColorFill`, `GradientFill` (same angle convention as `SlideBackgroundPainter`, refactor the shared gradient code instead of copying it), `ImageFill` via `MediaImages`; `ImageObject` paints the `crop` source rect into the box, clipped by `mask` when set; flips mirror the painted content but **not** text legibility rules (text mirrors with its box, as in Keynote).

- [ ] **Step 1: Write failing tests**

```dart
test('listMarker counts numbers over consecutive same-level paragraphs and restarts', () {});
test('measureTextHeight grows with narrower width and with line spacing', () {});
testWidgets('textbox paints its text with run properties', (t) async { /* find RichText, bold run has FontWeight.w700 */ });
testWidgets('shape paints fill, stroke and respects opacity', (t) async { /* painter fields via a public ShapePainter */ });
testWidgets('rotation is counter-clockwise: 90° moves the box's top edge to the left', (t) async { /* via RenderBox transform */ });
testWidgets('hidden object is not painted', (t) async {});
testWidgets('group paints children in slide coordinates', (t) async {});
testWidgets('unknown object paints a placeholder only if it has a size', (t) async {});
testWidgets('image without media renders a grey box, with media paints the crop rect', (t) async {});
testWidgets('SlideView scale scales every object uniformly', (t) async {});
testWidgets('thumbnail shows objects', (t) async {});
testWidgets('hiddenText suppresses text of that object only', (t) async {});
```

- [ ] **Step 2:** `flutter test test/canvas test/shell/canvas test/shell/navigator` → FAIL.
- [ ] **Step 3:** Implement. Expose `ShapePainter`, `ImagePainter` with public fields for assertions (as `SlideBackgroundPainter` does).
- [ ] **Step 4:** Run the tests, `flutter analyze`, and `flutter test` (full) → PASS.
- [ ] **Step 5:** Commit: `feat(canvas): render text, shapes, images and groups`

---

### Task 8: Object commands and selection pruning

**Files:**
- Create: `lib/document/object_commands.dart`
- Modify: `lib/document/document_session.dart`
- Test: `test/document/object_commands_test.dart`, extend `document_session_test.dart`

**Interfaces:**
- Consumes: `seedObject`, `locateObject`, `descendants` (Task 2); geometry math (Task 3); `addMedia` (Task 5); `shapePath` defaults (Task 4).
- Produces `extension ObjectCommands on DocumentSession`. Every method is one `edit` with the label shown; a no-op does not edit. Objects operated on are always the current `ObjectSelection` unless an id set is given.
  - `ObjectId insertTextbox({String text = 'Text'})` — label `Insert Text`; 600×(measured) box centred on the focused slide, `autoGrow` true, no fill/stroke, top of z-order, selects it.
  - `ObjectId insertShape(String preset)` — `Insert Shape`; 300×300 (`line`: 400×0 stored as height `kMinObjectSize`), fill `Color(0.18,0.49,0.96,1)`, stroke empty; `line` has stroke black 4 pt and no fill; params from `kShapeDefaults`.
  - `ObjectId insertImage(String mediaId, ImageInfo info)` — `Insert Image`; fits within 70% of the slide keeping aspect ratio, centred.
  - `void setGeometry(Map<ObjectId, core.Geometry> geometry, {String label = 'Move'})` — sanitises every value (rejects the whole call with `ArgumentError` on non-finite input); skips locked objects (and objects inside a locked group) and `UnknownObject`; for a `Group` it writes the group's geometry **and transforms every descendant** with `applyTransform(child, oldBox, newBox)`; ancestors' bounding geometry is recomputed with `boundingGeometry` when a child changes; writes preserve `positionUnknown`/`sizeUnknown`.
  - `void deleteObjects()` (`Delete`/`Delete Objects`), `List<ObjectId> duplicateObjects({Offset offset = const Offset(20, 20)})` (`Duplicate`, copies appear above their originals keeping relative z-order, selection moves to the copies), `void bringToFront()`, `bringForward()`, `sendBackward()`, `sendToBack()` (labels `Bring to Front` etc.; selected objects keep relative order; operate within each object's own parent list), `void setLocked(bool)` (`Lock`/`Unlock`), `void nudge(Offset d)` (`Nudge`), `void alignSelected(ObjectAlign a)` where `enum ObjectAlign { left, centerH, right, top, centerV, bottom }` (renamed from `Align`, which clashes with Flutter's `Align` widget) (relative to the selection bounds; a single object aligns to the slide; label `Align Objects`), `void distributeSelected(Axis axis)` (`Distribute Objects`; needs ≥ 3 objects; equal gaps between rotated bounds), `ObjectId? groupSelected()` (`Group`; ≥ 2 unlocked objects of the **same parent**; the group goes at the topmost member's index; children keep z-order; group geometry = `boundingGeometry`; selects the group), `void ungroupSelected()` (`Ungroup`; children replace the group at its index in z-order, geometry untouched because it is absolute; selects the children).
  - `void setProps(String label, Set<ObjectId> ids, Map<String, Object?> Function(core.SlideObject) props)` — writes store props (`Prop.*` keys) for unlocked, known objects; skips an object whose returned map is empty; used by every inspector panel. Values are checked for finiteness.
  - `bool get hasObjectSelection`, `bool get canGroup`, `bool get canUngroup`, `bool get canAlign`, `bool get canDistribute`, `bool get canReorder`.
  - `DocumentSession._reconcile` (Task 3 of plan 2) now **prunes `ObjectSelection`**: ids of objects that are missing, deleted or not on the selection's slide are dropped; if none remain the selection becomes `SlideSelection` of that slide; if the slide is gone the existing slide fallback applies.

- [ ] **Step 1: Write failing tests**

```dart
test('insertTextbox centres on the focused slide, selects it, is one undo step', () {});
test('insertShape line gets stroke and no fill; others get fill and no stroke', () {});
test('insertImage fits within 70% of the slide keeping aspect ratio', () {});
test('setGeometry rejects NaN with ArgumentError and writes nothing', () {});
test('locked object ignores setGeometry', () {});
test('locked group ignores move', () { /* group locked → no child written */ });
test('moving a group moves every descendant, including nested groups', () {});
test('unknown object untouched by setGeometry, align and nudge', () {});
test('duplicate places copies above originals in the same relative order, offset by 20', () {});
test('reorder: bring to front keeps relative order of a multi selection; forward moves one step', () {});
test('align left uses selection bounds; single object aligns to slide', () {});
test('distribute makes equal gaps between rotated bounds', () {});
test('group requires same parent; group geometry is the bounding box', () {});
test('ungroup restores order and geometry', () { /* group then ungroup → contents equal original */ });
test('nested group and ungroup of the outer group keeps inner group', () {});
test('undo of delete restores objects and prunes nothing valid', () {});
test('undo prunes selection', () { /* select inserted object, undo → SlideSelection of the slide */ });
test('setProps skips locked objects and empty maps; rejects non-finite values', () {});
test('every command is a single undo step with its label', () {});
```

- [ ] **Step 2:** `flutter test test/document` → FAIL.
- [ ] **Step 3:** Implement. `setGeometry` for groups/ancestors is the one non-obvious algorithm: collect the final geometry per object id first, then write each once.
- [ ] **Step 4:** Run the tests, `flutter analyze` → PASS.
- [ ] **Step 5:** Commit: `feat(app): object commands and object-selection pruning`

---

### Task 9: Command table, menus, clipboard and editor-flush registry

**Files:**
- Create: `lib/document/object_clipboard.dart`
- Modify: `lib/commands/commands.dart`, `lib/commands/menus.dart`, `lib/app/app_state.dart`, `lib/shell/notes/notes_controller.dart` (rename/generalise), every `notes.flush()` call site, `lib/app/icons.dart`
- Test: `test/commands/object_commands_wiring_test.dart`, `test/document/object_clipboard_test.dart`, extend `commands_test.dart`, `menus_test.dart`

**Interfaces:**
- Consumes: `ObjectCommands` (Task 8).
- Produces:
  - `CommandId` gains: `insertText, insertImage, group, ungroup, lock, unlock, bringToFront, bringForward, sendBackward, sendToBack, bold, italic, underline`. (Shape insertion, align and distribute are menu items that call `ObjectCommands` through `AppState`, as `openRecent` does — no `CommandId`.)
  - Shortcuts (⌘ is Ctrl off macOS): group ⌥⌘G, ungroup ⌥⇧⌘G, lock ⌘L, unlock ⌥⌘L, bring to front ⇧⌘F, send to back ⇧⌘B, bring forward ⌥⌘F, send backward ⌥⌘B, bold ⌘B, italic ⌘I, underline ⌘U; insert text and insert image have none.
  - Routing (decided; each branch checks text-field focus first, as Task 10 of plan 2 does): **Delete/Backspace**: focused text field → text; `ObjectSelection` → `deleteObjects`; else slides. **Select All**: text field → text; canvas focused or any `ObjectSelection` → select every selectable object on the slide; else all slides. **Duplicate (⌘D)**: `ObjectSelection` → `duplicateObjects`; else `duplicateSlide`. **Copy/Cut/Paste**: text field → text intents; `ObjectSelection` (or canvas focus) → object clipboard; else no-op.
  - `final class ObjectClipboard { void copy(DocumentSession s); void cut(DocumentSession s); bool get hasContent; List<ObjectId> paste(DocumentSession target); }` — holds the copied `SlideObject`s (deep, ids ignored) **and the media bytes they reference**; `paste` re-adds media with `addMedia` (dedupes by bytes), seeds the objects with fresh ids on the target's focused slide, offsets by 20 pt on repeated pastes at the same place (+20 each), selects the pasted objects, one undo step `Paste`. Works across documents in the same app instance because `AppState` owns one clipboard and it survives session swaps.
  - `AppState`: `ObjectClipboard get clipboard`; `void insertShape(String preset)`; `Future<void> insertImageFromPicker()` (flushes editors, `pickImage`, `inspectImage`, `addMedia`, `insertImage`; failures go through `alerts.message`; cancel does nothing); `void align(ObjectAlign)`, `void distribute(Axis)`; **`EditorFlushRegistry`**: replace `NotesController` with `class EditorFlush { void register(String key, void Function() flush); void unregister(String key); void flushAll(); }` (the notes pane registers `'notes'`, Task 13 registers `'canvas_text'`); `AppState.notes` becomes `AppState.editors`, and every previous `notes.flush()` call site (undo/redo, save flows, retire/quit, autosave `beforeSave`, close) calls `editors.flushAll()`. `flushAll` is synchronous and never throws.
  - Menus: Edit keeps its groups; new top-level **Insert** (Text Box, Image…, Shape ▸ 7 presets) and **Arrange** (Bring to Front, Bring Forward, Send Backward, Send to Back, separator, Group, Ungroup, separator, Lock, Unlock, separator, Align Objects ▸ 6, Distribute Objects ▸ 2) menus, on both the macOS `PlatformMenuBar` path and the in-window bar; entries are disabled by `isEnabled` (selection and modal/busy guards as today). Insert/Arrange sit between Slide and View, as in Keynote.
  - `FreenoteIcons` gains `text, shape, image, group, ungroup, bringToFront, sendToBack, lock` (Lucide `type, square, image, group, ungroup, bringToFront, sendToBack, lock`) and the shape icons `circle, triangle, star, arrowRight, minus` as `shapeEllipse, shapeTriangle, shapeStar, shapeArrow, shapeLine`.

- [ ] **Step 1: Write failing tests**

```dart
test('delete routes to objects, slides or text depending on selection and focus', () {});
test('select all selects objects when an object is selected, slides otherwise', () {});
test('duplicate command duplicates objects when objects are selected, slide otherwise', () {});
test('copy then paste on another slide places copies offset by 20; repeated paste offsets again', () {});
test('paste into another document copies the image media and dedupes by bytes', () {});
test('cut removes and can be pasted; one undo step each', () {});
test('flushAll runs every registered flusher synchronously and survives a throwing one', () {});
test('undo, save, close and quit flush editors first', () { /* a registered fake flusher is called before the operation */ });
test('Arrange commands are disabled without an object selection and while a modal is open', () {});
test('group shortcut Alt+Cmd+G and ungroup Alt+Shift+Cmd+G', () {});
testWidgets('Insert and Arrange menus exist on macOS and in-window menu, with shape and align submenus', (t) async {});
test('no stale NotesController references remain', () { /* grep-style test over lib/ for 'notes.flush' and 'NotesController' */ });
```

- [ ] **Step 2:** `flutter test test/commands test/document` → FAIL.
- [ ] **Step 3:** Implement; the registry rename touches Task 10/12/11 call sites — update their tests in the same commit and keep every existing test green.
- [ ] **Step 4:** `flutter test` (full), `flutter analyze` → PASS.
- [ ] **Step 5:** Commit: `feat(app): object commands in menus, clipboard, and editor flush registry`

---

### Task 10: Canvas interaction — select, move, marquee, duplicate-drag

**Files:**
- Create: `lib/canvas/canvas_controller.dart`, `lib/canvas/interaction/canvas_interaction.dart`
- Modify: `lib/shell/canvas/canvas_viewport.dart`
- Test: `test/canvas/canvas_controller_test.dart`, `test/canvas/interaction/canvas_interaction_test.dart`

**Interfaces:**
- Consumes: geometry math (Task 3); `ObjectCommands`, selection types; `SlideView` overrides (Task 7).
- Produces:
  - `final class Modifiers { final bool shift, alt, command; }` (`command` = ⌘ on macOS, Ctrl elsewhere).
  - `final class CanvasController extends ChangeNotifier` (pure Dart, no widgets):
    - `CanvasController({required DocumentSession session, required double Function() scale})` — `scale` is the current slide-to-screen scale (used for the 3 px drag threshold and handle sizes).
    - `Map<ObjectId, core.Geometry> get preview` (empty when idle), `Rect? get marquee`, `bool get dragging`.
    - `void pointerDown(Offset slidePoint, Modifiers m, {int clickCount = 1})`, `pointerMove(Offset slidePoint, Modifiers m)`, `pointerUp(Offset slidePoint, Modifiers m)`, `void cancel()`.
    - Hit order: topmost first; `isVisible == false` skipped; locked objects are selectable but not draggable; clicking inside a group selects the **group**; `clickCount == 2` on a group's child selects that child ("enter group"), and while a child is selected, clicks on its siblings select siblings; clicking empty space clears object selection (selection becomes `SlideSelection` of the slide); `shift` or `command` toggles membership; dragging an unselected object selects it first; a drag starts after 3 screen pixels; marquee on empty space selects objects whose rotated bounds intersect it (with `shift` it adds); `alt` held at drag start duplicates the objects first (one `edit`) and drags the copies — everything in the gesture is **one undo step** (`Move` or `Duplicate`), implemented by committing with `setGeometry` at `pointerUp` only (duplication also happens at `pointerUp`: copies are inserted at the dragged position).
    - `void dispose()` ends any gesture without edits.
  - `CanvasInteraction` (`StatefulWidget`): wraps the `SlideView` **inside** the viewport's scroll/centre/padding, so `localPosition / scale` is slide space; owns the controller, a `Focus` node (keyboard focus for Task 11/13), a `Listener` for pointer events, mouse cursor (`SystemMouseCursors.move` over a selectable unlocked object, `basic` otherwise), and a second `SlideView` is **not** created — it passes `controller.preview` as `overrides`. Cancels the gesture on: `Esc`, `PointerCancelEvent`, `AppState.modalOpen` becoming true, session replaced, widget disposed.
  - Arrow keys nudge the selection by 1 pt (`Shift`: 10 pt), one undo step per key press, only while the canvas has focus and a text editor is not active.

- [ ] **Step 1: Write failing tests** (controller tests need no widgets)

```dart
test('click selects topmost object; hidden object is skipped', () {});
test('click on group selects the group; double click selects the child', () {});
test('click on empty space selects the slide', () {});
test('shift or command click toggles membership', () {});
test('drag below 3 screen pixels is a click, above is a move', () {});
test('drag moves the selection and previews without editing until pointer up', () { /* revision unchanged during drag */ });
test('pointer up commits one undo step labelled Move', () {});
test('locked object is selectable but does not move', () {});
test('alt-drag duplicates and moves the copies in one undo step', () {});
test('marquee selects intersecting rotated bounds; shift adds', () {});
test('esc cancels a drag', () { /* no transaction, no dirty flag, preview empty */ });
test('modal opening cancels a gesture', () {});
test('session swap disposes controller without edits', () {});
testWidgets('dragging an object in the real canvas moves it at scale 0.5 and 2.0', (t) async {});
testWidgets('arrow nudges by 1 and shift+arrow by 10', (t) async {});
testWidgets('cursor is move over an unlocked object', (t) async {});
```

- [ ] **Step 2:** `flutter test test/canvas` → FAIL.
- [ ] **Step 3:** Implement. Keep gesture state only in the controller; `CanvasViewport` stays stateless and rebuilds freely.
- [ ] **Step 4:** Run the tests, full `flutter test`, `flutter analyze` → PASS.
- [ ] **Step 5:** Commit: `feat(canvas): select, move, marquee and duplicate-drag with single-step undo`

---

### Task 11: Selection overlay — resize and rotate handles

**Files:**
- Create: `lib/canvas/interaction/selection_overlay.dart`
- Modify: `lib/canvas/canvas_controller.dart`, `canvas_interaction.dart`
- Test: `test/canvas/canvas_controller_handles_test.dart`, `test/canvas/interaction/selection_overlay_test.dart`

**Interfaces:**
- Consumes: `resizeByHandle`, `rotationFromPointer`, `applyTransform`, `unionBounds` (Task 3); `setGeometry` (Task 8).
- Produces:
  - `SelectionOverlay` (paints above the objects, in screen pixels regardless of zoom): a 1 px `selectionAccent` outline per selected object (rotated), and for the whole selection a box with 8 square handles (7 px) plus a rotate handle 24 px above the top-centre. A single object uses its own rotated box; several objects use the unrotated union box. Locked objects get a lock badge and **no handles**; a selection that contains any locked object shows no handles. `UnknownObject` shows an outline only.
  - `CanvasController` additions: `Handle? hoveredHandle`; `pointerDown` on a handle starts a resize (or `rotate` on the rotate handle); `Shift` keeps aspect on corner handles, `Alt` resizes from the centre, `Shift` while rotating snaps to 15°; multi-selection resize/rotate maps every member with `applyTransform(child, oldBox, newBox)`; groups resize/rotate through the same path via `setGeometry`; the whole gesture is one undo step (`Resize` or `Rotate`); `Esc` or `cancel()` restores everything.
  - Cursors: resize cursors by handle (accounting for rotation to the nearest of the four axes), `SystemMouseCursors.grab` for rotate.
  - Hit radius for handles is 8 screen px (`radius / scale` in slide space).

- [ ] **Step 1: Write failing tests**

```dart
test('dragging bottomRight resizes and previews; pointer up is one Resize step', () {});
test('shift keeps aspect; alt resizes from the centre', () {});
test('cancelled resize restores geometry', () {});
test('rotate handle sets rotation; shift snaps to 15 degrees', () {});
test('multi selection resize scales each member inside the union box', () {});
test('resize past the opposite edge clamps at minimum size', () {});
test('locked selection has no handles', () {});
testWidgets('handles keep constant screen size at 50% and 200% zoom', (t) async {});
testWidgets('handle hit area is 8px', (t) async {});
testWidgets('rotated object shows rotated outline', (t) async {});
```

- [ ] **Step 2:** `flutter test test/canvas` → FAIL.
- [ ] **Step 3:** Implement. The overlay is a `CustomPaint` over the interaction layer; handle sizes divide by the current scale.
- [ ] **Step 4:** Run the tests, full `flutter test`, `flutter analyze` → PASS.
- [ ] **Step 5:** Commit: `feat(canvas): resize and rotate handles`

---

### Task 12: Smart guides and live measurements

**Files:**
- Create: `lib/canvas/snap_engine.dart`, `lib/canvas/interaction/guides_overlay.dart`
- Modify: `lib/canvas/canvas_controller.dart`, `lib/app/theme.dart` (`guideColor = Color(0xFFFFB800)`)
- Test: `test/canvas/snap_engine_test.dart`, `test/canvas/interaction/guides_overlay_test.dart`

**Interfaces:**
- Produces:
  - `enum GuideAxis { vertical, horizontal }`; `final class Guide { final GuideAxis axis; final double position; final double from, to; final bool equalSpacing; }`.
  - `final class SnapResult { final Offset delta; final List<Guide> guides; }`
  - `SnapResult snapMove(Rect moving, {required Iterable<Rect> others, required Size slide, required double threshold})` — snaps the moving box's left/centre/right to the slide edges, the slide centre and other objects' left/centre/right (and the same on the vertical axis) when within `threshold` points (callers pass `6 / scale`); picks the nearest candidate per axis; also snaps to **equal spacing** with the two nearest objects on an axis (the gap before equals the gap after, or equals an existing gap between two others). `guides` lists every aligned line drawn for the snapped positions, spanning both involved boxes.
  - `SnapResult snapResize(Rect moving, Handle handle, {required Iterable<Rect> others, required Size slide, required double threshold})` — snaps the moved edges only.
  - `GuideLabels` overlay: while moving, a small tooltip near the pointer showing `X: 120  Y: 80` (points, rounded); while resizing `W: 300  H: 200`; while rotating `45°`. Text uses Inter 12 on a dark rounded rectangle.
  - Snapping integrates in `CanvasController` for move and resize (not rotate): the preview geometry is adjusted by `delta`, `guides` is exposed as `List<Guide> get guides`; holding `command` while dragging disables snapping; `others` are the visible, non-selected objects of the slide (rotated bounds).

- [ ] **Step 1: Write failing tests**

```dart
test('snaps left edge to slide left within threshold and not beyond', () {});
test('snaps centre to slide centre on both axes', () {});
test('snaps to another object's edges and centre', () {});
test('equal spacing snap makes the gap before equal the gap after', () {});
test('nearest candidate wins when two are in range', () {});
test('resize snaps only the moved edges', () {});
test('command held disables snapping in the controller', () {});
test('guides are cleared on pointer up and on cancel', () {});
testWidgets('guide lines draw in yellow and labels show X/Y during move, W/H during resize', (t) async {});
```

- [ ] **Step 2:** `flutter test test/canvas` → FAIL.
- [ ] **Step 3:** Implement the engine as pure functions; the overlay paints `guides` and labels using the same scale convention as Task 11.
- [ ] **Step 4:** Run the tests, `flutter analyze` → PASS.
- [ ] **Step 5:** Commit: `feat(canvas): smart guides with equal-spacing snap and live measurements`

---

### Task 13: In-place text editing

**Files:**
- Create: `lib/canvas/text_edit/rich_text_controller.dart`, `lib/canvas/text_edit/text_editor_overlay.dart`
- Modify: `lib/canvas/canvas_controller.dart`, `canvas_interaction.dart`, `lib/app/app_state.dart` (`TextEditHandle`), `lib/commands/commands.dart` (bold/italic/underline)
- Test: `test/canvas/text_edit/rich_text_controller_test.dart`, `test/canvas/text_edit/text_editor_overlay_test.dart`

**Interfaces:**
- Consumes: `RichBuffer` (Task 6); `buildSpan`, `measureTextHeight` (Task 7); `setProps` (Task 8); `EditorFlush` (Task 9).
- Produces:
  - `class RichTextController extends TextEditingController` — holds a `RichBuffer`; `buildTextSpan` renders runs with `buildSpan` styles (so what you type looks like what will be committed); when Flutter's text changes, it diffs old and new `plain` (common prefix/suffix) into one `replaceRange`, which keeps IME composition intact because composing text is never rewritten; `core.Text toText()`; `void applyCharacter(CharacterProperties patch)` and `applyParagraph(...)` operate on the current selection (collapsed selection: the paragraph / the typing style for new text).
  - `abstract interface class TextEditHandle { CharacterProperties get selectionStyle; ParagraphProperties get paragraphStyle; void applyCharacter(CharacterProperties patch); void applyParagraph(ParagraphProperties Function(ParagraphProperties) update); }` exposed as `AppState.textEdit` (null when not editing); the inspector Text panel and the bold/italic/underline commands use it when present, otherwise they apply to **all runs** of the selected text object via `setProps`.
  - `TextEditorOverlay` — an `EditableText` positioned, rotated and sized exactly like the object (inside the interaction layer, using `hiddenText` to hide the painted text underneath), Inter default style, multi-line, cursor in `selectionAccent`; for a `Textbox` with `autoGrow` the editor's height follows `measureTextHeight` while typing.
  - Entering edit mode: double-click a textbox or shape (a shape without text gets an empty centred `Text`); `Return` with a single selected textbox/shape; inserting a textbox enters edit mode immediately with all text selected. `Esc` exits (commit); clicking elsewhere, selecting another object, switching slide, `EditorFlush.flushAll()` all commit. **Commit** = one `setProps('Edit Text')` writing `Prop.text` (and `Prop.size` height when auto-growing); nothing is written if the text is unchanged; a `Textbox` whose text is empty on commit is **deleted in the same edit** (so the freshly inserted empty box leaves no trace and undo of `Edit Text` restores it).
  - The overlay registers `'canvas_text'` with `EditorFlush` while open and unregisters on dispose; when a remote/undo change arrives for the edited object while editing, the user's typed text wins (as in the notes pane) and the next commit overwrites.
  - While a text editor has focus, canvas arrow-nudge, Delete-object and the object clipboard routes are disabled (the text field handles them; this is the plan-2 text-field rule extended).

- [ ] **Step 1: Write failing tests**

```dart
test('typing diffs into a single replaceRange and keeps run styles', () {});
test('selection-level bold splits runs only inside the selection', () {});
test('IME composing range is never rewritten', () { /* simulate composing value updates */ });
testWidgets('double-click a textbox opens the editor over it and hides the painted text', (t) async {});
testWidgets('typing then Esc commits one undo step Edit Text', (t) async {});
testWidgets('blur commits once', (t) async { /* focus loss twice → one step */ });
testWidgets('quit flushes open editor', (t) async { /* prepareToQuit writes the typed text */ });
testWidgets('empty new textbox is removed', (t) async { /* insert, Esc without typing → no object, undo restores nothing extra */ });
testWidgets('autoGrow height follows content while typing and is committed', (t) async {});
testWidgets('unicode, emoji, RTL and CJK round-trip through the editor', (t) async { /* '👋 مرحبا 你好' */ });
testWidgets('Backspace and Cmd+A edit text and never delete objects or select all slides', (t) async {});
testWidgets('typing while an undo arrives keeps the typed text', (t) async {});
testWidgets('shape text is centred and commits to Prop.text', (t) async {});
```

- [ ] **Step 2:** `flutter test test/canvas/text_edit` → FAIL.
- [ ] **Step 3:** Implement. Reuse the Task-10 pattern for text-field-aware command routing; verify against the real global `Shortcuts` (plan 2 Task 14).
- [ ] **Step 4:** Run the tests, full `flutter test`, `flutter analyze` → PASS.
- [ ] **Step 5:** Commit: `feat(canvas): in-place rich text editing`

---

### Task 14: Insert UI — toolbar, shape menu, image picker, file drop

**Files:**
- Modify: `lib/shell/toolbar.dart`, `lib/shell/canvas/canvas_viewport.dart`, `pubspec.yaml`, `macos/Runner/Info.plist` if the drop plugin needs nothing (state), `test/support/fakes.dart`
- Test: `test/shell/toolbar_insert_test.dart`, `test/shell/canvas/file_drop_test.dart`, `test/document/insert_image_flow_test.dart`

**Interfaces:**
- Consumes: `AppState.insertShape`, `insertImageFromPicker` (Task 9); `inspectImage`, `addMedia` (Task 5).
- Produces:
  - Toolbar items between *Add Slide* and the spacer: **Text** (`FreenoteIcons.text`, runs `insertText`), **Shape** (`ToolBarPullDownButton` listing the 7 presets with icons; Rectangle, Rounded Rectangle, Ellipse, Triangle, Arrow, Star, Line), **Image** (`insertImage`); disabled when there is no focused slide, a modal is open, or the app is busy.
  - File drop: add `desktop_drop` (verify MIT licence and macOS/Linux/Windows support on pub.dev first; if it is not permissive or fails to build on any desktop, **stop and record the ruling**); `CanvasViewport` wraps the interaction layer in a `DropTarget` that accepts image files (png/jpg/jpeg/gif/webp/bmp), reads bytes, runs `inspectImage`, `addMedia`, and inserts each image at the **drop point** (centred there, clamped inside the slide); several files insert in order, offset 24 pt; a bad file shows `alerts.message` naming the file and the reason and the rest still insert; while a file is dragged over, the slide shows a 2 px `selectionAccent` outline.
  - The same insertion code path (`ImageInserter`) serves picker and drop, so Review Focus 3 is covered once.

- [ ] **Step 1: Write failing tests**

```dart
testWidgets('toolbar has Text, Shape and Image buttons that insert and select an object', (t) async {});
testWidgets('shape pulldown lists seven presets and inserts the chosen one', (t) async {});
test('picker flow: pick → inspect → addMedia → insertImage, one undo step', () {});
test('cancelled picker inserts nothing', () {});
test('bad image shows an alert and inserts nothing, no orphan media', () {});
test('same file inserted twice reuses one media entry', () {});
testWidgets('dropping two images inserts both at the drop point offset by 24', (t) async {});
testWidgets('dropping a non-image shows an alert and the valid files still insert', (t) async {});
testWidgets('toolbar insert buttons are disabled with a modal open', (t) async {});
```

- [ ] **Step 2:** `flutter test test/shell test/document` → FAIL.
- [ ] **Step 3:** Implement. Drop events in tests use the package's testable callbacks (inject a drop-event stream through a small `FileDropSource` interface so tests do not need the plugin).
- [ ] **Step 4:** `flutter test` (full), `flutter analyze`, `flutter build macos --debug` → PASS.
- [ ] **Step 5:** Commit: `feat(app): insert text, shapes and images from toolbar, picker and drop`

---

### Task 15: Inspector — shared fields and the Arrange tab

**Files:**
- Create: `lib/shell/inspector/fields.dart`, `lib/shell/inspector/arrange_panel.dart`
- Modify: `lib/shell/inspector/inspector.dart`
- Test: `test/shell/inspector/fields_test.dart`, `test/shell/inspector/arrange_panel_test.dart`

**Interfaces:**
- Consumes: `setGeometry`, `setProps`, align/distribute/reorder/group commands (Task 8–9).
- Produces:
  - `NumberField({required double? value, required ValueChanged<double> onCommit, double? min, double? max, int decimals = 0, String? suffix, bool mixed = false})` — a `MacosTextField` that shows the value (blank with a "—" placeholder when `mixed` or null); commits on Enter or blur; accepts `,` or `.` as the decimal mark; **a garbled, empty or non-finite entry reverts to the previous value without calling `onCommit`**; values are clamped to `min`/`max`; up/down arrows step by 1 (Shift 10).
  - `ColorField({required core.Color? color, required ValueChanged<core.Color> onChanged, bool mixed = false})` — wraps `MacosColorWell`; converts to/from `core.Color` (add the missing `ui.Color → core.Color` helper next to `toUiColor`).
  - `ArrangePanel({required DocumentSession session})` for the **Arrange** tab (Text-box, shape, image, group and multiple contexts), top to bottom: *Size*: Width, Height fields and a "Constrain proportions" checkbox (UI-only state, on by default for images); *Position*: X, Y; *Rotate*: field plus a −/+ nudge and *Flip* H/V buttons (`Geometry.flip*`, Task 2); *Order*: Back/Backward/Forward/Front buttons; *Lock* checkbox; *Group/Ungroup* buttons; with ≥ 2 objects *Align* (6 buttons) and, with ≥ 3, *Distribute* (2). Mixed values across a multi-selection show blank fields; editing one applies to every object (X/Y apply to the **selection box** and move members together). Every change is one edit labelled `Resize`, `Move`, `Rotate`, `Flip`, `Lock`, etc.
  - `Inspector` swaps the Arrange tab placeholder (`_Hint('Arrange')`) for `ArrangePanel`; the Style/Text/Image tabs keep their placeholders until Tasks 16–18. Slide context is unchanged.

- [ ] **Step 1: Write failing tests**

```dart
testWidgets('garbled field reverts', (t) async { /* 'abc', '', '1e999', 'NaN' → no onCommit, text restored */ });
testWidgets('comma decimal and clamping', (t) async { /* '1,5' → 1.5; below min clamps */ });
testWidgets('arrow keys step by 1, shift by 10', (t) async {});
testWidgets('Arrange shows size and position of the selected object', (t) async {});
testWidgets('editing width with constrain proportions scales height', (t) async {});
testWidgets('editing X on a multi-selection moves the whole selection box', (t) async {});
testWidgets('mixed rotation shows blank and editing applies to all', (t) async {});
testWidgets('flip horizontal toggles and is one undo step', (t) async {});
testWidgets('order, lock, group and align buttons run the matching commands and enable by selection', (t) async {});
testWidgets('a locked selection disables size and position fields', (t) async {});
testWidgets('size field refuses zero and negative values', (t) async {});
```

- [ ] **Step 2:** `flutter test test/shell/inspector` → FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the tests, `flutter analyze` → PASS.
- [ ] **Step 5:** Commit: `feat(app): Arrange inspector with number fields`

---

### Task 16: Inspector — Style tab (fill, stroke, shadow, opacity)

**Files:**
- Create: `lib/shell/inspector/style_panel.dart`
- Modify: `lib/shell/inspector/inspector.dart`
- Test: `test/shell/inspector/style_panel_test.dart`

**Interfaces:**
- Consumes: `NumberField`, `ColorField` (Task 15); `setProps` (Task 8).
- Produces `StylePanel({required DocumentSession session})` for the **Style** tab (shape, text box, image, multiple):
  - *Fill* (textbox, shape): a popup `None | Color | Gradient`; Color shows a `ColorField`; Gradient shows two colour stops and an angle field (two stops at 0 and 1, angle degrees CCW); writes `Prop.fill`.
  - *Border* (textbox, shape, image): `None | Line`; Line shows colour, width field (0.25–100), and a pattern popup `Solid | Dashed | Dotted`; writes `Prop.stroke` (`Stroke.empty()` for None).
  - *Shadow* (shape, image): checkbox, then colour, blur, offset, angle and opacity fields; writes `Prop.shadow` (`Shadow.none()` when off).
  - *Opacity* (all): `MacosSlider` 0–100% plus a field; writes `Prop.opacity`.
  - Mixed values across a selection show the mixed state; an edit applies to every object that supports the property (objects that do not, e.g. a shadow on a textbox, are skipped silently); an `UnknownObject` is never written. Style edits made while text is being edited apply to the object (not the text selection).
  - Values written preserve `unknown` keys of the replaced value where the model class carries them (e.g. editing a gradient keeps `GradientFill.unknown`).

- [ ] **Step 1: Write failing tests**

```dart
testWidgets('choosing Color fill writes a ColorFill and is one undo step', (t) async {});
testWidgets('gradient fill edits stops and angle', (t) async {});
testWidgets('border width clamps and pattern popup writes StrokePattern', (t) async {});
testWidgets('None border writes Stroke.empty', (t) async {});
testWidgets('shadow off writes Shadow.none; on restores previous values', (t) async {});
testWidgets('opacity slider and field stay in sync and clamp to 0..1', (t) async {});
testWidgets('mixed fills show mixed state and editing applies to all that support fill', (t) async {});
testWidgets('unknown object is never written', (t) async {});
testWidgets('unknown keys of the fill survive an edit', (t) async {});
```

- [ ] **Step 2:** `flutter test test/shell/inspector/style_panel_test.dart` → FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the test, `flutter analyze` → PASS.
- [ ] **Step 5:** Commit: `feat(app): Style inspector for fill, border, shadow and opacity`

---

### Task 17: Inspector — Text tab

**Files:**
- Create: `lib/shell/inspector/text_panel.dart`
- Modify: `lib/shell/inspector/inspector.dart`
- Test: `test/shell/inspector/text_panel_test.dart`

**Interfaces:**
- Consumes: `TextEditHandle` (Task 13); `RichBuffer`; `setProps`; `NumberField`, `ColorField`.
- Produces `TextPanel({required DocumentSession session, required AppState app})` for the **Text** tab (textbox and shape):
  - *Font*: popup of bundled families (`kBundledFonts = ['Inter']`; any other family already in the selection is listed as "Name (not bundled)" and preserved), *Style* toggles Bold/Italic/Underline, *Size* `NumberField` 1–999, *Colour* `ColorField`.
  - *Alignment*: segmented left/centre/right/justified. *Lists*: popup `None | Bullet | Number | Letter`, indent −/+ (level 0–8), *Line spacing* field 0.5–5.0 (×).
  - *Auto-grow* checkbox (textbox only) → `Prop.autoGrow`.
  - Target rule (decided): while a text editor is open the controls read and change the **editor selection** through `TextEditHandle` (live, committed with the text); otherwise they change **every run/paragraph of the selected objects** with one `setProps('…')` edit (`Font`, `Font Size`, `Bold`, `Alignment`, `List Style`, `Line Spacing`…). Mixed values show blank/mixed. `UnknownObject` and locked objects are skipped.

- [ ] **Step 1: Write failing tests**

```dart
testWidgets('with an editor open, Bold applies to the selection only', (t) async {});
testWidgets('without an editor, size applies to all runs of the selected objects in one step', (t) async {});
testWidgets('alignment, list style, indent and line spacing write paragraph properties', (t) async {});
testWidgets('mixed bold shows mixed state', (t) async {});
testWidgets('indent is clamped to 0..8', (t) async {});
testWidgets('non-bundled font in the selection is preserved and labelled', (t) async {});
testWidgets('auto-grow toggle writes auto_grow only for textboxes', (t) async {});
testWidgets('garbled size reverts', (t) async {});
testWidgets('Cmd+B toggles bold through the command table in both modes', (t) async {});
```

- [ ] **Step 2:** `flutter test test/shell/inspector/text_panel_test.dart` → FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the test, full `flutter test`, `flutter analyze` → PASS.
- [ ] **Step 5:** Commit: `feat(app): Text inspector with live editor and whole-object modes`

---

### Task 18: Inspector — Image tab and crop mode

**Files:**
- Create: `lib/shell/inspector/image_panel.dart`
- Modify: `lib/canvas/geometry_math.dart` (crop math), `lib/canvas/interaction/selection_overlay.dart`, `lib/canvas/canvas_controller.dart`, `lib/shell/inspector/inspector.dart`
- Test: `test/shell/inspector/image_panel_test.dart`, extend `geometry_math_test.dart`, `canvas_controller_handles_test.dart`

**Interfaces:**
- Consumes: `ImageObject.mask`, `crop` (Task 2); `shapePath` (Task 4); `setProps`.
- Produces:
  - `core.CropRect panCrop(core.CropRect c, Offset delta, Size box)` and `core.CropRect resizeCrop(core.CropRect c, Handle h, Offset delta, Size box, Size source)` — pure; results stay inside the unit square, never degenerate (min 5% per side), and keep the image's displayed scale constant while the frame changes (the box geometry changes with the crop so pixels do not stretch).
  - `ImagePanel({required DocumentSession session})` for the **Image** tab: *Mask* popup `None | Rectangle | Rounded Rectangle | Ellipse | Triangle | Star` (writes `Prop.mask` as `ShapePath`); *Edit Crop* toggle (crop mode on/off; Esc and clicking elsewhere leave it); *Reset* (restores `CropRect.full` and the original aspect ratio box, one `Reset Crop` step); *Description* text field (alt text, `Prop.description`, committed on blur/Enter, one step `Change Description`); read-only line with pixel size from `inspectImage` cached by media id.
  - **Crop mode** (controller state `CanvasMode.crop` for exactly one selected, unlocked image): the overlay shows the whole source image faintly beyond the frame, the frame with 8 handles, dragging inside pans the crop, handles resize the frame; the gesture commits once as `Crop Image` writing `Prop.crop` and `Prop.size`/`Prop.position`; entering crop mode on other selections is disabled.

- [ ] **Step 1: Write failing tests**

```dart
test('panCrop stays inside the unit square', () {});
test('resizeCrop never goes below 5% and keeps displayed scale', () {});
testWidgets('mask popup writes a ShapePath mask and None removes it', (t) async {});
testWidgets('crop mode pans and resizes the frame; one Crop Image step on commit', (t) async {});
testWidgets('Esc leaves crop mode without edits', (t) async {});
testWidgets('Reset restores the full crop and aspect ratio', (t) async {});
testWidgets('description commits on blur once', (t) async {});
testWidgets('crop is disabled for locked or multiple selection', (t) async {});
```

- [ ] **Step 2:** `flutter test test/shell/inspector/image_panel_test.dart test/canvas` → FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the tests, full `flutter test`, `flutter analyze` → PASS.
- [ ] **Step 5:** Commit: `feat(app): Image inspector with masks and non-destructive crop`

---

### Task 19: Plain window shell for Windows and Linux

**Files:**
- Create: `lib/shell/window_shell.dart`, `lib/shell/macos_shell.dart`, `lib/shell/plain_shell.dart`
- Modify: `lib/shell/editor_window.dart`, `lib/shell/toolbar.dart`, `lib/main.dart`, `lib/app/app.dart`, `linux/runner/my_application.cc`, `windows/runner/main.cpp` (title and default size only)
- Test: `test/shell/plain_shell_test.dart`, `test/shell/shell_selection_test.dart`, `test/app/native_plugin_isolation_test.dart`

**Interfaces:**
- Produces:
  - `abstract interface class WindowShell { Widget build(BuildContext context, ShellParts parts); }` with `final class ShellParts { final Widget navigator, canvasColumn, inspector; final PanelState panels; final String title; final List<ToolbarEntry> toolbar; }` and `enum ToolbarKind { button, pulldown, spacer, modeToggle }`; `ToolbarEntry` is a plain data description (label, icon, tooltip, enabled, onPressed, items) so the **toolbar is defined once** and rendered by each shell (`MacosToolbar` for macOS, a plain row for others). `FreenoteToolBar` (macOS) and `PlainToolbar` both consume `List<ToolbarEntry>` built by one function `buildToolbarEntries(AppState)`.
  - `WindowShell shellFor(TargetPlatform p)` — macOS → `MacosShell` (today's `MacosWindow`, `Sidebar`, `MacosScaffold`, `ToolBar`, unchanged behaviour); every other platform → `PlainShell`. `EditorWindow({WindowShell? shell})` takes an override so tests on a macOS host can build the plain shell.
  - `PlainShell` is built **only** from `widgets` and `macos_ui` widgets that do not use `macos_window_utils` (the implementer reads the macos_ui source to list which; `MacosWindow`, `Sidebar`, `MacosScaffold`, `ToolBar`, `MacosWindowScope`, `MacosWindowUtilsConfig` are forbidden in `plain_shell.dart`): a `Row` of a resizable navigator panel (120–320, drag divider), the centre column (a 44 px toolbar row with the title, toolbar buttons and mode toggle, then the canvas column), and the 260 px inspector, all with the same opaque colours; panel visibility follows `PanelState` (View menu and toolbar toggles work); the in-window menu bar sits above it as today.
  - `main.dart`: `MacosWindowUtilsConfig` stays macOS-only; nothing else imports a native macOS plugin on other platforms. Linux/Windows runner: window title `Freenote`, default size 1280×800 (title/size strings only, no logic).
  - Guard test `native_plugin_isolation_test.dart`: reads `lib/shell/plain_shell.dart` and every file it imports under `lib/shell/` and asserts none references `MacosWindow`, `Sidebar(`, `MacosScaffold`, `ToolBar(`, `MacosWindowScope`, `macos_window_utils`, `macos_secure_bookmarks`, or `MethodChannel('org.getdown.freenote/file_writer')`.

- [ ] **Step 1: Write failing tests**

```dart
test('shellFor picks MacosShell on macOS and PlainShell elsewhere', () {});
testWidgets('plain shell shows navigator, canvas, inspector and toolbar entries', (t) async {});
testWidgets('plain shell toolbar runs the same commands and respects disabled state', (t) async {});
testWidgets('View menu toggles hide and show navigator, inspector, notes in the plain shell', (t) async {});
testWidgets('navigator divider resizes within 120..320', (t) async {});
testWidgets('plain shell runs the whole editing flow under linux and windows platform overrides', (t) async { /* new → insert text → move → undo */ });
test('plain_shell.dart and its imports use no native-plugin-backed widget', () {});
test('toolbar entries are defined once and identical for both shells', () {});
```

- [ ] **Step 2:** `flutter test test/shell test/app` → FAIL.
- [ ] **Step 3:** Implement. Keep macOS behaviour byte-for-byte: the existing editor-window tests must pass unchanged against `MacosShell`.
- [ ] **Step 4:** `flutter test` (full), `flutter analyze`, `flutter build macos --debug`, `flutter test integration_test -d macos` → PASS.
- [ ] **Step 5:** Commit: `feat(app): plain window shell for Windows and Linux`

---

### Task 20: CI for Linux, Windows and macOS, and portability hardening

**Files:**
- Create: `.github/workflows/ci.yml`
- Modify: tests that use POSIX-only APIs (`chmod`, `Directory.systemTemp` assumptions), `README.md`, any `Platform.pathSeparator` assumptions found by the scan
- Test: `test/app/portability_test.dart`

**Interfaces:**
- Produces:
  - Workflow `CI` on push and pull request with jobs: **analyze-test** (ubuntu-latest: pin Flutter 3.50.1 stable with `subosito/flutter-action` — check the action's current major and that the version string exists, pin both; `flutter pub get`, `dart format --set-exit-if-changed .`, `flutter analyze`, `flutter test`, and `dart test` in `packages/freenote_core`); **build-linux** (ubuntu-latest: install `clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev`, `flutter build linux --release`, then `xvfb-run flutter test integration_test -d linux` for a smoke subset); **build-windows** (windows-latest: `flutter build windows --release`, `flutter test`); **macos** (macos-latest: `flutter build macos --release`, `flutter test integration_test -d macos`). Actions are pinned by commit-SHA or exact major as the implementer verifies; no secrets, no deploy, read-only permissions.
  - Portability fixes: tests that depend on POSIX file modes are skipped on Windows with a reason (`skip: Platform.isWindows ? 'POSIX permissions' : false`); path handling in `lib/` uses `package:path`; the integration test selects the right device per OS; `README.md` gets a "Platforms" section: macOS is the reference platform; Windows and Linux build in CI; list what has **not** been hand-tested.
  - `test/app/portability_test.dart` scans `lib/` for `'/'`-joined path literals and `Platform.isMacOS`-only branches without fallback (a short allow-list for the existing guarded ones in `main.dart`).

- [ ] **Step 1: Write failing test** — the portability scan fails because of at least one violation to fix, or is added with the current allow-list and asserts the scan itself works on a seeded bad snippet.
- [ ] **Step 2:** `flutter test test/app/portability_test.dart` → FAIL.
- [ ] **Step 3:** Write the workflow and fix findings. Validate the YAML locally (`ruby -ryaml -e` or `python3 -c yaml.safe_load`) and run `flutter test` locally to prove the skips do not change macOS results. **Say plainly in the report that the workflow has not run** (nothing is pushed here) and what the first CI run is expected to reveal.
- [ ] **Step 4:** `flutter test`, `flutter analyze` → PASS.
- [ ] **Step 5:** Commit: `ci: build and test on Linux, Windows and macOS; portability fixes`

---

### Task 21: End-to-end flow and README

**Files:**
- Modify: `integration_test/app_flow_test.dart` (or add `integration_test/canvas_flow_test.dart`), `README.md`, `test/support/images.dart`
- Test: the integration tests themselves

**Interfaces:**
- Consumes: everything above; `createServices` seam and fakes as in plan 2 (`FakeFileDialogs.imageAnswers`).
- Produces integration tests (real macOS app, temp dirs, isolated prefs):

- [ ] **Step 1: Write the failing integration tests**

```dart
testWidgets('insert text, type, move, group, undo and redo', (t) async {
  // New deck → toolbar Text → type 'Hello 👋' → Esc → drag it → insert shape → select both (Cmd+A on canvas)
  // → Group (Alt+Cmd+G) → Cmd+Z removes the group → Cmd+Shift+Z restores it; title shows '— Edited'
});
testWidgets('insert image from the picker, save, reopen from recents', (t) async {
  // FakeFileDialogs.imageAnswers: tiny PNG → Insert Image → Cmd+S → close → reopen → image object present, media entry present
});
testWidgets('interrupted gesture leaves the document untouched', (t) async {
  // press on an object, move, press Escape → geometry unchanged, not dirty beyond the prior state, undo stack unchanged
});
testWidgets('copy and paste between slides and between decks', (t) async {});
testWidgets('crash recovery keeps objects', (t) async { /* insert objects, rebuild app without saving → recovered deck has them */ });
```

- [ ] **Step 2:** `flutter test integration_test -d macos` → FAIL.
- [ ] **Step 3:** Fix whatever the real app exposes (report each real bug found and fixed with its test). Update `README.md` (features now: text, shapes, images, groups; Windows/Linux status).
- [ ] **Step 4:** Run: `flutter test integration_test -d macos` → PASS (3 consecutive runs); `flutter test`, `dart test` (core), `flutter analyze`, `dart format`, `flutter build macos --release`.
- [ ] **Step 5:** Commit: `test: end-to-end canvas editing flow; update README`
