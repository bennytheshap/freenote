# Freenote — Product Requirements & Design

*Date: 2026-11-28 · Status: draft for owner approval*

## 1. Intent

Freenote is an open-source presentation app, built in Flutter, that lets people
make their **new** presentations outside Apple's proprietary Keynote without
giving up Keynote's power and ease. The owner likes how Keynote looks and works
and wants that experience, not a reinterpretation of it.

**Why now:** freedom from a proprietary, single-vendor tool. Apple's January 2026
split of Keynote (free core; premium themes and most new features behind a
$12.99/mo Creator Studio subscription) strengthens the case.

**Success:** a Keynote user can build and deliver a real talk in Freenote and feel
at home within minutes; decks live in an open, documented format nobody can lock
them into.

## 2. Goals, non-goals, anti-goals

**Goals**
- Faithful Keynote parity in layout, behavior, and feel — copy behaviors, not
  just feature names.
- Open, documented native file format.
- PowerPoint (`.pptx`) import and export.
- Pluggable format architecture so `.keyx` / `.key`, PDF, images, etc. are added
  as adapters without touching the core.
- Cross-platform: macOS is the reference platform; Windows and Linux are real
  targets.

**Non-goals (for now)**
- Bringing a user's existing Keynote archive across is *not* the driver; import
  is a convenience.
- AI features (generated slides, Slide Clean Up, auto notes, generative images,
  MCP agent control). *[Proposal — can be revisited.]*
- Apple's artwork: themes, icons, shape art, and branding are not copied.
  Freenote ships its own original themes in Keynote's spirit.
