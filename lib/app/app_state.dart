import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Axis, Offset;
import 'package:freenote_core/freenote_core.dart';
import 'package:path/path.dart' as p;

import '../canvas/media_images.dart';
import '../canvas/text_edit/text_edit_handle.dart';
import '../document/document_io.dart';
import '../document/document_session.dart';
import '../document/file_dialogs.dart' show PickedImage;
import '../document/image_inserter.dart';
import '../document/object_clipboard.dart';
import '../document/object_commands.dart';
import '../document/recent_files.dart';
import '../document/selection.dart';
import '../shell/alerts.dart';
import 'editor_flush.dart';
import 'scope.dart';

enum InspectorMode { format, animate, document }

/// Which panels of the document window are showing.
final class PanelState {
  const PanelState({
    this.navigator = true,
    this.inspector = true,
    this.notes = false,
    this.toolbar = true,
    this.mode = InspectorMode.format,
  });

  final bool navigator, inspector, notes, toolbar;
  final InspectorMode mode;

  PanelState copyWith({
    bool? navigator,
    bool? inspector,
    bool? notes,
    bool? toolbar,
    InspectorMode? mode,
  }) => PanelState(
    navigator: navigator ?? this.navigator,
    inspector: inspector ?? this.inspector,
    notes: notes ?? this.notes,
    toolbar: toolbar ?? this.toolbar,
    mode: mode ?? this.mode,
  );
}

/// How the canvas is scaled: to fit the viewport, or a fixed scale.
sealed class CanvasZoom {
  const CanvasZoom();
}

final class ZoomFit extends CanvasZoom {
  const ZoomFit();

  @override
  bool operator ==(Object other) => other is ZoomFit;

  @override
  int get hashCode => (ZoomFit).hashCode;
}

final class ZoomPercent extends CanvasZoom {
  const ZoomPercent(this.scale);

  final double scale;

  @override
  bool operator ==(Object other) =>
      other is ZoomPercent && other.scale == scale;

  @override
  int get hashCode => scale.hashCode;
}

const kZoomLevels = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0, 4.0];

/// Window-level state: the open document, panels and zoom. Notifies when any
/// of them, or the session itself, changes.
final class AppState extends ChangeNotifier {
  AppState({DocumentSession? session, AppServices? services})
    : services = services ?? AppServices() {
    _session = session;
    _session?.addListener(_onSession);
    final auto = this.services.autosaver;
    if (auto != null) {
      auto.beforeSave = editors.flushAll;
      if (session != null) auto.attach(session);
    }
  }

  @visibleForTesting
  AppState.forTest(DocumentSession? session, {AppServices? services})
    : this(session: session, services: services);

  final AppServices services;

  DocumentSession? _session;
  PanelState _panels = const PanelState();
  CanvasZoom _zoom = const ZoomFit();
  double _fitScale = 1.0;

  /// In-progress editors (notes pane, canvas text) to commit before undo,
  /// save, close, quit and session swaps.
  final EditorFlush editors = EditorFlush();

  MediaImages _images = MediaImages();

  /// The decoded-image cache shared by the canvas and the thumbnails.
  MediaImages get images => _images;

  /// The object clipboard. One per app; it outlives session swaps, so
  /// objects copied in one document paste into the next.
  final ObjectClipboard clipboard = ObjectClipboard();

  TextEditHandle? _textEdit;

  /// The active canvas text editor, or null. While set, Bold/Italic/
  /// Underline act on its selection. Set by the canvas text editor.
  TextEditHandle? get textEdit => _textEdit;
  set textEdit(TextEditHandle? h) {
    if (identical(h, _textEdit)) return;
    _textEdit = h;
    notifyListeners();
  }

  ({ObjectId object, bool selectAll})? _textEditRequest;

  /// Asks the canvas to open the text editor on [object] (e.g. a text box
  /// just inserted, with [selectAll] so typing replaces its placeholder).
  /// The canvas showing the object's slide takes it with
  /// [takeTextEditRequest].
  void requestTextEdit(ObjectId object, {bool selectAll = false}) {
    _textEditRequest = (object: object, selectAll: selectAll);
    notifyListeners();
  }

  /// The pending [requestTextEdit], cleared.
  ({ObjectId object, bool selectAll})? takeTextEditRequest() {
    final r = _textEditRequest;
    _textEditRequest = null;
    return r;
  }

