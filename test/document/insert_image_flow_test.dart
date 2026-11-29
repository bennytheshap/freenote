import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/document/document_io.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/file_dialogs.dart';
import 'package:freenote/document/image_inserter.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/document/slide_commands.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../support/fakes.dart';
import '../support/images.dart';

void main() {
  late FakeFileDialogs dialogs;
  late RecordingAlerts alerts;

  setUp(() {
    dialogs = FakeFileDialogs();
    alerts = RecordingAlerts();
  });

  AppState makeApp(DocumentSession? s) {
    final app = AppState.forTest(
      s,
      services: AppServices(
        io: DocumentIo(write: (path, bytes) async {}),
        dialogs: dialogs,
        alerts: alerts,
      ),
    );
    addTearDown(app.dispose);
    return app;
  }

  List<core.SlideObject> contents(DocumentSession s) =>
      s.presentation.slides.first.contents;

  PickedImage failing(String name, Object error, {int? length}) =>
      PickedImage.lazy(name, read: () async => throw error, length: length);

  group('picker flow', () {
    testWidgets('pick, inspect, addMedia, insertImage: one undo step', (
      t,
    ) async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      dialogs.imageAnswers.add(PickedImage('dot.png', kTinyPng));
      await t.runAsync(app.insertImageFromPicker);
      expect(s.media.keys, ['dot.png']);
      expect(contents(s), hasLength(1));
      expect(s.undo.undoLabel, 'Insert Image');
      s.undo.undo();
      expect(contents(s), isEmpty);
    });

    testWidgets('a cancelled picker inserts nothing', (t) async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      final revision = s.revision;
      await t.runAsync(app.insertImageFromPicker);
      expect(s.revision, revision);
      expect(alerts.messages, isEmpty);
    });

    testWidgets('an undecodable image alerts by name, no orphan media', (
      t,
    ) async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      final revision = s.revision;
      dialogs.imageAnswers.add(
        PickedImage('bad.png', Uint8List.fromList([1, 2, 3])),
      );
      await t.runAsync(app.insertImageFromPicker);
      expect(alerts.messages.single.$1, "Can't insert image");
      expect(alerts.messages.single.$2, startsWith('bad.png: '));
      expect(s.media, isEmpty);
      expect(s.revision, revision);
    });

    testWidgets('an unreadable file alerts and does not throw', (t) async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      dialogs.imageAnswers.add(
        failing('gone.png', const FileSystemException('Permission denied')),
      );
      await t.runAsync(app.insertImageFromPicker);
      expect(alerts.messages, hasLength(1));
      expect(alerts.messages.single.$2, startsWith('gone.png: '));
      expect(s.media, isEmpty);
    });

    testWidgets('a picker that throws alerts and does not throw', (t) async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      dialogs.pickError = StateError('panel failed');
      await t.runAsync(app.insertImageFromPicker);
      expect(alerts.messages, hasLength(1));
      expect(s.media, isEmpty);
    });

    testWidgets('the same file twice reuses one media entry', (t) async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      dialogs.imageAnswers
        ..add(PickedImage('dot.png', kTinyPng))
        ..add(PickedImage('dot.png', kTinyPng));
      await t.runAsync(() async {
        await app.insertImageFromPicker();
        await app.insertImageFromPicker();
      });
      expect(s.media.keys, ['dot.png']);
      expect(contents(s), hasLength(2));
    });
  });

  group('ImageInserter', () {
    DocumentSession? current;
    late bool allowed;
    late ImageInserter inserter;

    setUp(() {
      current = DocumentSession.untitled();
      allowed = true;
      inserter = ImageInserter(
        session: () => current,
        canInsert: () => allowed,
        alerts: () => alerts,
      );
    });

    testWidgets('an oversize file is rejected before it is read', (t) async {
      var reads = 0;
      final file = PickedImage.lazy(
        'huge.png',
        read: () async {
          reads++;
          return kTinyPng;
        },
        length: (50 << 20) + 1,
      );
      final r = await t.runAsync(() => inserter.insertFiles([file]));
      expect(reads, 0);
      expect(r!.inserted, 0);
      expect(alerts.messages.single.$2, contains('huge.png'));
      expect(alerts.messages.single.$2, contains('too large'));
      expect(current!.media, isEmpty);
    });

    testWidgets('failures do not stop the other files; one undo step', (
      t,
    ) async {
      final s = current!;
      final r = await t.runAsync(
        () => inserter.insertFiles([
          failing('a.png', StateError('boom')),
          PickedImage('b.png', kTinyPng),
          PickedImage('c.png', Uint8List.fromList([9, 9, 9])),
          PickedImage('d.png', Uint8List.fromList([...kTinyPng, 0])),
        ]),
      );
      expect(r!.inserted, 2);
      expect(r.failures.map((f) => f.$1), containsAll(['a.png', 'c.png']));
      expect(alerts.messages.length, r.failures.length);
      final ids = contents(s).map((o) => o.id).toSet();
      expect(s.selection, ObjectSelection(s.focusedSlide!, ids));
      expect(s.undo.undoLabel, 'Insert Images');
      s.undo.undo();
      expect(contents(s), isEmpty);
    });

    testWidgets('a session swapped while reading gets nothing', (t) async {
      final old = current!;
      final fresh = DocumentSession.untitled();
      final file = PickedImage.lazy(
        'dot.png',
        read: () async {
          current = fresh;
          return kTinyPng;
        },
      );
      await t.runAsync(() => inserter.insertFiles([file]));
      expect(old.media, isEmpty);
      expect(fresh.media, isEmpty);
      expect(contents(old), isEmpty);
      expect(contents(fresh), isEmpty);
    });

    testWidgets('a modal opening while reading inserts nothing', (t) async {
      final file = PickedImage.lazy(
        'dot.png',
        read: () async {
          allowed = false;
          return kTinyPng;
        },
      );
      await t.runAsync(() => inserter.insertFiles([file]));
      expect(current!.media, isEmpty);
      expect(contents(current!), isEmpty);
    });

    testWidgets(
      'switching slides while reading inserts nothing and adds no orphan media',
      (t) async {
        final s = current!;
        final slide1 = s.focusedSlide!;
        s.newSlide();
        final slide2 = s.focusedSlide!;
        expect(slide2, isNot(slide1));
        s.select(SlideSelection([slide1]));

        final file = PickedImage.lazy(
          'dot.png',
          read: () async {
            s.select(SlideSelection([slide2]));
            return kTinyPng;
          },
        );
        final r = await t.runAsync(() => inserter.insertFiles([file]));
        expect(r!.inserted, 0);
        expect(r.failures, isEmpty);
        expect(s.media, isEmpty);
        expect(s.presentation.slides[0].contents, isEmpty);
        expect(s.presentation.slides[1].contents, isEmpty);
      },
    );

    testWidgets('unsupported extensions are reported when required', (t) async {
      final r = await t.runAsync(
        () => inserter.insertFiles([
          PickedImage('notes.TXT', Uint8List.fromList([1])),
          PickedImage('DOT.PNG', kTinyPng),
        ], requireImageExtension: true),
      );
      expect(r!.inserted, 1);
      expect(alerts.messages.single.$2, 'notes.TXT: Unsupported file type');
    });

    testWidgets('inserts at a point, centred, 24 apart, clamped', (t) async {
      final s = current!;
      await t.runAsync(
        () => inserter.insertFiles([
          PickedImage('a.png', kTinyPng),
          PickedImage('b.png', Uint8List.fromList([...kTinyPng, 0])),
        ], at: const Offset(500, 400)),
      );
      final objs = contents(s);
      expect(objs, hasLength(2));
      // 1x1 px image is kept at the minimum object size.
      final g0 = objs[0].object.geometry;
      final g1 = objs[1].object.geometry;
      expect(g0.position.x + g0.size.width / 2, closeTo(500, 1e-6));
      expect(g0.position.y + g0.size.height / 2, closeTo(400, 1e-6));
      expect(g1.position.x - g0.position.x, closeTo(24, 1e-6));
      expect(g1.position.y - g0.position.y, closeTo(24, 1e-6));

      await t.runAsync(
        () => inserter.insertFiles([
          PickedImage('c.png', Uint8List.fromList([...kTinyPng, 0, 0])),
        ], at: const Offset(-300, 99999)),
      );
      final g = contents(s).last.object.geometry;
      expect(g.position.x, 0);
      expect(g.position.y + g.size.height, closeTo(1080, 1e-6));
    });
  });
}
