# Library API notes

These notes were gathered on 2026-11-28 from Context7 and from the installed
package sources. Versions match `pubspec.lock`.

## archive 4.7.1 (MIT): `.freenote` ZIP

Context7 has no entry for this package. Source:
`~/.pub-cache/hosted/pub.dev/archive-4.7.1`.

**Building an archive**

- `final a = Archive();`
- `a.addFile(ArchiveFile.bytes(name, bytes))`
- `ArchiveFile.string(name, content)`

**Encoding**

- `ZipEncoder().encodeBytes(a)` returns a `Uint8List`.
- `encode(a)` returns `List<int>`.

**Decoding**

- `ZipDecoder().decodeBytes(bytes)` returns an `Archive`. It throws on a bad
  ZIP, and the caller must wrap that in `FreenoteFormatException`.

**Reading entries**

- `a.find(name)` returns an `ArchiveFile?`.
- `file.content` returns a `Uint8List`, or empty if there is no data.
- `file.readBytes()` returns a `Uint8List?`.
- Iterate `a` (or `a.files`) to see every entry. Use this to keep entries the
  reader does not recognise.

## json_schema 5.2.2 (BSL-1.0, dev only): schema test

Context7 has no entry for this package. Source:
`~/.pub-cache/hosted/pub.dev/json_schema-5.2.2`.

- `JsonSchema.create(schemaMapOrString)`. Draft 2020-12 is supported
  (`SchemaVersion.draft2020_12`). It is chosen from `$schema`.
- `schema.validate(instance)` returns `ValidationResults`. Check `.isValid` and
  `.errors`.
- Put `"$schema": "https://json-schema.org/draft/2020-12/schema"` in the
  schema file.
- To get the `.keyx`-style one-key unions (exactly one variant key), use
  `oneOf` over `{required:[k]}` branches, or `minProperties`/`maxProperties`
  on the variant set.

## package:test 1.32

- Tag a test with `tags: ['perf']` or the `@Tag('perf')` annotation.
- Declare the tags in `dart_test.yaml` (`tags: {perf: {}}`) to avoid
  "undeclared tag" warnings.
- Skip tagged tests with `dart test --exclude-tags perf`.

## Flutter 3.50: macOS menu bar (P0.6, plan 2)

- `PlatformMenuBar(menus: [...], child: ...)`
- `PlatformMenu(label:, menus:)`
- `PlatformMenuItemGroup(members:)`
- `PlatformMenuItem(label:, shortcut: SingleActivator(LogicalKeyboardKey.keyN, meta: true, shift: true), onSelected:)`
- `PlatformProvidedMenuItem(type: .quit)`, guarded by
  `PlatformProvidedMenuItem.hasMenu(...)`.

`PlatformMenuBar` is macOS only. Windows and Linux need an in-window menu,
for example `MenuBar` from widgets/material.

## macos_ui (MIT-style): window shell (plan 2)

- `MacosWindow(titleBar:, sidebar: Sidebar(...), endSidebar: Sidebar(...), child: MacosScaffold(...))`
  - `sidebar` gives the slide navigator on the left.
  - `endSidebar` gives the inspector on the right.
- `Sidebar` is a config object, not a widget:
  - `Sidebar(builder: (ctx, scrollController) => ..., minWidth:, maxWidth: 400, startWidth:, isResizable: true, shownByDefault: true, windowBreakpoint: 556, top:, bottom:)`
- `MacosScaffold(toolBar: ToolBar(title:, actions: [ToolBarIconButton(...)]), children: [ResizablePane(...), ContentArea(builder: ...)])`
  - It allows at most one `ContentArea`.
  - Every other child must be a `ResizablePane`. That fits the presenter-notes
    pane.
- To toggle a sidebar, call `MacosWindowScope.of(context).toggleSidebar()`.
  The scaffold must be wrapped in a `Builder` for this to work.
- Before plan 2, check that the package runs on Windows and Linux. Its native
  `NSVisualEffectView` and wallpaper-tinting pieces only work on macOS.
