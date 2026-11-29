import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:freenote_core/freenote_core.dart';
import 'package:path/path.dart' as p;

import '../shell/alerts.dart';
import 'document_io.dart';
import 'document_session.dart';
import 'save_queue.dart';

const _extension = '.freenote';

/// Where untitled documents are kept between manual saves, so a crash does
/// not lose them. One `<sessionId>.freenote` file per session in [dir].
final class RecoveryStore {
  RecoveryStore(this.dir);

  final Directory dir;

  String pathFor(String sessionId) => p.join(dir.path, '$sessionId$_extension');

  /// The recovery files, newest first.
  Future<List<File>> pending() async {
    if (!await dir.exists()) return const [];
    final entries = <(File, DateTime)>[];
    await for (final e in dir.list()) {
      if (e is! File || p.extension(e.path) != _extension) continue;
      try {
        entries.add((e, await e.lastModified()));
      } on FileSystemException {
        continue; // vanished while listing
      }
    }
    entries.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final e in entries) e.$1];
  }

  /// Deletes the recovery file for [sessionId]; a missing file is fine.
  /// Never throws: a file that can't be deleted is only logged (it is
  /// offered again, or cleaned up, at the next launch).
  Future<void> discard(String sessionId) async {
    try {
      await File(pathFor(sessionId)).delete();
    } on PathNotFoundException {
      // Already gone.
    } on FileSystemException catch (e) {
      debugPrint('Freenote: could not delete recovery file: $e');
    }
  }
}

/// Opens the newest readable recovery file as an untitled, unsaved session
/// that keeps the file's session id, and deletes every other recovery file.
/// A file that cannot be read is skipped and the next newest is tried.
/// Returns null when there is nothing to recover; unreadable files are left
/// alone in that case. Never throws: launch must not fail because the
/// recovery folder can't be read.
Future<DocumentSession?> recoverSession(
  RecoveryStore recovery,
  DocumentIo io,
) async {
  final List<File> files;
  try {
    files = await recovery.pending();
  } on Object catch (e) {
    debugPrint('Freenote: could not read the recovery folder: $e');
    return null;
  }
  for (final f in files) {
    final actor = newActorId();
    final OpenResult result;
    try {
      result = await io.open(f.path, actor: actor);
    } on DocumentIoException {
      continue;
    }
    final id = p.basenameWithoutExtension(f.path);
    try {
      for (final other in files) {
        if (other.path != f.path) {
          await recovery.discard(p.basenameWithoutExtension(other.path));
        }
      }
    } on Object catch (e) {
      // Leftovers are harmless; they are tried again at the next launch.
      debugPrint('Freenote: could not clean up recovery files: $e');
    }
    return DocumentSession(
      result.document,
      actor: actor,
      sessionId: id,
      startDirty: true,
    );
  }
  return null;
}

typedef TimerFactory = Timer Function(Duration d, void Function() callback);

Timer _realTimer(Duration d, void Function() callback) => Timer(d, callback);

/// Saves the current session in the background.
///
/// A save starts [idle] after the last change, and at most [maxDelay] after
/// the first unsaved change. A saved document is written to its own path and
/// marked saved; an untitled one is written to its recovery file and stays
/// dirty. One save runs at a time (all of them go through [queue], which the
/// app shares with manual saves); changes made during a save schedule
/// another. A failure is reported once per streak of failures; the next
/// change tries again, and a success ends the streak.
final class Autosaver {
  Autosaver({
    required this.io,
    required this.recovery,
    required this.alerts,
    this.idle = const Duration(seconds: 2),
    this.maxDelay = const Duration(seconds: 30),
    SaveQueue? queue,
    TimerFactory timerFactory = _realTimer,
  }) : queue = queue ?? SaveQueue(),
       _timer = timerFactory;

  final DocumentIo io;
  final RecoveryStore recovery;
  final AlertPresenter alerts;
  final Duration idle, maxDelay;
  final SaveQueue queue;
  final TimerFactory _timer;

