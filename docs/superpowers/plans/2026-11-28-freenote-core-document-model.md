# Freenote Core Document Model Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build `freenote_core`, a pure-Dart package containing the
collaboration-ready document store, the typed document model (shaped like
`.keyx`), per-user undo, the `.freenote` file format, and the format-adapter
interface. Every later P0 plan builds on it.

**Architecture:** The source of truth is a normalized CRDT store: a map of
nodes keyed by ID. Each node property is a last-writer-wins register, stamped
`(lamport counter, actor)`. Order within a list comes from fractional-index
keys. There are only two operation kinds, `CreateNode` and `SetProp`. Delete
and move are both `SetProp` on reserved keys, which keeps apply commutative,
idempotent, and undoable. A read-only projection turns the store into
immutable typed model objects (`Presentation`, `Slide`, …) whose JSON uses
`.keyx` names. A `.freenote` file is a ZIP containing a `.keyx`-shaped snapshot
(`main.json`, for open readability), the full op log (`history/ops.jsonl`, for
history and future merging), and media.

**Tech Stack:** Dart 3.14 (pure Dart, no Flutter), `archive` (ZIP), `collection`,
`meta`, `test`, `json_schema` (dev only). Dart pub workspace.

**Spec:** `docs/superpowers/specs/2026-11-28-freenote-requirements-design.md`
(§5 architecture decisions 1–6, P0.4, P0.5, P0.27).

**This is plan 1 of the P0 series.** The rest of P0 follows in its own plans:

2. App shell & macOS-style window
3. Canvas editing & layout tools
4. Themes, layouts & styles
5. Builds & transitions
6. Presenting
7. PDF export

## Global Constraints

- License: Apache-2.0. Every dependency must be permissive (MIT/BSD/Apache); no GPL.
- `packages/freenote_core` must not import `package:flutter`. It is pure Dart so
  the CLI, tests, and future web/server code can use it.
- Units follow `.keyx`: lengths in points; origin at the top-left; Y down;
  rotation in degrees counter-clockwise about the center; color channels and
  opacity 0–1, sRGB.
- JSON keys are `snake_case`, matching `.keyx`. Freenote-only data lives under
  `"extensions": {"org.getdown.freenote": {...}}` on any object.
- File format id `"freenote"`, format version `"1.0"` (major.minor). A reader
  opens any `1.x`. It refuses a higher major version.
- Files must preserve data they don't understand. Unknown properties and
  extension data survive load → save.
- Lints: `package:lints/recommended.yaml` in the package. Run
  `dart analyze` clean and `dart format` before every commit.

## Review Focus

1. **Corrupt or truncated `.freenote` file.** Expect a typed
   `FreenoteFormatException` with a readable message. No crash, and the file on
   disk is never touched. *(Task 7 test `corrupt zip throws FreenoteFormatException`.)*
2. **File from a newer Freenote.** Major version 2 is refused with
   `UnsupportedFormatVersion`. Version 1.9 with unknown keys opens, and the
   unknown keys are written back unchanged. *(Task 6 test
   `unknown properties round-trip`; Task 7 tests `newer major version refused`,
   `newer minor version opens`.)*
3. **Ops arriving duplicated or out of order** (future sync, or a log replayed
   twice). The store must converge to the same state. *(Task 3 test
   `any permutation of ops converges`.)*
4. **Undo after someone else changed the same thing,** and undo of a delete.
   Undo must not clobber the other user's newer value. Undoing a delete
   restores the object together with its children. *(Task 4 tests
   `undo skips property changed by another actor`,
   `undo delete restores subtree`.)*
5. **Non-ASCII content:** emoji, RTL text, CJK, and non-ASCII media file names
   must round-trip byte-exact through save/load. *(Task 7 test
   `unicode text and media names round-trip`.)*

---

## File Structure

