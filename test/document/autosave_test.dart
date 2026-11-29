import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/document/autosave.dart';
import 'package:freenote/document/document_io.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/save_queue.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote_core/freenote_core.dart';
import 'package:path/path.dart' as p;

import '../support/fakes.dart';

/// A clock for the autosaver's timers: nothing fires until [advance].
final class FakeTimers {
  Duration now = Duration.zero;
  final List<_FakeTimer> _timers = [];

  Timer create(Duration d, void Function() cb) {
    final t = _FakeTimer(now + d, cb);
    _timers.add(t);
    return t;
  }

  int get active => _timers.where((t) => t.isActive).length;

  /// Moves time forward, firing due timers in order. A timer fired here may
  /// start the autosave, whose real I/O completes later (see `settle`).
  void advance(Duration d) {
    final end = now + d;
    while (true) {
      final due = _timers.where((t) => t.isActive && t.at <= end).toList()
        ..sort((a, b) => a.at.compareTo(b.at));
      if (due.isEmpty) break;
      final t = due.first;
      now = t.at;
      t.fire();
    }
    now = end;
  }
}

final class _FakeTimer implements Timer {
  _FakeTimer(this.at, this.cb);
  final Duration at;
  final void Function() cb;
  bool _active = true;

  void fire() {
    _active = false;
    cb();
  }

  @override
  void cancel() => _active = false;
  @override
  bool get isActive => _active;
  @override
  int get tick => 0;
}

const _s = Duration(seconds: 1);

