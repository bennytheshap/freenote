import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/commands/commands.dart';
import 'package:freenote/document/autosave.dart';
import 'package:freenote/document/document_io.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/save_queue.dart';
import 'package:freenote/shell/alerts.dart';
import 'package:freenote/shell/editor_window.dart';
import 'package:freenote/shell/start_view.dart';
import 'package:freenote_core/freenote_core.dart';
import 'package:path/path.dart' as p;

import '../support/fakes.dart';

/// Timers that never fire on their own, so only explicit flushes write.
Timer _neverTimer(Duration d, void Function() cb) => _Inert();

final class _Inert implements Timer {
  bool _active = true;
  @override
  void cancel() => _active = false;
  @override
  bool get isActive => _active;
  @override
  int get tick => 0;
}

void main() {
  late Directory dir;
  late Directory recoveryDir;
  late FakeFileDialogs dialogs;
  late RecordingAlerts alerts;
  late RecoveryStore recovery;
  late SaveQueue queue;
  late Autosaver autosaver;
  late List<String> written;
  void Function(String path)? onWrite;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('freenote_close');
    recoveryDir = Directory(p.join(dir.path, 'Autosave'));
    dialogs = FakeFileDialogs();
    alerts = RecordingAlerts();
    recovery = RecoveryStore(recoveryDir);
    queue = SaveQueue();
    written = [];
    onWrite = null;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  String at(String name) => p.join(dir.path, name);

  AppState makeApp(DocumentSession? s) {
    final io = DocumentIo(
      write: (path, bytes) async {
        written.add(path);
        await writeFileAtomically(path, bytes);
        onWrite?.call(path);
      },
    );
    autosaver = Autosaver(
      io: io,
      recovery: recovery,
      alerts: alerts,
      queue: queue,
      timerFactory: _neverTimer,
    );
    final app = AppState.forTest(
      s,
      services: AppServices(
        io: io,
        dialogs: dialogs,
        alerts: alerts,
        recovery: recovery,
        saveQueue: queue,
        autosaver: autosaver,
      ),
    );
    addTearDown(app.dispose);
    return app;
  }

  void addSlide(DocumentSession s) =>
      s.edit('Add', (tx) => seedSlide(tx, Slide(id: '')));

  Future<DocumentSession> savedSession(String name) async {
    final base = DocumentSession.untitled();
    await DocumentIo().save(base.toDocument(), at(name));
    base.dispose();
    final r = await DocumentIo().open(at(name), actor: newActorId());
    return DocumentSession(r.document, path: at(name));
  }

  int slidesIn(String path) {
    final bytes = File(path).readAsBytesSync();
    final doc = decodeFreenote(bytes, importActor: newActorId());
    return projectPresentation(doc.store).slides.length;
  }

  bool recoveryExists(DocumentSession s) =>
      File(recovery.pathFor(s.sessionId)).existsSync();

  group('close', () {
    test('a saved document with unsaved edits is saved, then closed', () async {
      final s = await savedSession('a.freenote');
      final app = makeApp(s);
      addSlide(s);
      await app.close();
      expect(app.session, isNull);
      expect(slidesIn(at('a.freenote')), 2);
      expect(alerts.keepCalls, 0);
    });

    test('a pristine untitled document closes silently, no recovery', () async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      await app.close();
      expect(app.session, isNull);
      expect(alerts.keepCalls, 0);
      expect(await recovery.pending(), isEmpty);
    });

    test('untitled with edits: Delete removes the recovery file', () async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      addSlide(s);
      await autosaver.flush();
      expect(recoveryExists(s), isTrue);
      alerts.keepAnswers.add(KeepChoice.delete);
      await app.close();
      expect(alerts.keepCalls, 1);
      expect(app.session, isNull);
      expect(recoveryExists(s), isFalse);
    });

    test('untitled with edits: Cancel keeps it open and recoverable', () async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      addSlide(s);
      await autosaver.flush();
      alerts.keepAnswers.add(KeepChoice.cancel);
      await app.close();
      expect(app.session, same(s));
      expect(recoveryExists(s), isTrue);
    });

    test('Delete must not let a late autosave resurrect the file', () async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      addSlide(s);
      alerts.keepAnswers.add(KeepChoice.delete);
      await app.close();
      await autosaver.flush();
      expect(recoveryExists(s), isFalse);
    });

    test('Save… saves to the picked path, closes, drops recovery', () async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      addSlide(s);
      await autosaver.flush();
      alerts.keepAnswers.add(KeepChoice.save);
      dialogs.saveAnswers.add(at('new.freenote'));
      await app.close();
      expect(app.session, isNull);
      expect(slidesIn(at('new.freenote')), 2);
      expect(recoveryExists(s), isFalse);
    });

    test('Save… with a cancelled panel keeps the document open', () async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      addSlide(s);
      alerts.keepAnswers.add(KeepChoice.save);
      dialogs.saveAnswers.add(null);
      await app.close();
      expect(app.session, same(s));
    });

    test('Save… with a failing write keeps it open', () async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      addSlide(s);
      alerts.keepAnswers.add(KeepChoice.save);
      dialogs.saveAnswers.add(p.join(dir.path, 'missing', 'dir', 'x.freenote'));
      await app.close();
      expect(app.session, same(s));
      // The unwritable path made the write fail with an alert.
      expect(alerts.errors, isNotEmpty);
    });
  });

  group('recovery discard', () {
    test(
      'Save As of an untitled document discards its recovery file',
      () async {
        final s = DocumentSession.untitled();
        final app = makeApp(s);
        addSlide(s);
        await autosaver.flush();
        expect(recoveryExists(s), isTrue);
        dialogs.saveAnswers.add(at('x.freenote'));
        await app.saveAs();
        expect(recoveryExists(s), isFalse);
        expect(s.path, at('x.freenote'));
      },
    );

    test('a later autosave goes to the new path, not recovery', () async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      addSlide(s);
      dialogs.saveAnswers.add(at('x.freenote'));
      await app.saveAs();
      addSlide(s);
      await autosaver.flush();
      expect(slidesIn(at('x.freenote')), 3);
      expect(recoveryExists(s), isFalse);
    });
  });

  group('autosaver follows the current session', () {
    test('New attaches the new session', () async {
      final app = makeApp(await savedSession('a.freenote'));
      await app.newDocument();
      final fresh = app.session!;
      addSlide(fresh);
      await autosaver.flush();
      expect(recoveryExists(fresh), isTrue);
    });

    test('closing detaches: nothing is written for a closed session', () async {
      final s = await savedSession('a.freenote');
      final app = makeApp(s);
      await app.close();
      written.clear();
      await autosaver.flush();
      expect(written, isEmpty);
      expect(autosaver.hasPending, isFalse);
    });
  });

  group('quit', () {
    test('flushes notes and the pending autosave before exiting', () async {
      final s = await savedSession('a.freenote');
      final app = makeApp(s);
      // Notes typed but not committed: the pane commits them on flush.
      var typed = true;
      app.editors.register('test', () {
        if (typed) addSlide(s);
        typed = false;
      });
      expect(await app.prepareToQuit(), isTrue);
      expect(slidesIn(at('a.freenote')), 2);
      expect(s.isDirty, isFalse);
    });

    test('a saved, clean document just exits', () async {
      final app = makeApp(await savedSession('a.freenote'));
      written.clear();
      expect(await app.prepareToQuit(), isTrue);
      expect(written, isEmpty);
    });

    test('no document just exits', () async {
      expect(await makeApp(null).prepareToQuit(), isTrue);
    });

    test('untitled with edits asks; Cancel cancels the quit', () async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      addSlide(s);
      alerts.keepAnswers.add(KeepChoice.cancel);
      expect(await app.prepareToQuit(), isFalse);
      expect(app.session, same(s));
    });

    test('untitled with edits: Delete exits and drops the file', () async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      addSlide(s);
      alerts.keepAnswers.add(KeepChoice.delete);
      expect(await app.prepareToQuit(), isTrue);
      expect(recoveryExists(s), isFalse);
    });

    test('a pristine untitled document quits silently', () async {
      final app = makeApp(DocumentSession.untitled());
      expect(await app.prepareToQuit(), isTrue);
      expect(alerts.keepCalls, 0);
      expect(await recovery.pending(), isEmpty);
    });

    test('an unexpected error cancels the quit with an alert and does not '
        'block the next quit', () async {
      final s = DocumentSession.untitled();
      addSlide(s);
      // The keep sheet fails once with something unexpected, then deletes.
      final boom = _BoomOnceAlerts();
      final app = AppState.forTest(
        s,
        services: AppServices(
          dialogs: dialogs,
          alerts: boom,
          recovery: recovery,
          saveQueue: queue,
        ),
      );
      addTearDown(app.dispose);
      expect(await app.prepareToQuit(), isFalse);
      expect(boom.errors, hasLength(1));
      expect(boom.errors.single.reason, contains('boom'));
      expect(app.busy, isFalse);
      expect(await app.prepareToQuit(), isTrue);
    });

    test('quit while another close is in progress is cancelled', () async {
      final s = DocumentSession.untitled();
      addSlide(s);
      final gate = Completer<KeepChoice>();
      final slow = _GatedAlerts(gate.future);
      final app2 = AppState.forTest(
        s,
        services: AppServices(
          dialogs: dialogs,
          alerts: slow,
          recovery: recovery,
          saveQueue: queue,
        ),
      );
      addTearDown(app2.dispose);
      final closing = app2.close();
      await Future<void>.delayed(Duration.zero);
      expect(await app2.prepareToQuit(), isFalse);
      gate.complete(KeepChoice.cancel);
      await closing;
      expect(app2.session, same(s));
    });
  });

  group('close feedback', () {
    test('tells the user when edits keep arriving during the saves', () async {
      final s = await savedSession('a.freenote');
      final app = makeApp(s);
      addSlide(s);
      onWrite = (path) {
        if (path == at('a.freenote')) addSlide(s);
      };
      await app.close();
      expect(app.session, same(s));
      expect(alerts.errors, hasLength(1));
      expect(alerts.errors.single.saving, isTrue);
      expect(
        alerts.errors.single.reason,
        'The document kept changing while it was being saved.',
      );
    });
  });

  group('widgets', () {
    void useWindow(WidgetTester t) {
      t.view.physicalSize = const Size(1200, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
    }

    setUp(() {
      // macos_ui asks the platform for the accent colour on first build.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('appkit_ui_element_colors'),
            (call) async => <String, double>{'hueComponent': 0.0},
          );
    });

    Future<void> settle(WidgetTester t) async {
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 1));
    }

    testWidgets('closing untitled deck with content asks', (t) async {
      useWindow(t);
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      await t.pumpWidget(FreenoteApp(state: app));
      await settle(t);
      addSlide(s);
      await t.runAsync(autosaver.flush);
      expect(recoveryExists(s), isTrue);

      // Cancel: still open.
      alerts.keepAnswers.add(KeepChoice.cancel);
      FreenoteCommands(app).run(CommandId.close);
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await settle(t);
      expect(alerts.keepCalls, 1);
      expect(find.byType(EditorWindow), findsOneWidget);
      expect(recoveryExists(s), isTrue);

      // Delete: StartView, file gone.
      alerts.keepAnswers.add(KeepChoice.delete);
      FreenoteCommands(app).run(CommandId.close);
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await settle(t);
      expect(find.byType(StartView), findsOneWidget);
      expect(find.byType(EditorWindow), findsNothing);
      expect(recoveryExists(s), isFalse);
    });

    testWidgets('quit flushes notes and pending autosave', (t) async {
      useWindow(t);
      final s = await t.runAsync(() => savedSession('a.freenote'));
      final app = makeApp(s);
      await t.pumpWidget(FreenoteApp(state: app));
      await settle(t);
      var typed = true; // typed notes, uncommitted until flushed
      app.editors.register('test', () {
        if (typed) addSlide(s!);
        typed = false;
      });
      final response = await t.runAsync(
        () => WidgetsBinding.instance.handleRequestAppExit(),
      );
      expect(response, AppExitResponse.exit);
      expect(slidesIn(at('a.freenote')), 2);
      expect(s!.isDirty, isFalse);
    });

    testWidgets('quit is cancelled when the user cancels the keep sheet', (
      t,
    ) async {
      useWindow(t);
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      await t.pumpWidget(FreenoteApp(state: app));
      await settle(t);
      addSlide(s);
      alerts.keepAnswers.add(KeepChoice.cancel);
      final response = await t.runAsync(
        () => WidgetsBinding.instance.handleRequestAppExit(),
      );
      expect(response, AppExitResponse.cancel);
      expect(app.session, same(s));
    });
  });
}

/// Holds the keep/delete question open until [gate] completes.
final class _GatedAlerts implements AlertPresenter {
  _GatedAlerts(this.gate);
  final Future<KeepChoice> gate;
  @override
  Future<void> error(DocumentIoException e) async {}
  @override
  Future<void> notFound(String displayName) async {}
  @override
  Future<void> fidelity(String fileName, FidelityReport r) async {}
  @override
  Future<KeepChoice> keepNewPresentation() => gate;
  @override
  Future<void> message(String title, String detail) async {}
}

/// Throws from the first keep sheet, answers Delete afterwards, and records
/// error alerts.
final class _BoomOnceAlerts implements AlertPresenter {
  final List<DocumentIoException> errors = [];
  var _thrown = false;
  @override
  Future<void> error(DocumentIoException e) async => errors.add(e);
  @override
  Future<void> notFound(String displayName) async {}
  @override
  Future<void> fidelity(String fileName, FidelityReport r) async {}
  @override
  Future<KeepChoice> keepNewPresentation() async {
    if (_thrown) return KeepChoice.delete;
    _thrown = true;
    throw StateError('boom');
  }

  @override
  Future<void> message(String title, String detail) async {}
}