```
pubspec.yaml                         (modify: add workspace)
LICENSE                              (create: Apache-2.0)
packages/freenote_core/
  pubspec.yaml
  analysis_options.yaml
  lib/freenote_core.dart               public exports
  lib/src/ids.dart                   ID generation
  lib/src/crdt/clock.dart            OpStamp, LamportClock
  lib/src/crdt/fractional_index.dart keyBetween
  lib/src/crdt/ops.dart              Op, CreateNode, SetProp (+ JSON)
  lib/src/crdt/doc_store.dart        DocStore (apply, query, listeners)
  lib/src/edit/editor.dart           DocumentEditor, Transaction, TxBuilder
  lib/src/edit/undo.dart             UndoManager
  lib/src/model/values.dart          Color, Fill, Stroke, Shadow, Geometry, Text…
  lib/src/model/model.dart           Presentation, Slide, SlideLayout, SlideObject, CanvasObject…
  lib/src/model/schema.dart          node types + property key constants
  lib/src/model/projection.dart      DocStore → Presentation
  lib/src/model/seed.dart            Presentation → ops (import snapshot)
  lib/src/format/snapshot_json.dart  Presentation ⇄ main.json
  lib/src/format/freenote_package.dart .freenote ZIP encode/decode
  lib/src/format/atomic_write.dart   crash-safe file write
  lib/src/format/adapter.dart        FormatAdapter, FidelityReport, FormatRegistry
  lib/src/format/native_adapter.dart NativeFreenoteAdapter
  schema/freenote-1.0.schema.json      published JSON Schema for main.json
  test/...                           mirrors lib/src
```

---

### Task 1: Package scaffold, IDs, Lamport clock

**Files:**
- Create: `LICENSE`, `packages/freenote_core/pubspec.yaml`,
  `packages/freenote_core/analysis_options.yaml`, `packages/freenote_core/lib/freenote_core.dart`,
  `packages/freenote_core/lib/src/ids.dart`, `packages/freenote_core/lib/src/crdt/clock.dart`
- Modify: `pubspec.yaml` (add `workspace: [packages/freenote_core]`; the app keeps its own deps)
- Test: `packages/freenote_core/test/ids_test.dart`, `packages/freenote_core/test/crdt/clock_test.dart`

**Interfaces:**
- Produces:
  - `typedef ObjectId = String;` `typedef ActorId = String;`
  - `ObjectId newObjectId({Random? random})` returns 26 chars of Crockford base32 (128 random bits, `Random.secure()` by default).
  - `ActorId newActorId({Random? random})` uses the same format.
  - `final class OpStamp implements Comparable<OpStamp> { final int counter; final ActorId actor; }`.
    It orders by counter, then actor (lexicographically). It implements `==`
    and `hashCode`, and offers `toJson() → [counter, actor]` and
    `OpStamp.fromJson(List)`.
  - `final class LamportClock { LamportClock(ActorId actor, {int counter = 0}); ActorId get actor; OpStamp tick(); void observe(OpStamp s); }`

- [ ] **Step 1:** Create the package with `resolution: workspace`, SDK `^3.14.0`,
  and deps `archive`, `collection`, `meta`; dev deps `test`, `lints`,
  `json_schema`. Confirm each dependency's licence on pub.dev is permissive.
  Add the Apache-2.0 `LICENSE` at the repo root.
- [ ] **Step 2: Write failing tests**

```dart
test('newObjectId is 26 base32 chars and unique', () {
  final ids = {for (var i = 0; i < 10000; i++) newObjectId()};
  expect(ids.length, 10000);
  expect(ids.every((s) => RegExp(r'^[0-9A-HJKMNP-TV-Z]{26}$').hasMatch(s)), isTrue);
});
test('tick increments; observe jumps past remote', () {
  final c = LamportClock('A');
  expect(c.tick(), OpStamp(1, 'A'));
  c.observe(OpStamp(10, 'B'));
  expect(c.tick(), OpStamp(11, 'A'));
});
test('OpStamp orders by counter then actor', () {
  expect(OpStamp(2, 'A').compareTo(OpStamp(1, 'Z')), greaterThan(0));
  expect(OpStamp(1, 'B').compareTo(OpStamp(1, 'A')), greaterThan(0));
});
test('OpStamp json round-trip', () {
  expect(OpStamp.fromJson(OpStamp(5, 'X').toJson()), OpStamp(5, 'X'));
});
```

- [ ] **Step 3:** Run `cd packages/freenote_core && dart test`. Expect FAIL (undefined names).
- [ ] **Step 4:** Implement `ids.dart` and `clock.dart`, and export them from `freenote_core.dart`.
- [ ] **Step 5:** Run `dart pub get` at the root, then `dart test` and `dart analyze` in the package. Expect PASS with no issues. Also check that `flutter analyze` at the root still passes.
- [ ] **Step 6:** Commit: `feat(core): scaffold freenote_core with ids and lamport clock`

