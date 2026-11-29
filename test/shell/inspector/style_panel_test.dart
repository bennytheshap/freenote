import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/app/theme.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/shell/inspector/inspector.dart';
import 'package:freenote/shell/inspector/style_panel.dart';
import 'package:freenote_core/freenote_core.dart' as core;
import 'package:macos_ui/macos_ui.dart';

core.Geometry _geo([double x = 0]) =>
    core.Geometry(position: (x: x, y: 0), size: (width: 100, height: 100));

Future<(AppState, DocumentSession)> _pumpStyle(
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
  return (app, session);
}

DocumentSession _sessionWith(List<core.CanvasObject> objs) {
  final s = DocumentSession.untitled();
  final slide = s.presentation.slides.single.id;
  s.edit('Seed', (tx) {
    for (final o in objs) {
      core.seedObject(
        tx,
        slide,
        core.ListName.contents,
        core.SlideObject(id: '', object: o),
      );
    }
  });
  return s;
}

core.CanvasObject _obj(DocumentSession s, core.ObjectId id) =>
    core.locateObject(s.presentation, id)!.object.object;

Future<void> _enter(WidgetTester t, Key key, String value) async {
  await t.enterText(find.byKey(key), value);
  await t.testTextInput.receiveAction(TextInputAction.done);
  await t.pump();
}

String _textOf(WidgetTester t, Key key) {
  final tf = t.widget<MacosTextField>(
    find.descendant(of: find.byKey(key), matching: find.byType(MacosTextField)),
  );
  return tf.controller!.text;
}

Future<void> _pickPopup(WidgetTester t, Key key, String label) async {
  await t.tap(find.byKey(key));
  await t.pumpAndSettle();
  await t.tap(find.text(label).last);
  await t.pumpAndSettle();
}

