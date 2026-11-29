import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/app/theme.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/object_commands.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/shell/inspector/arrange_panel.dart';
import 'package:freenote/shell/inspector/inspector.dart';
import 'package:freenote_core/freenote_core.dart' as core;
import 'package:macos_ui/macos_ui.dart';

Future<(AppState, DocumentSession)> _pumpArrange(
  WidgetTester t,
  DocumentSession session,
) async {
  t.view.physicalSize = const Size(1200, 900);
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
            const Spacer(),
            const SizedBox(width: 260, child: Inspector()),
          ],
        ),
      ),
    ),
  );
  await t.pump();
  await t.tap(find.text('Arrange'));
  await t.pump();
  return (app, session);
}

core.SlideObject _obj(DocumentSession s, core.ObjectId id) =>
    core.locateObject(s.presentation, id)!.object;

String _textOf(WidgetTester t, Key key) {
  final tf = t.widget<MacosTextField>(
    find.descendant(of: find.byKey(key), matching: find.byType(MacosTextField)),
  );
  return tf.controller!.text;
}

Future<void> _enter(WidgetTester t, Key key, String value) async {
  await t.enterText(find.byKey(key), value);
  await t.testTextInput.receiveAction(TextInputAction.done);
  await t.pump();
}

DocumentSession _sessionWithShapes(List<core.Geometry> geometries) {
  final s = DocumentSession.untitled();
  final slide = s.presentation.slides.single.id;
  s.edit('Seed', (tx) {
    for (final g in geometries) {
      core.seedObject(
        tx,
        slide,
        core.ListName.contents,
        core.SlideObject(
          id: '',
          object: core.ShapeObject(
            geometry: g,
            path: core.ShapePath('rectangle', const {}),
          ),
        ),
      );
    }
  });
  return s;
}

