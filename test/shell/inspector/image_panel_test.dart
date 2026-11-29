import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/app/theme.dart';
import 'package:freenote/canvas/canvas_controller.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/shell/canvas/canvas_viewport.dart';
import 'package:freenote/shell/inspector/image_panel.dart';
import 'package:freenote/shell/inspector/inspector.dart';
import 'package:freenote_core/freenote_core.dart' as core;
import 'package:macos_ui/macos_ui.dart';

import '../../support/images.dart';

Future<Uint8List> _makePng(int width, int height) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF2F7CF6),
  );
  final img = await rec.endRecording().toImage(width, height);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return data!.buffer.asUint8List();
}

DocumentSession _sessionWithImage({
  Uint8List? bytes,
  double x = 200,
  double y = 100,
  double w = 400,
  double h = 200,
  core.CropRect crop = core.CropRect.full,
  bool locked = false,
  String? description,
  bool extraImage = false,
}) {
  final s = DocumentSession.untitled();
  final mediaId = s.addMedia('photo.png', bytes ?? kTinyPng);
  final slide = s.presentation.slides.single.id;
  s.edit('Seed', (tx) {
    core.seedObject(
      tx,
      slide,
      core.ListName.contents,
      core.SlideObject(
        id: '',
        object: core.ImageObject(
          geometry: core.Geometry(
            position: (x: x, y: y),
            size: (width: w, height: h),
          ),
          resource: core.Resource.indirect(mediaId),
          crop: crop,
          locked: locked,
          description: description,
        ),
      ),
    );
    if (extraImage) {
      core.seedObject(
        tx,
        slide,
        core.ListName.contents,
        core.SlideObject(
          id: '',
          object: core.ImageObject(
            geometry: core.Geometry(
              position: (x: 700, y: 100),
              size: (width: 200, height: 200),
            ),
            resource: core.Resource.indirect(mediaId),
          ),
        ),
      );
    }
  });
  return s;
}

core.ImageObject _img(DocumentSession s, core.ObjectId id) =>
    core.locateObject(s.presentation, id)!.object.object as core.ImageObject;