void main() {
  late Directory dir;
  late Directory recoveryDir;
  late RecordingAlerts alerts;
  late FakeTimers timers;
  late List<(String, Duration)> writes;
  late int failures;
  Completer<void>? gate;
  late int running;
  late int maxRunning;
  late Autosaver auto;
  late RecoveryStore recovery;
  late SaveQueue queue;

  Autosaver makeAutosaver() => Autosaver(
    io: DocumentIo(
      write: (path, bytes) async {
        running++;
        if (running > maxRunning) maxRunning = running;
        try {
          writes.add((path, timers.now));
          final g = gate;
          if (g != null) await g.future;
          if (failures > 0) {
            failures--;
            throw FileSystemException(
              'x',
              path,
              const OSError('Disk full', 28),
            );
          }
          await writeFileAtomically(path, bytes);
        } finally {
          running--;
        }
      },
    ),
    recovery: recovery,
    alerts: alerts,
    queue: queue,
    timerFactory: timers.create,
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('freenote_auto');
    recoveryDir = Directory(p.join(dir.path, 'Autosave'));
    alerts = RecordingAlerts();
    timers = FakeTimers();
    writes = [];
    failures = 0;
    gate = null;
    running = 0;
    maxRunning = 0;
    recovery = RecoveryStore(recoveryDir);
    queue = SaveQueue();
    auto = makeAutosaver();
  });
  tearDown(() {
    auto.dispose();
    dir.deleteSync(recursive: true);
  });

  /// Lets the real isolate/file work of a started autosave finish.
  Future<void> settle() async {
    for (var i = 0; i < 300; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (!auto.isSaving) return;
    }
    fail('autosave never finished');
  }

  void edit(DocumentSession s) =>
      s.edit('Add', (tx) => seedSlide(tx, Slide(id: '')));

  Future<DocumentSession> savedSession() async {
    final base = DocumentSession.untitled();
    final path = p.join(dir.path, 'deck.freenote');
    await DocumentIo().save(base.toDocument(), path);
    base.dispose();
    final r = await DocumentIo().open(path, actor: newActorId());
    return DocumentSession(r.document, path: path);
  }

  group('timing', () {
    test('saved document autosaves 2 s after the last change', () async {
      final s = await savedSession();
      auto.attach(s);
      edit(s); // 0
      timers.advance(_s);
      edit(s); // 1
      timers.advance(const Duration(milliseconds: 1500));
      edit(s); // 2.5
      timers.advance(const Duration(milliseconds: 1999)); // 4.499
      await settle();
      expect(writes, isEmpty);
      timers.advance(const Duration(milliseconds: 1));
      await settle();
      expect(writes, [(s.path!, const Duration(milliseconds: 4500))]);
      expect(s.isDirty, isFalse);
      expect(File(s.path!).existsSync(), isTrue);
    });

    test('continuous editing autosaves within 30 s', () async {
      final s = await savedSession();
      auto.attach(s);
      for (var i = 0; i < 40; i++) {
        edit(s);
        timers.advance(_s);
        if (auto.isSaving) break;
      }
      await settle();
      // The first change was at 0 s; the cap fires at 30 s although the
      // 2 s idle timer was reset by every edit.
      expect(writes.first.$2, const Duration(seconds: 30));
    });

    test('maxDelay counts from the first unsaved change', () async {
      final s = await savedSession();
      auto = Autosaver(
        io: DocumentIo(write: (p, b) async => writes.add((p, timers.now))),
        recovery: recovery,
        alerts: alerts,
        idle: const Duration(seconds: 10),
        maxDelay: const Duration(seconds: 30),
        timerFactory: timers.create,
      );
      auto.attach(s);
      timers.advance(const Duration(seconds: 5));
      edit(s); // first change at 5 s
      for (var i = 0; i < 28; i++) {
        timers.advance(_s);
        edit(s);
      }
      // Now 33 s; idle (10 s) never expired but the 35 s cap is not due.
      expect(writes, isEmpty);
      timers.advance(const Duration(seconds: 2));
      await settle();
      expect(writes.single.$2, const Duration(seconds: 35));
    });

    test('does nothing for a pristine untitled document', () async {
      final s = DocumentSession.untitled();
      auto.attach(s);
      timers.advance(const Duration(minutes: 5));
      await settle();
      expect(writes, isEmpty);
      expect(auto.hasPending, isFalse);
      expect(recoveryDir.existsSync(), isFalse);
    });

    test('no timer is armed by selection-only notifications', () async {
      final s = await savedSession();
      auto.attach(s);
      s.select(const NoSelection());
      expect(timers.active, 0);
    });
  });

  group('what is written', () {
    test('untitled autosaves to recovery and stays dirty', () async {
      final s = DocumentSession.untitled();
      auto.attach(s);
      edit(s);
      timers.advance(const Duration(seconds: 2));
      await settle();
      expect(writes.single.$1, recovery.pathFor(s.sessionId));
      expect(File(recovery.pathFor(s.sessionId)).existsSync(), isTrue);
      expect(s.isDirty, isTrue);
      expect(s.path, isNull);
      // Nothing more to write until the next change.
      timers.advance(const Duration(minutes: 1));
      await settle();
      expect(writes, hasLength(1));
      expect(auto.hasPending, isFalse);
    });

    test('recovery file round-trips the edits', () async {
      final s = DocumentSession.untitled();
      auto.attach(s);
      edit(s);
      await auto.flush();
      final r = await DocumentIo().open(
        recovery.pathFor(s.sessionId),
        actor: newActorId(),
      );
      expect(
        projectPresentation(r.document.store).slides,
        hasLength(s.presentation.slides.length),
      );
    });

    test('beforeSave runs inside the save, before the snapshot', () async {
      final s = await savedSession();
      var calls = 0;
      auto.beforeSave = () {
        calls++;
        edit(s); // like a notes flush committing text
      };
      auto.attach(s);
      edit(s);
      final before = s.revision;
      await auto.flush();
      expect(calls, greaterThan(0));
      expect(s.revision, greaterThan(before));
      expect(s.isDirty, isFalse, reason: 'flushed edit is in the snapshot');
    });
  });

  group('one at a time', () {
    test('changes during a save schedule another', () async {
      final s = await savedSession();
      auto.attach(s);
      gate = Completer<void>();
      edit(s);
      timers.advance(const Duration(seconds: 2)); // first save starts
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(writes, hasLength(1));
      edit(s); // during the save
      timers.advance(const Duration(seconds: 2)); // its timer fires too
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(writes, hasLength(1), reason: 'no overlapping write');
      gate!.complete();
      await settle();
      expect(writes, hasLength(2));
      expect(maxRunning, 1);
      expect(s.isDirty, isFalse);
    });

    test('autosave waits for a manual save on the shared queue', () async {
      final s = await savedSession();
      auto.attach(s);
      final release = Completer<void>();
      final manual = queue.run(() => release.future);
      edit(s);
      timers.advance(const Duration(seconds: 2));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(writes, isEmpty);
      release.complete();
      await manual;
      await settle();
      expect(writes, hasLength(1));
    });

    test(
      'a manual save that already covers the change skips autosave',
      () async {
        final s = await savedSession();
        auto.attach(s);
        final release = Completer<void>();
        final manual = queue.run(() async {
          await release.future;
          s.markSaved(path: s.path!, revision: s.revision);
        });
        edit(s);
        timers.advance(const Duration(seconds: 2));
        release.complete();
        await manual;
        await settle();
        expect(writes, isEmpty);
      },
    );
  });

  group('failures', () {
    test('failure is reported once and the next change retries', () async {
      final s = await savedSession();
      auto.attach(s);
      failures = 2;
      edit(s);
      timers.advance(const Duration(seconds: 2));
      await settle();
      expect(alerts.errors, hasLength(1));
      expect(alerts.errors.single.saving, isTrue);
      expect(s.isDirty, isTrue);
      // No retry loop: time passing alone writes nothing.
      timers.advance(const Duration(minutes: 1));
      await settle();
      expect(writes, hasLength(1));
      edit(s);
      timers.advance(const Duration(seconds: 2));
      await settle();
      expect(writes, hasLength(2));
      expect(alerts.errors, hasLength(1), reason: 'same streak');
      edit(s);
      timers.advance(const Duration(seconds: 2));
      await settle();
      expect(writes, hasLength(3));
      expect(s.isDirty, isFalse);
      expect(alerts.errors, hasLength(1));
    });

    test('an unexpected error is a failed save, not an uncaught one', () async {
      final s = await savedSession();
      auto.attach(s);
      var throwing = true;
      auto.beforeSave = () {
        if (throwing) throw StateError('boom');
      };
      edit(s);
      await auto.flush(); // must not throw
      expect(alerts.errors, hasLength(1));
      expect(alerts.errors.single.saving, isTrue);
      expect(s.isDirty, isTrue);
      // The next change tries again and succeeds.
      throwing = false;
      edit(s);
      await auto.flush();
      expect(s.isDirty, isFalse);
      expect(alerts.errors, hasLength(1));
    });

    test('success resets the streak so a new failure alerts again', () async {
      final s = await savedSession();
      auto.attach(s);
      failures = 1;
      edit(s);
      timers.advance(const Duration(seconds: 2));
      await settle();
      edit(s);
      timers.advance(const Duration(seconds: 2));
      await settle(); // succeeds
      failures = 1;
      edit(s);
      timers.advance(const Duration(seconds: 2));
      await settle();
      expect(alerts.errors, hasLength(2));
    });
  });

  group('session lifecycle', () {
    test('flush writes the pending change now and clears pending', () async {
      final s = await savedSession();
      auto.attach(s);
      edit(s);
      expect(auto.hasPending, isTrue);
      await auto.flush();
      expect(writes, hasLength(1));
      expect(auto.hasPending, isFalse);
      expect(timers.active, 0);
      expect(s.isDirty, isFalse);
    });

    test('flush waits for a save already running', () async {
      final s = await savedSession();
      auto.attach(s);
      gate = Completer<void>();
      edit(s);
      timers.advance(const Duration(seconds: 2));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      var done = false;
      final f = auto.flush().then((_) => done = true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(done, isFalse);
      gate!.complete();
      await f;
      expect(s.isDirty, isFalse);
    });

    test('detach stops pending autosave', () async {
      final s = await savedSession();
      auto.attach(s);
      edit(s);
      auto.detach();
      timers.advance(const Duration(minutes: 1));
      await settle();
      expect(writes, isEmpty);
      expect(auto.hasPending, isFalse);
    });

    test('dispose cancels timers', () async {
      final s = await savedSession();
      auto.attach(s);
      edit(s);
      auto.dispose();
      expect(timers.active, 0);
      timers.advance(const Duration(minutes: 1));
      expect(writes, isEmpty);
    });

    test('a save finishing after the session was replaced leaves the new '
        'session alone', () async {
      final s1 = await savedSession();
      auto.attach(s1);
      gate = Completer<void>();
      edit(s1);
      timers.advance(const Duration(seconds: 2));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final s2 = DocumentSession.untitled();
      auto.attach(s2);
      edit(s2);
      gate!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(s2.isDirty, isTrue);
      expect(s2.path, isNull);
      expect(File(recovery.pathFor(s2.sessionId)).existsSync(), isFalse);
    });

    test('attach switches sessions: only the current one is saved', () async {
      final s1 = await savedSession();
      auto.attach(s1);
      edit(s1);
      final s2 = DocumentSession.untitled();
      auto.attach(s2);
      timers.advance(const Duration(minutes: 1));
      await settle();
      expect(writes, isEmpty);
      expect(s1.isDirty, isTrue);
    });
  });

  group('RecoveryStore', () {
    Future<String> put(String id, DateTime modified) async {
      final s = DocumentSession.untitled(sessionId: id);
      final path = recovery.pathFor(id);
      Directory(recoveryDir.path).createSync(recursive: true);
      await DocumentIo().save(s.toDocument(), path);
      File(path).setLastModifiedSync(modified);
      s.dispose();
      return path;
    }

    test('pathFor uses <sessionId>.freenote', () {
      expect(recovery.pathFor('abc'), p.join(recoveryDir.path, 'abc.freenote'));
    });

    test('pending is empty when the directory does not exist', () async {
      expect(await recovery.pending(), isEmpty);
    });

    test('pending lists newest first and ignores other files', () async {
      final t = DateTime(2026, 1, 1);
      await put('old', t);
      await put('new', t.add(const Duration(hours: 2)));
      await put('mid', t.add(const Duration(hours: 1)));
      File(p.join(recoveryDir.path, 'notes.txt')).writeAsStringSync('x');
      final names = [
        for (final f in await recovery.pending()) p.basename(f.path),
      ];
      expect(names, ['new.freenote', 'mid.freenote', 'old.freenote']);
    });

    test('discard deletes the file and tolerates a missing one', () async {
      final path = await put('a', DateTime(2026));
      await recovery.discard('a');
      expect(File(path).existsSync(), isFalse);
      await recovery.discard('a');
    });

    test('discard swallows a delete that fails', () async {
      // A directory where the file should be: delete fails, not "not found".
      Directory(p.join(recovery.pathFor('x'), 'inner'))
          .createSync(recursive: true);
      await recovery.discard('x');
    });

    test(
      'restore yields nothing, not an error, when the folder is unreadable',
      () async {
        await put('a', DateTime(2026));
        Process.runSync('chmod', ['000', recoveryDir.path]);
        addTearDown(() => Process.runSync('chmod', ['755', recoveryDir.path]));
        expect(await recoverSession(recovery, DocumentIo()), isNull);
      },
      skip: Platform.isWindows ? 'POSIX permissions' : false,
    );

    test(
      'restore still opens the newest when an older one cannot be deleted',
      () async {
        final t = DateTime(2026, 1, 1);
        await put('old', t);
        await put('new', t.add(const Duration(hours: 1)));
        // A read-only folder: listing works, deleting the older file fails.
        Process.runSync('chmod', ['555', recoveryDir.path]);
        addTearDown(() => Process.runSync('chmod', ['755', recoveryDir.path]));
        final s = await recoverSession(recovery, DocumentIo());
        expect(s!.sessionId, 'new');
      },
      skip: Platform.isWindows ? 'POSIX permissions' : false,
    );

    test('restore opens the newest as dirty untitled, deletes older', () async {
      final t = DateTime(2026, 1, 1);
      final oldP = await put('old', t);
      final newP = await put('new', t.add(const Duration(hours: 1)));
      final s = await recoverSession(recovery, DocumentIo());
      expect(s, isNotNull);
      expect(s!.sessionId, 'new');
      expect(s.path, isNull);
      expect(s.displayName, 'Untitled');
      expect(s.isDirty, isTrue);
      expect(File(newP).existsSync(), isTrue);
      expect(File(oldP).existsSync(), isFalse);
    });

    test('restore skips a corrupt newest file and tries the next', () async {
      final t = DateTime(2026, 1, 1);
      await put('good', t);
      final bad = recovery.pathFor('bad');
      File(bad).writeAsBytesSync([1, 2, 3]);
      File(bad).setLastModifiedSync(t.add(const Duration(hours: 1)));
      final s = await recoverSession(recovery, DocumentIo());
      expect(s!.sessionId, 'good');
    });

    test('restore returns null when nothing is usable', () async {
      expect(await recoverSession(recovery, DocumentIo()), isNull);
      File(recovery.pathFor('bad'))
        ..createSync(recursive: true)
        ..writeAsBytesSync(Uint8List.fromList([9]));
      expect(await recoverSession(recovery, DocumentIo()), isNull);
    });

    test('a recovered session is not re-saved until it changes', () async {
      await put('r', DateTime(2026));
      final s = (await recoverSession(recovery, DocumentIo()))!;
      auto.attach(s);
      timers.advance(const Duration(minutes: 1));
      await settle();
      expect(writes, isEmpty);
      edit(s);
      timers.advance(const Duration(seconds: 2));
      await settle();
      expect(writes.single.$1, recovery.pathFor('r'));
    });
  });

  test('DocumentSession sessionId defaults to a fresh id', () {
    final a = DocumentSession.untitled();
    final b = DocumentSession.untitled();
    expect(a.sessionId, isNotEmpty);
    expect(a.sessionId, isNot(b.sessionId));
    expect(DocumentSession.untitled(sessionId: 'x').sessionId, 'x');
  });
}
