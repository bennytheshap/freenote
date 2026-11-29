# Freenote

A Keynote-style presentation editor built with Flutter. The look follows
classic flat Keynote, with the same UI on every platform (native menu bar on
macOS, in-window menu elsewhere).

## Status

Early development. The app shell works on macOS: create, open, save, save as
and duplicate `.freenote` documents, edit slides and presenter notes, undo and
redo, autosave with crash recovery for untitled decks, and a recent files list
that uses security-scoped bookmarks under the App Sandbox. The document model
lives in `packages/freenote_core` (pure Dart, no Flutter). Finder
double-click opening is not implemented yet.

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
- **Windows and Linux** use the cross-platform `PlainShell` (in-window menu bar, plain resizable navigator/toolbar/inspector layout without native macOS plugins) and are configured to build and test in GitHub Actions CI (`.github/workflows/ci.yml`).
- **Not yet hand-tested on Windows or Linux:** real desktop UI rendering, native file picker / file drop integration (`file_selector`, `desktop_drop`), font metrics, and keyboard shortcut ergonomics (e.g., `Ctrl+Alt` chords on EU/Linux layouts). The first CI run on Windows/Linux runners is expected to validate native CMake/GTK/Win32 plugin compilation and catch any remaining platform-specific test assumptions.

## Docs

Design specs are in [docs/superpowers/specs](docs/superpowers/specs) and
implementation plans in [docs/superpowers/plans](docs/superpowers/plans).

## Licence

Apache-2.0, see [LICENSE](LICENSE).
