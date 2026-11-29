import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/document/document_io.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/slide_commands.dart';
import 'package:freenote/shell/alerts.dart';
import 'package:freenote_core/freenote_core.dart';
// ignore: implementation_imports
import 'package:freenote_core/src/format/atomic_write.dart' show writeFileVia;
import 'package:path/path.dart' as p;

import '../support/fakes.dart';

void main() {
  late Directory dir;
  late FakeFileDialogs dialogs;
  late RecordingAlerts alerts;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('freenote_state');
    dialogs = FakeFileDialogs();
    alerts = RecordingAlerts();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  String at(String name) => p.join(dir.path, name);

  AppState makeApp(
    DocumentSession? s, {
    Future<void> Function(String, Uint8List)? write,
    FormatRegistry? registry,
  }) {
    final io = write == null
        ? DocumentIo(registry: registry)
        : DocumentIo(registry: registry, write: write);
    return AppState.forTest(
      s,
      services: AppServices(io: io, dialogs: dialogs, alerts: alerts),
    );
  }

  void addSlide(DocumentSession s) =>
      s.edit('Add', (tx) => seedSlide(tx, Slide(id: '')));

  /// Writes a saved file with [slides] extra slides and returns its path.
  Future<String> makeFile(String name, {int slides = 0}) async {
    final s = DocumentSession.untitled();
    for (var i = 0; i < slides; i++) {
      addSlide(s);
    }
    await DocumentIo().save(s.toDocument(), at(name));
    s.dispose();
    return at(name);
  }

  Future<DocumentSession> savedSession(String name) async {
    final path = await makeFile(name);
    final r = await DocumentIo().open(path, actor: newActorId());
    return DocumentSession(r.document, path: path);
  }

  test('failed save keeps document dirty and file intact', () async {
    final s = await savedSession('b.freenote');
    final path = s.path!;
    final before = File(path).readAsBytesSync();
    final app = makeApp(
      s,
      write: (p, _) async => throw FileSystemException(
        'x',
        p,
        const OSError('Read-only file system', 30),
      ),
    );
    addSlide(s);
    await app.save();
    expect(alerts.errors.single.reason, 'Read-only file system');
    expect(alerts.errors.single.saving, isTrue);
    expect(s.isDirty, isTrue);
    expect(File(path).readAsBytesSync(), before);
  });

  test('a write that fails before the rename leaves the file intact and no '
      'temp file behind', () async {
    final s = await savedSession('b.freenote');
    final path = s.path!;
    final before = File(path).readAsBytesSync();
    final app = makeApp(
      s,
      // The real atomic writer, failing after the temp file is fully
      // written, just before it would replace the original.
      write: (p, b) => writeFileVia(
        p,
        b,
        beforeRename: (_) async =>
            throw const FileSystemException('Disk full', ''),
      ),
    );
    addSlide(s);
    await app.save();
    expect(alerts.errors.single.reason, 'Disk full');
    expect(s.isDirty, isTrue);
    expect(File(path).readAsBytesSync(), before);
    expect(dir.listSync().map((e) => p.basename(e.path)), ['b.freenote']);
  });

  test('edits during save keep document dirty', () async {
    final s = await savedSession('a.freenote');
    final gate = Completer<void>();
    final app = makeApp(
      s,
      write: (p, b) async {
        await gate.future;
        File(p).writeAsBytesSync(b);
      },
    );
    addSlide(s);
    final saving = app.save();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    addSlide(s);
    gate.complete();
    await saving;
    expect(s.isDirty, isTrue);
    await app.save();
    expect(s.isDirty, isFalse);
  });

  test('overlapping saves do not interleave; the later one wins', () async {
    final s = await savedSession('a.freenote');
    final gates = [Completer<void>(), Completer<void>()];
    final log = <String>[];
    var n = 0;
    final app = makeApp(
      s,
      write: (p, b) async {
        final i = n++;
        log.add('start$i');
        await gates[i].future;
        File(p).writeAsBytesSync(b);
        log.add('end$i');
      },
    );
    addSlide(s);
    final first = app.save();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    addSlide(s);
    final second = app.save();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(log, ['start0']);
    gates[0].complete();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    gates[1].complete();
    await Future.wait([first, second]);
    expect(log, ['start0', 'end0', 'start1', 'end1']);
    final onDisk = decodeFreenote(
      File(s.path!).readAsBytesSync(),
      importActor: newActorId(),
    );
    expect(projectPresentation(onDisk.store).slides.length, 3);
    expect(s.isDirty, isFalse);
  });

  test('save on untitled goes through saveAs', () async {
    final s = DocumentSession.untitled();
    addSlide(s);
    final app = makeApp(s);
    dialogs.saveAnswers.add(at('Deck.freenote'));
    await app.save();
    expect(dialogs.suggestedNames, ['Untitled']);
    expect(s.path, at('Deck.freenote'));
    expect(s.displayName, 'Deck');
    expect(s.isDirty, isFalse);
    expect(File(at('Deck.freenote')).existsSync(), isTrue);
  });

  test('saveAs cancelled changes nothing', () async {
    final s = DocumentSession.untitled();
    addSlide(s);
    final app = makeApp(s);
    await app.saveAs();
    expect(s.path, isNull);
    expect(s.isDirty, isTrue);
    expect(alerts.errors, isEmpty);
  });

  test('open of a bad file alerts and keeps the current session', () async {
    File(at('bad.freenote')).writeAsBytesSync([1, 2, 3]);
    final s = DocumentSession.untitled();
    addSlide(s);
    final app = makeApp(s);
    await app.openPath(at('bad.freenote'));
    expect(alerts.errors.single.fileName, 'bad.freenote');
    expect(alerts.keepCalls, 0);
    expect(app.session, same(s));
  });

  test('open of a missing file alerts notFound', () async {
    final s = DocumentSession.untitled();
    final app = makeApp(s);
    await app.openPath(at('gone.freenote'));
    expect(alerts.notFounds, ['gone']);
    expect(app.session, same(s));
  });

  test(
    'open: pick then replace; pristine untitled is replaced silently',
    () async {
      final path = await makeFile('a.freenote', slides: 1);
      final old = DocumentSession.untitled();
      final app = makeApp(old);
      dialogs.openAnswers.add(path);
      await app.open();
      expect(alerts.keepCalls, 0);
      expect(app.session, isNot(same(old)));
      expect(app.session!.path, path);
      expect(app.session!.presentation.slides.length, 2);
      expect(alerts.fidelities, isEmpty);
    },
  );

  test('open cancelled in the picker does nothing', () async {
    final old = DocumentSession.untitled();
    final app = makeApp(old);
    await app.open();
    expect(app.session, same(old));
  });

  test('open saves a dirty saved session first', () async {
    final other = await makeFile('o.freenote');
    final s = await savedSession('a.freenote');
    final app = makeApp(s);
    addSlide(s);
    await app.openPath(other);
    expect(app.session!.path, other);
    final onDisk = decodeFreenote(
      File(at('a.freenote')).readAsBytesSync(),
      importActor: newActorId(),
    );
    expect(projectPresentation(onDisk.store).slides.length, 2);
  });

  test('a failed save of the current session aborts the open', () async {
    final other = await makeFile('o.freenote');
    final s = await savedSession('a.freenote');
    final app = makeApp(s, write: (_, _) async => throw StateError('no'));
    addSlide(s);
    await app.openPath(other);
    expect(app.session, same(s));
    expect(alerts.errors, hasLength(1));
  });

  group('untitled with content', () {
    Future<(AppState, DocumentSession, String)> setup() async {
      final path = await makeFile('o.freenote');
      final s = DocumentSession.untitled();
      addSlide(s);
      return (makeApp(s), s, path);
    }

    test('cancel aborts the whole operation', () async {
      final (app, s, path) = await setup();
      alerts.keepAnswers.add(KeepChoice.cancel);
      await app.openPath(path);
      expect(app.session, same(s));
    });

    test('delete discards and proceeds', () async {
      final (app, s, path) = await setup();
      alerts.keepAnswers.add(KeepChoice.delete);
      await app.openPath(path);
      expect(app.session!.path, path);
    });

    test('save runs saveAs and proceeds when it succeeds', () async {
      final (app, s, path) = await setup();
      alerts.keepAnswers.add(KeepChoice.save);
      dialogs.saveAnswers.add(at('kept.freenote'));
      await app.openPath(path);
      expect(File(at('kept.freenote')).existsSync(), isTrue);
      expect(app.session!.path, path);
    });

    test('save cancelled in the picker aborts', () async {
      final (app, s, path) = await setup();
      alerts.keepAnswers.add(KeepChoice.save);
      await app.openPath(path);
      expect(app.session, same(s));
    });

    test('newDocument follows the same rule', () async {
      final (app, s, _) = await setup();
      alerts.keepAnswers.add(KeepChoice.delete);
      await app.newDocument();
      expect(app.session, isNot(same(s)));
      expect(app.session!.path, isNull);
    });

    test('close discards or aborts', () async {
      final (app, s, _) = await setup();
      alerts.keepAnswers.add(KeepChoice.cancel);
      await app.close();
      expect(app.session, same(s));
      alerts.keepAnswers.add(KeepChoice.delete);
      await app.close();
      expect(app.session, isNull);
    });
  });

  test('newDocument saves a dirty saved session', () async {
    final s = await savedSession('a.freenote');
    final app = makeApp(s);
    addSlide(s);
    await app.newDocument();
    expect(app.session!.path, isNull);
    final onDisk = decodeFreenote(
      File(at('a.freenote')).readAsBytesSync(),
      importActor: newActorId(),
    );
    expect(projectPresentation(onDisk.store).slides.length, 2);
  });

  test('fidelity sheet only for lossy imports', () async {
    final registry = FormatRegistry.withBuiltIns()
      ..register(FakeLossyAdapter());
    File(at('a.fake')).writeAsBytesSync([0]);
    final native = await makeFile('n.freenote');
    final app = makeApp(null, registry: registry);
    await app.openPath(native);
    expect(alerts.fidelities, isEmpty);
    await app.openPath(at('a.fake'));
    expect(alerts.fidelities.single.$1, 'a.fake');
    expect(alerts.fidelities.single.$2.summary(), '3 animations simplified');
    expect(app.session!.path, at('a.fake'));
  });

  test('duplicate writes a copy and opens it', () async {
    final s = await savedSession('a.freenote');
    final app = makeApp(s);
    addSlide(s);
    dialogs.saveAnswers.add(at('a copy.freenote'));
    await app.duplicate();
    expect(dialogs.suggestedNames, ['a copy']);
    expect(app.session!.path, at('a copy.freenote'));
    expect(app.session!.presentation.slides.length, 2);
    expect(app.session!.isDirty, isFalse);
  });

  group('notes contract', () {
    test('typed-but-uncommitted notes are in the saved file', () async {
      final s = await savedSession('a.freenote');
      final app = makeApp(s);
      final slide = s.presentation.slides.first.id;
      app.editors.register('test', () => s.setNotes(slide, 'typed notes'));
      await app.save();
      final onDisk = decodeFreenote(
        File(at('a.freenote')).readAsBytesSync(),
        importActor: newActorId(),
      );
      expect(
        projectPresentation(onDisk.store)
            .slides
            .first
            .presenterNotes
            ?.plainText,
        'typed notes',
      );
    });

    test('are committed before New replaces a saved session', () async {
      final s = await savedSession('a.freenote');
      final app = makeApp(s);
      final slide = s.presentation.slides.first.id;
      app.editors.register('test', () => s.setNotes(slide, 'typed notes'));
      await app.newDocument();
      final onDisk = decodeFreenote(
        File(at('a.freenote')).readAsBytesSync(),
        importActor: newActorId(),
      );
      expect(
        projectPresentation(onDisk.store)
            .slides
            .first
            .presenterNotes
            ?.plainText,
        'typed notes',
      );
    });

    test('flush happens before the untitled keep/delete decision', () async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      final slide = s.presentation.slides.first.id;
      app.editors.register('test', () => s.setNotes(slide, 'typed notes'));
      alerts.keepAnswers.add(KeepChoice.cancel);
      await app.newDocument();
      expect(alerts.keepCalls, 1);
      expect(app.session, same(s));
    });
  });

  group('never discards edits during a swap', () {
    test('an edit during the pre-swap save is saved before the swap', () async {
      final other = await makeFile('o.freenote');
      final s = await savedSession('a.freenote');
      final gate = Completer<void>();
      var n = 0;
      final app = makeApp(
        s,
        write: (p, b) async {
          if (n++ == 0) await gate.future;
          File(p).writeAsBytesSync(b);
        },
      );
      addSlide(s);
      final opening = app.openPath(other);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      addSlide(s);
      gate.complete();
      await opening;
      expect(app.session!.path, other);
      final onDisk = decodeFreenote(
        File(at('a.freenote')).readAsBytesSync(),
        importActor: newActorId(),
      );
      expect(projectPresentation(onDisk.store).slides.length, 3);
    });

    test('edits that keep arriving abort open and keep the session', () async {
      final other = await makeFile('o.freenote');
      final s = await savedSession('a.freenote');
      final app = makeApp(
        s,
        write: (p, b) async {
          addSlide(s);
          File(p).writeAsBytesSync(b);
        },
      );
      addSlide(s);
      await app.openPath(other);
      expect(app.session, same(s));
      expect(s.isDirty, isTrue);
    });

    test('edits that keep arriving abort New and close', () async {
      final s = await savedSession('a.freenote');
      final app = makeApp(
        s,
        write: (p, b) async {
          addSlide(s);
          File(p).writeAsBytesSync(b);
        },
      );
      addSlide(s);
      await app.newDocument();
      expect(app.session, same(s));
      await app.close();
      expect(app.session, same(s));
    });

    test('a second New/Open while one is in flight is ignored', () async {
      final other = await makeFile('o.freenote');
      final s = await savedSession('a.freenote');
      final gate = Completer<void>();
      final app = makeApp(
        s,
        write: (p, b) async {
          await gate.future;
          File(p).writeAsBytesSync(b);
        },
      );
      addSlide(s);
      final first = app.newDocument();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      var secondDone = false;
      final second = app.newDocument().then((_) => secondDone = true);
      final third = app.openPath(other);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(secondDone, isTrue);
      gate.complete();
      await Future.wait([first, second, third]);
      expect(app.session!.path, isNull);
    });

    test('opening the file already open is a no-op', () async {
      final s = await savedSession('a.freenote');
      final app = makeApp(s);
      addSlide(s);
      await app.openPath(p.join(dir.path, '.', 'a.freenote'));
      expect(app.session, same(s));
      expect(s.isDirty, isTrue);
      expect(s.presentation.slides.length, 2);
      expect(alerts.errors, isEmpty);
    });

    test(
      'Save… onto the file being opened keeps the untitled content',
      () async {
        // X is on disk with no extra slides; the untitled deck has two.
        final x = await makeFile('x.freenote');
        final s = DocumentSession.untitled();
        addSlide(s);
        addSlide(s);
        final slides = s.presentation.slides.length;
        final app = makeApp(s);
        alerts.keepAnswers.add(KeepChoice.save);
        dialogs.saveAnswers.add(x); // the user confirms replacing X
        await app.openPath(x);
        // The session is X now, and it holds what was just written there,
        // not the copy of X read before the sheet.
        expect(app.session, same(s));
        expect(s.path, x);
        expect(s.isDirty, isFalse);
        expect(s.presentation.slides, hasLength(slides));
        final onDisk = await DocumentIo().open(x, actor: newActorId());
        expect(
          projectPresentation(onDisk.document.store).slides,
          hasLength(slides),
        );
      },
    );

    test('duplicate onto the same path is refused without writing', () async {
      final s = await savedSession('a.freenote');
      final before = File(at('a.freenote')).readAsBytesSync();
      final app = makeApp(s);
      addSlide(s);
      dialogs.saveAnswers.add(at('a.freenote'));
      await app.duplicate();
      expect(alerts.errors.single.saving, isTrue);
      expect(app.session, same(s));
      expect(s.isDirty, isTrue);
      expect(File(at('a.freenote')).readAsBytesSync(), before);
    });
  });
}
