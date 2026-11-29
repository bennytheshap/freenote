# Freenote App Shell & macOS-Style Window Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the Flutter scaffold into a working Keynote-style editor
window around `freenote_core`. The window has a toolbar, slide navigator,
canvas viewport, inspector and presenter-notes pane. It supports
new/open/save, autosave, crash recovery, recent files, deep undo/redo,
Keynote's menus and shortcuts, and a notarizable sandboxed macOS build.

**Architecture:** One `DocumentSession` (a `ChangeNotifier`) owns a document's
`DocStore`, `DocumentEditor`, `UndoManager`, cached `Presentation`
projection, selection, path and dirty state. Every UI edit goes through
`session.edit(label, body)`, so undo, autosave and repaint all come from one
place. App-level services (file dialogs, document I/O, autosave, recent
files) are plain Dart classes behind interfaces, injected through an
`InheritedWidget` (`FreenoteScope`), so widget tests swap in fakes. One
command table (`FreenoteCommands`) feeds the macOS `PlatformMenuBar`, the
in-window menu bar on Windows/Linux, keyboard shortcuts and toolbar
buttons. The window is built from `macos_ui` (`MacosWindow`, `Sidebar`,
`MacosScaffold`, `ToolBar`, `ResizablePane`). Only the canvas and thumbnails
are custom, and in this plan they draw only the slide background. Plan 3
fills in object rendering.

**Tech Stack:** Flutter 3.50.1 / Dart ^3.14. New deps: `macos_ui` ^2.2.2 (MIT),
`file_selector` ^1.1.0 (BSD-3), `shared_preferences` ^2.5.6 (BSD-3),
`path_provider` ^2.1.6 (BSD-3), `macos_secure_bookmarks` ^0.3.0 (Apache-2.0),
`lucide_icons_flutter` ^4.0.5 (MIT/ISC), `path`. Dev: `integration_test` (SDK).
Bundled font: Inter (OFL-1.1). State management: `ChangeNotifier` +
`ListenableBuilder`, with no state-management package.

**Spec:** `docs/superpowers/specs/2026-11-28-freenote-requirements-design.md`
(§3 constraints, §6 design qualities 2, 9, 10; P0.1, P0.2, P0.4, P0.5, P0.6,
P0.7, P0.20, P0.27 UI). Builds on plan 1:
`docs/superpowers/plans/2026-11-28-freenote-core-document-model.md` and the
code in `packages/freenote_core` (see its `README.md`).

**This is plan 2 of the P0 series.** Out of scope here, and where each goes:

- Object rendering, selection and editing on the canvas, and copy/paste
  between decks: plan 3.
- The theme chooser (P0.3), layouts and the inspector's style panels: plan 4.
- The Animate inspector's contents: plan 5.
- Play, the presenter display and the toolbar's Play button: plan 6.
- Export to PDF and the File ▸ Export To menu: plan 7.
- **Deferred, with owner sign-off needed:** P0.20 *indenting slides into
  collapsible groups* (it needs a new slide property in the core format;
  proposed for plan 3). Opening `.freenote` files by double-clicking them in
  Finder. Several windows/documents open at once: P0 has one window with one
  document, and New/Open replace it after saving.

## Global Constraints

- Flutter stable 3.50.x, Dart `^3.14.0`. `packages/freenote_core` must not
  import `package:flutter`.
- Apache-2.0. Every dependency must be permissive (MIT/BSD/Apache/ISC; the
  Inter font is OFL-1.1). No GPL. Check each new dependency's licence on
  pub.dev before adding it.
- **Look: classic flat Keynote** (opaque macOS 13–15 era), not macOS 26
  "Liquid Glass". No translucent/vibrancy sidebars: give every `Sidebar` an
  opaque `decoration` and use no `NSVisualEffectView` materials.
- **Prefer existing widgets** (`macos_ui`, `widgets`, Cupertino). Custom
  widgets only for the canvas and thumbnails. Remove the scaffold's
  `material_ui` dependency, and import no `package:flutter/material.dart`
  anywhere in `lib/`.
- **Same Keynote look on all platforms.** The only per-OS differences are
  that the menu bar is native on macOS and in-window elsewhere, and that
  shortcuts use Cmd on macOS and Ctrl elsewhere.
- **No SF Symbols, no SF Pro.** All UI text uses the bundled Inter. All icons
  go through `FreenoteIcons` (Task 1), which wraps Lucide.
- All file I/O works under the macOS App Sandbox: user-selected files only,
  security-scoped bookmarks for recent files, app-container paths for
  autosave.
- App id `org.getdown.freenote`, display name `Freenote`, document extension
  `freenote`.
- Every feature is tested: a unit or widget test per task, plus the
  `integration_test` flow in Task 14.
- Before every commit: `flutter analyze` clean at the root, `dart format`
  applied, `flutter test` passing (and `dart test` in
  `packages/freenote_core` when it changed).

## Review Focus

1. **Save fails** (read-only folder, disk full, sandbox access lost). Show an
   alert naming the file and the reason. The document stays dirty, the file
   on disk is unchanged, and autosave retries on the next change. *(Task 11
   test `failed save keeps document dirty and file intact`; Task 12 test
   `autosave failure is reported once and retried`.)*
2. **Opening a corrupt or newer-major file.** Show an alert with the core's
   message ("Not a readable ZIP…", "file is format 2.0…"). The document that
   was already open stays open and untouched. *(Task 11 test
   `open of a bad file shows alert and keeps current document`.)*
3. **A recent file that was moved, deleted, or whose bookmark went stale.**
   Choosing it shows "“Name” can't be found." and removes it from Open
   Recent. There is no crash, and the current document is unchanged. *(Task 13
   test `missing recent file is reported and removed`.)*
4. **Quitting or closing while notes are mid-edit or an autosave is
   pending.** The typed notes are committed and written before the app
   exits. An untitled deck with content asks Keep / Delete / Cancel. *(Task
   10 test `notes commit on focus loss and flush`; Task 12 tests
   `quit flushes notes and pending autosave`,
   `closing untitled deck with content asks`.)*
5. **Undo/redo that removes the selected slide** (undo of New Slide, redo of
   Delete), and deleting the last slide. The selection moves to the nearest
   remaining slide, or becomes empty with the canvas showing its empty
   state. No dangling ids and no exceptions. *(Task 3 test
   `selection falls back when selected slide disappears`; Task 4 test
   `deleting every slide leaves an empty, valid deck`.)*

---

## File Structure

