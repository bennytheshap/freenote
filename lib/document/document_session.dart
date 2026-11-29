import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:freenote_core/freenote_core.dart';
import 'package:path/path.dart' as p;

import 'selection.dart';

/// The live state of one open document: the CRDT store and its editor, undo,
/// the cached projected model, selection and dirty tracking.
final class DocumentSession extends ChangeNotifier {
  /// [sessionId] names this session's recovery file; it defaults to a fresh
  /// id, and recovery passes the id taken from the file name. A session made
  /// with [startDirty] has unsaved changes from the start (a recovered one).
  DocumentSession(
    FreenoteDocument document, {
    String? path,
    ActorId? actor,
    String? sessionId,
    bool startDirty = false,
  }) : this._(
         document,
         path,
         actor ?? newActorId(),
         sessionId ?? newObjectId(),
         startDirty,
       );

  /// A new document: an empty [Presentation] with one empty slide. The seed
  /// is not recorded for undo and the session starts clean.
  factory DocumentSession.untitled({ActorId? actor, String? sessionId}) {
    final id = actor ?? newActorId();
    final store = DocStore();
    DocumentEditor(store, LamportClock(id)).transact('New', (tx) {
      seedPresentation(tx, Presentation());
      seedSlide(tx, Slide(id: ''));
    });
    return DocumentSession._(
      FreenoteDocument(store: store),
      null,
      id,
      sessionId ?? newObjectId(),
      false,
    );
  }

  DocumentSession._(
    FreenoteDocument document,
    this._path,
    ActorId actor,
    this.sessionId,
    bool startDirty,
  ) : _store = document.store,
      _media = Map.of(document.media),
      _extraEntries = document.extraEntries,
      editor = DocumentEditor(document.store, LamportClock(actor)),
      _savedRevision = startDirty ? -1 : 0 {
    undo = UndoManager(editor);
    editor.attachUndo(undo);
    _presentation = projectPresentation(_store);
    _store.addListener(_onStoreChange);
    final slides = _liveSlides();
    _selection = slides.isEmpty
        ? const NoSelection()
        : SlideSelection([slides.first]);
  }

  final DocStore _store;
  final Map<String, Uint8List> _media;
  final Map<String, Uint8List> _extraEntries;
  final DocumentEditor editor;

  /// Names this session's recovery file.
  final String sessionId;
  late final UndoManager undo;

  late Presentation _presentation;
  Selection _selection = const NoSelection();
  int _focusIndex = 0;
  String? _path;
  int _revision = 0;
  int _savedRevision;
  bool _local = false;
  bool _disposed = false;

  /// The projected model; always current with the store.
  Presentation get presentation => _presentation;
  String? get path => _path;
  String get displayName =>
      _path == null ? 'Untitled' : p.basenameWithoutExtension(_path!);
  int get revision => _revision;
  bool get isDirty => _revision != _savedRevision;
  Selection get selection => _selection;
  Map<String, Uint8List> get media => UnmodifiableMapView(_media);
  Map<String, Uint8List> get extraEntries => _extraEntries;

  ObjectId? get focusedSlide => switch (_selection) {
    SlideSelection(:final focus) => focus,
    ObjectSelection(:final slide) => slide,
    NoSelection() => null,
  };

  /// Runs [body] as one undoable transaction, bumping [revision] and
  /// notifying once if it changed anything.
  Transaction edit(String label, void Function(TxBuilder tx) body) {
    return _runLocal(() => editor.transact(label, body))!;
  }

  /// Undoes the latest local transaction; false if nothing happened.
  bool undoLast() => _runLocal(undo.undo)?.ops.isNotEmpty ?? false;

  /// Redoes the latest undone transaction; false if nothing happened.
  bool redoLast() => _runLocal(undo.redo)?.ops.isNotEmpty ?? false;

  void select(Selection s) {
    _selection = s;
    _focusIndex = _indexOf(s) ?? _focusIndex;
    notifyListeners();
  }

  FreenoteDocument toDocument() => FreenoteDocument(
    store: _store,
    media: Map.of(_media),
    extraEntries: _extraEntries,
  );