Future<(AppState, DocumentSession)> _pumpImageInspector(
  WidgetTester t,
  DocumentSession session, {
  bool withCanvas = false,
}) async {
  t.view.physicalSize = const Size(1400, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final app = AppState.forTest(session);
  await t.pumpWidget(
    MacosApp(
      theme: FreenoteTheme.light(),
      home: FreenoteScope(
        state: app,
        child: Row(
          children: [
            if (withCanvas) const Expanded(child: CanvasViewport()),
            if (!withCanvas) const Spacer(),
            const SizedBox(width: 260, child: Inspector()),
          ],
        ),
      ),
    ),
  );
  await t.pump();
  if (find.text('Image').evaluate().isNotEmpty) {
    await t.tap(find.text('Image'));
    await t.pump();
  }
  return (app, session);
}

Future<void> _pickPopup(WidgetTester t, Key key, String label) async {
  await t.tap(find.byKey(key));
  await t.pumpAndSettle();
  await t.tap(find.text(label).last);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('mask popup writes a ShapePath mask and None removes it', (
    t,
  ) async {
    final s = _sessionWithImage();
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpImageInspector(t, s);

    expect(find.byType(ImagePanel), findsOneWidget);
    expect(_img(s, id).mask, isNull);

    await _pickPopup(t, const Key('image_mask'), 'Ellipse');
    expect(_img(s, id).mask?.preset, 'ellipse');
    expect(s.undo.undoLabel, 'Change Mask');

    await _pickPopup(t, const Key('image_mask'), 'None');
    expect(_img(s, id).mask, isNull);
  });

  testWidgets(
    'crop mode pans and resizes the frame; one Crop Image step on commit',
    (t) async {
      final s = _sessionWithImage(x: 200, y: 100, w: 400, h: 200);
      final slide = s.presentation.slides.single;
      final id = slide.contents.single.id;
      s.select(ObjectSelection(slide.id, {id}));

      final controller = CanvasController(session: s, scale: () => 1.0);
      addTearDown(controller.dispose);

      expect(controller.beginCrop(id), isTrue);
      expect(controller.mode, CanvasMode.crop);

      // Resize right handle inward by 100 pt -> crop width becomes 0.75, box width 300.
      const none = Modifiers();
      controller.pointerDown(const Offset(600, 200), none);
      controller.pointerMove(const Offset(500, 200), none);
      controller.pointerUp(const Offset(500, 200), none);

      expect(s.undo.undoLabel, 'Crop Image');
      var img = _img(s, id);
      expect(img.crop.left, closeTo(0.0, 1e-6));
      expect(img.crop.width, closeTo(0.75, 1e-6));
      expect(img.geometry.size.width, closeTo(300, 1e-6));
      expect(img.geometry.position.x, closeTo(200, 1e-6));

      // Pan crop inside the image (drag left by 40 pt -> left increases by 40/400 = 0.1).
      controller.pointerDown(const Offset(350, 200), none);
      controller.pointerMove(const Offset(310, 200), none);
      controller.pointerUp(const Offset(310, 200), none);

      expect(s.undo.undoLabel, 'Crop Image');
      img = _img(s, id);
      expect(img.crop.left, closeTo(0.1, 1e-6));
      expect(img.crop.width, closeTo(0.75, 1e-6));

      // Clicking outside leaves crop mode.
      controller.pointerDown(const Offset(10, 10), none);
      controller.pointerUp(const Offset(10, 10), none);
      expect(controller.mode, CanvasMode.normal);
    },
  );

  testWidgets('Esc leaves crop mode without edits', (t) async {
    final s = _sessionWithImage(x: 200, y: 100, w: 400, h: 200);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    final (app, _) = await _pumpImageInspector(t, s, withCanvas: true);

    await t.tap(find.byKey(const Key('image_edit_crop')));
    await t.pump();
    expect(app.cropObject, id);

    final rev = s.revision;
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(app.cropObject, isNull);
    expect(s.revision, rev);
  });

  testWidgets('Reset restores the full crop and aspect ratio', (t) async {
    final png = await t.runAsync(() => _makePng(400, 200));
    final s = _sessionWithImage(
      bytes: png!,
      x: 200,
      y: 100,
      w: 200,
      h: 200,
      crop: core.CropRect(left: 0.25, top: 0, width: 0.5, height: 1),
    );
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpImageInspector(t, s);
    // Allow async inspectImage to resolve pixel size.
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pump();
    expect(find.text('400 × 200 px'), findsOneWidget);

    await t.tap(find.byKey(const Key('image_reset_crop')));
    await t.pump();

    final img = _img(s, id);
    expect(img.crop, core.CropRect.full);
    expect(
      img.geometry.size.width / img.geometry.size.height,
      closeTo(2.0, 1e-4),
    );
    expect(s.undo.undoLabel, 'Reset Crop');
  });

  testWidgets('description commits on blur once', (t) async {
    final s = _sessionWithImage();
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpImageInspector(t, s);

    final revBefore = s.revision;
    await t.enterText(
      find.byKey(const Key('image_description')),
      'Mountain view',
    );
    // Not committed yet until blur/Enter.
    expect(s.revision, revBefore);

    // Blur by tapping outside the text field.
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
    expect(_img(s, id).description, 'Mountain view');
    expect(s.undo.undoLabel, 'Change Description');
    expect(s.revision, revBefore + 1);
  });

  testWidgets('crop is disabled for locked or multiple selection', (t) async {
    final sLocked = _sessionWithImage(locked: true);
    final slideL = sLocked.presentation.slides.single;
    final idL = slideL.contents.single.id;
    sLocked.select(ObjectSelection(slideL.id, {idL}));
    final (appL, _) = await _pumpImageInspector(t, sLocked);

    await t.tap(find.byKey(const Key('image_edit_crop')));
    await t.pump();
    expect(appL.cropObject, isNull);

    final controllerL = CanvasController(session: sLocked, scale: () => 1.0);
    addTearDown(controllerL.dispose);
    expect(controllerL.beginCrop(idL), isFalse);

    // Multiple selection: cannot enter crop mode.
    final sMulti = _sessionWithImage(extraImage: true);
    final slideM = sMulti.presentation.slides.single;
    sMulti.select(
      ObjectSelection(slideM.id, {for (final o in slideM.contents) o.id}),
    );
    final appM = AppState.forTest(sMulti);
    expect(appM.canCropSelection, isFalse);
  });

  testWidgets('typed description commits once when switching tabs', (t) async {
    final s = _sessionWithImage();
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpImageInspector(t, s);
    final rev = s.revision;
    await t.enterText(find.byKey(const Key('image_description')), 'A lake');
    await t.pump();
    expect(s.revision, rev);
    await t.tap(find.text('Arrange'));
    await t.pump();
    await t.pump();
    expect(_img(s, id).description, 'A lake');
    expect(s.revision, rev + 1);
    expect(s.undo.undoLabel, 'Change Description');
  });

  testWidgets('Enter commits the description; Shift+Enter does not', (t) async {
    final s = _sessionWithImage();
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpImageInspector(t, s);
    final rev = s.revision;
    await t.enterText(find.byKey(const Key('image_description')), 'Sky');
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    expect(s.revision, rev);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(_img(s, id).description, 'Sky');
    expect(s.revision, rev + 1);
    // Still focused and clean: a later blur writes nothing more.
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
    expect(s.revision, rev + 1);
  });

  testWidgets('changing the target while dirty commits outside build', (
    t,
  ) async {
    final s = _sessionWithImage(extraImage: true);
    final slide = s.presentation.slides.single;
    final a = slide.contents.first.id;
    final b = slide.contents.last.id;
    s.select(ObjectSelection(slide.id, {a}));
    await _pumpImageInspector(t, s);
    await t.enterText(find.byKey(const Key('image_description')), 'First');
    s.select(ObjectSelection(slide.id, {b}));
    await t.pump();
    await t.pump();
    expect(t.takeException(), isNull);
    expect(_img(s, a).description, 'First');
    expect(_img(s, b).description, isNull);
    expect(s.undo.undoLabel, 'Change Description');
  });
}