  /// The pending [requestTextEdit] without clearing it.
  ObjectId? get pendingTextEdit => _textEditRequest?.object;

  ObjectId? _cropObject;

  /// The image object currently in crop mode, or null. The single source of
  /// truth for crop mode: it is cleared (not merely hidden) as soon as the
  /// selection stops being exactly that one unlocked image, a modal opens
  /// or the session changes, so crop mode never comes back on its own.
  ObjectId? get cropObject {
    if (_cropObject != null && !_cropStillValid()) _cropObject = null;
    return _cropObject;
  }

  bool _cropStillValid() {
    final id = _cropObject;
    if (id == null || !canCropSelection) return false;
    final sel = _session!.selection as ObjectSelection;
    return sel.objects.single == id;
  }

  /// Session changes: drop a crop mode whose condition no longer holds,
  /// then tell listeners.
  void _onSession() {
    if (_cropObject != null && !_cropStillValid()) _cropObject = null;
    notifyListeners();
  }

  /// Whether the current selection can enter crop mode: exactly one unlocked
  /// [ImageObject] on the focused slide, and no modal open.
  bool get canCropSelection {
    final s = _session;
    if (s == null || modalOpen) return false;
    final sel = s.selection;
    if (sel is! ObjectSelection || sel.objects.length != 1) return false;
    final l = locateObject(s.presentation, sel.objects.single);
    if (l == null || l.slide?.id != sel.slide) return false;
    final o = l.object.object;
    if (o is! ImageObject) return false;
    return !o.locked && !l.ancestors.any((a) => a.object.locked);
  }

  /// Enters or leaves crop mode. Passing null leaves crop mode; passing an id
  /// enters only when [canCropSelection] holds for that id.
  void setCropObject(ObjectId? id) {
    if (id != null) {
      if (!canCropSelection) return;
      final sel = _session!.selection as ObjectSelection;
      if (sel.objects.single != id) return;
    }
    if (_cropObject == id) return;
    _cropObject = id;
    notifyListeners();
  }

  bool _canvasFocused = false;

  /// Whether the slide canvas holds keyboard focus. Select All, Copy, Cut
  /// and Paste then act on objects even without an object selection. Set
  /// by the canvas.
  bool get canvasFocused => _canvasFocused;
  set canvasFocused(bool v) {
    if (v == _canvasFocused) return;
    _canvasFocused = v;
    notifyListeners();
  }

  DocumentSession? get session => _session;
  PanelState get panels => _panels;
  CanvasZoom get zoom => _zoom;
  set zoom(CanvasZoom z) {
    if (z == _zoom) return;
    _zoom = z;
    notifyListeners();
  }

  /// The viewport's current fit scale; 1.0 until the canvas reports one.
  double get fitScale => _fitScale;
  set fitScale(double v) {
    if (v == _fitScale) return;
    _fitScale = v;
    notifyListeners();
  }

  void setPanels(PanelState p) {
    _panels = p;
    notifyListeners();
  }

  /// Swaps in [next] (or none), disposing the previous session and resetting
  /// zoom to fit. Only called right after [_retireCurrent], with no await
  /// between, so nothing typed since its final flush can be lost; there is
  /// deliberately no public way to replace a session without settling it.
  void _swap(DocumentSession? next) {
    final old = _session;
    final oldPath = old?.path;
    old?.removeListener(_onSession);
    _session = next;
    _cropObject = null;
    _images.clear();
    _images = MediaImages();
    next?.addListener(_onSession);
    final auto = services.autosaver;
    if (next == null) {
      auto?.detach();
    } else {
      auto?.attach(next);
    }
    _zoom = const ZoomFit();
    notifyListeners();
    old?.dispose();
    // The session's file keeps its security scope until the session ends.
    if (oldPath != null) unawaited(_release(oldPath));
  }

  Future<void> _release(String path) async {
    try {
      await services.recents?.release(path);
    } on Object {
      // Nothing to do: the scope ends with the process anyway.
    }
  }

  Future<void> _remember(String path) async {
    try {
      await services.recents?.add(path);
    } on Object {
      // A recents failure must never fail the open or save.
    }
  }

  // Flows. Each commits text held by in-progress editors
  // (`editors.flushAll()`, which is synchronous) before it captures or replaces
  // the session.

  bool _swapping = false;
  bool _disposed = false;

