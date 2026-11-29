import 'dart:typed_data';

import 'package:flutter/painting.dart' show Axis;
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/commands/commands.dart';
import 'package:freenote/document/document_io.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/file_dialogs.dart';
import 'package:freenote/document/object_commands.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/document/slide_commands.dart';
import 'package:freenote/shell/alerts.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../support/fakes.dart';
import '../support/images.dart';
import '../support/presentations.dart';

void main() {
  late FakeFileDialogs dialogs;
  late RecordingAlerts alerts;
  late List<String> log;

  setUp(() {
    dialogs = FakeFileDialogs();
    alerts = RecordingAlerts();
    log = [];
  });

  AppState makeApp(DocumentSession? s) {
    final app = AppState.forTest(
      s,
      services: AppServices(
        io: DocumentIo(write: (path, bytes) async => log.add('write')),
        dialogs: dialogs,
        alerts: alerts,
      ),
    );
    addTearDown(app.dispose);
    return app;
  }

  List<core.SlideObject> contents(DocumentSession s) =>
      s.presentation.slides.first.contents;

  group('insertImageFromPicker', () {
    testWidgets('cancel does nothing', (t) async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      final before = s.presentation;
      await t.runAsync(app.insertImageFromPicker);
      expect(s.presentation, before);
      expect(s.media, isEmpty);
      expect(alerts.messages, isEmpty);
    });

    testWidgets('a bad image alerts with the file name and adds no media', (
      t,
    ) async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      final before = s.presentation;
      final revision = s.revision;
      dialogs.imageAnswers.add(
        PickedImage('broken.png', Uint8List.fromList([1, 2, 3])),
      );
      await t.runAsync(app.insertImageFromPicker);
      expect(alerts.messages, hasLength(1));
      final (title, detail) = alerts.messages.single;
      expect(title, "Can't insert image");
      expect(detail, contains('broken.png'));
      expect(detail, contains('not an image'));
      expect(s.presentation, before);
      expect(s.media, isEmpty, reason: 'no orphan media');
      expect(s.revision, revision);
    });

    testWidgets('a good image is added as media and inserted, selected', (
      t,
    ) async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      var flushed = 0;
      app.editors.register('test', () => flushed++);
      dialogs.imageAnswers.add(PickedImage('dot.png', kTinyPng));
      await t.runAsync(app.insertImageFromPicker);
      expect(flushed, greaterThan(0));
      expect(s.media.keys, ['dot.png']);
      final o = contents(s).last;
      expect(
        (o.object as core.ImageObject).resource,
        core.Resource.indirect('dot.png'),
      );
      expect(s.selection, ObjectSelection(s.focusedSlide!, {o.id}));
      expect(s.undo.undoLabel, 'Insert Image');
    });

    testWidgets('without a focused slide or behind a modal nothing happens', (
      t,
    ) async {
      final s = DocumentSession.untitled()..select(const NoSelection());
      final app = makeApp(s);
      dialogs.imageAnswers.add(PickedImage('dot.png', kTinyPng));
      await t.runAsync(app.insertImageFromPicker);
      expect(s.media, isEmpty);
      expect(dialogs.imageAnswers, hasLength(1), reason: 'never asked');

      final s2 = DocumentSession.untitled();
      final app2 = makeApp(s2)..modalShown();
      await t.runAsync(app2.insertImageFromPicker);
      expect(s2.media, isEmpty);
      expect(dialogs.imageAnswers, hasLength(1));
    });

    testWidgets('a session swapped while picking gets nothing', (t) async {
      final s = DocumentSession.untitled();
      final app = makeApp(s);
      dialogs.imageAnswers.add(PickedImage('dot.png', kTinyPng));
      await t.runAsync(() async {
        final pending = app.insertImageFromPicker();
        await app.close(); // pristine: closes at once
        await pending;
      });
      expect(app.session, isNull);
      expect(s.media, isEmpty);
    });
  });

  test('insertShape, align and distribute act on the session and respect '
      'the modal and busy guards', () {
    final s = sessionWith(
      oneSlide([
        rect('a', geo(x: 0, y: 0)),
        rect('b', geo(x: 300, y: 50)),
        rect('c', geo(x: 1000, y: 100)),
      ]),
    );
    final app = makeApp(s);
    s.select(ObjectSelection('s1', {'a', 'b', 'c'}));
    app.modalShown();
    app.align(ObjectAlign.top);
    app.distribute(Axis.horizontal);
    app.insertShape('star');
    expect(contents(s), hasLength(3));
    expect(s.undo.undoLabel, 'Seed');
    app.modalHidden();

    app.align(ObjectAlign.top);
    expect(
      [for (final o in contents(s)) o.object.geometry.position.y],
      [0, 0, 0],
    );
    app.distribute(Axis.horizontal);
    expect(contents(s)[1].object.geometry.position.x, 500);
    app.insertShape('star');
    expect(contents(s), hasLength(4));
    expect((contents(s).last.object as core.ShapeObject).path.preset, 'star');
    app.insertShape('no_such_shape'); // ignored, never throws
    expect(contents(s), hasLength(4));
  });

  test('the clipboard is one instance that survives session swaps', () async {
    final s = sessionWith(oneSlide([rect('a', geo())]));
    final app = makeApp(s);
    final clip = app.clipboard;
    s.select(ObjectSelection('s1', {'a'}));
    clip.copy(s);
    dialogs.saveAnswers.clear();
    alerts.keepAnswers.add(KeepChoice.delete);
    await app.newDocument();
    expect(app.session, isNot(same(s)));
    expect(app.clipboard, same(clip));
    expect(clip.paste(app.session!), hasLength(1));
  });

  group('undo, save, close and quit flush editors first', () {
    test('undo', () {
      final s = DocumentSession.untitled()..newSlide();
      final app = makeApp(s);
      app.editors.register('test', () {
        log.add('flush');
        app.editors.unregister('test');
        s.newSlide(); // the typed edit
      });
      FreenoteCommands(app).run(CommandId.undo);
      expect(log, ['flush']);
      expect(s.presentation.slides, hasLength(2));
    });

    test('save', () async {
      final app = makeApp(DocumentSession.untitled());
      app.editors.register('test', () => log.add('flush'));
      dialogs.saveAnswers.add('/tmp/never-written.freenote');
      await app.save();
      expect(log.first, 'flush');
      expect(log, contains('write'));
    });

    test('close', () async {
      final s = DocumentSession.untitled()..newSlide();
      final app = makeApp(s);
      app.editors.register('test', () => log.add('flush'));
      alerts.keepAnswers.add(KeepChoice.cancel);
      await app.close();
      expect(log, isNotEmpty);
      expect(log.first, 'flush');
      expect(alerts.keepCalls, 1, reason: 'flushed before the keep sheet');
    });

    test('quit', () async {
      final app = makeApp(DocumentSession.untitled());
      app.editors.register('test', () => log.add('flush'));
      expect(await app.prepareToQuit(), isTrue);
      expect(log, contains('flush'));
    });
  });

  testWidgets('session swap replaces and clears images cache; dispose clears', (
    t,
  ) async {
    // Two distinct valid 1x1 PNGs of the exact same byte length (68 bytes).
    // If AppState.images is not cleared/replaced on swap, deck B renders deck A's pixel.
    final redPng = kTinyPng;
    final greenPng = Uint8List.fromList(const [
      137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, //
      1, 0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65,
      84, 120, 156, 99, 96, 248, 207, 240, 31, 0, 4, 1, 1, 255, 113, 235, 71,
      229, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
    ]);
    expect(greenPng.length, redPng.length);

    await t.runAsync(() async {
      final s1 = DocumentSession.untitled();
      s1.addMedia('pic.png', redPng);
      final app = AppState.forTest(
        s1,
        services: AppServices(
          io: DocumentIo(write: (path, bytes) async {}),
          dialogs: dialogs,
          alerts: alerts,
        ),
      );
      final firstImages = app.images;
      final res = core.Resource.indirect('pic.png');
      final img1 = await firstImages.load(res, (id) => app.session!.media[id]);
      expect(img1, isNotNull);

      // Allow newDocument to discard s1 (addMedia edited s1).
      alerts.keepAnswers.add(KeepChoice.delete);
      await app.newDocument();
      final s2 = app.session!;
      expect(s2, isNot(same(s1)));
      s2.addMedia('pic.png', greenPng);

      final secondImages = app.images;
      expect(identical(secondImages, firstImages), isFalse);
      final img2 = await secondImages.load(res, (id) => s2.media[id]);
      expect(img2, isNotNull);
      expect(identical(img1, img2), isFalse);
      final px2 = await img2!.toByteData();
      expect(px2!.getUint32(0), 0x00FF00FF); // green from s2, not red from s1

      // The old MediaImages instance was also cleared on swap.
      final oldReloaded = await firstImages.load(res, (_) => redPng);
      expect(identical(img1, oldReloaded), isFalse);

      // dispose clears the active cache too.
      app.dispose();
      final afterDispose = await secondImages.load(res, (_) => greenPng);
      expect(identical(img2, afterDispose), isFalse);
    });
  });
}