---

### Task 2: Fractional index

**Files:**
- Create: `packages/freenote_core/lib/src/crdt/fractional_index.dart`
- Test: `packages/freenote_core/test/crdt/fractional_index_test.dart`

**Interfaces:**
- Produces: `String keyBetween(String? before, String? after)`. It returns a
  key strictly between the two by plain `String.compareTo`. `null` means an
  open end. The alphabet is base-62 digits `0-9A-Za-z`, in ASCII order. It
  throws `ArgumentError` if `before >= after`. Keys never end in `'0'`, which
  is what guarantees a key always fits between any two.

- [ ] **Step 1: Write failing tests**

```dart
test('between nulls', () => expect(keyBetween(null, null), isNotEmpty));
test('strictly between', () {
  final a = keyBetween(null, null), b = keyBetween(a, null);
  final m = keyBetween(a, b);
  expect(a.compareTo(m) < 0 && m.compareTo(b) < 0, isTrue);
});
test('1000 inserts at front stay ordered', () {
  var first = keyBetween(null, null); final keys = [first];
  for (var i = 0; i < 1000; i++) { first = keyBetween(null, first); keys.insert(0, first); }
  expect([...keys]..sort(), keys);
});
test('1000 inserts at end and 1000 repeated bisections stay ordered', () { /* same pattern for end and for keyBetween(a, b) repeatedly narrowing toward a */ });
test('rejects inverted bounds', () => expect(() => keyBetween('b', 'a'), throwsArgumentError));
```

- [ ] **Step 2:** Run `dart test test/crdt/fractional_index_test.dart`. Expect FAIL.
- [ ] **Step 3:** Implement midpoint-string bisection over the base-62
  alphabet. Use a variable-length key. Don't use the integer-part encoding
  scheme. Keys grow by about one char per 62 consecutive front/end inserts,
  which is acceptable.
- [ ] **Step 4:** Run the tests. Expect PASS.
- [ ] **Step 5:** Commit: `feat(core): fractional index keys for ordered lists`

---

### Task 3: Ops and DocStore (the CRDT)

**Files:**
- Create: `packages/freenote_core/lib/src/crdt/ops.dart`, `packages/freenote_core/lib/src/crdt/doc_store.dart`
- Test: `packages/freenote_core/test/crdt/doc_store_test.dart`

**Interfaces:**
- Consumes: `OpStamp`, `ObjectId` (Task 1); `keyBetween` (Task 2, only in tests).
- Produces:
  - `sealed class Op { OpStamp get stamp; ObjectId get target; Map<String, Object?> toJson(); static Op fromJson(Map<String, Object?>) }`
  - `final class CreateNode extends Op { final String type; }`
  - `final class SetProp extends Op { final String key; final Object? value; }`.
    The value must be JSON-compatible (null, bool, num, String, List, Map
    with String keys).
  - JSON:
    - `{"op":"create","id":…,"type":…,"stamp":[c,a]}`
    - `{"op":"set","id":…,"key":…,"value":…,"stamp":[c,a]}`
  - Reserved keys (constants in `ops.dart`):
    - `kDeleted = r'$deleted'`: bool.
    - `kPosition = r'$position'`: `{"parent": ObjectId, "list": String, "key": String}`,
      or null for a root.
  - `final class NodeView { final ObjectId id; final String type; final Map<String, Object?> props; final bool deleted; final ObjectId? parent; final String? list; final String? orderKey; }`.
    `props` excludes reserved keys.
  - `final class DocStore`:
    - `void apply(Op op)`
    - `void applyAll(Iterable<Op> ops)`
    - `NodeView? node(ObjectId id)`
    - `List<ObjectId> children(ObjectId parent, String list)`: sorted by
      `(orderKey, id)`. Excludes deleted nodes. Also excludes nodes whose
      ancestor chain contains a cycle.
    - `OpStamp? stampOf(ObjectId id, String key)`
    - `Object? valueOf(ObjectId id, String key)`
    - `List<Op> get log`: every distinct op applied, in arrival order.
    - `void addListener(void Function(List<Op> applied) l)` / `removeListener`.
    - `OpStamp? get maxStamp`.