  /// Stores [bytes] as media and returns its identifier.
  ///
  /// Bytes already stored reuse that identifier and change nothing. Otherwise
  /// [suggestedName] is made a safe, unique identifier. Media is not an op,
  /// so this bumps [revision] itself to make the document dirty.
  String addMedia(String suggestedName, Uint8List bytes) {
    for (final MapEntry(:key, :value) in _media.entries) {
      if (value.length == bytes.length && listEquals(value, bytes)) return key;
    }
    final base = _safeMediaName(suggestedName);
    final ext = p.extension(base);
    final stem = base.substring(0, base.length - ext.length);
    var id = base;
    for (var n = 2; _media.containsKey(id); n++) {
      id = '$stem-$n$ext';
    }
    _media[id] = Uint8List.fromList(bytes);
    _revision++;
    notifyListeners();
    return id;
  }

  /// Records a save of [revision] to [path]. Edits made since [revision]
  /// leave the document dirty.
  void markSaved({required String path, required int revision}) {
    _path = path;
    _savedRevision = revision;
    notifyListeners();
  }

  @override
  void dispose() {
    if (!_disposed) {
      _disposed = true;
      _store.removeListener(_onStoreChange);
    }
    super.dispose();
  }

  T? _runLocal<T extends Object>(T? Function() action) {
    _local = true;
    final T? result;
    try {
      result = action();
    } finally {
      _local = false;
    }
    final ops = switch (result) {
      Transaction(:final ops) => ops,
      _ => const <Op>[],
    };
    if (ops.isNotEmpty) {
      _revision++;
      notifyListeners();
    }
    return result;
  }

  void _onStoreChange(List<Op> applied) {
    if (applied.isEmpty) return;
    _presentation = projectPresentation(_store);
    _reconcile();
    if (!_local) {
      _revision++;
      notifyListeners();
    }
  }

  List<ObjectId> _liveSlides() =>
      _store.children(kPresentationId, ListName.slides);

  int? _indexOf(Selection s) {
    final slides = _liveSlides();
    final id = switch (s) {
      SlideSelection(:final focus) => focus,
      ObjectSelection(:final slide) => slide,
      NoSelection() => null,
    };
    if (id == null) return null;
    final i = slides.indexOf(id);
    return i < 0 ? null : i;
  }

  void _reconcile() {
    final slides = _liveSlides();
    final live = slides.toSet();
    final current = _selection;
    Selection next = current;
    switch (current) {
      case NoSelection():
        // Slides came back (undo of deleting them all, a remote add):
        // select one, as Keynote does.
        if (slides.isNotEmpty) next = _fallback(slides);
      case SlideSelection(slides: final ids, :final focus):
        final kept = [
          for (final id in slides)
            if (ids.contains(id)) id,
        ];
        if (kept.length != ids.length) {
          next = kept.isEmpty
              ? _fallback(slides)
              : SlideSelection(
                  kept,
                  focus: kept.contains(focus) ? focus : null,
                );
        }
      case ObjectSelection(:final slide, :final objects):
        if (!live.contains(slide)) {
          next = _fallback(slides);
        } else {
          // Drop objects that are gone or no longer on the slide.
          final kept = {
            for (final id in objects)
              if (locateObject(_presentation, id)?.slide?.id == slide) id,
          };
          if (kept.length != objects.length) {
            next = kept.isEmpty
                ? SlideSelection([slide])
                : ObjectSelection(slide, kept);
          }
        }
    }
    _selection = next;
    _focusIndex = _indexOf(next) ?? _focusIndex;
  }

  Selection _fallback(List<ObjectId> slides) {
    if (slides.isEmpty) return const NoSelection();
    final i = _focusIndex.clamp(0, slides.length - 1);
    return SlideSelection([slides[i]]);
  }
}

final _unsafeNameChars = RegExp(r'[/\\:\u0000-\u001f\u007f]');

/// [name] as a single safe path segment: separators, drive colons and
/// control characters become `-`, leading dots, trailing dots and
/// whitespace go, and an empty result is `image`.
String _safeMediaName(String name) {
  var s = name.replaceAll(_unsafeNameChars, '-').trim();
  s = s.replaceFirst(RegExp(r'^\.+'), '');
  s = s.replaceFirst(RegExp(r'[.\s]+$'), '').trim();
  return s.isEmpty ? 'image' : s;
}