```
pubspec.yaml                                  (modify: deps, fonts, assets)
assets/fonts/Inter/{Inter-Regular,Inter-Medium,Inter-SemiBold,Inter-Bold}.ttf, OFL.txt
lib/main.dart                                 bootstrap (window config, services, runApp)
lib/app/app.dart                              FreenoteApp: MacosApp + menus + home
lib/app/theme.dart                            FreenoteTheme (MacosThemeData, tokens)
lib/app/icons.dart                            FreenoteIcons (Lucide indirection)
lib/app/scope.dart                            FreenoteScope (InheritedWidget), AppServices
lib/app/app_state.dart                        AppState: current session, open/new/close flows
lib/document/document_session.dart            DocumentSession
lib/document/selection.dart                   Selection types
lib/document/slide_commands.dart              extension SlideCommands on DocumentSession
lib/document/document_io.dart                 DocumentIo (open/save via FormatRegistry)
lib/document/file_dialogs.dart                FileDialogs interface + file_selector impl
lib/document/autosave.dart                    Autosaver, RecoveryStore
lib/document/recent_files.dart                RecentFiles, BookmarkStore (+ macOS impl)
lib/commands/commands.dart                    CommandId, FreenoteCommands (enabled/run/shortcut)
lib/commands/menus.dart                       buildMenus → PlatformMenuBar | MenuBar
lib/shell/editor_window.dart                  MacosWindow layout, panel visibility
lib/shell/start_view.dart                     no-document view (New / Open / recents)
lib/shell/toolbar.dart                        ToolBar contents
lib/shell/canvas/canvas_viewport.dart         zoom/fit, grey overflow, scroll
lib/shell/canvas/slide_view.dart              SlideView (background-only renderer in P0 plan 2)
lib/shell/navigator/slide_navigator.dart      list, selection, reorder, keyboard
lib/shell/navigator/slide_thumbnail.dart      thumbnail tile
lib/shell/inspector/inspector.dart            Format/Animate/Document modes; tabs by selection
lib/shell/inspector/document_inspector.dart   slide size (Wide/Standard)
lib/shell/inspector/slide_inspector.dart      Skip slide
lib/shell/notes/notes_pane.dart               presenter notes editor
lib/shell/alerts.dart                         showErrorAlert, showFidelitySheet, keep/delete sheet
packages/freenote_core/lib/src/model/seed.dart   (modify: seedSlide)
packages/freenote_core/lib/src/model/values.dart (modify: Text plain-text helpers)
macos/Runner/{DebugProfile,Release}.entitlements, Info.plist, MainFlutterWindow.swift (modify)
test/...                                      mirrors lib/
integration_test/app_flow_test.dart
```

---

### Task 1: App scaffold — dependencies, theme, Inter, icons

**Files:**
- Modify: `pubspec.yaml`, `lib/main.dart`, `analysis_options.yaml`
  (add `lints` rule `depend_on_referenced_packages`)
- Create: `lib/app/app.dart`, `lib/app/theme.dart`, `lib/app/icons.dart`,
  `assets/fonts/Inter/*`
- Test: `test/app/theme_test.dart`, `test/app/no_material_test.dart`

**Interfaces:**
- Produces:
  - `abstract final class FreenoteTheme { static const fontFamily = 'Inter'; static MacosThemeData light(); static const canvasBackground = Color(0xFFD9D9D9); static const navigatorBackground = Color(0xFFF2F2F2); static const inspectorBackground = Color(0xFFF7F7F7); static const selectionAccent = Color(0xFF2F7CF6); }`.
    `light()` sets `typography` to Inter for every style, and sets
    `brightness: Brightness.light`. P0 is light only.
  - `abstract final class FreenoteIcons { static const IconData addSlide, view, zoom, format, animate, document, notes, play, sidebarLeft, sidebarRight; }`.
    Every value comes from `LucideIcons`. No other file imports Lucide.
  - `class FreenoteApp extends StatelessWidget { const FreenoteApp({super.key, required this.home}); final Widget home; }`.
    It wraps `MacosApp(theme: FreenoteTheme.light(), themeMode: ThemeMode.light, debugShowCheckedModeBanner: false, title: 'Freenote')`.
    Menus and services are added in later tasks.

- [ ] **Step 1:** Replace `material_ui` and `uses-material-design` with the
  deps listed in Tech Stack. Run `flutter pub get`. Check each package's
  licence on pub.dev. Download Inter (static TTFs, weights 400/500/600/700)
  from the official `rsms/inter` GitHub release into `assets/fonts/Inter/`
  together with its `OFL.txt`, and declare the family `Inter` in `pubspec.yaml`.
- [ ] **Step 2: Write failing tests**

```dart
testWidgets('app uses Inter, light, flat theme', (t) async {
  await t.pumpWidget(const FreenoteApp(home: Text('x')));
  final theme = MacosTheme.of(t.element(find.text('x')));
  expect(theme.brightness, Brightness.light);
  expect(theme.typography.body.fontFamily, 'Inter');
  expect(theme.typography.headline.fontFamily, 'Inter');
});
test('lib/ never imports material', () {
  final hits = Directory('lib').listSync(recursive: true).whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .where((f) => f.readAsStringSync().contains('package:flutter/material.dart')
          || f.readAsStringSync().contains('package:material_ui/'));
  expect(hits.map((f) => f.path), isEmpty);
});
test('only icons.dart imports lucide', () { /* same scan for 'lucide_icons_flutter', allow lib/app/icons.dart */ });
```

- [ ] **Step 3:** Run `flutter test test/app`. Expect FAIL.
- [ ] **Step 4:** Implement `theme.dart`, `icons.dart` and `app.dart`. In
  `main.dart`, on macOS only (`Platform.isMacOS`), apply
  `MacosWindowUtilsConfig(toolbarStyle: NSWindowToolbarStyle.unified).apply()`
  before `runApp`, then run `FreenoteApp(home: MacosWindow(child: Center(child: Text('Freenote'))))`.
- [ ] **Step 5:** Run `flutter test` and `flutter analyze`. Expect PASS. Run
  `flutter run -d macos` once and check the window opens with an opaque
  title bar and Inter text.
- [ ] **Step 6:** Commit: `feat(app): macos_ui shell scaffold with Inter and Lucide`

---

### Task 2: Core additions — seed one slide, plain-text notes

**Files:**
- Modify: `packages/freenote_core/lib/src/model/seed.dart`, `packages/freenote_core/lib/src/model/values.dart`
- Test: `packages/freenote_core/test/model/seed_test.dart`, `packages/freenote_core/test/model/text_plain_test.dart`

**Interfaces:**
- Consumes: `TxBuilder`, `seedPresentation`'s private `_seedObjects`.
- Produces:
  - `ObjectId seedSlide(TxBuilder tx, Slide slide, {int? index, bool freshIds = true})`.
    It creates the slide under `kPresentationId`/`ListName.slides` at
    `index` (null means append), including all of its contents. With
    `freshIds`, the slide and every object, groups' children included, get
    new ids. `unknown` maps are copied unchanged. Returns the new slide id.
    `seedPresentation` uses it internally with `freshIds: false`.
  - `Text.fromPlainText(String s, {Text? styleFrom})`. Splits on `\n` into
    paragraphs, one run each. Paragraph *i* copies `ParagraphProperties` from
    `styleFrom.paragraphs[min(i, last)]` and `CharacterProperties` from that
    paragraph's first run. Without `styleFrom` it uses defaults.
    `Text.fromPlainText('')` is `Text([])`.
  - `String get plainText` on `Text`: the paragraphs' run texts joined, with
    paragraphs joined by `\n`.

- [ ] **Step 1: Write failing tests**

```dart
test('seedSlide with fresh ids duplicates contents under new ids', () {
  // seed fixture presentation; tx: seedSlide(tx, p.slides[0], index: 1)
  // → slides.length +1; slides[1] equals slides[0] after mapping ids;
  //   no id of slides[1] (incl. nested group children) appears in slides[0]
});
test('seedPresentation still round-trips', () { /* existing identity test unchanged */ });
test('plainText round-trip', () {
  expect(Text.fromPlainText('a\nb').plainText, 'a\nb');
  expect(Text.fromPlainText('').paragraphs, isEmpty);
  expect(Text.fromPlainText('👋 مرحبا\n你好').plainText, '👋 مرحبا\n你好');
});
test('fromPlainText keeps style of styleFrom', () {
  // styleFrom: one paragraph, run with font_size 18, bold → each new run has font_size 18, bold
});
```

- [ ] **Step 2:** Run `cd packages/freenote_core && dart test test/model`. Expect FAIL.
- [ ] **Step 3:** Implement both. Export `seedSlide` (it lives in `seed.dart`,
  which is already exported).
- [ ] **Step 4:** Run `dart test`, `dart analyze` and `dart format --set-exit-if-changed .`. Expect PASS.
- [ ] **Step 5:** Commit: `feat(core): seedSlide with fresh ids and plain-text helpers`