Future<void> _pickSwatch(WidgetTester t, Key fieldKey, String hex) async {
  await t.tap(find.byKey(fieldKey));
  await t.pumpAndSettle();
  await t.tap(find.byKey(Key('color_swatch_$hex')));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('choosing Color fill writes a ColorFill and is one undo step', (
    t,
  ) async {
    final s = _sessionWith([
      core.ShapeObject(
        geometry: _geo(),
        path: core.ShapePath('rectangle', const {}),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpStyle(t, s);

    expect(find.byType(StylePanel), findsOneWidget);
    await _pickPopup(t, const Key('style_fill_type'), 'Color');
    expect((_obj(s, id) as core.ShapeObject).fill, isA<core.ColorFill>());
    expect(s.undo.undoLabel, 'Change Fill');

    await _pickSwatch(t, const Key('style_fill_color'), 'FF0000');
    final fill = (_obj(s, id) as core.ShapeObject).fill as core.ColorFill;
    expect(fill.color.red, closeTo(1.0, 1e-3));
    expect(fill.color.green, closeTo(0.0, 1e-3));
    expect(s.undo.undoLabel, 'Change Fill');

    s.undoLast();
    await t.pump();
    final undone = (_obj(s, id) as core.ShapeObject).fill as core.ColorFill;
    expect(undone.color.red, isNot(closeTo(1.0, 1e-3)));
  });

  testWidgets('editing a 3-stop gradient keeps its middle stop', (t) async {
    final mid = core.GradientStop(
      0.4,
      core.Color(0, 1, 0, 1),
      unknown: const {'x_mid': 1},
    );
    final s = _sessionWith([
      core.ShapeObject(
        geometry: _geo(),
        path: core.ShapePath('rectangle', const {}),
        fill: core.GradientFill(
          [
            core.GradientStop(0.1, core.Color(1, 0, 0, 1)),
            mid,
            core.GradientStop(0.9, core.Color(0, 0, 1, 1)),
          ],
          90,
          unknown: const {'x_grad': true},
        ),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpStyle(t, s);

    await _enter(t, const Key('style_gradient_angle'), '45');
    var g = (_obj(s, id) as core.ShapeObject).fill as core.GradientFill;
    expect(g.angle, closeTo(45, 1e-6));
    expect(g.stops.length, 3);
    expect(g.stops[0].fraction, 0.1);
    expect(g.stops[1].fraction, 0.4);
    expect(g.stops[1].unknown, {'x_mid': 1});
    expect(g.stops[2].fraction, 0.9);
    expect(g.unknown, {'x_grad': true});

    await _pickSwatch(t, const Key('style_gradient_end'), '000000');
    g = (_obj(s, id) as core.ShapeObject).fill as core.GradientFill;
    expect(g.stops.length, 3);
    expect(g.stops[1].color.green, closeTo(1, 1e-6));
    expect(g.stops[2].color.blue, closeTo(0, 1e-3));
    expect(g.stops[2].fraction, 0.9);
    expect(g.angle, closeTo(45, 1e-6));
  });

  testWidgets('gradient fill edits stops and angle', (t) async {
    final s = _sessionWith([
      core.ShapeObject(
        geometry: _geo(),
        path: core.ShapePath('rectangle', const {}),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpStyle(t, s);

    await _pickPopup(t, const Key('style_fill_type'), 'Gradient');
    expect((_obj(s, id) as core.ShapeObject).fill, isA<core.GradientFill>());

    await _pickSwatch(t, const Key('style_gradient_start'), 'FF0000');
    await _pickSwatch(t, const Key('style_gradient_end'), '000000');
    await _enter(t, const Key('style_gradient_angle'), '135');

    final g = (_obj(s, id) as core.ShapeObject).fill as core.GradientFill;
    expect(g.stops.length, 2);
    expect(g.stops[0].fraction, 0.0);
    expect(g.stops[0].color.red, closeTo(1.0, 1e-3));
    expect(g.stops[1].fraction, 1.0);
    expect(g.stops[1].color.red, closeTo(0.0, 1e-3));
    expect(g.angle, closeTo(135, 1e-6));
  });

  testWidgets('border width clamps and pattern popup writes StrokePattern', (
    t,
  ) async {
    final s = _sessionWith([
      core.ShapeObject(
        geometry: _geo(),
        path: core.ShapePath('rectangle', const {}),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpStyle(t, s);

    await _pickPopup(t, const Key('style_border_type'), 'Line');
    var st = (_obj(s, id) as core.ShapeObject).stroke!;
    expect(st.isEmpty, isFalse);

    await _enter(t, const Key('style_border_width'), '0.01');
    st = (_obj(s, id) as core.ShapeObject).stroke!;
    expect(st.width, closeTo(0.25, 1e-6));

    await _enter(t, const Key('style_border_width'), '500');
    st = (_obj(s, id) as core.ShapeObject).stroke!;
    expect(st.width, closeTo(100, 1e-6));

    await _pickPopup(t, const Key('style_border_pattern'), 'Dashed');
    st = (_obj(s, id) as core.ShapeObject).stroke!;
    expect(st.pattern, core.StrokePattern.dash);

    await _pickPopup(t, const Key('style_border_pattern'), 'Dotted');
    st = (_obj(s, id) as core.ShapeObject).stroke!;
    expect(st.pattern, core.StrokePattern.dot);
  });

  testWidgets('None border writes Stroke.empty', (t) async {
    final s = _sessionWith([
      core.ShapeObject(
        geometry: _geo(),
        path: core.ShapePath('rectangle', const {}),
        stroke: core.Stroke(color: core.Color(0, 0, 0, 1), width: 3),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpStyle(t, s);

    await _pickPopup(t, const Key('style_border_type'), 'None');
    expect((_obj(s, id) as core.ShapeObject).stroke, core.Stroke.empty());
  });

  testWidgets('shadow off writes Shadow.none; on restores previous values', (
    t,
  ) async {
    final initial = core.Shadow(
      offset: 8,
      blur: 14,
      opacity: 0.4,
      angle: 270,
      color: core.Color(0, 0, 0, 1),
    );
    final s = _sessionWith([
      core.ShapeObject(
        geometry: _geo(),
        path: core.ShapePath('rectangle', const {}),
        shadow: initial,
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpStyle(t, s);

    await t.tap(find.byKey(const Key('style_shadow_toggle')));
    await t.pump();
    expect((_obj(s, id) as core.ShapeObject).shadow, core.Shadow.none());

    await t.tap(find.byKey(const Key('style_shadow_toggle')));
    await t.pump();
    final restored = (_obj(s, id) as core.ShapeObject).shadow!;
    expect(restored.isNone, isFalse);
    expect(restored.offset, closeTo(8, 1e-6));
    expect(restored.blur, closeTo(14, 1e-6));
    expect(restored.opacity, closeTo(0.4, 1e-6));
    expect(restored.angle, closeTo(270, 1e-6));
  });

  testWidgets('opacity slider and field stay in sync and clamp to 0..1', (
    t,
  ) async {
    final s = _sessionWith([
      core.ShapeObject(
        geometry: _geo(),
        path: core.ShapePath('rectangle', const {}),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpStyle(t, s);

    expect(_textOf(t, const Key('style_opacity_field')), '100');

    await _enter(t, const Key('style_opacity_field'), '50');
    expect(_obj(s, id).opacity, closeTo(0.5, 1e-6));
    final slider = t.widget<MacosSlider>(
      find.byKey(const Key('style_opacity_slider')),
    );
    expect(slider.value, closeTo(50, 1e-6));

    // Clamps above 100 and below 0.
    await _enter(t, const Key('style_opacity_field'), '150');
    expect(_obj(s, id).opacity, closeTo(1.0, 1e-6));
    await _enter(t, const Key('style_opacity_field'), '-20');
    expect(_obj(s, id).opacity, closeTo(0.0, 1e-6));

    // Driving the slider (a click on its track) updates model and field.
    final r = t.getRect(find.byKey(const Key('style_opacity_slider')));
    await t.tapAt(Offset(r.left + r.width * 0.25, r.center.dy));
    await t.pump();
    expect(_obj(s, id).opacity, closeTo(0.25, 0.05));
    expect(
      _textOf(t, const Key('style_opacity_field')),
      '${(_obj(s, id).opacity * 100).round()}',
    );
  });

  testWidgets('an opacity slider gesture is exactly one undo step', (t) async {
    final s = _sessionWith([
      core.ShapeObject(
        geometry: _geo(),
        path: core.ShapePath('rectangle', const {}),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpStyle(t, s);
    final slider = find.byKey(const Key('style_opacity_slider'));
    final r = t.getRect(slider);

    // A drag of many ticks.
    var rev = s.revision;
    final g = await t.startGesture(Offset(r.left + r.width * 0.8, r.center.dy));
    await t.pump();
    for (var i = 1; i <= 10; i++) {
      await g.moveBy(Offset(-r.width * 0.05, 0));
      await t.pump();
    }
    expect(s.revision, rev, reason: 'no edits during the drag');
    // The slider previews the value being dragged.
    expect(t.widget<MacosSlider>(slider).value, lessThan(60));
    await g.up();
    await t.pump();
    expect(s.revision, rev + 1);
    expect(s.undo.undoLabel, 'Change Opacity');
    expect(_obj(s, id).opacity, lessThan(0.6));
    s.undoLast();
    expect(_obj(s, id).opacity, 1.0);
    await t.pump();

    // A single click on the track.
    rev = s.revision;
    await t.tapAt(Offset(r.left + r.width * 0.5, r.center.dy));
    await t.pump();
    expect(s.revision, rev + 1);
    expect(_obj(s, id).opacity, closeTo(0.5, 0.05));

    // A cancelled drag still commits once.
    rev = s.revision;
    final c = await t.startGesture(Offset(r.left + r.width * 0.5, r.center.dy));
    for (var i = 1; i <= 5; i++) {
      await c.moveBy(Offset(r.width * 0.05, 0));
      await t.pump();
    }
    await c.cancel();
    await t.pump();
    expect(s.revision, rev + 1);

    // The field next to it commits one step.
    rev = s.revision;
    await _enter(t, const Key('style_opacity_field'), '30');
    expect(s.revision, rev + 1);
    expect(_obj(s, id).opacity, closeTo(0.3, 1e-6));
  });

  testWidgets(
    'mixed fills show mixed state and editing applies to all that support fill',
    (t) async {
      final s = _sessionWith([
        core.ShapeObject(
          geometry: _geo(0),
          path: core.ShapePath('rectangle', const {}),
          fill: core.ColorFill(core.Color(1, 0, 0, 1)),
        ),
        core.Textbox(
          geometry: _geo(150),
          text: core.Text.fromPlainText('Hi'),
          fill: core.ColorFill(core.Color(0, 0, 1, 1)),
        ),
        core.ImageObject(
          geometry: _geo(300),
          resource: core.Resource.indirect('a.png'),
        ),
      ]);
      final slide = s.presentation.slides.single;
      final shapeId = slide.contents[0].id;
      final textId = slide.contents[1].id;
      final imgId = slide.contents[2].id;
      s.select(ObjectSelection(slide.id, {shapeId, textId, imgId}));
      await _pumpStyle(t, s);

      // Both shape & textbox have ColorFill but different colours -> mixed swatch.
      expect(find.text('—'), findsWidgets);

      await _pickSwatch(t, const Key('style_fill_color'), '34C759');
      final sf = (_obj(s, shapeId) as core.ShapeObject).fill as core.ColorFill;
      final tf = (_obj(s, textId) as core.Textbox).fill as core.ColorFill;
      expect(sf.color.green, closeTo(0xC7 / 255, 1e-3));
      expect(tf.color.green, closeTo(0xC7 / 255, 1e-3));
      // Image untouched (no fill property).
      expect(_obj(s, imgId), isA<core.ImageObject>());
    },
  );

  testWidgets('unknown object is never written', (t) async {
    final s = _sessionWith([
      core.ShapeObject(
        geometry: _geo(0),
        path: core.ShapePath('rectangle', const {}),
      ),
      core.UnknownObject(variant: 'table', raw: {'rows': 2}),
    ]);
    final slide = s.presentation.slides.single;
    final shapeId = slide.contents[0].id;
    final unkId = slide.contents[1].id;
    s.select(ObjectSelection(slide.id, {shapeId, unkId}));
    await _pumpStyle(t, s);

    await _enter(t, const Key('style_opacity_field'), '40');
    expect(_obj(s, shapeId).opacity, closeTo(0.4, 1e-6));
    expect(
      _obj(s, unkId),
      core.UnknownObject(variant: 'table', raw: {'rows': 2}),
    );
  });

  testWidgets('unknown keys of the fill survive an edit', (t) async {
    final s = _sessionWith([
      core.ShapeObject(
        geometry: _geo(),
        path: core.ShapePath('rectangle', const {}),
        fill: core.GradientFill(
          [
            core.GradientStop(
              0,
              core.Color(1, 0, 0, 1),
              unknown: {'easing': 'ease_in'},
            ),
            core.GradientStop(1, core.Color(0, 0, 1, 1)),
          ],
          90,
          unknown: {'kind': 'linear_v2'},
        ),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpStyle(t, s);

    await _enter(t, const Key('style_gradient_angle'), '45');
    final g = (_obj(s, id) as core.ShapeObject).fill as core.GradientFill;
    expect(g.angle, closeTo(45, 1e-6));
    expect(g.unknown, {'kind': 'linear_v2'});
    expect(g.stops[0].unknown, {'easing': 'ease_in'});
  });
}