**Semantics (decided):**
- `CreateNode` is idempotent. The first create for an id fixes its type. A
  later create with a different type is ignored.
- `SetProp` is a last-writer-wins register per `(id, key)`. It is applied only
  if `op.stamp > current stamp`.
- A `SetProp` for an id that has not been created yet is buffered. It applies
  once the create arrives, so ops can be delivered in any order.
- An op whose `(stamp, target, key)` is already in the log is ignored, which
  makes delivery idempotent.
- Listeners fire once per `apply`/`applyAll` call, with the ops that actually
  changed state.

- [ ] **Step 1: Write failing tests**

```dart
test('set is last-writer-wins by stamp', () {
  final s = DocStore()..apply(CreateNode(OpStamp(1,'A'), 'n1', 'shape'))
    ..apply(SetProp(OpStamp(3,'B'), 'n1', 'opacity', 0.5))
    ..apply(SetProp(OpStamp(2,'A'), 'n1', 'opacity', 1.0));
  expect(s.valueOf('n1', 'opacity'), 0.5);
});
test('equal counters tie-break by actor', () { /* (2,'B') beats (2,'A') */ });
test('any permutation of ops converges', () {
  // 1 presentation, 3 slides via $position with keyBetween keys, sets, a delete, a move;
  // apply 50 seeded-random shuffles (with each op duplicated once) to fresh stores;
  // expect identical children('p','slides') and identical valueOf for every (id,key).
});
test('set before create is buffered', () { /* SetProp then CreateNode → value present */ });
test('deleted nodes are excluded from children but remain queryable', () {});
test('children ordered by orderKey then id', () {});
test('move cycle hides cycled nodes from children', () {
  // a under b, b under a (concurrent moves) → neither appears in children of root list
});
test('op json round-trip', () { /* both kinds, including nested map values */ });
test('listener receives only effective ops', () { /* stale set not reported */ });
```

- [ ] **Step 2:** Run `dart test test/crdt/doc_store_test.dart`. Expect FAIL.
- [ ] **Step 3:** Implement `ops.dart` and `doc_store.dart`. Store registers as
  `Map<ObjectId, Map<String, (OpStamp, Object?)>>`, plus a parent→children
  index that is rebuilt incrementally when `$position` or `$deleted` changes.
- [ ] **Step 4:** Run the tests. Expect PASS.
- [ ] **Step 5:** Commit: `feat(core): op-based LWW document store`

---

### Task 4: Editor, transactions, per-user undo

**Files:**
- Create: `packages/freenote_core/lib/src/edit/editor.dart`, `packages/freenote_core/lib/src/edit/undo.dart`
- Test: `packages/freenote_core/test/edit/editor_test.dart`, `packages/freenote_core/test/edit/undo_test.dart`

**Interfaces:**
- Consumes: `DocStore`, `Op`, `CreateNode`, `SetProp`, `kDeleted`, `kPosition` (Task 3); `LamportClock` (Task 1); `keyBetween` (Task 2).
- Produces:
  - `final class Transaction { final String label; final List<Op> ops; final List<(ObjectId, String, Object?, OpStamp?)> priorValues; }`.
    `priorValues` holds each `(id, key)` written: its value and stamp before
    this transaction.
  - `final class TxBuilder`, with these methods:
    - `ObjectId create(String type, {ObjectId? parent, String? list, int? index, Map<String, Object?> props = const {}})`.
      `index` is the position among current live children (null means
      append). The key comes from `keyBetween` of the neighbours.
    - `void set(ObjectId id, String key, Object? value)`
    - `void move(ObjectId id, {required ObjectId parent, required String list, int? index})`
    - `void delete(ObjectId id)`, which sets `$deleted` to true. Children are
      not touched, so restoring the parent restores the subtree.
  - `final class DocumentEditor { DocumentEditor(DocStore store, LamportClock clock); DocStore get store; Transaction transact(String label, void Function(TxBuilder tx) body); void applyRemote(Iterable<Op> ops); }`.
    `applyRemote` calls `clock.observe` for each op, then `store.applyAll`.
  - `final class UndoManager { UndoManager(DocumentEditor editor, {int limit = 500}); void record(Transaction t); bool get canUndo; bool get canRedo; String? get undoLabel; String? get redoLabel; Transaction? undo(); Transaction? redo(); }`.
    Editor transactions are recorded automatically: `DocumentEditor` takes an
    optional `UndoManager` through `attachUndo(UndoManager)`. A new transaction
    clears the redo stack.