---

### Task 3: DocumentSession and Selection

**Files:**
- Create: `lib/document/document_session.dart`, `lib/document/selection.dart`
- Test: `test/document/document_session_test.dart`

**Interfaces:**
- Consumes: `DocStore`, `DocumentEditor`, `UndoManager`, `LamportClock`,
  `newActorId`, `projectPresentation`, `seedPresentation`, `FreenoteDocument`
  (core).
- Produces:
  - `sealed class Selection { const Selection(); }`, with variants:
    - `final class NoSelection extends Selection { const NoSelection(); }`
    - `final class SlideSelection extends Selection { SlideSelection(List<ObjectId> slides, {ObjectId? focus}); final List<ObjectId> slides; final ObjectId focus; }`.
      `slides` is in deck order and non-empty. `focus` defaults to the last
      id and must be in `slides`. Has value `==`.
    - `final class ObjectSelection extends Selection { ObjectSelection(this.slide, Set<ObjectId> objects); final ObjectId slide; final Set<ObjectId> objects; }`.
      Defined here for plan 3; nothing in this plan creates one.
  - `final class DocumentSession extends ChangeNotifier`:
    - `DocumentSession(FreenoteDocument document, {String? path, ActorId? actor})`.
      Selects the first slide if there is one.
    - `factory DocumentSession.untitled({ActorId? actor})`. Contents:
      `Presentation()` plus one empty slide, seeded in a transaction that is
      **not** recorded for undo, with `isDirty == false`.
    - Getters: `DocumentEditor editor`, `UndoManager undo`,
      `Presentation presentation` (cached; recomputed when the store's
      listener fires), `String? path`, `String displayName` (basename without
      `.freenote`, or `'Untitled'`), `bool isDirty`, `int revision`,
      `Selection selection`, `ObjectId? focusedSlide` (the `SlideSelection`
      focus or the `ObjectSelection` slide, else null),
      `Map<String, Uint8List> media`, `Map<String, Uint8List> extraEntries`.
    - `Transaction edit(String label, void Function(TxBuilder tx) body)`:
      runs `editor.transact`, bumps `revision` when ops is non-empty, and
      notifies.
    - `bool undoLast()` / `bool redoLast()`: return false when nothing
      happened. They bump `revision` and notify.
    - `void select(Selection s)`
    - `FreenoteDocument toDocument()`
    - `void markSaved({required String path, required int revision})`: sets
      `path`. `isDirty` becomes `this.revision != revision`, so edits made
      during a save keep the document dirty.
    - `void dispose()`: removes the store listener.

**Semantics (decided):** `isDirty` is `revision != savedRevision`. An
untitled session starts with `savedRevision = revision = 0`. After every
store change the session **reconciles the selection**, dropping ids that are
no longer live slides (a slide whose node is missing or deleted). If a
`SlideSelection` becomes empty, the session selects the live slide at
`min(previousFocusIndex, slideCount - 1)`, or `NoSelection` when there are no
slides. The session remembers the focus index from the last
reconciliation.

- [ ] **Step 1: Write failing tests**

```dart
test('untitled has one slide, is clean, nothing to undo', () {
  final s = DocumentSession.untitled();
  expect(s.presentation.slides, hasLength(1));
  expect(s.isDirty, isFalse); expect(s.undo.canUndo, isFalse);
  expect(s.selection, SlideSelection([s.presentation.slides[0].id]));
});
test('edit makes dirty, notifies once, undo restores', () {
  // listen count; edit('Skip Slide', set is_skipped true) → count 1, dirty, presentation.slides[0].isSkipped
  // undoLast() → isSkipped false; undo.redoLabel == 'Skip Slide'
});
test('markSaved with an older revision stays dirty', () {
  // r = s.revision; edit(...); s.markSaved(path: '/x.freenote', revision: r) → isDirty true; displayName 'x'
});
test('selection falls back when selected slide disappears', () {
  // 3 slides, select slides[2]; edit delete slides[2] → selection == SlideSelection([slides[1]])
  // undo → slide 2 back, selection unchanged (slides[1]); delete all → NoSelection
});
test('remote ops reconcile selection too', () { /* editor.applyRemote(delete op) → selection updated */ });
```

- [ ] **Step 2:** Run `flutter test test/document/document_session_test.dart`. Expect FAIL.
- [ ] **Step 3:** Implement both files.
- [ ] **Step 4:** Run the test. Expect PASS.
- [ ] **Step 5:** Commit: `feat(app): DocumentSession with undo, dirty state and selection`

---

### Task 4: Slide commands

**Files:**
- Create: `lib/document/slide_commands.dart`
- Test: `test/document/slide_commands_test.dart`

**Interfaces:**
- Consumes: `DocumentSession`, `SlideSelection` (Task 3); `seedSlide` (Task 2).
- Produces `extension SlideCommands on DocumentSession`. Each method is one
  `edit` with the undo label shown:
  - `ObjectId newSlide()`, label `'New Slide'`. Inserts an empty slide
    after the focused slide (append if none) with the focused slide's
    `layout`, then selects it.
  - `List<ObjectId> duplicateSlides()`, label `'Duplicate Slide'`
    (`'Duplicate Slides'` when there are several). Each copy goes right
    after the last selected slide, keeping order. Uses
    `seedSlide(freshIds: true)` and selects the copies.
  - `void deleteSlides()`, label `'Delete Slide'` / `'Delete Slides'`.
    Deletes the selected slides. Selection follows Task 3's reconcile rule.
  - `void toggleSkip()`, label `'Skip Slide'` or `'Don't Skip Slide'`. If any
    selected slide is not skipped, all become skipped; otherwise all
    become unskipped.
  - `void moveSlides(List<ObjectId> ids, int toIndex)`, label
    `'Move Slide'` / `'Move Slides'`. `toIndex` is an insertion index in the
    current list, counted before removal (the `ReorderableList` convention).
    Keeps relative order.
  - `void setNotes(ObjectId slide, String plain)`, label
    `'Change Presenter Notes'`. Writes
    `Text.fromPlainText(plain, styleFrom: current)`, or null when `plain`
    is empty. Writes nothing if the plain text is unchanged.
  - `bool get canDeleteSlides`, `bool get canDuplicateSlides`: true when the
    selection is a `SlideSelection`.

- [ ] **Step 1: Write failing tests**

```dart
test('newSlide inserts after focus with its layout and selects it', () {});
test('duplicate of two slides inserts copies after the last, in order', () {
  // [a,b,c], select [a,c] → [a,b,c,a',c']; selection [a',c']; undo → [a,b,c]
});
test('toggleSkip mixed selection skips all; then unskips all', () {});
test('moveSlides uses ReorderableList index convention', () {
  // [a,b,c,d]: move [a] to 3 → [b,c,a,d]; move [d] to 0 → [d,b,c,a]; move [b,c] to 4 → [d,a,b,c]
});
test('setNotes is a no-op when text unchanged and null when empty', () {});
test('deleting every slide leaves an empty, valid deck', () {
  // select all, delete → slides empty, selection NoSelection; encodeFreenote(toDocument()) decodes; undo restores all
});
test('labels pluralise', () { /* undo.undoLabel == 'Delete Slides' for 2 */ });
```

- [ ] **Step 2:** Run `flutter test test/document/slide_commands_test.dart`. Expect FAIL.
- [ ] **Step 3:** Implement the extension.
- [ ] **Step 4:** Run the test. Expect PASS.
- [ ] **Step 5:** Commit: `feat(app): slide commands (new, duplicate, delete, skip, move, notes)`

---

### Task 5: Command table, menus and shortcuts