  /// True while New, Open, Close, Duplicate or the quit flow runs. The
  /// commands that start such flows are disabled meanwhile.
  bool get busy => _swapping;

  void _setSwapping(bool value) {
    if (_swapping == value) return;
    _swapping = value;
    if (!_disposed) notifyListeners();
  }

  int _modals = 0;

  /// True while an alert or sheet is showing over the window. Document
  /// commands are disabled meanwhile, so nothing changes behind it.
  bool get modalOpen => _modals > 0;

  /// Called by the app's navigator observer as dialogs come and go. The
  /// count changes at once; listeners hear about it in a microtask, since
  /// the navigator may report a route while the tree is being built.
  void modalShown() => _changeModals(1);
  void modalHidden() => _changeModals(-1);

  void _changeModals(int delta) {
    _modals = (_modals + delta).clamp(0, 1 << 30);
    if (_modals > 0) _cropObject = null;
    scheduleMicrotask(() {
      if (!_disposed) notifyListeners();
    });
  }

  /// Runs a flow that can replace the session. A call made while another
  /// such flow is in progress is ignored, not queued.
  Future<void> _exclusive(Future<void> Function() flow) async {
    if (_swapping) return;
    _setSwapping(true);
    try {
      await flow();
    } finally {
      _setSwapping(false);
    }
  }

  Future<void> newDocument() => _exclusive(() async {
    if (!await _retireCurrent()) return;
    _swap(DocumentSession.untitled());
  });

  /// Picks a file, then opens it.
  Future<void> open() => _exclusive(() async {
    final path = await services.dialogs.pickOpen(extensions: _importable);
    if (path != null) await _openPath(path);
  });

  /// Opens [path] into a new session.
  ///
  /// The order is: read and decode the file (a failure alerts and changes
  /// nothing), then settle the current session (save it, or ask keep/delete
  /// for an untitled one; cancel or a failed save aborts), then swap, then
  /// show the fidelity report when the import was lossy.
  ///
  /// Opening the file that is already open does nothing. A call made while
  /// another new/open/close/duplicate is in progress is ignored.
  Future<void> openPath(String path) => _exclusive(() => _openPath(path));

  /// Opens a file from the recent list: resolves its bookmark (starting
  /// security-scoped access), then opens it like [openPath]. A file that is
  /// gone is reported, dropped from the list, and the session is untouched.
  Future<void> openRecent(RecentFile file) => _exclusive(() async {
    final recents = services.recents;
    if (recents == null) return;
    final path = await recents.resolve(file);
    if (path == null) {
      await services.alerts.notFound(file.displayName);
      return;
    }
    await _openPath(path);
    // The open was refused, failed or was a no-op: nothing holds the scope
    // taken by resolve, unless it is the file that is already open.
    if (!_isCurrentFile(path)) await _release(path);
  });

  bool _isCurrentFile(String path) {
    final current = _session?.path;
    return current != null && _canonical(current) == _canonical(path);
  }

  String _canonical(String path) => p.normalize(p.absolute(path));

  Future<void> _openPath(String path) async {
    if (_isCurrentFile(path)) return;
    final name = p.basename(path);
    if (!await File(path).exists()) {
      await services.alerts.notFound(p.basenameWithoutExtension(name));
      return;
    }
    final actor = newActorId();
    final OpenResult result;
    try {
      result = await services.io.open(path, actor: actor);
    } on DocumentIoException catch (e) {
      await services.alerts.error(e);
      return;
    }
    if (!await _retireCurrent()) return;
    if (_isCurrentFile(path)) {
      // Keep sheet → Save… chose this very file: the session now IS it,
      // and the copy decoded above is stale.
      await _remember(path);
      return;
    }
    _swap(DocumentSession(result.document, path: path, actor: actor));
    await _remember(path);
    if (!result.report.isLossless) {
      await services.alerts.fidelity(name, result.report);
    }
  }

  /// Settles the current session and closes it to the start view.
  Future<void> close() => _exclusive(() async {
    if (_session == null) return;
    if (!await _retireCurrent()) return;
    _swap(null);
  });

  Future<void> save() async {
    final s = _session;
    if (s == null) return;
    editors.flushAll();
    final path = s.path;
    if (path == null) {
      await saveAs();
    } else {
      await _save(s, path);
    }
  }