**Semantics (decided):** Undo is a new transaction, labelled
`"Undo <label>"`, that writes each `priorValue` back with fresh stamps. It
**skips** any `(id, key)` whose current stamp is no longer the stamp this
transaction wrote, because someone else changed it since. Undoing a `create` sets `$deleted` to
true. Redo re-applies the transaction's values with the same skip rule.

- [ ] **Step 1: Write failing tests**

```dart
test('transact applies ops atomically and notifies once', () {});
test('create with index inserts between live siblings', () {
  // create 3 slides, create another at index 1 → children order [s0, new, s1, s2]
});
test('undo then redo restores values', () {
  // set opacity 1 → 0.3 in tx; undo → 1; redo → 0.3; labels 'Undo Change Opacity'
});
test('undo skips property changed by another actor', () {
  // A sets x=10; B (remote) sets x=20 with higher stamp; A undo → x stays 20
});
test('undo delete restores subtree', () {
  // group with 2 children; delete group; undo → group and both children visible in children()
});
test('undo of create deletes the node', () {});
test('new transaction clears redo', () {});
test('undo limit drops oldest', () {});
```

- [ ] **Step 2:** Run `dart test test/edit`. Expect FAIL.
- [ ] **Step 3:** Implement `editor.dart` and `undo.dart`.
- [ ] **Step 4:** Run the tests. Expect PASS.
- [ ] **Step 5:** Commit: `feat(core): transactions and per-user undo`

---

### Task 5: Typed model, schema keys, projection, seeding

**Files:**
- Create: `packages/freenote_core/lib/src/model/values.dart`, `.../model/model.dart`,
  `.../model/schema.dart`, `.../model/projection.dart`, `.../model/seed.dart`
- Test: `packages/freenote_core/test/model/projection_test.dart`, `packages/freenote_core/test/model/seed_test.dart`

**Interfaces:**
- Consumes: `DocStore`, `NodeView` (Task 3); `DocumentEditor`, `TxBuilder` (Task 4).
- Produces: immutable model classes with `==`/`hashCode` (deep for
  maps/lists), each with `toJson()` and `fromJson()` using the JSON shapes in
  the table below. Every class carries
  `final Map<String, Object?> unknown`: properties the projection didn't
  recognise, kept so they round-trip.
  - **values.dart**
    - `Color(r, g, b, a)`, JSON `{"rgba":{"color_space":"srgb","red","green","blue","alpha"}}`.
    - `sealed Fill`: `ColorFill`, `GradientFill(stops: List<(double, Color)>, angle)`,
      `ImageFill(Resource)`. JSON is a one-key union: `color` / `gradient` / `image`.
    - `Stroke(color, width, pattern: 'solid'|'dash'|'dot')`, or the string `"empty"`.
    - `Shadow(offset, blur, opacity, angle, color)` under the key
      `"dropShadow"`, or the string `"none"`.
    - `Geometry(position: (x, y), size: (width, height), rotation)`.
    - `Resource.indirect(identifier)` and `Resource.base64(data)`.
    - `Text(paragraphs: List<Paragraph>)`, where
      `Paragraph(properties: ParagraphProperties, runs: List<TextRun>)`
      and `TextRun(text, CharacterProperties)`.
    - `ParagraphProperties(alignment: left|center|right|justified, list_level: int, style_name?)`.
    - `CharacterProperties(font_name?, font_size?, bold?, italic?, underline?, color?, style_name?)`.
      A null field means "inherit".
  - **model.dart**
    - `Presentation(id, slideSize, themeName, stylesheet: Map, layouts: List<SlideLayout>, slides: List<Slide>)`
    - `SlideLayout(id, name, background: Fill?, contents: List<SlideObject>)`
    - `Slide(id, layout: String?, isSkipped, background: Fill?, presenterNotes: Text?, contents: List<SlideObject>)`
    - `SlideObject(id, sourceKind: user|placeholder|layout, placeholderType: title|body|object|slide_number?, isVisible, object: CanvasObject)`
    - `sealed CanvasObject(geometry, opacity, locked)`, with subclasses:
      - `Textbox(text, fill?, stroke?)`
      - `ShapeObject(path: ShapePath, fill?, stroke?, shadow?, text?, presetIdentifier?)`
      - `ImageObject(resource, mask: ShapePath?, stroke?, shadow?, description?)`
      - `Group(children: List<SlideObject>)`
    - `ShapePath(preset: String, params: Map<String, double>)`, with presets
      `rectangle, rounded_rectangle, ellipse, triangle, right_triangle, arrow,
      double_arrow, star, polygon, callout, line`.
  - **projection.dart**: `Presentation projectPresentation(DocStore store)`.
    It reads the node at `kPresentationId`.
  - **seed.dart**: `void seedPresentation(TxBuilder tx, Presentation p)`, which
    creates nodes and props for a whole model. Used when importing a snapshot
    and by format adapters.

