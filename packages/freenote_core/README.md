# freenote_core

The pure-Dart core of Freenote: the presentation document model, its CRDT
store, per-user undo, the `main.json` snapshot and the `.freenote` package
format. It has no Flutter dependency, so it runs in tests, command-line
tools and isolates.

The file format is specified in [FORMAT.md](FORMAT.md); the `main.json`
snapshot is described by the JSON Schema in
[schema/freenote-1.0.schema.json](schema/freenote-1.0.schema.json).

## Layers

Everything is exported from `package:freenote_core/freenote_core.dart`.

### CRDT store (`lib/src/crdt`)

- `DocStore`: an op-based CRDT of nodes with last-writer-wins property
  registers. `apply`/`applyAll` take ops in any order, any number of times;
  `node(id)` returns a read-only `NodeView`, `children(parent, list)` the
  ordered live children. `addListener` reports the ops that changed state.
- `Op` (`CreateNode`, `SetProp`) with `toJson`/`Op.fromJson`; reserved keys
  `kDeleted` (`$deleted`) and `kPosition` (`$position`).
- `OpStamp` (Lamport `[counter, actor]`) and `LamportClock`.
- `keyBetween` for fractional order keys; `newObjectId`/`newActorId`.

### Editing (`lib/src/edit`)

- `DocumentEditor`: the local editing entry point. `transact(label, body)`
  runs a `TxBuilder` body (`create`, `set`, `move`, `delete`) and applies its
  ops at once, returning a `Transaction` with the prior values.
  `applyRemote` merges ops from another replica.
- `UndoManager`: per-user undo/redo of local transactions. Undo never
  overwrites a value someone else wrote since; an undo or redo that would
  change nothing is not pushed.

### Model (`lib/src/model`)

- Immutable `.keyx`-shaped model: `Presentation`, `SlideLayout`, `Slide`,
  `SlideObject`, canvas objects (`Textbox`, `ShapeObject`, `ImageObject`,
  `Group`, `UnknownObject`) and values (`Color`, `Fill`, `GradientStop`,
  `Stroke`, `Shadow`, `Text`, `Resource`, `ShapePath`, …). Every class has
  `toJson`/`fromJson` and keeps keys it does not understand in `unknown`.
- `seedPresentation(tx, presentation)` writes a model into a transaction;
  `projectPresentation(store)` builds the model from a store. Seeding and
  projecting round-trip exactly.
- `schema.dart`: the store layout constants (`NodeType`, `ListName`, `Prop`,
  `kPresentationId`, `kUnknownPrefix`).

### Formats (`lib/src/format`)

- `presentationToSnapshot`/`presentationFromSnapshot`: the `main.json`
  snapshot (the model JSON plus `type_identifier`s). Structural errors throw
  `FreenoteFormatException`.
- `FreenoteDocument`, `encodeFreenote`, `decodeFreenote`: the `.freenote` ZIP
  package (store, media, extra entries). `FormatVersion` holds the version
  rules; `UnsupportedFormatVersion` is thrown for a newer major version.
- `writeFileAtomically`: replace a file so readers never see a partial
  write.
- `FormatAdapter`, `FormatRegistry`, `FidelityReport`: the interface for
  import/export converters; `NativeFreenoteAdapter` is the lossless built-in.

## Example

```dart
import 'package:freenote_core/freenote_core.dart';

void main() {
  final store = DocStore();
  final editor = DocumentEditor(store, LamportClock(newActorId()));
  editor.transact('New', (tx) => seedPresentation(tx, Presentation()));
  final undo = UndoManager(editor);
  editor.attachUndo(undo);

  editor.transact('Add Slide', (tx) {
    tx.create(NodeType.slide, parent: kPresentationId, list: ListName.slides);
  });
  print(projectPresentation(store).slides.length); // 1
  undo.undo();
  print(projectPresentation(store).slides.length); // 0

  final bytes = encodeFreenote(FreenoteDocument(store: store));
  final reopened = decodeFreenote(bytes, importActor: newActorId());
  print(projectPresentation(reopened.store) == projectPresentation(store));
}
```

## Development

From this directory:

```sh
dart test
dart analyze
dart format --set-exit-if-changed .
```