  /// Called at the start of every save, before the document is captured, to
  /// commit text the UI still holds (presenter notes).
  VoidCallback? beforeSave;

  DocumentSession? _session;
  int _seenRevision = 0;

  /// For an untitled session: the revision its recovery file holds.
  int _recoveredRevision = 0;
  Timer? _idle, _cap;
  Future<void>? _inflight;
  bool _rerun = false;
  bool _alerted = false;
  bool _disposed = false;

  /// True while a save is running or queued to run.
  bool get isSaving => _inflight != null;

  /// Whether the current session has changes that are not yet written.
  bool get hasPending {
    final s = _session;
    if (s == null) return false;
    return _idle != null || _cap != null || _inflight != null || _needsSave(s);
  }

  bool _needsSave(DocumentSession s) =>
      s.path != null ? s.isDirty : s.revision != _recoveredRevision;

  /// Starts watching [s] (and stops watching the previous session). Changes
  /// from now on are saved; the state [s] has now is taken as already
  /// persisted.
  void attach(DocumentSession s) {
    if (_disposed) return;
    detach();
    _session = s;
    _seenRevision = s.revision;
    _recoveredRevision = s.revision;
    _alerted = false;
    s.addListener(_onChange);
  }

  /// Stops watching and cancels scheduled saves. A save already running
  /// finishes its write but touches nothing afterwards.
  void detach() {
    _session?.removeListener(_onChange);
    _session = null;
    _cancelTimers();
    _rerun = false;
  }

  /// Writes any pending change now, after waiting for a save in progress.
  Future<void> flush() async {
    _cancelTimers();
    await _inflight;
    final s = _session;
    if (s == null || !_needsSave(s)) return;
    _start();
    await _inflight;
  }

  void dispose() {
    _disposed = true;
    detach();
  }

  void _onChange() {
    final s = _session;
    if (s == null || s.revision == _seenRevision) return;
    _seenRevision = s.revision;
    _idle?.cancel();
    _idle = _timer(idle, _fire);
    _cap ??= _timer(maxDelay, _fire);
  }

  void _cancelTimers() {
    _idle?.cancel();
    _cap?.cancel();
    _idle = _cap = null;
  }

  void _fire() {
    _cancelTimers();
    if (_inflight != null) {
      _rerun = true;
    } else {
      _start();
    }
  }

  void _start() {
    if (_inflight != null) {
      _rerun = true;
      return;
    }
    _inflight = _run().whenComplete(() => _inflight = null);
  }

  Future<void> _run() async {
    do {
      _rerun = false;
      await _saveOnce();
    } while (_rerun && _session != null);
  }

  Future<void> _saveOnce() async {
    final s = _session;
    if (s == null) return;
    DocumentIoException? error;
    await queue.run(() async {
      // Everything is decided here, inside the queue, from the state at the
      // moment the write really starts: a manual save may have run first.
      if (!identical(s, _session)) return;
      final path = s.path;
      final target = path ?? recovery.pathFor(s.sessionId);
      final int revision;
      try {
        beforeSave?.call();
        revision = s.revision;
        if (!_needsSave(s)) return;
        final doc = s.toDocument();
        if (path == null) {
          try {
            await recovery.dir.create(recursive: true);
          } on FileSystemException catch (e) {
            throw DocumentIoException(
              fileName: p.basename(target),
              reason: e.osError?.message ?? e.message,
              saving: true,
            );
          }
        }
        await io.save(doc, target);
      } on DocumentIoException catch (e) {
        error = e;
        return;
      } on Object catch (e) {
        // Anything else is a failed save too: never an uncaught error.
        error = DocumentIoException(
          fileName: p.basename(target),
          reason: e.toString(),
          saving: true,
        );
        return;
      }
      _alerted = false;
      if (!identical(s, _session)) return;
      if (path != null) {
        if (s.path == path) s.markSaved(path: path, revision: revision);
      } else if (s.path == null) {
        _recoveredRevision = revision;
      }
    });
    final e = error;
    if (e != null && !_alerted && !_disposed) {
      _alerted = true;
      await alerts.error(e);
    }
  }
}