**Store layout (decided; constants in `schema.dart`):**

| Node `type` | Parent / list | Props (store key → model field) |
|---|---|---|
| `presentation` (id `kPresentationId = 'presentation'`) | root | `slide_size` {width,height}; `theme_name`; `stylesheet` |
| `layout` | presentation / `layouts` | `name`; `background` |
| `slide` | presentation / `slides` | `layout` (layout name); `is_skipped`; `background`; `presenter_notes` |
| `textbox` / `shape` / `image` / `group` | slide·layout / `contents`; group / `children` | common: `source_kind`, `placeholder_type`, `is_visible`, `position` {x,y}, `size` {width,height}, `rotation`, `opacity`, `locked`. Textbox: `text`, `fill`, `stroke`. Shape: `path`, `fill`, `stroke`, `shadow`, `text`, `preset_identifier`. Image: `resource`, `mask`, `stroke`, `shadow`, `description` |

`position`, `size`, and `rotation` are separate registers, so concurrent
move and resize don't clobber each other. The projection combines them into
`Geometry`. `text` is a single whole-value register. *(Known P0 limitation:
concurrent edits to the same text box are last-writer-wins. A sequence CRDT
for text is deferred to P2.6 and needs no format break, because a new key can
replace `text`.)* Defaults when a prop is absent: `opacity` 1, `rotation` 0,
`is_visible` true, `locked` false, `source_kind` user, `is_skipped` false,
`slide_size` 1920×1080, `theme_name` `"Basic White"`.

- [ ] **Step 1: Write failing tests**

```dart
test('empty store projects default presentation', () {
  // store with only the presentation node → slideSize (1920,1080), no slides
});
test('slide with textbox and shape projects in z-order', () {
  // seed via editor; expect slides[0].contents.map(type) == [Textbox, ShapeObject]
});
test('geometry assembled from separate registers', () {});
test('deleted slide is not projected', () {});
test('group children projected recursively', () {});
test('unknown props are kept in .unknown', () {
  // tx.set(shapeId, 'future_glow', {'radius': 3}) → projected ShapeObject.unknown['future_glow']
});
test('seed then project is identity', () {
  // build a Presentation literal covering every class & union variant; seed; project; expect equals
});
```

- [ ] **Step 2:** Run `dart test test/model`. Expect FAIL.
- [ ] **Step 3:** Implement the five files.
- [ ] **Step 4:** Run the tests. Expect PASS.
- [ ] **Step 5:** Commit: `feat(core): keyx-shaped typed model and projection`

---

### Task 6: Snapshot JSON (`main.json`) and published schema

**Files:**
- Create: `packages/freenote_core/lib/src/format/snapshot_json.dart`, `packages/freenote_core/schema/freenote-1.0.schema.json`
- Test: `packages/freenote_core/test/format/snapshot_json_test.dart`