void main() {
  testWidgets('Arrange shows size and position of the selected object', (
    t,
  ) async {
    final s = _sessionWithShapes([
      core.Geometry(
        position: (x: 120, y: 80),
        size: (width: 300, height: 150),
        rotation: 25,
      ),
    ]);
    final slide = s.presentation.slides.single;
    s.select(ObjectSelection(slide.id, {slide.contents.single.id}));
    await _pumpArrange(t, s);

    expect(find.byType(ArrangePanel), findsOneWidget);
    expect(_textOf(t, const Key('arrange_width')), '300');
    expect(_textOf(t, const Key('arrange_height')), '150');
    expect(_textOf(t, const Key('arrange_x')), '120');
    expect(_textOf(t, const Key('arrange_y')), '80');
    expect(_textOf(t, const Key('arrange_rotation')), '25');
  });

  testWidgets('editing width with constrain proportions scales height', (
    t,
  ) async {
    final s = _sessionWithShapes([
      core.Geometry(
        position: (x: 100, y: 100),
        size: (width: 200, height: 100),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpArrange(t, s);

    // Constrain proportions defaults off for shapes.
    expect(
      t.widget<MacosCheckbox>(find.byKey(const Key('arrange_constrain'))).value,
      isFalse,
    );
    await t.tap(find.byKey(const Key('arrange_constrain')));
    await t.pump();
    expect(
      t.widget<MacosCheckbox>(find.byKey(const Key('arrange_constrain'))).value,
      isTrue,
    );

    final beforeUndo = s.undo.undoLabel;
    await _enter(t, const Key('arrange_width'), '400');
    final g = _obj(s, id).object.geometry;
    expect(g.size.width, closeTo(400, 1e-6));
    expect(g.size.height, closeTo(200, 1e-6));
    expect(s.undo.undoLabel, 'Resize');
    expect(s.undo.undoLabel, isNot(beforeUndo));
  });

  testWidgets('constrain proportions defaults on for images', (t) async {
    final s = DocumentSession.untitled();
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
              position: (x: 50, y: 50),
              size: (width: 400, height: 200),
            ),
            resource: core.Resource.indirect('img.png'),
          ),
        ),
      );
    });
    final id = s.presentation.slides.single.contents.single.id;
    s.select(ObjectSelection(slide, {id}));
    await _pumpArrange(t, s);

    expect(
      t.widget<MacosCheckbox>(find.byKey(const Key('arrange_constrain'))).value,
      isTrue,
    );
  });

  testWidgets('editing X on a multi-selection moves the whole selection box', (
    t,
  ) async {
    final s = _sessionWithShapes([
      core.Geometry(position: (x: 100, y: 50), size: (width: 100, height: 100)),
      core.Geometry(position: (x: 250, y: 120), size: (width: 80, height: 80)),
    ]);
    final slide = s.presentation.slides.single;
    final a = slide.contents[0].id;
    final b = slide.contents[1].id;
    s.select(ObjectSelection(slide.id, {a, b}));
    await _pumpArrange(t, s);

    // Union bounds left = 100, top = 50.
    expect(_textOf(t, const Key('arrange_x')), '100');
    expect(_textOf(t, const Key('arrange_y')), '50');

    await _enter(t, const Key('arrange_x'), '140');
    expect(_obj(s, a).object.geometry.position.x, closeTo(140, 1e-6));
    expect(_obj(s, b).object.geometry.position.x, closeTo(290, 1e-6));
    expect(s.undo.undoLabel, 'Move');
  });

  testWidgets('mixed rotation shows blank and editing applies to all', (
    t,
  ) async {
    final s = _sessionWithShapes([
      core.Geometry(
        position: (x: 0, y: 0),
        size: (width: 100, height: 100),
        rotation: 10,
      ),
      core.Geometry(
        position: (x: 200, y: 0),
        size: (width: 100, height: 100),
        rotation: 45,
      ),
    ]);
    final slide = s.presentation.slides.single;
    final a = slide.contents[0].id;
    final b = slide.contents[1].id;
    s.select(ObjectSelection(slide.id, {a, b}));
    await _pumpArrange(t, s);

    expect(_textOf(t, const Key('arrange_rotation')), '');
    await _enter(t, const Key('arrange_rotation'), '30');
    expect(_obj(s, a).object.geometry.rotation, closeTo(30, 1e-6));
    expect(_obj(s, b).object.geometry.rotation, closeTo(30, 1e-6));
    expect(s.undo.undoLabel, 'Rotate');
  });

  testWidgets('flip horizontal toggles and is one undo step', (t) async {
    final s = _sessionWithShapes([
      core.Geometry(position: (x: 50, y: 50), size: (width: 100, height: 100)),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpArrange(t, s);

    await t.tap(find.byKey(const Key('arrange_flip_h')));
    await t.pump();
    expect(_obj(s, id).object.geometry.flipHorizontal, isTrue);
    expect(s.undo.undoLabel, 'Flip');

    s.undoLast();
    await t.pump();
    expect(_obj(s, id).object.geometry.flipHorizontal, isFalse);
  });

  testWidgets('flip buttons are disabled for a group', (t) async {
    final s = _sessionWithShapes([
      core.Geometry(position: (x: 0, y: 0), size: (width: 100, height: 100)),
      core.Geometry(position: (x: 150, y: 0), size: (width: 100, height: 100)),
    ]);
    final slide = s.presentation.slides.single;
    s.select(ObjectSelection(slide.id, {for (final o in slide.contents) o.id}));
    s.groupSelected();
    await _pumpArrange(t, s);

    final rev = s.revision;
    await t.tap(find.byKey(const Key('arrange_flip_h')));
    await t.pump();
    expect(s.revision, rev);
  });

  testWidgets(
    'order, lock, group and align buttons run matching commands and enable by selection',
    (t) async {
      final s = _sessionWithShapes([
        core.Geometry(position: (x: 10, y: 10), size: (width: 50, height: 50)),
        core.Geometry(position: (x: 100, y: 20), size: (width: 50, height: 50)),
        core.Geometry(position: (x: 300, y: 30), size: (width: 50, height: 50)),
      ]);
      final slide = s.presentation.slides.single;
      final a = slide.contents[0].id;
      final b = slide.contents[1].id;
      final c = slide.contents[2].id;

      // Single object: align & distribute disabled, bringToFront works.
      s.select(ObjectSelection(slide.id, {a}));
      await _pumpArrange(t, s);

      final revBeforeAlign = s.revision;
      await t.tap(find.byKey(const Key('arrange_align_left')));
      await t.pump();
      expect(s.revision, revBeforeAlign);

      await t.tap(find.byKey(const Key('arrange_front')));
      await t.pump();
      expect(s.presentation.slides.single.contents.last.id, a);

      // Two objects: align works, distribute still disabled, group works.
      s.select(ObjectSelection(slide.id, {a, b}));
      await t.pump();
      await t.tap(find.byKey(const Key('arrange_align_left')));
      await t.pump();
      expect(_obj(s, a).object.geometry.position.x, closeTo(10, 1e-6));
      expect(_obj(s, b).object.geometry.position.x, closeTo(10, 1e-6));

      final revBeforeDist = s.revision;
      await t.tap(find.byKey(const Key('arrange_distribute_h')));
      await t.pump();
      expect(s.revision, revBeforeDist);

      // Three objects: distribute works.
      s.select(ObjectSelection(slide.id, {a, b, c}));
      await t.pump();
      await t.tap(find.byKey(const Key('arrange_distribute_h')));
      await t.pump();
      expect(s.undo.undoLabel, 'Distribute Objects');

      // Group and ungroup.
      s.select(ObjectSelection(slide.id, {a, b}));
      await t.pump();
      await t.tap(find.byKey(const Key('arrange_group')));
      await t.pump();
      expect(s.undo.undoLabel, 'Group');
      expect(s.canUngroup, isTrue);

      await t.tap(find.byKey(const Key('arrange_ungroup')));
      await t.pump();
      expect(s.undo.undoLabel, 'Ungroup');

      // Lock checkbox locks selection.
      s.select(ObjectSelection(slide.id, {a}));
      await t.pump();
      await t.tap(find.byKey(const Key('arrange_lock')));
      await t.pump();
      expect(_obj(s, a).object.locked, isTrue);
    },
  );

  testWidgets('a locked selection disables size and position fields', (
    t,
  ) async {
    final s = _sessionWithShapes([
      core.Geometry(
        position: (x: 100, y: 100),
        size: (width: 200, height: 100),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    s.setLocked(true);
    await _pumpArrange(t, s);

    for (final k in const [
      Key('arrange_width'),
      Key('arrange_height'),
      Key('arrange_x'),
      Key('arrange_y'),
      Key('arrange_rotation'),
    ]) {
      final tf = t.widget<MacosTextField>(
        find.descendant(
          of: find.byKey(k),
          matching: find.byType(MacosTextField),
        ),
      );
      expect(tf.enabled, isFalse, reason: '$k should be disabled');
    }

    // Lock checkbox remains enabled to unlock.
    await t.tap(find.byKey(const Key('arrange_lock')));
    await t.pump();
    expect(_obj(s, id).object.locked, isFalse);
  });

  testWidgets('size field refuses zero and negative values', (t) async {
    final s = _sessionWithShapes([
      core.Geometry(
        position: (x: 100, y: 100),
        size: (width: 200, height: 100),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpArrange(t, s);

    final rev = s.revision;
    for (final bad in ['0', '-50', '-0.1']) {
      await _enter(t, const Key('arrange_width'), bad);
      expect(s.revision, rev, reason: 'width $bad should be refused');
      expect(_obj(s, id).object.geometry.size.width, 200);
      expect(_textOf(t, const Key('arrange_width')), '200');
    }
    for (final bad in ['0', '-10']) {
      await _enter(t, const Key('arrange_height'), bad);
      expect(s.revision, rev, reason: 'height $bad should be refused');
      expect(_obj(s, id).object.geometry.size.height, 100);
      expect(_textOf(t, const Key('arrange_height')), '100');
    }
  });

  testWidgets('typed width commits once when switching inspector tabs', (
    t,
  ) async {
    final s = _sessionWithShapes([
      core.Geometry(
        position: (x: 100, y: 100),
        size: (width: 200, height: 100),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpArrange(t, s);
    final rev = s.revision;
    await t.enterText(find.byKey(const Key('arrange_width')), '250');
    await t.pump();
    expect(s.revision, rev);
    // The segmented control takes no focus: no blur reaches the field.
    await t.tap(find.text('Style'));
    await t.pump();
    await t.pump();
    expect(_obj(s, id).object.geometry.size.width, closeTo(250, 1e-6));
    expect(s.revision, rev + 1);
    expect(s.undo.undoLabel, 'Resize');
  });

  testWidgets('rotation is normalised, not clamped', (t) async {
    final s = _sessionWithShapes([
      core.Geometry(
        position: (x: 100, y: 100),
        size: (width: 200, height: 100),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpArrange(t, s);
    await _enter(t, const Key('arrange_rotation'), '400');
    expect(_obj(s, id).object.geometry.rotation, closeTo(40, 1e-9));
    await t.pump();
    expect(_textOf(t, const Key('arrange_rotation')), '40');
    await _enter(t, const Key('arrange_rotation'), '-190');
    expect(_obj(s, id).object.geometry.rotation, closeTo(170, 1e-9));
    await _enter(t, const Key('arrange_rotation'), '720');
    expect(_obj(s, id).object.geometry.rotation, closeTo(0, 1e-9));
  });

  testWidgets('X/Y with a locked object use the movable objects only', (
    t,
  ) async {
    final s = _sessionWithShapes([
      core.Geometry(position: (x: 0, y: 0), size: (width: 50, height: 50)),
      core.Geometry(
        position: (x: 500, y: 300),
        size: (width: 100, height: 100),
      ),
      core.Geometry(
        position: (x: 700, y: 400),
        size: (width: 100, height: 100),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final ids = [for (final o in slide.contents) o.id];
    s.select(ObjectSelection(slide.id, {ids[0]}));
    s.setLocked(true);
    s.select(ObjectSelection(slide.id, ids.toSet()));
    await _pumpArrange(t, s);

    expect(_textOf(t, const Key('arrange_x')), '500');
    expect(_textOf(t, const Key('arrange_y')), '300');
    await _enter(t, const Key('arrange_x'), '600');
    expect(_obj(s, ids[0]).object.geometry.position.x, 0);
    expect(_obj(s, ids[1]).object.geometry.position.x, closeTo(600, 1e-9));
    expect(_obj(s, ids[2]).object.geometry.position.x, closeTo(800, 1e-9));
    expect(s.undo.undoLabel, 'Move');

    // With only one movable object next to a locked one.
    s.select(ObjectSelection(slide.id, {ids[0], ids[1]}));
    await t.pump();
    expect(_textOf(t, const Key('arrange_x')), '600');
    await _enter(t, const Key('arrange_y'), '350');
    expect(_obj(s, ids[1]).object.geometry.position.y, closeTo(350, 1e-9));
    expect(_obj(s, ids[0]).object.geometry.position.y, 0);
  });
}