**Files:**
- Create: `lib/commands/commands.dart`, `lib/commands/menus.dart`, `lib/app/scope.dart`, `lib/app/app_state.dart` (skeleton here; Tasks 11–13 fill in its flows)
- Modify: `lib/app/app.dart`
- Test: `test/commands/commands_test.dart`, `test/commands/menus_test.dart`

**Interfaces:**
- Consumes: `DocumentSession`, `SlideCommands`.
- Produces:
  - `enum CommandId { newDocument, open, close, save, duplicate, saveAs, undo, redo, cut, copy, paste, delete, selectAll, newSlide, duplicateSlide, skipSlide, toggleNavigator, toggleInspector, toggleNotes, toggleToolbar, zoomIn, zoomOut, actualSize, zoomToFit, minimize, about, quit }`.
  - `final class AppState extends ChangeNotifier`:
    - `DocumentSession? get session`
    - `PanelState get panels`
    - `CanvasZoom get zoom`
    - `set zoom(CanvasZoom z)`
    - `double fitScale`: the viewport's current fit scale, 1.0 until Task 7
      reports one.
    - `void setPanels(PanelState p)`
    - `NotesController get notes` (Task 10 defines the class; until then
      a stub with an empty `flush()`).
    - Flow methods, stubbed until Tasks 11–13: `Future<void> newDocument()`,
      `open()`, `openPath(String)`, `close()`, `save()`, `saveAs()`,
      `duplicate()`.
  - `final class PanelState { final bool navigator, inspector, notes, toolbar; InspectorMode mode; PanelState copyWith(...); }`.
    Defaults: navigator, inspector and toolbar on; notes off; mode
    `InspectorMode.format`.
  - `enum InspectorMode { format, animate, document }`.
  - `sealed class CanvasZoom`, with variants `ZoomFit()` and
    `ZoomPercent(double scale)`.
    `const kZoomLevels = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0, 4.0];`.
  - `final class FreenoteCommands`:
    - `FreenoteCommands(AppState app)`
    - `bool isEnabled(CommandId id)`
    - `void run(CommandId id)`
    - `String label(CommandId id)`: for undo/redo this is
      `'Undo ${undoLabel}'`, or plain `'Undo'` when disabled.
    - `bool? isChecked(CommandId id)`: for the toggles.
    - `SingleActivator? shortcut(CommandId id, TargetPlatform p)`.
  - `class FreenoteScope extends InheritedNotifier<AppState>`, with
    `static AppState of(BuildContext)`, `static AppServices servicesOf(BuildContext)`.
    `AppServices` holds `FileDialogs`, `DocumentIo`, `Autosaver`, `RecentFiles`
    (from Tasks 11–13; until then a constructor with the ones that exist).
  - `Widget buildMenus({required FreenoteCommands commands, required TargetPlatform platform, required Widget child})`.
    On macOS it returns `PlatformMenuBar`. Elsewhere it returns a `Column`
    with `InWindowMenuBar` above `child`. `MenuBar` itself is material-only,
    so `InWindowMenuBar` is built from the widgets library's
    `RawMenuAnchorGroup` and `RawMenuAnchor`. It uses one anchor per
    top-level menu, rows styled with `MacosTheme` colors and Inter 13, and
    shortcut hints right-aligned. On both platforms `buildMenus` adds a
    `Shortcuts` + `Actions` pair built from the same table, so shortcuts
    work everywhere.