**Interfaces:**
- Consumes: the model classes (Task 5).
- Produces:
  - `Map<String, Object?> presentationToSnapshot(Presentation p)`
  - `Presentation presentationFromSnapshot(Map<String, Object?> json)`, which
    throws `FreenoteFormatException(String message)` (defined here, exported) on
    structural errors.
  - Every non-primitive object carries
    `"type_identifier": "org.getdown.freenote.content.<name>"`, where `<name>` is
    `presentation`, `slide`, `slide-layout`, `slide-object`, `textbox`,
    `shape`, `image`, `group`, `geometry`, `color.rgba`, … (mirroring `.keyx`
    names under our own prefix).
  - A slide object is
    `{"type_identifier":…slide-object, "id", "source_kind", "placeholder_info": {"type"}?, "is_visible", "object": {"type_identifier":…canvas-object, "<textbox|shape|image|group>": {…}}}`,
    the same one-key union as `.keyx`.
  - Top level: `{"type_identifier", "id", "slide_size", "theme", "stylesheet", "layouts", "slides"}`.
    `theme` is `{"name": themeName}` in this plan; the themes plan fills it out.
  - `unknown` entries are written back at the level they were read from.

- [ ] **Step 1: Write failing tests**

```dart
test('snapshot round-trip is identity', () { /* reuse the full Presentation literal from Task 5 */ });
test('snapshot validates against freenote-1.0.schema.json', () {
  // load schema with package:json_schema; validate presentationToSnapshot(fullLiteral) → valid
});
test('unknown properties round-trip', () {
  // json with extra top-level key, extra shape key, and "extensions":{"org.getdown.freenote":{...}} → from→to preserves all
});
test('missing required field throws FreenoteFormatException', () { /* slide without "contents" */ });
test('wrong union shape throws FreenoteFormatException', () { /* object with two variant keys */ });
```

- [ ] **Step 2:** Run `dart test test/format/snapshot_json_test.dart`. Expect FAIL.
- [ ] **Step 3:** Implement the codec. Write the JSON Schema (Draft 2020-12) by
  hand, matching the shapes above. Set `additionalProperties: true` everywhere
  so newer files still validate.
- [ ] **Step 4:** Run the tests. Expect PASS.
- [ ] **Step 5:** Commit: `feat(core): main.json snapshot codec and JSON Schema`

---

### Task 7: `.freenote` package and atomic save

**Files:**
- Create: `packages/freenote_core/lib/src/format/freenote_package.dart`, `packages/freenote_core/lib/src/format/atomic_write.dart`
- Test: `packages/freenote_core/test/format/freenote_package_test.dart`, `packages/freenote_core/test/format/atomic_write_test.dart`

**Interfaces:**
- Consumes: `DocStore`, `Op.fromJson`/`toJson` (Task 3); `DocumentEditor` (Task 4);
  `projectPresentation`, `seedPresentation` (Task 5); snapshot codec and
  `FreenoteFormatException` (Task 6).
- Produces:
  - `final class FormatVersion { final int major, minor; static const current = FormatVersion(1, 0); }`
  - `final class UnsupportedFormatVersion implements Exception { final FormatVersion found; }`
  - `final class FreenoteDocument { final DocStore store; final Map<String, Uint8List> media; final FormatVersion version; }`.
    The media key is the resource identifier.
  - `Uint8List encodeFreenote(FreenoteDocument doc)`
  - `FreenoteDocument decodeFreenote(Uint8List bytes, {required ActorId importActor})`
  - `Future<void> writeFileAtomically(String path, Uint8List bytes)`
- ZIP layout (decided, deflated):
  - `manifest.json` `{"format":"freenote","format_version":"1.0","generator":"Freenote <version>"}`
  - `main.json` (snapshot)
  - `history/ops.jsonl` (one op JSON per line, in log order)
  - `Data/<identifier>` (media, flat)
  - `Fonts/` is reserved for embedded fonts (spec §5.5, P2). Decoders keep any
    entries found there and re-encode them unchanged. Nothing writes to it yet.
- Decode rules:
  1. Missing `main.json`, invalid JSON, or a bad ZIP raises `FreenoteFormatException`.
  2. A `format_version` major > 1 raises `UnsupportedFormatVersion`.
  3. If `history/ops.jsonl` exists, replay it into a fresh `DocStore` and
     ignore `main.json`.
  4. Otherwise seed from `main.json` with a `LamportClock(importActor)`.
     This covers files written by other tools.
  5. A `Data/` entry not referenced by any resource is still kept.
- `writeFileAtomically` writes `<path>.tmp-<random>` in the same directory,
  flushes, then `rename`s it over `path`. On any error it deletes the temp
  file and rethrows, leaving the original untouched.

- [ ] **Step 1: Write failing tests**

