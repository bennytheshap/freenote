import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:freenote_core/freenote_core.dart';
import 'package:path/path.dart' as p;

import '../document/document_io.dart';
import '../document/document_session.dart';
import '../shell/alerts.dart';
import '../shell/notes/notes_controller.dart';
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
    _session?.addListener(notifyListeners);
  }

  @visibleForTesting
  AppState.forTest(DocumentSession? session, {AppServices? services})
    : this(session: session, services: services);

  final AppServices services;

  DocumentSession? _session;
  PanelState _panels = const PanelState();
  CanvasZoom _zoom = const ZoomFit();
  double _fitScale = 1.0;
  final NotesController notes = NotesController();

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
  /// zoom to fit.
  void replaceSession(DocumentSession? next) {
    final old = _session;
    old?.removeListener(notifyListeners);
    _session = next;
    next?.addListener(notifyListeners);
    _zoom = const ZoomFit();
    notifyListeners();
    old?.dispose();
  }

  // Flows. Each commits uncommitted presenter notes (`notes.flush()`, which
  // is synchronous) before it captures or replaces the session.

  /// Tail of the save queue: saves run one at a time, so the file never sees
  /// interleaved writes and a later save writes the newer state.
  Future<void> _saveTail = Future.value();

  bool _swapping = false;

  /// Runs a flow that can replace the session. A call made while another
  /// such flow is in progress is ignored, not queued.
  Future<void> _exclusive(Future<void> Function() flow) async {
    if (_swapping) return;
    _swapping = true;
    try {
      await flow();
    } finally {
      _swapping = false;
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
    _swap(DocumentSession(result.document, path: path, actor: actor));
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
    notes.flush();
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
    notes.flush();
    final path = await services.dialogs.pickSave(suggestedName: s.displayName);
    if (path == null || !identical(_session, s)) return;
    await _save(s, path);
  }

  /// Writes a copy to a picked path and opens the copy, as Keynote does.
  Future<void> duplicate() => _exclusive(_duplicate);

  Future<void> _duplicate() async {
    final s = _session;
    if (s == null) return;
    notes.flush();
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
      notes.flush();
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
      notes.flush();
      // Taken together, before any await: [revision] is exactly the state
      // [toDocument] captures, so edits made during the write stay dirty.
      final revisionAtStart = s.revision;
      final doc = s.toDocument();
      final error = await _write(doc, path);
      if (error == null && identical(_session, s)) {
        s.markSaved(path: path, revision: revisionAtStart);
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

  Future<T> _serialized<T>(Future<T> Function() job) {
    final done = Completer<T>();
    final previous = _saveTail;
    _saveTail = done.future.then((_) {}, onError: (_) {});
    previous.then((_) async {
      try {
        done.complete(await job());
      } catch (e, st) {
        done.completeError(e, st);
      }
    });
    return done.future;
  }

  /// Settles the current session before it is replaced or closed. Returns
  /// true only when it is safe to drop it: saved with no edits since, or
  /// deliberately deleted. Edits that arrive while a save runs trigger
  /// another save (up to [_maxRetireSaves] in all); if the session is still
  /// dirty after that the operation stops and the session stays.
  Future<bool> _retireCurrent() async {
    final s = _session;
    if (s == null) return true;
    notes.flush();
    var path = s.path;
    if (path == null) {
      if (!s.isDirty && !s.undo.canUndo) return true;
      switch (await services.alerts.keepNewPresentation()) {
        case KeepChoice.cancel:
          return false;
        case KeepChoice.delete:
          _discardRecovery(s);
          return identical(_session, s);
        case KeepChoice.save:
          final target = await services.dialogs.pickSave(
            suggestedName: s.displayName,
          );
          if (target == null || !identical(_session, s)) return false;
          if (!await _save(s, target)) return false;
          path = target;
      }
    }
    for (var i = 0; i < _maxRetireSaves; i++) {
      notes.flush();
      if (!identical(_session, s)) return false;
      if (!s.isDirty) return true;
      if (!await _save(s, path)) return false;
    }
    notes.flush();
    return identical(_session, s) && !s.isDirty;
  }

  static const _maxRetireSaves = 3;

  /// Replaces the session. Only called right after [_retireCurrent], with no
  /// await between, so nothing typed since its final flush can be lost.
  void _swap(DocumentSession? next) => replaceSession(next);

  /// Where the autosaver's recovery file for [session] is deleted.
  void _discardRecovery(DocumentSession session) {}

  List<String> get _importable => [
    for (final a in services.io.registry.importers) ...a.extensions,
  ];

  @override
  void dispose() {
    _session?.removeListener(notifyListeners);
    super.dispose();
  }
}