  Future<void> saveAs() async {
    final s = _session;
    if (s == null) return;
    editors.flushAll();
    final path = await services.dialogs.pickSave(suggestedName: s.displayName);
    if (path == null || !identical(_session, s)) return;
    if (await _save(s, path)) await _remember(path);
  }

  /// Writes a copy to a picked path and opens the copy, as Keynote does.
  Future<void> duplicate() => _exclusive(_duplicate);

  Future<void> _duplicate() async {
    final s = _session;
    if (s == null) return;
    editors.flushAll();
    final path = await services.dialogs.pickSave(
      suggestedName: '${s.displayName} copy',
    );
    if (path == null || !identical(_session, s)) return;
    if (_isCurrentFile(path)) {
      // Never overwrite the original with itself.
      await services.alerts.error(
        DocumentIoException(
          fileName: p.basename(path),
          reason: 'Choose a different name for the copy.',
          saving: true,
        ),
      );
      return;
    }
    final error = await _serialized(() async {
      editors.flushAll();
      return _write(s.toDocument(), path);
    });
    if (error != null) {
      await services.alerts.error(error);
      return;
    }
    await _openPath(path);
  }

  /// Saves [s] to [path] and records it; alerts and returns false on failure.
  Future<bool> _save(DocumentSession s, String path) async {
    final error = await _serialized(() async {
      editors.flushAll();
      // Taken together, before any await: [revision] is exactly the state
      // [toDocument] captures, so edits made during the write stay dirty.
      final previous = s.path;
      final revisionAtStart = s.revision;
      final doc = s.toDocument();
      final error = await _write(doc, path);
      if (error == null) {
        if (identical(_session, s)) {
          s.markSaved(path: path, revision: revisionAtStart);
          if (previous != null && _canonical(previous) != _canonical(path)) {
            unawaited(_release(previous));
          }
        }
        // The document has a real file now; the recovery copy (if any) is
        // stale. Inside the job so no queued autosave can write it later.
        await services.recovery?.discard(s.sessionId);
      }
      return error;
    });
    if (error == null) return true;
    await services.alerts.error(error);
    return false;
  }

  Future<DocumentIoException?> _write(FreenoteDocument doc, String path) async {
    try {
      await services.io.save(doc, path);
      return null;
    } on DocumentIoException catch (e) {
      return e;
    }
  }

  /// Saves run one at a time on the queue shared with the autosaver, so a
  /// file never sees interleaved writes and a later save writes the newer
  /// state.
  Future<T> _serialized<T>(Future<T> Function() job) =>
      services.saveQueue.run(job);

  /// Settles the current session before it is replaced or closed. Returns
  /// true only when it is safe to drop it: saved with no edits since, or
  /// deliberately deleted. Edits that arrive while a save runs trigger
  /// another save (up to [_maxRetireSaves] in all); if the session is still
  /// dirty after that the operation stops and the session stays.
  Future<bool> _retireCurrent() async {
    final s = _session;
    if (s == null) return true;
    editors.flushAll();
    var path = s.path;
    if (path == null) {
      // Pristine: autosave never writes for an unchanged session, so there
      // is no recovery file to leave behind either.
      if (!s.isDirty && !s.undo.canUndo) return true;
      switch (await services.alerts.keepNewPresentation()) {
        case KeepChoice.cancel:
          return false;
        case KeepChoice.delete:
          if (!identical(_session, s)) return false;
          // Stop autosave first: a timer must not rewrite the file after it
          // is deleted. The session is dropped by the caller right after.
          services.autosaver?.detach();
          await _discardRecovery(s);
          return identical(_session, s);
        case KeepChoice.save:
          final target = await services.dialogs.pickSave(
            suggestedName: s.displayName,
          );
          if (target == null || !identical(_session, s)) return false;
          if (!await _save(s, target)) return false;
          await _remember(target);
          path = target;
      }
    }
    for (var i = 0; i < _maxRetireSaves; i++) {
      editors.flushAll();
      if (!identical(_session, s)) return false;
      if (!s.isDirty) return true;
      if (!await _save(s, path)) return false;
    }
    editors.flushAll();
    if (identical(_session, s) && !s.isDirty) return true;
    if (identical(_session, s)) {
      await services.alerts.error(
        DocumentIoException(
          fileName: p.basename(s.path ?? s.displayName),
          reason: 'The document kept changing while it was being saved.',
          saving: true,
        ),
      );
    }
    return false;
  }