```dart
test('encode → decode preserves projection, log, and media', () {});
test('file without history is seeded from main.json', () {});
test('corrupt zip throws FreenoteFormatException', () { /* random bytes, truncated valid file */ });
test('newer major version refused', () { /* manifest 2.0 → UnsupportedFormatVersion */ });
test('newer minor version opens', () { /* manifest 1.9 + unknown keys in main.json and ops → opens; re-encode keeps them */ });
test('unicode text and media names round-trip', () {
  // text runs '👋 مرحبا 你好 é', media identifier 'фото-1.png' → byte-exact after decode
});
test('200 slides × 30 objects encodes and decodes in under 2 s', () {}, tags: ['perf']);
test('atomic write replaces file; failure leaves original', () {
  // write v1; attempt write into a path whose directory is read-only (or inject failing sink) → original bytes unchanged, no .tmp-* left
});
```

- [ ] **Step 2:** Run `dart test test/format`. Expect FAIL.
- [ ] **Step 3:** Implement both files with `package:archive`.
- [ ] **Step 4:** Run the tests. Expect PASS, with the perf test included.
- [ ] **Step 5:** Commit: `feat(core): .freenote package format and atomic writes`

---

### Task 8: Format adapters, FidelityReport, native adapter

**Files:**
- Create: `packages/freenote_core/lib/src/format/adapter.dart`, `packages/freenote_core/lib/src/format/native_adapter.dart`
- Test: `packages/freenote_core/test/format/adapter_test.dart`

**Interfaces:**
- Consumes: `FreenoteDocument`, `encodeFreenote`, `decodeFreenote` (Task 7); `DocStore`.
- Produces:
  - `enum FidelitySeverity { info, simplified, dropped }`
  - `final class FidelityIssue { final FidelitySeverity severity; final String code; final String message; final ObjectId? objectId; final int? slideIndex; }`
  - `final class FidelityReport { final List<FidelityIssue> issues; bool get isLossless; String summary(); }`.
    `isLossless` is true when there is no `simplified` or `dropped` issue.
    `summary()` returns, for example, `"3 animations simplified, 1 chart dropped"`:
    issues are grouped by `code` and pluralised with the per-code noun from
    `FidelityReport.nouns`. Unknown codes count as `"items"`.
  - `final class ImportResult { final FreenoteDocument document; final FidelityReport report; }`
  - `final class ExportResult { final Uint8List bytes; final FidelityReport report; }`
  - `abstract interface class FormatAdapter`:
    - `String get id`
    - `String get displayName`
    - `List<String> get extensions`: lowercase, without the dot.
    - `bool get canImport`
    - `bool get canExport`
    - `Future<ImportResult> import(Uint8List bytes, {required ActorId actor})`
    - `Future<ExportResult> export(FreenoteDocument doc)`
  - `final class FormatRegistry`:
    - `void register(FormatAdapter a)`: throws `StateError` on a duplicate id.
    - `FormatAdapter? forExtension(String ext)`: case-insensitive.
    - `List<FormatAdapter> get importers`
    - `List<FormatAdapter> get exporters`
    - `static FormatRegistry withBuiltIns()`: registers the native adapter.
  - `final class NativeFreenoteAdapter implements FormatAdapter`: id `freenote`,
    extensions `['freenote']`, and always a lossless report.

- [ ] **Step 1: Write failing tests**

```dart
test('native adapter round-trips losslessly', () {});
test('registry finds by extension case-insensitively', () { /* 'FREENOTE' */ });
test('duplicate adapter id throws', () {});
test('summary groups and pluralises', () {
  // 3× code 'animation' simplified + 1× 'chart' dropped → '3 animations simplified, 1 chart dropped'
});
test('isLossless false when anything simplified or dropped', () {});
```

- [ ] **Step 2:** Run `dart test test/format/adapter_test.dart`. Expect FAIL.
- [ ] **Step 3:** Implement both files and export the public API from
  `freenote_core.dart`. That means everything listed in the Interfaces blocks
  except internal helpers.
- [ ] **Step 4:** Run `dart test`, `dart analyze`, and
  `dart format --set-exit-if-changed .` in the package, then `flutter analyze`
  at the root. Expect everything to PASS or come back clean.
- [ ] **Step 5:** Commit: `feat(core): format adapter interface, fidelity reports, native adapter`