- Hosted cloud service. Freenote is a local-first desktop app.
- Legacy formats (`.ppt`, Keynote '09).

**Anti-goals (failure even if it "works")**
- It has every feature but feels like LibreOffice Impress: dialogs, ribbons,
  fiddly defaults, ugly output.
- The Freenote format becomes its own lock-in (undocumented, unstable, or
  unreadable without Freenote).
- Import/export silently drops content. Every lossy conversion must tell the user
  what changed.

## 3. Constraints

- **Flutter** (stable 3.50.x, Dart ^3.14). Existing scaffold in this repo with
  all six platform folders.
- **Every feature is tested.** Each feature must be covered by unit tests or
  integration tests (Flutter widget tests or `integration_test` for UI flows).
  A feature without tests is not done. *[Owner decided.]*
- **Look: classic flat Keynote** (the opaque look of macOS 13–15 era Keynote),
  not macOS 26 "Liquid Glass". *[Owner decided.]*
- **Prefer existing widgets over custom ones.** Use Flutter's Cupertino library
  and established macOS-style packages (e.g. `macos_ui`) wherever they can do
  the job. Build custom widgets only where nothing existing fits (e.g. the slide
  canvas). *[Owner decided.]* The scaffold's `material_ui` dependency is replaced.
- **Same Keynote look on all platforms**, not adapted per OS. *[Our call.]*
- Open source under **Apache-2.0**. *[Owner decided.]* Dependencies must be
  Apache-2.0-compatible (permissive, e.g. MIT/BSD/Apache; no GPL).
- **No SF Symbols or SF Pro.** Apple restricts their licences to Apple platforms,
  so Freenote ships an original (or permissively licensed) icon set in the Keynote
  spirit and a bundled open UI font (e.g. Inter) on every platform. *[Our call.]*
- **macOS distribution:** direct download, notarized. All file I/O (recent files,
  autosave, linked media) is designed to work under the App Sandbox
  (security-scoped bookmarks), so a Mac App Store build stays possible.
  *[Our call.]*
- **Accessible by default.** Built-in themes and layouts meet WCAG AA contrast
  and natural reading order; decorative layout chrome is hidden from assistive
  technologies while non-decorative elements carry semantic (alt text)
  descriptions — shapes automatically describe what kind of shape they are
  (e.g. square, circle, arrow, line) with optional custom descriptions, and
  users can add or edit alt text on images they insert. *[Owner decided.]*

## 4. Approaches considered (file format strategy)

| | Approach | Trade-off |
|---|---|---|
| A | Fully independent Freenote format; `.keyx` is just another adapter | Total freedom, but `.keyx` conversion becomes a lossy translation layer |
| B | Adopt Apple's `.keyx` as the native format | Free Keynote compatibility, but Apple controls a beta schema that covers "most but not all" features — lock-in in a nicer wrapper |
| **C ✔** | **Own open format with a document model deliberately shaped like `.keyx`**; Freenote-only features in an extension namespace | Owns its format *and* keeps `.keyx` (and via it, `.key`) conversion near-lossless and cheap to add later |

**Chosen: C** (by the owner). Reference: Apple's Keynote Interchange Format —
a ZIP of `main.json` (+ `manifest.json` with format version) and media,
defined by authoritative JSON Schemas (Draft 2020-12):
https://developer.apple.com/documentation/keynoteinterchangeformat

## 5. Architecture decisions (decided)

1. **Document model** is the core: a pure-Dart package with no Flutter/UI
   dependency, using `.keyx` concepts and names where they exist (presentation,
   slides, slide layouts, placeholders, styles, builds, transitions, theme).
   Anything Freenote needs that `.keyx` lacks goes in a clearly namespaced
   extension.
2. **Native format `.freenote`**: a ZIP containing JSON plus media files, with a
   format version and a published JSON Schema in this repo. It is the source of
   truth and stores everything the editor can do, losslessly.
3. **Format adapters** form a plugin interface: `import(bytes) → (Document,
   FidelityReport)` and `export(Document) → (bytes, FidelityReport)`. The
   FidelityReport lists what was dropped or simplified, and the UI shows it
   (e.g. "3 animations simplified").
4. **Importer/exporter roadmap**: PPTX (P1), PDF/images export (P0/P1),
   `.keyx` (P2), and direct `.key` (P2, best-effort, reverse-engineered; may be
   unnecessary once `.keyx` exists, since users can export `.keyx` from Keynote).

5. **Fonts**: documents reference fonts by family name. Themes use only
   open-licensed fonts that Freenote bundles, so theme decks render the same
   everywhere. A missing font is substituted and the substitution is reported
   (FidelityReport / document warning). The format reserves a slot for embedded
   fonts, but embedding itself is P2 (licence permitting). *[Our call.]*

6. **Collaboration-ready core from P0.** *[Owner decided.]* Every edit is a
   recorded, replayable operation on objects with stable IDs, in a shape that
   can later be merged across users (CRDT-friendly). Undo/redo, autosave,
   version history (P2.5), and real-time collaboration (P2.6) are all built on
   this operation log. Undo is designed to be per-user. P0 accepts the extra
   up-front cost so that P2 needs no rewrite of the core.

*Left to the builder:* the specific operation/CRDT design, state management, rendering approach (widget tree vs.
custom painter vs. hybrid), package layout, test strategy, exact extension
namespace syntax.

## 6. Design qualities (treated as P0 requirements)

What makes Keynote feel easy — Freenote must reproduce these:

1. **Beautiful themes by default.** Any deck looks professional with zero design
   work: fonts, colors, layouts, and object styles all match.
2. **The inspector follows the selection.** Only relevant options, in a few tabs.
   No ribbons, few modal dialogs.
3. **Smart alignment guides with live measurements.** Center/edge/equal-spacing
   snapping and size/position tooltips while dragging.
4. **Style swatches, not dialogs.** One click applies a themed style. "Update
   style" applies a change everywhere.
5. **Motion that looks good with no tuning.** Good default durations and easing.
6. **Direct manipulation everywhere.** Drag media onto placeholders, drag slides
   to reorder or indent, edit text in place, drag-edit motion paths.
7. **Strong presenter tooling.** Clear current/next view, timer, and a
   ready-to-advance indicator.
8. **Curated, not exhaustive.** A small, well-chosen set of transitions, charts,
   and options.
9. **Safe editing.** Autosave, deep undo/redo, and non-destructive masks and crops.
10. **Keynote's keyboard shortcuts and menu structure**, so muscle memory carries
    over.
11. **Accessible decks out of the box.** Built-in themes meet WCAG AA contrast,
    non-decorative template elements and shapes carry meaningful automatic
    semantic descriptions, and adding alt text to images and shapes is easy and
    first-class.

## 7. Prioritized requirements

Priority means **build order**, not inclusion. Nothing Keynote does is cut
except the non-goals above.

- **P0 — Give your next real talk in Freenote.** First release.
- **P1 — Day-to-day Keynote power.**
- **P2 — The long tail.**

### P0 — Give your next real talk in Freenote

**App shell & workflow**
- P0.1 Keynote-style window: toolbar, slide navigator (left), canvas
  (center, zoom/fit, grey overflow area), inspector (right), presenter-notes
  pane (bottom, toggleable).
- P0.2 Inspector with Format / Animate / Document modes. Format tabs change with
  the selection (slide, text, shape, image, multiple).
- P0.3 Theme chooser on new document. At least 6 original themes, each in Wide
  (16:9) and Standard (4:3).
- P0.4 Native `.freenote` open/save, autosave, crash-safe writes, recent files.
- P0.5 Deep undo/redo across all edits.
- P0.6 Keynote keyboard shortcuts and menu-bar structure (macOS menu bar; an
  equivalent on Windows/Linux).
- P0.7 macOS build.

**Themes, layouts, styles**
- P0.8 Slide layouts (master slides) per theme: Title, Title & Subtitle,
  Title & Bullets, Title Only, Photo, Quote, Section, Blank, and so on. Themes
  and layouts meet WCAG AA contrast, declare elements in logical reading order,
  exclude decorative chrome from assistive technologies, and provide semantic
  descriptions for non-decorative template elements.
- P0.9 Placeholders: title, body, slide number, and media placeholders that
  accept a dragged-in image. Show/hide per slide. Placeholders expose semantic
  roles and alt-text descriptions.
- P0.10 Theme colors and fonts. Paragraph styles (Title, Body, Bullet levels)
  with apply / update-from-selection.
- P0.11 Object style swatches (six per object type, from the theme) for text,
  shapes, lines, and images, each with a descriptive accessible name.

**Objects**
- P0.12 Text boxes: rich text (font, size, weight, color, alignment, spacing),
  bullets and numbering with indent levels, auto-grow, shrink-to-fit in
  placeholders, text inside shapes.
- P0.13 Shapes: a basic library (rect, rounded rect, ellipse, triangle, arrows,
  star, callouts, polygon) with editable control handles. Fill (color, gradient,
  image), stroke, shadow, opacity. Shapes automatically describe what kind of
  shape they are (e.g., square, rectangle, circle, arrow) for assistive
  technologies, with an optional user-editable description.
- P0.14 Lines and arrows with endpoint styles, with automatic semantic
  descriptions (e.g., line, arrow line).
- P0.15 Images: drag/drop/paste, resize/rotate, crop via mask (rectangle or
  shape), opacity, border/shadow, and user-editable alt text (description)
  exposed to assistive technologies.

**Layout & editing**
- P0.16 Smart guides with live measurements (§6.3).
- P0.17 Multi-select, group/ungroup (with in-group editing), lock, layering
  (forward/back), align and distribute.
- P0.18 Arrange tab: exact X/Y/W/H/rotation, flip, constrain proportions.
- P0.19 Arrow-key nudge (Shift for bigger steps), Opt/Alt-drag to duplicate,
  copy/paste between slides and decks.

**Navigator**
- P0.20 Thumbnails. Drag to reorder, multi-select, duplicate, delete, skip, and
  indent slides into collapsible groups.

**Animation**
- P0.21 Slide transitions: core set (Dissolve, Push, Move In, Reveal, Fade
  Through Color, and about 3 more) with duration and direction.
- P0.22 Build In / Build Out: core set (Appear, Dissolve, Move In, Fly In,
  Scale/Pop, Wipe), deliverable by bullet. On-click order with simple
  "with/after previous".

**Presenting**
- P0.23 Play full screen from current or first slide. Advance and reverse by
  keyboard and standard presentation clickers (HID). Esc to exit. Skips skipped
  slides.
- P0.24 Presenter display on a second screen: current slide, next slide, notes,
  clock, elapsed timer, and a ready-to-advance indicator. Swap displays.
- P0.25 During playback: type a number to jump to that slide, a slide-switcher,
  black/white screen (B/W keys).
- P0.26 Play in Window, for video calls.

**Formats**
- P0.27 Format-adapter interface and FidelityReport UI (§5.3), with the native
  format as the first adapter.
- P0.28 Export to PDF (one slide per page; option to include notes).

### P1 — Day-to-day Keynote power

**Animation**
- P1.1 **Magic Move** — Keynote's signature transition. Automatic tweening of
  matching objects between slides, with object/word/character matching. *First
  P1 item.*
- P1.2 Action builds: Move along an editable motion path, Rotate, Scale,
  Opacity.
- P1.3 Build Order window: reorder steps, On Click / With / After, delays,
  duration.
- P1.4 Builds by word and by character. Expanded build set (Typewriter,
  Keyboard, Blur, and others).
- P1.5 Expanded transitions (Cube, Flip, Doorway, Object Zoom, and others).

**Formats**
- P1.6 **PPTX import**, with a FidelityReport.
- P1.7 **PPTX export**, with a FidelityReport.
- P1.8 Export to images (PNG/JPEG per slide), movie, and animated GIF.

**Objects**
- P1.9 Tables: insert, styles, merge cells, cell formats, borders, row/column
  operations, basic formulas (SUM, AVERAGE, and others).
- P1.10 Charts: column, bar, stacked, line, area, pie, donut, scatter. A chart
  data editor. Theme chart palettes. Builds by series/element.
- P1.11 Video and audio: insert, trim, poster frame, loop, start on click.
  Presentation soundtrack.
- P1.12 Expanded shape library (searchable, categorized), connection lines that
  snap to objects, saving custom shapes.
- P1.13 Pen tool (Bezier editing) and boolean ops (Unite, Intersect, Subtract,
  Exclude, Break Apart).
- P1.14 Image tools: Instant-Alpha-style background removal, basic adjustments
  (exposure, saturation, enhance).
- P1.15 SVG import, which can be broken apart into shapes.
- P1.16 Links on objects (go to slide, URL).

**Themes & styles**
- P1.17 Edit slide layouts (master editing mode).
- P1.18 Character and list styles (image bullets, tiered numbering).
- P1.19 Save custom themes and use them as a starting point.

**Views & workflow**
- P1.20 Light Table view and Outline view.
- P1.21 Object list sidebar (layer tree, select hidden/stacked objects, lock).
- P1.22 Rulers and drag-out guides. Guide settings.
- P1.23 Customizable toolbar.
- P1.24 Full-screen editing.

**Presenting**
- P1.25 Rehearse mode. Customizable presenter display layout. Edit notes while
  presenting.
- P1.26 Self-playing (with timings), loop, and links-only (kiosk) modes.

**Platform & accessibility**
- P1.27 Windows and Linux builds at parity with macOS.
- P1.28 Expanded accessibility: complete keyboard navigation throughout
  authoring and presenting, live screen-reader announcements for canvas edits
  and builds, and tagged PDF export (building on P0's semantic descriptions,
  image/shape alt text, and accessible themes).

### P2 — The long tail

**Formats**
- P2.1 `.keyx` import and export (Keynote Interchange Format).
- P2.2 Direct `.key` import (best-effort; reverse-engineered IWA protobuf). Only
  if `.keyx` proves insufficient.
- P2.3 HTML export with builds. Print with handouts and notes.

**Collaboration & documents**
- P2.4 Comments and highlights.
- P2.5 Version history (browse and revert).
- P2.6 Real-time collaboration. Needs a server/sync design; out of scope until
  then.
- P2.7 Password protection.

**Objects**
- P2.8 Equations (LaTeX/MathML).
- P2.9 Interactive charts (data slider), 3D charts, radar, bubble, two-axis.
- P2.10 Freehand drawing with Line Draw build.
- P2.11 3D objects (USDZ / glTF) with Magic Move.
- P2.12 Live video (camera) objects and backdrops.
- P2.13 Web video embeds. Image galleries.
- P2.14 Dynamic themes. Mail merge.

**Presenting**
- P2.15 Phone/tablet remote (notes, laser, draw).
- P2.16 Recorded narration (Record Slideshow) with movie export.
- P2.17 Multi-presenter slideshows.

**Platforms**
- P2.18 Web build. iPad/tablet authoring. Mobile viewer.

## 8. What's left to the builder

- Which existing widget packages to use, within the "prefer existing widgets"
  constraint (§3).
- Rendering architecture, text layout engine, and animation engine (including
  how Magic Move matching is computed).
- State management, persistence internals, undo model.
- How PPTX is parsed and written (library vs. in-house).
- The exact contents of each original theme. They must be original, in the
  Keynote spirit, and look professional out of the box.
- The exact list of the "~3 more" transitions in P0.21.
- Test and CI strategy.

## 9. Open questions

None. License, look, and collaboration-readiness were settled by the owner on
2026-11-28.