**Menu structure and shortcuts (decided; Keynote's).** `⌘` means Cmd on
macOS and Ctrl elsewhere.

| Menu | Items (shortcut) |
|---|---|
| Freenote | About Freenote · Hide (provided) · Quit Freenote ⌘Q (provided) |
| File | New ⌘N · Open… ⌘O · Open Recent ▸ (Task 13) · Close ⌘W · Save ⌘S · Duplicate ⇧⌘S · Save As… ⌥⇧⌘S |
| Edit | Undo ⌘Z · Redo ⇧⌘Z · Cut ⌘X · Copy ⌘C · Paste ⌘V · Delete ⌫ · Select All ⌘A |
| Slide | New Slide ⇧⌘N · Duplicate Slide ⌘D · Skip Slide (none) |
| View | Navigator (none) · Show/Hide Inspector ⌥⌘I · Show/Hide Presenter Notes (none) · Show/Hide Toolbar ⌥⌘T · Zoom In ⇧⌘. (⌘>) · Zoom Out ⇧⌘, (⌘<) · Actual Size ⌘0 · Zoom to Fit ⇧⌘0 |
| Window | Minimize ⌘M (provided on macOS) |
| Help | (empty in P0) |

Cut, Copy, Paste and Select All dispatch the standard intents
(`CopySelectionTextIntent`, `PasteTextIntent`, `SelectAllTextIntent`) to the
focused widget, so they work in the notes field. In the navigator, Select
All selects every slide, and Delete calls `deleteSlides`. Slide clipboard
operations are plan 3.

- [ ] **Step 1: Write failing tests**

```dart
test('shortcuts use meta on macOS and control elsewhere', () {
  final c = FreenoteCommands(AppState.forTest(DocumentSession.untitled()));
  expect(c.shortcut(CommandId.save, TargetPlatform.macOS), const SingleActivator(LogicalKeyboardKey.keyS, meta: true));
  expect(c.shortcut(CommandId.save, TargetPlatform.linux), const SingleActivator(LogicalKeyboardKey.keyS, control: true));
  expect(c.shortcut(CommandId.saveAs, TargetPlatform.macOS), const SingleActivator(LogicalKeyboardKey.keyS, meta: true, shift: true, alt: true));
});
test('undo label and enablement follow the session', () {
  // fresh: isEnabled(undo) false, label 'Undo'; after newSlide: true, 'Undo New Slide'
});
test('no session disables document commands', () { /* save, newSlide, undo disabled; newDocument, open enabled */ });
test('zoomIn steps through kZoomLevels from fit', () {
  // fit scale 0.6 (given) → zoomIn → 0.75; at 4.0 zoomIn disabled
});
testWidgets('Cmd+Shift+N adds a slide on macOS', (t) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.macOS; /* pump buildMenus; sendKeyEvent combo → slides 2 */
});
testWidgets('in-window menu bar appears on Linux, not on macOS', (t) async {});
testWidgets('Edit ▸ Undo label updates', (t) async { /* PlatformMenuBar menus contain 'Undo New Slide' */ });
```

- [ ] **Step 2:** Run `flutter test test/commands`. Expect FAIL.
- [ ] **Step 3:** Implement the files. `AppState.forTest(DocumentSession?)` is a
  `@visibleForTesting` constructor with fake services. Zoom In from
  `ZoomFit` goes to the smallest `kZoomLevels` value greater than
  `fitScale`. Zoom Out goes to the largest value smaller than it.
- [ ] **Step 4:** Run the tests. Expect PASS.
- [ ] **Step 5:** Commit: `feat(app): command table, Keynote menus and shortcuts`

---

### Task 6: Editor window layout

**Files:**
- Create: `lib/shell/editor_window.dart`, `lib/shell/toolbar.dart`, `lib/shell/start_view.dart`
- Modify: `lib/main.dart`, `lib/app/app.dart` (home = `EditorWindow` when there is a session, else `StartView`)
- Test: `test/shell/editor_window_test.dart`

**Interfaces:**
- Consumes: `AppState`, `PanelState`, `FreenoteCommands` (Task 5).
- Produces:
  - `class EditorWindow extends StatelessWidget`. It builds:

```
MacosWindow(
  sidebar: Sidebar(minWidth: 120, startWidth: 180, maxWidth: 320, isResizable: true,
                   shownByDefault: panels.navigator, decoration: opaque navigatorBackground,
                   builder: → SlideNavigator (Task 8)),
  endSidebar: Sidebar(minWidth: 260, startWidth: 260, maxWidth: 260, isResizable: false,
                      shownByDefault: panels.inspector, decoration: opaque inspectorBackground,
                      builder: → Inspector (Task 9)),
  child: MacosScaffold(
    toolBar: panels.toolbar ? FreenoteToolBar(...) : null,
    children: [ ContentArea(builder: → Column[ Expanded(CanvasViewport (Task 7)),
                                               if (panels.notes) NotesPane (Task 10) ]) ]))
```

    The notes pane sits below the canvas behind a draggable divider. Its
    default height is 140 px. Its minimum is 80 px and its maximum is 50% of
    the content height. It sits inside `ContentArea`, because `MacosScaffold` puts
    `ResizablePane`s beside the content, not below it.
    The sidebar toggles call `MacosWindowScope.of(context).toggleSidebar()` /
    `toggleEndSidebar()` from inside a `Builder`, and `PanelState` mirrors them.
  - `FreenoteToolBar` items, left to right (Keynote order, P0 subset):
    - View (pulldown: Navigator, Slide Only)
    - Zoom (pulldown: Fit, then each `kZoomLevels` value as a percentage)
    - Add Slide (`newSlide`)
    - flexible space
    - Format, Animate and Document as a three-way toggle that sets
      `panels.mode`. Clicking the active mode hides the inspector (Keynote
      behavior). Clicking another mode shows it.

    The title is `session.displayName`, with a trailing ` — Edited` when it
    is dirty.
  - `StartView`: centred **New** and **Open…** buttons (`PushButton`) and a
    list of recent files (Task 13 supplies them; empty until then).

- [ ] **Step 1: Write failing tests**

```dart
testWidgets('window shows navigator, canvas, inspector; notes hidden by default', (t) async {});
testWidgets('toggling inspector via View menu command hides end sidebar', (t) async {});
testWidgets('clicking the active inspector mode hides the inspector', (t) async {});
testWidgets('title shows Untitled — Edited after an edit', (t) async {});
testWidgets('no session shows StartView with New and Open', (t) async {});
testWidgets('notes divider drag resizes within limits', (t) async { /* drag up 1000px → height == 50% */ });
```

- [ ] **Step 2:** Run `flutter test test/shell/editor_window_test.dart`. Expect FAIL.
- [ ] **Step 3:** Implement. Until Tasks 7–10 land, `SlideNavigator`,
  `CanvasViewport`, `Inspector` and `NotesPane` are minimal widgets keyed
  `Key('navigator')` etc., which those tasks replace.
- [ ] **Step 4:** Run the tests. Expect PASS. Check by eye with `flutter run -d macos`.
- [ ] **Step 5:** Commit: `feat(app): Keynote-style editor window layout`

---

### Task 7: Canvas viewport and background-only SlideView

**Files:**
- Create: `lib/shell/canvas/canvas_viewport.dart`, `lib/shell/canvas/slide_view.dart`
- Test: `test/shell/canvas/canvas_viewport_test.dart`, `test/shell/canvas/slide_view_test.dart`

**Interfaces:**
- Consumes: `Presentation`, `Slide`, `Fill`, `ColorFill`, `GradientFill`
  (core); `AppState.zoom`, `AppState.fitScale` (Task 5).
- Produces:
  - `class SlideView extends StatelessWidget { const SlideView({super.key, required this.slide, required this.slideSize, this.scale = 1}); }`.
    Size is `slideSize * scale`. It paints the background: `ColorFill` as a
    solid color, `GradientFill` as a linear gradient at its angle, and
    `ImageFill` as a flat `Color(0xFFBDBDBD)` until plan 3. A slide with no
    background is white. Plan 3 adds a contents layer to this widget, so
    keep the background in its own `CustomPaint` child.
  - `double fitScale(Size2 slide, Size viewport, {double margin = 40})`
    returns `min((vw - 2m)/sw, (vh - 2m)/sh)`, clamped to at least 0.05.
  - `class CanvasViewport extends StatelessWidget`. It fills the area with
    `FreenoteTheme.canvasBackground` (the grey overflow) and centres the
    focused slide's `SlideView` with a 1px `Color(0x33000000)` shadow
    border. With `ZoomFit` the slide fits. With `ZoomPercent` it scrolls in
    both axes (nested `SingleChildScrollView`s, padding 40), keeping the
    slide centred when it is smaller than the viewport. It reports the
    current fit scale to `AppState.fitScale` after layout. With no focused
    slide it shows a centred hint: `'Click + to add a slide.'`

- [ ] **Step 1: Write failing tests**

```dart
test('fitScale', () {
  expect(fitScale((width: 1920, height: 1080), const Size(1040, 1000)), closeTo(0.5, 1e-9));
  expect(fitScale((width: 1920, height: 1080), const Size(10, 10)), 0.05);
});
testWidgets('fit centres slide at fit scale', (t) async {
  // viewport 1040×700 → SlideView size 960×540, centred
});
testWidgets('200% zoom scrolls and keeps size', (t) async { /* SlideView size 3840×2160; Scrollable present */ });
testWidgets('color background painted; none is white', (t) async { /* golden-free: find CustomPaint, check painter.background */ });
testWidgets('empty deck shows hint', (t) async {});
```

- [ ] **Step 2:** Run `flutter test test/shell/canvas`. Expect FAIL.
- [ ] **Step 3:** Implement. Expose the background painter as
  `SlideBackgroundPainter(Fill? fill)` with a public `fill` field, so tests
  can inspect it without golden files.
- [ ] **Step 4:** Run the tests. Expect PASS.
- [ ] **Step 5:** Commit: `feat(app): canvas viewport with zoom and fit`

---

### Task 8: Slide navigator

**Files:**
- Create: `lib/shell/navigator/slide_navigator.dart`, `lib/shell/navigator/slide_thumbnail.dart`
- Test: `test/shell/navigator/slide_navigator_test.dart`

**Interfaces:**
- Consumes: `SlideView` (Task 7); `SlideCommands`, `SlideSelection` (Tasks 3–4).
- Produces:
  - `class SlideNavigator extends StatelessWidget`. A `ReorderableList` (the
    widgets library, not material) of `SlideThumbnail`s, with width set by
    the sidebar.
  - `class SlideThumbnail`: slide number on the left (1-based over *all*
    slides, as in Keynote), a `SlideView` scaled to the available width, a
    selection ring of `FreenoteTheme.selectionAccent` 3px when selected, and
    the focus slide's ring drawn solid. A skipped slide is shown as a
    collapsed 8px-tall bar instead of a thumbnail (Keynote's look) and keeps
    its number.

**Interaction (decided, Keynote/Finder conventions):**
- Click selects one slide. ⌘-click toggles a slide. ⇧-click extends the
  selection from the focus to the clicked slide. ⌘ is Ctrl off macOS.
- ↑/↓ move the focus and select one slide. ⇧↑/⇧↓ extend the selection.
  Delete/Backspace call `deleteSlides`. Return calls `newSlide`. These only
  apply while the navigator has focus.
- Dragging any selected slide moves the whole selection
  (`moveSlides(selection, index)`). Dragging an unselected slide selects it
  first.
- The list scrolls to keep the focused slide visible when the selection
  changes.

- [ ] **Step 1: Write failing tests**

```dart
testWidgets('shows one thumbnail per slide with numbers', (t) async {});
testWidgets('click, cmd-click, shift-click selection', (t) async {
  // 5 slides: click s1 → [s1]; cmd-click s3 → [s1,s3] focus s3;
  // shift-click s4 → [s1,s3,s4] (range from focus added, existing kept); click s5 → [s5]
});
testWidgets('arrow keys move focus; Delete deletes selection', (t) async {});
testWidgets('drag reorders the whole selection, undoable', (t) async {
  // select [s1,s2], drag s1 below s4 → order [s3,s4,s1,s2,s5]; undo → original
});
testWidgets('skipped slide renders as collapsed bar keeping its number', (t) async {});
```

- [ ] **Step 2:** Run `flutter test test/shell/navigator`. Expect FAIL.
- [ ] **Step 3:** Implement. Drive reordering through
  `ReorderableDragStartListener` on the whole tile (`ReorderableDelayedDragStartListener` is not needed on desktop).
- [ ] **Step 4:** Run the tests. Expect PASS.
- [ ] **Step 5:** Commit: `feat(app): slide navigator with selection and drag reorder`

---

### Task 9: Inspector shell

**Files:**
- Create: `lib/shell/inspector/inspector.dart`, `lib/shell/inspector/document_inspector.dart`, `lib/shell/inspector/slide_inspector.dart`
- Test: `test/shell/inspector/inspector_test.dart`

**Interfaces:**
- Consumes: `PanelState.mode` (Task 5); `Selection`, `DocumentSession` (Task 3); `SlideCommands.toggleSkip` (Task 4).
- Produces:
  - `enum InspectorContext { none, slide, text, shape, image, multiple }`.
  - `InspectorContext inspectorContextFor(Selection s, Presentation p)`:
    `NoSelection` gives `none`. `SlideSelection` gives `slide`. An
    `ObjectSelection` of one object gives `text`, `shape` or `image` by its
    `CanvasObject` type, a `Group` gives `shape`, and several objects give
    `multiple`. Plan 3 is the first to produce object selections, but the
    mapping is defined and tested here.
  - `List<String> formatTabsFor(InspectorContext c)`, using Keynote's tab
    names:
    - `slide`: `['Slide']`
    - `text`: `['Style', 'Text', 'Arrange']`
    - `shape`: `['Style', 'Text', 'Arrange']`
    - `image`: `['Style', 'Image', 'Arrange']`
    - `multiple`: `['Style', 'Arrange']`
    - `none`: `[]`
  - `class Inspector extends StatelessWidget`. Its header is a segmented tab
    bar (`MacosSegmentedControl` or `MacosTabView`) for the current mode's
    tabs.
    - **Format** shows `formatTabsFor(context)`. The `Slide` tab body is
      `SlideInspector`. Every other tab body shows the panel name in
      secondary text, and plans 3–4 replace those bodies.
    - **Animate** has one tab, `'Animate'`, and the body text
      `'Select an object to add an animation, or select a slide to add a transition.'`
      (plan 5 replaces it).
    - **Document** has one tab, `'Document'`, with body `DocumentInspector`.
    - With `none`, Format shows `'Nothing selected.'`
  - `SlideInspector`: a "Skip slide" `MacosCheckbox` that calls `toggleSkip`.
    It is in the mixed state when some, but not all, of the selected slides
    are skipped.
  - `DocumentInspector`: a "Slide Size" `MacosPopupButton` with `Wide (16:9)`
    → 1920×1080 and `Standard (4:3)` → 1024×768. Any other size shows as
    `Custom` (read-only in P0). Selecting a size runs
    `session.edit('Change Slide Size', set kPresentationId slide_size)`.

- [ ] **Step 1: Write failing tests**

```dart
test('inspectorContextFor maps every selection kind', () {});
test('formatTabsFor matches Keynote tab names', () {});
testWidgets('Document mode changes slide size, undoable', (t) async {
  // choose Standard → presentation.slideSize == (1024,768); undo → (1920,1080)
});
testWidgets('Skip slide checkbox is mixed for mixed selection', (t) async {});
testWidgets('Animate mode shows placeholder text', (t) async {});
```

- [ ] **Step 2:** Run `flutter test test/shell/inspector`. Expect FAIL.
- [ ] **Step 3:** Implement. Keep the `Size2` presets as constants
  `kWideSlideSize` and `kStandardSlideSize` in `document_inspector.dart`. Plan
  4's theme chooser reuses them.
- [ ] **Step 4:** Run the tests. Expect PASS.
- [ ] **Step 5:** Commit: `feat(app): inspector with Format/Animate/Document modes`

---

### Task 10: Presenter notes pane

**Files:**
- Create: `lib/shell/notes/notes_pane.dart`
- Test: `test/shell/notes/notes_pane_test.dart`

**Interfaces:**
- Consumes: `SlideCommands.setNotes` (Task 4); `DocumentSession.focusedSlide`.
- Produces:
  - `class NotesPane extends StatefulWidget`. A multi-line `MacosTextField`
    (no border, Inter 14, placeholder `'Click to add notes'`) bound to the
    focused slide's `presenterNotes.plainText`.
  - `class NotesController`, owned by `AppState` so that quit can flush it:
    - `void Function()? pending`
    - `void flush()`: commits any uncommitted text now.

**Semantics (decided):**
- Typing does not create a transaction per keystroke. Text is committed with
  `setNotes` 750 ms after the last keystroke, on focus loss, when the focused
  slide changes (the text goes to the slide it was typed for), and on
  `flush()`. Each commit is one undo step, `'Change Presenter Notes'`.
- When the store changes from undo or a remote op and the field has no
  uncommitted text, the field shows the new value. If it does have
  uncommitted text, the typed text wins and is committed on the next
  trigger.

- [ ] **Step 1: Write failing tests**

```dart
testWidgets('typing commits once after 750 ms idle', (t) async {
  // enter 'hello' char by char with pumps of 100 ms; pump 750 ms → undo stack +1, notes 'hello'
});
testWidgets('notes commit on focus loss and flush', (t) async {
  // type 'x', immediately call notesController.flush() → committed without waiting
});
testWidgets('switching slides commits to the original slide', (t) async {});
testWidgets('undo updates the field', (t) async {});
testWidgets('unicode notes round-trip', (t) async { /* '👋 مرحبا\n你好' */ });
```

- [ ] **Step 2:** Run `flutter test test/shell/notes`. Expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the tests. Expect PASS.
- [ ] **Step 5:** Commit: `feat(app): presenter notes pane with coalesced undo`

---

### Task 11: Open, Save, Save As, Duplicate; error alerts; FidelityReport sheet

**Files:**
- Create: `lib/document/document_io.dart`, `lib/document/file_dialogs.dart`, `lib/shell/alerts.dart`
- Modify: `lib/app/app_state.dart` (fill in `open`, `openPath`, `save`, `saveAs`, `duplicate`, `newDocument`), `lib/app/scope.dart`
- Test: `test/document/document_io_test.dart`, `test/app/app_state_io_test.dart`, `test/shell/alerts_test.dart`

**Interfaces:**
- Consumes: `FormatRegistry.withBuiltIns()`, `FormatAdapter`, `FidelityReport`,
  `FreenoteFormatException`, `UnsupportedFormatVersion`, `writeFileAtomically`,
  `encodeFreenote`, `Op` (core); `DocumentSession` (Task 3).
- Produces:
  - `abstract interface class FileDialogs { Future<String?> pickOpen({required List<String> extensions}); Future<String?> pickSave({required String suggestedName}); }`.
    `FileSelectorDialogs` implements it with `openFile`/`getSaveLocation`
    using an `XTypeGroup(label: 'Freenote Presentation', extensions: ['freenote'], uniformTypeIdentifiers: ['org.getdown.freenote.document'])`.
    `pickSave` appends `.freenote` when it is missing.
  - `final class OpenResult { final FreenoteDocument document; final FidelityReport report; }`
  - `final class DocumentIoException implements Exception { final String fileName; final String reason; final bool saving; }`.
    `toString` returns `'“$fileName” couldn't be opened. $reason'`, or
    `'“$fileName” couldn't be saved. $reason'` when `saving`. The reason is
    the core exception's message, or the `FileSystemException`'s
    `osError?.message ?? message`.
  - `enum KeepChoice { delete, cancel, save }`
  - `abstract interface class AlertPresenter`. It lives in `AppServices`. The
    real implementation uses the sheets below; the test fake records each
    call and returns a scripted `KeepChoice`. Methods:
    - `Future<void> error(DocumentIoException e)`
    - `Future<void> notFound(String displayName)`: the message is
      `'“$displayName” can't be found.'`
    - `Future<void> fidelity(String fileName, FidelityReport r)`
    - `Future<KeepChoice> keepNewPresentation()` (Task 12's sheet)
  - `final class DocumentIo`:
    - `DocumentIo({FormatRegistry? registry, Future<void> Function(String, Uint8List) write = writeFileAtomically})`
    - `Future<OpenResult> open(String path, {required ActorId actor})`: picks
      the adapter by extension and maps core exceptions and I/O errors to
      `DocumentIoException`.
    - `Future<void> save(FreenoteDocument doc, String path)`: encodes in a
      background isolate via `Isolate.run`. Only plain data crosses: it
      sends `store.log`, `media` and `extraEntries`, rebuilds a `DocStore`
      from the log in the isolate, and calls `encodeFreenote` there. Then it
      writes with `write`, and maps failures to `DocumentIoException`.
  - `Future<void> showErrorAlert(BuildContext, DocumentIoException)`: a
    `MacosAlertDialog` with the app icon, the message and an OK button.
  - `Future<void> showFidelitySheet(BuildContext, String fileName, FidelityReport r)`:
    shown only when `!r.isLossless`. The title is
    `'Some content in “$fileName” was changed.'`, the body is `r.summary()`
    plus a disclosure list of each issue's message, and there is an OK
    button.
  - `AppState` flows:
    - `newDocument()`: saves the current document if dirty and saved;
      otherwise runs the keep/delete flow of Task 12. Then it creates
      `DocumentSession.untitled()`.
    - `open()`: `pickOpen`, then `openPath`.
    - `openPath(p)`: opens into a new session. On success it replaces the
      current session (after the same save rule as `newDocument`) and shows
      the fidelity sheet if needed. On failure it shows an alert and the
      current session is unchanged.
    - `save()`: on an untitled document calls `saveAs()`. Otherwise saves to
      `path` and then calls `markSaved(path, revisionAtStart)`.
    - `saveAs()`: `pickSave(displayName)`, then saves, then `markSaved`.
    - `duplicate()`: `pickSave('$displayName copy')`, writes a copy, and
      opens the copy as the current session. Keynote's Duplicate opens the
      copy.

- [ ] **Step 1: Write failing tests**

```dart
test('save then open round-trips the presentation and log', () async {
  // temp dir; DocumentIo().save(session.toDocument(), p); open(p) → projection equal, store.log length equal
});
test('open maps corrupt bytes to DocumentIoException', () async { /* random bytes file → reason contains 'Not a readable ZIP' */ });
test('open maps newer major to DocumentIoException', () async { /* reason contains '2.0' */ });
test('failed save keeps document dirty and file intact', () async {
  // existing v1 file; DocumentIo(write: (_, _) => throw FileSystemException('Read-only file system'));
  // appState.save() → alert shown (fake alert sink), session.isDirty true, file bytes == v1
});
testWidgets('open of a bad file shows alert and keeps current document', (t) async {});
testWidgets('fidelity sheet appears only for lossy imports', (t) async {
  // register FakeLossyAdapter (ext 'fake', returns 3× 'animation' simplified) → sheet text '3 animations simplified'
});
test('edits during save keep document dirty', () async {
  // slow fake write (Completer); edit during await; complete → isDirty true
});
test('saveAs appends .freenote and updates title', () async {});
```

- [ ] **Step 2:** Run `flutter test test/document/document_io_test.dart test/app test/shell/alerts_test.dart`. Expect FAIL.
- [ ] **Step 3:** Implement. `AppState` reports problems only through
  `AlertPresenter`, so it stays testable without a widget tree. The real
  presenter calls `showErrorAlert`/`showFidelitySheet` with the navigator
  context of `FreenoteApp`.
- [ ] **Step 4:** Run the tests. Expect PASS.
- [ ] **Step 5:** Commit: `feat(app): open/save/save-as/duplicate with error and fidelity UI`

---

### Task 12: Autosave, crash recovery, close and quit

**Files:**
- Create: `lib/document/autosave.dart`
- Modify: `lib/app/app_state.dart` (`close`, quit hook), `lib/main.dart` (recovery at launch), `lib/shell/alerts.dart` (keep/delete sheet)
- Test: `test/document/autosave_test.dart`, `test/app/app_state_close_test.dart`

**Interfaces:**
- Consumes: `DocumentIo.save` (Task 11); `NotesController.flush` (Task 10);
  `path_provider.getApplicationSupportDirectory`.
- Produces:
  - `final class RecoveryStore { RecoveryStore(Directory dir); String pathFor(String sessionId); Future<List<File>> pending(); Future<void> discard(String sessionId); }`.
    `dir` is `<app support>/Autosave/`. Files are named
    `<sessionId>.freenote`. `pending()` is newest first.
  - `DocumentSession` gains `final String sessionId`, set by a new optional
    constructor parameter `String? sessionId` that defaults to
    `newObjectId()`. Recovery passes the id taken from the file name.
  - `final class Autosaver`:
    - `Autosaver({required DocumentIo io, required RecoveryStore recovery, required AlertPresenter alerts, Duration idle = const Duration(seconds: 2), Duration maxDelay = const Duration(seconds: 30)})`
    - `void attach(DocumentSession s)`
    - `void detach()`
    - `Future<void> flush()`
    - `bool get hasPending`

**Semantics (decided):**
- After each change, an autosave happens `idle` after the last change, and
  at most `maxDelay` after the first unsaved change.
- A saved document autosaves to its own `path`, Keynote-style, and calls
  `markSaved`. An untitled document autosaves to `recovery.pathFor(sessionId)`
  and stays dirty, because it has no file of its own yet.
- One save runs at a time. Changes made during a save schedule another one.
- On failure the alert is shown **once** per failure streak. The next change
  retries, and a success resets the streak.
- Saving an untitled document to a real path, or closing it with Delete,
  calls `recovery.discard(sessionId)`.
- At launch, `main` checks `recovery.pending()`. If there is a file, it opens
  the newest as an untitled session (dirty, same `sessionId`) instead of the
  start view, and deletes any older recovery files.
- **Close (⌘W):** the app flushes notes, then:
  - A saved document is autosaved and closed.
  - An untitled document with no edits since creation is closed silently.
  - An untitled document with edits shows a sheet:
    `'Do you want to keep this new presentation?'` with buttons
    **Delete**, **Cancel** and **Save…**. Delete discards the recovery
    file. Save… runs `saveAs`, and the document closes only if that
    succeeds.

  After closing, the window shows `StartView`.
- **Quit:** `AppLifecycleListener(onExitRequested:)` runs the same close
  flow and returns `AppExitResponse.cancel` if the user cancels.

- [ ] **Step 1: Write failing tests** (use `fake_async`, or `t.pump(duration)` in widget tests)

```dart
test('saved document autosaves 2 s after last change', () { /* fake write records; edits at 0, 1, 2.5 s → one write at 4.5 s */ });
test('continuous editing autosaves within 30 s', () { /* edit every 1 s for 40 s → first write at 30 s */ });
test('untitled autosaves to recovery and stays dirty', () {});
test('autosave failure is reported once and retried', () {
  // write throws twice then succeeds; two edits → alerts.count == 1; third edit → write succeeds, dirty false
});
test('recovery restores newest untitled session at launch', () async {});
testWidgets('closing untitled deck with content asks', (t) async { /* Delete → StartView, recovery file gone; Cancel → still open */ });
testWidgets('quit flushes notes and pending autosave', (t) async {
  // saved doc; type notes; trigger onExitRequested → write contains the notes; response exit
});
```

- [ ] **Step 2:** Run `flutter test test/document/autosave_test.dart test/app/app_state_close_test.dart`. Expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the tests. Expect PASS.
- [ ] **Step 5:** Commit: `feat(app): autosave, crash recovery, close and quit flows`

---

### Task 13: Recent files with security-scoped bookmarks

**Files:**
- Create: `lib/document/recent_files.dart`
- Modify: `lib/commands/menus.dart` (File ▸ Open Recent), `lib/shell/start_view.dart`, `lib/app/app_state.dart`
- Test: `test/document/recent_files_test.dart`, `test/commands/open_recent_test.dart`

**Interfaces:**
- Consumes: `AppState.openPath` (Task 11); `shared_preferences`; `macos_secure_bookmarks`.
- Produces:
  - `abstract interface class BookmarkStore { Future<String?> create(String path); Future<ResolvedBookmark?> resolve(String bookmark); Future<void> release(String path); }`.
    `final class ResolvedBookmark { final String path; final bool stale; }`.
    - `MacBookmarkStore` uses `SecureBookmarks.bookmark(File)`,
      `resolveBookmark`, and
      `startAccessingSecurityScopedResource`/`stopAccessing…`.
    - `PlainPathBookmarkStore` is for Windows/Linux and tests. Its bookmark
      is the path itself, and `resolve` returns null if the file doesn't
      exist.
  - `final class RecentFile { final String path; final String bookmark; String get displayName; }`
  - `final class RecentFiles extends ChangeNotifier`:
    - `RecentFiles({required SharedPreferencesAsync prefs, required BookmarkStore bookmarks, int limit = 10})`
    - `List<RecentFile> get items`: most recent first.
    - `Future<void> load()`
    - `Future<void> add(String path)`: moves the path to the front,
      de-duplicates, and trims to `limit`.
    - `Future<String?> resolve(RecentFile f)`: starts access and returns the
      path. It refreshes the bookmark when stale. It returns null and
      removes the entry when the file can't be resolved or no longer
      exists.
    - `Future<void> clear()`
    - The prefs key is `'recent_files'`, stored as a JSON list of
      `{"path","bookmark"}`.
  - Every successful `openPath`, `saveAs` and `duplicate` calls
    `recents.add(path)`. The session's file keeps its security scope until
    the session closes, which calls `bookmarks.release(path)`.
  - File ▸ Open Recent lists `displayName`s, adds a separator, then
    **Clear Menu**. `StartView` lists the same items.

- [ ] **Step 1: Write failing tests**

```dart
test('add de-duplicates, orders newest first, trims to 10', () async {});
test('persists across instances', () async { /* SharedPreferencesAsyncPlatform in-memory fake */ });
test('stale bookmark is refreshed', () async { /* fake store resolve → stale true → create called; stored bookmark replaced */ });
testWidgets('missing recent file is reported and removed', (t) async {
  // recent path deleted on disk → choose it → alert '“Talk” can't be found.'; items no longer contain it; current session unchanged
});
testWidgets('Open Recent menu lists items and Clear Menu empties it', (t) async {});
```

- [ ] **Step 2:** Run `flutter test test/document/recent_files_test.dart test/commands/open_recent_test.dart`. Expect FAIL.
- [ ] **Step 3:** Implement. In `main.dart`, choose `MacBookmarkStore` on macOS
  and `PlainPathBookmarkStore` everywhere else.
- [ ] **Step 4:** Run the tests. Expect PASS.
- [ ] **Step 5:** Commit: `feat(app): recent files with security-scoped bookmarks`

---

### Task 14: macOS build configuration and end-to-end flow

**Files:**
- Modify: `macos/Runner/DebugProfile.entitlements`, `macos/Runner/Release.entitlements`,
  `macos/Runner/Info.plist`, `macos/Runner/Configs/AppInfo.xcconfig` (check the bundle id and name)
- Create: `integration_test/app_flow_test.dart`
- Modify: `README.md` (how to run, test and build; screenshot not needed)
- Test: `integration_test/app_flow_test.dart`

**Interfaces:**
- Consumes: everything above. `AppServices` is built in `main.dart` through
  `Future<AppServices> createServices({FileDialogs? dialogs})`, so the
  integration test can inject a `FakeFileDialogs` that returns paths in a
  temp directory.

**Decided configuration:**
- Both entitlement files contain:
  - `com.apple.security.app-sandbox` = true
  - `com.apple.security.files.user-selected.read-write` = true
  - `com.apple.security.files.bookmarks.app-scope` = true

  Keep `cs.allow-jit` and `network.server` in DebugProfile only (Flutter
  debugging needs them). Release gets no network entitlement.
- `Info.plist`:
  - `CFBundleDisplayName` = `Freenote`.
  - `UTExportedTypeDeclarations`: `org.getdown.freenote.document`, conforming
    to `public.data` and `public.composite-content`, tag extension
    `freenote`, description `Freenote Presentation`.
  - `CFBundleDocumentTypes`: that UTI, role `Editor`, `LSHandlerRank` `Owner`.

  This makes save panels and Finder show the type. Handling Finder's
  open-file event is out of scope (see top).
- `PRODUCT_BUNDLE_IDENTIFIER` = `org.getdown.freenote`. Minimum macOS version
  stays the Flutter 3.50 template default.

- [ ] **Step 1: Write the failing integration test**

```dart
testWidgets('new → edit → save → close → reopen from recents', (t) async {
  // createServices(dialogs: FakeFileDialogs(save: '$tmp/Talk.freenote')); pump app
  // StartView: tap New → 1 slide; Cmd+Shift+N twice → 3 slides
  // show notes (View command), type 'Hello' into notes of slide 3, pump 1 s
  // Cmd+S → file exists; title 'Talk'; Cmd+Z → notes cleared, title 'Talk — Edited'; Cmd+Shift+Z
  // Cmd+W → StartView lists 'Talk'; tap it → 3 slides, slide 3 notes 'Hello'
});
testWidgets('crash recovery reopens an unsaved deck', (t) async {
  // new deck, add slide, pump 3 s (autosave to recovery); rebuild app from scratch with same support dir → 2 slides, title 'Untitled — Edited'
});
```

- [ ] **Step 2:** Run `flutter test integration_test -d macos`. Expect FAIL
  until the configuration and the `createServices` seam exist.
- [ ] **Step 3:** Apply the configuration above and add `createServices`.
- [ ] **Step 4:** Run, and expect each to pass:
  - `flutter test integration_test -d macos`: PASS.
  - `flutter test`: PASS.
  - `flutter analyze`: no issues.
  - `flutter build macos --release`: succeeds.
  - `codesign -d --entitlements - build/macos/Build/Products/Release/Freenote.app`:
    lists the three entitlements and no network entitlement.
- [ ] **Step 5:** Manual check on macOS, recorded in the commit message body:
  - Open a file from outside the container via Open….
  - Quit and relaunch.
  - Reopen it from Open Recent. This proves the bookmark works under the
    sandbox.
- [ ] **Step 6:** Commit: `feat(macos): sandboxed build, document type, end-to-end test`