  static const _maxRetireSaves = 3;

  /// Deletes the recovery file for [session], on the save queue so it is
  /// ordered after any write already in flight.
  Future<void> _discardRecovery(DocumentSession session) {
    final recovery = services.recovery;
    if (recovery == null) return Future.value();
    return _serialized(() => recovery.discard(session.sessionId));
  }

  /// The quit flow: commits editors, writes any pending autosave, then settles
  /// the current session exactly as [close] does (a saved document is saved
  /// if it changed; an untitled one with edits asks Delete/Cancel/Save…).
  /// True means the app may exit; false means the user cancelled, a save
  /// failed, or another flow is in progress. The session is not swapped out:
  /// the process is about to end.
  ///
  /// Never throws: an unexpected error is shown and cancels the quit.
  Future<bool> prepareToQuit() async {
    if (_swapping) return false;
    _setSwapping(true);
    try {
      editors.flushAll();
      await services.autosaver?.flush();
      return await _retireCurrent();
    } on Object catch (e) {
      try {
        await services.alerts.error(
          DocumentIoException(
            fileName: _session?.displayName ?? 'Freenote',
            reason: 'Freenote could not finish before quitting ($e).',
            saving: true,
          ),
        );
      } on Object {
        // Nothing more can be done; the quit is cancelled regardless.
      }
      return false;
    } finally {
      _setSwapping(false);
    }
  }

  // Object insertion and arrangement. Menu items call these directly (as
  // Open Recent calls [openRecent]), so each guards itself like
  // [FreenoteCommands.isEnabled] would.

  /// Whether objects can be inserted now: a slide is focused, no alert or
  /// sheet is up and no flow is running.
  bool get canInsertObjects =>
      !modalOpen && !busy && _session?.focusedSlide != null;

  bool get canAlign => !modalOpen && (_session?.canAlign ?? false);

  bool get canDistribute => !modalOpen && (_session?.canDistribute ?? false);

  /// Inserts a [preset] shape (a key of `kShapeDefaults`) on the focused
  /// slide. An unknown preset or a guard does nothing.
  void insertShape(String preset) {
    if (!canInsertObjects) return;
    try {
      _session!.insertShape(preset);
    } on ArgumentError {
      // Unknown preset: nothing to insert.
    }
  }

  void align(ObjectAlign a) {
    if (canAlign) _session!.alignSelected(a);
  }

  void distribute(Axis axis) {
    if (canDistribute) _session!.distributeSelected(axis);
  }

  bool _pickingImage = false;

  /// Image…: picks an image file and inserts it on the focused slide.
  ///
  /// Editors are flushed first. Cancel does nothing. A file that is not a
  /// usable image is reported with `alerts.message` and leaves the document
  /// untouched: the bytes are added as media only once the image checks
  /// out and the session that asked is still current with a slide focused.
  /// A second call while one is picking is ignored.
  Future<void> insertImageFromPicker() async {
    if (_pickingImage || !canInsertObjects) return;
    _pickingImage = true;
    try {
      editors.flushAll();
      final PickedImage? picked;
      try {
        picked = await services.dialogs.pickImage();
      } on Object {
        await services.alerts.message(
          "Can't insert image",
          'The file could not be chosen.',
        );
        return;
      }
      if (picked == null) return;
      await imageInserter.insertFiles([picked]);
    } finally {
      _pickingImage = false;
    }
  }

  /// The shared path for inserting image files (picker and drop).
  late final ImageInserter imageInserter = ImageInserter(
    session: () => _session,
    canInsert: () => canInsertObjects,
    alerts: () => services.alerts,
  );

  /// Inserts dropped image [files] on the focused slide, the first centred on
  /// [at] (slide points), as one undo step. Editors are flushed first. Files
  /// that are not images, or cannot be read, are reported by name; the rest
  /// still insert. Never throws.
  Future<void> insertDroppedImages(List<PickedImage> files, Offset at) async {
    if (!canInsertObjects || files.isEmpty) return;
    editors.flushAll();
    await imageInserter.insertFiles(files, at: at, requireImageExtension: true);
  }

  List<String> get _importable => [
    for (final a in services.io.registry.importers) ...a.extensions,
  ];

  @override
  void dispose() {
    _disposed = true;
    _session?.removeListener(_onSession);
    _images.clear();
    services.autosaver?.dispose();
    super.dispose();
  }
}
