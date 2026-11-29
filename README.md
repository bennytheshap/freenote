# Freenote

A Keynote-style presentation editor built with Flutter. The look follows
classic flat Keynote, with the same UI on every platform (native menu bar on
macOS, in-window menu elsewhere).

## Status

Early development. The app supports creating, opening, saving, saving as and duplicating `.freenote` documents, managing slides and presenter notes, and full canvas editing:

- **Objects:** insert text boxes, 7 preset shapes (rectangle, rounded rectangle, ellipse, triangle, arrow, star, line), and images (from the file picker or drag-and-drop onto the canvas).
- **Canvas interaction:** click/shift-click/marquee selection, dragging with smart alignment & equal-spacing guides and live measurement labels, Alt-drag duplication, rotated 8-handle resize & rotate, in-place rich-text editing, grouping/ungrouping, z-order, lock/unlock, and cross-slide/cross-deck copy/paste.
- **Format inspector:** **Style** (color/gradient fill, border, drop shadow, opacity), **Text** (font, bold/italic/underline, size, color, alignment, lists & indent, line spacing, auto-grow), **Image** (shape masks, non-destructive crop mode, reset, description, pixel dimensions), and **Arrange** (size with constrain proportions, position, rotation, flip, order, align/distribute, group, lock).
- **Reliability:** undo/redo across every operation, autosave with crash recovery for untitled decks, and security-scoped bookmarks for recent files under the macOS App Sandbox.

The document model lives in `packages/freenote_core` (pure Dart, no Flutter). Finder double-click opening, themes/layouts, animations, presenting mode, and PDF export are planned for later milestones.

## Prerequisites

- Flutter stable 3.50.x (Dart ^3.14.0)
- macOS with Xcode for the macOS app

## Run

```sh
flutter pub get
flutter run -d macos
```

## Test

```sh
flutter analyze
flutter test                                  # app unit and widget tests
(cd packages/freenote_core && dart test)      # core package tests
flutter test integration_test -d macos        # end-to-end flow in the real app
```

The integration test uses a temporary directory for saved files, autosave and
preferences, so it does not touch your real app data.

## Build

```sh
flutter build macos --release
```

The app is sandboxed (`com.apple.security.app-sandbox`, user-selected files
read/write, app-scoped bookmarks). The release build has no network
entitlement. The bundle id is `org.getdown.freenote`.

## Platforms

- **macOS** is the reference platform (native `PlatformMenuBar`, `MacosWindow` shell, App Sandbox, security-scoped bookmarks, native atomic file writer).
- **Windows and Linux** use the cross-platform `PlainShell` (in-window menu bar, plain resizable navigator/toolbar/inspector layout without native macOS plugins) and a plain start view, and are configured to build and test in GitHub Actions CI (`.github/workflows/ci.yml`).
- **Not yet verified on Windows or Linux.** The CI workflow has never run: nothing has been pushed from the environment it was written in. No human has built or run the Windows or Linux app. Real desktop UI rendering, native file picker / file drop integration (`file_selector`, `desktop_drop`), font metrics, and keyboard shortcut ergonomics (e.g., `Ctrl+Alt` chords on EU/Linux layouts) are untested there. The first CI run is expected to validate native CMake/GTK/Win32 plugin compilation and catch any remaining platform-specific test assumptions.
- **What was checked, on a macOS host only:** the whole widget-test suite was run with the Linux and the Windows UI selected through `FREENOTE_TEST_PLATFORM` (PlainShell, in-window menu bar, Ctrl shortcuts, plain start view), and the integration flows with the Linux UI. Native services (file writer, bookmarks, dialogs) still followed the macOS host in those runs. To reproduce:

  ```sh
  flutter test --dart-define=FREENOTE_TEST_PLATFORM=linux
  flutter test --dart-define=FREENOTE_TEST_PLATFORM=windows
  flutter test integration_test -d macos --dart-define=FREENOTE_TEST_PLATFORM=linux
  ```

  On a Linux machine the CI smoke test is `xvfb-run -a flutter test integration_test/app_flow_test.dart -d linux` (after `flutter build linux`); on Windows, `flutter test` and `flutter build windows`.

## Docs

Design specs are in [docs/superpowers/specs](docs/superpowers/specs) and
implementation plans in [docs/superpowers/plans](docs/superpowers/plans).

## Licence

Apache-2.0, see [LICENSE](LICENSE).
