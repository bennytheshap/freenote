import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/app/theme.dart';
import 'package:freenote/canvas/text_edit/text_edit_session.dart';
import 'package:freenote/commands/commands.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/shell/canvas/canvas_viewport.dart';
import 'package:freenote/shell/inspector/inspector.dart';
import 'package:freenote/shell/inspector/text_panel.dart';
import 'package:freenote_core/freenote_core.dart' as core;
import 'package:macos_ui/macos_ui.dart';

core.Geometry _geo([double x = 100]) =>
    core.Geometry(position: (x: x, y: 100), size: (width: 400, height: 120));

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

Future<(AppState, DocumentSession)> _pumpText(
  WidgetTester t,
  DocumentSession session, {
  bool withCanvas = false,
}) async {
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
            if (withCanvas) const Expanded(child: CanvasViewport()),
            if (!withCanvas) const Spacer(),
            const SizedBox(width: 260, child: Inspector()),
          ],
        ),
      ),
    ),
  );
  await t.pump();
  await t.tap(find.text('Text'));
  await t.pump();
  return (app, session);
}

core.Textbox _tb(DocumentSession s, core.ObjectId id) =>
    core.locateObject(s.presentation, id)!.object.object as core.Textbox;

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

void main() {
  testWidgets('with an editor open, Bold applies to the selection only', (
    t,
  ) async {
    final s = _sessionWith([
      core.Textbox(geometry: _geo(), text: core.Text.fromPlainText('Hello')),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    final (app, _) = await _pumpText(t, s);

    final edit = TextEditSession(session: s, object: id, slide: slide.id);
    addTearDown(edit.dispose);
    edit.controller.selection = const TextSelection(
      baseOffset: 0,
      extentOffset: 2,
    );
    app.textEdit = edit;
    await t.pump();

    await t.tap(find.byKey(const Key('text_bold')));
    await t.pump();

    final runs = edit.controller.toText().paragraphs.single.runs;
    expect(runs.length, 2);
    expect(runs[0].text, 'He');
    expect(runs[0].properties.bold, isTrue);
    expect(runs[1].text, 'llo');
    expect(runs[1].properties.bold, isNot(isTrue));
  });

  testWidgets(
    'without an editor, size applies to all runs of the selected objects in one step',
    (t) async {
      final s = _sessionWith([
        core.Textbox(
          geometry: _geo(0),
          text: core.Text([
            core.Paragraph(core.ParagraphProperties(), [
              core.TextRun('A', core.CharacterProperties(fontSize: 24)),
              core.TextRun('B', core.CharacterProperties(fontSize: 36)),
            ]),
          ]),
        ),
        core.ShapeObject(
          geometry: _geo(200),
          path: core.ShapePath('rectangle', const {}),
          text: core.Text.fromPlainText('C'),
        ),
      ]);
      final slide = s.presentation.slides.single;
      final a = slide.contents[0].id;
      final b = slide.contents[1].id;
      // Select textbox alone first to check Text tab, then test multi via
      // direct TextPanel with both selected.
      s.select(ObjectSelection(slide.id, {a}));
      final (app, _) = await _pumpText(t, s);

      // Select both and mount TextPanel directly (multiple context hides Text
      // tab in Keynote, so verify whole-object multi-selection support too).
      s.select(ObjectSelection(slide.id, {a, b}));
      await t.pumpWidget(
        MacosApp(
          theme: FreenoteTheme.light(),
          home: FreenoteScope(
            state: app,
            child: SizedBox(
              width: 260,
              child: TextPanel(session: s, app: app),
            ),
          ),
        ),
      );
      await t.pump();

      await _enter(t, const Key('text_size'), '48');
      expect(s.undo.undoLabel, 'Font Size');
      final t1 = _tb(s, a).text;
      final t2 =
          (core.locateObject(s.presentation, b)!.object.object
                  as core.ShapeObject)
              .text!;
      for (final r in t1.paragraphs.single.runs) {
        expect(r.properties.fontSize, 48);
      }
      expect(t2.paragraphs.single.runs.single.properties.fontSize, 48);

      s.undoLast();
      await t.pump();
      expect(
        _tb(s, a).text.paragraphs.single.runs.first.properties.fontSize,
        24,
      );
    },
  );

  testWidgets(
    'alignment, list style, indent and line spacing write paragraph properties',
    (t) async {
      final s = _sessionWith([
        core.Textbox(geometry: _geo(), text: core.Text.fromPlainText('Item')),
      ]);
      final slide = s.presentation.slides.single;
      final id = slide.contents.single.id;
      s.select(ObjectSelection(slide.id, {id}));
      await _pumpText(t, s);

      await t.tap(find.byKey(const Key('text_align_center')));
      await t.pump();
      expect(
        _tb(s, id).text.paragraphs.single.properties.alignment,
        core.ParagraphAlignment.center,
      );

      await _pickPopup(t, const Key('text_list_style'), 'Bullet');
      expect(
        _tb(s, id).text.paragraphs.single.properties.listStyle,
        core.ListStyle.bullet,
      );

      await t.tap(find.byKey(const Key('text_indent_inc')));
      await t.pump();
      expect(_tb(s, id).text.paragraphs.single.properties.listLevel, 1);

      await _enter(t, const Key('text_line_spacing'), '1.5');
      expect(
        _tb(s, id).text.paragraphs.single.properties.lineSpacing,
        closeTo(1.5, 1e-6),
      );
    },
  );

  testWidgets('mixed bold shows mixed state', (t) async {
    final s = _sessionWith([
      core.Textbox(
        geometry: _geo(),
        text: core.Text([
          core.Paragraph(core.ParagraphProperties(), [
            core.TextRun('Bold', core.CharacterProperties(bold: true)),
            core.TextRun('Plain', core.CharacterProperties(bold: false)),
          ]),
        ]),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpText(t, s);

    final boldBtn = find.byKey(const Key('text_bold'));
    expect(boldBtn, findsOneWidget);
    // Mixed state indicated semantically/visually via ValueKey('text_bold_mixed').
    expect(find.byKey(const Key('text_bold_mixed')), findsOneWidget);
  });

  testWidgets('indent is clamped to 0..8', (t) async {
    final s = _sessionWith([
      core.Textbox(
        geometry: _geo(),
        text: core.Text([
          core.Paragraph(
            core.ParagraphProperties(listStyle: core.ListStyle.bullet),
            [core.TextRun('Item', core.CharacterProperties())],
          ),
        ]),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpText(t, s);

    // Decreasing from 0 stays at 0.
    await t.tap(find.byKey(const Key('text_indent_dec')));
    await t.pump();
    expect(_tb(s, id).text.paragraphs.single.properties.listLevel, 0);

    // Increasing 10 times clamps at 8.
    for (var i = 0; i < 10; i++) {
      await t.tap(find.byKey(const Key('text_indent_inc')));
      await t.pump();
    }
    expect(_tb(s, id).text.paragraphs.single.properties.listLevel, 8);
  });

  testWidgets('non-bundled font in the selection is preserved and labelled', (
    t,
  ) async {
    final s = _sessionWith([
      core.Textbox(
        geometry: _geo(),
        text: core.Text([
          core.Paragraph(core.ParagraphProperties(), [
            core.TextRun(
              'Custom',
              core.CharacterProperties(fontName: 'Helvetica Neue'),
            ),
          ]),
        ]),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpText(t, s);

    expect(find.text('Helvetica Neue (not bundled)'), findsOneWidget);
    expect(
      _tb(s, id).text.paragraphs.single.runs.single.properties.fontName,
      'Helvetica Neue',
    );
  });

  testWidgets('auto-grow toggle writes auto_grow only for textboxes', (
    t,
  ) async {
    final s = _sessionWith([
      core.Textbox(geometry: _geo(0), text: core.Text.fromPlainText('Hi')),
      core.ShapeObject(
        geometry: _geo(200),
        path: core.ShapePath('rectangle', const {}),
        text: core.Text.fromPlainText('Shape'),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final tbId = slide.contents[0].id;
    final shId = slide.contents[1].id;

    // On shape: auto-grow checkbox is not shown.
    s.select(ObjectSelection(slide.id, {shId}));
    await _pumpText(t, s);
    expect(find.byKey(const Key('text_auto_grow')), findsNothing);

    // On textbox: auto-grow checkbox toggles autoGrow false -> true.
    s.select(ObjectSelection(slide.id, {tbId}));
    await t.pump();
    expect(find.byKey(const Key('text_auto_grow')), findsOneWidget);
    expect(_tb(s, tbId).autoGrow, isTrue);

    await t.tap(find.byKey(const Key('text_auto_grow')));
    await t.pump();
    expect(_tb(s, tbId).autoGrow, isFalse);

    await t.tap(find.byKey(const Key('text_auto_grow')));
    await t.pump();
    expect(_tb(s, tbId).autoGrow, isTrue);
  });

  testWidgets('garbled size reverts', (t) async {
    final s = _sessionWith([
      core.Textbox(
        geometry: _geo(),
        text: core.Text([
          core.Paragraph(core.ParagraphProperties(), [
            core.TextRun('Hi', core.CharacterProperties(fontSize: 28)),
          ]),
        ]),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    await _pumpText(t, s);

    final rev = s.revision;
    await _enter(t, const Key('text_size'), 'not-a-number');
    expect(s.revision, rev);
    expect(_textOf(t, const Key('text_size')), '28');
  });

  testWidgets('Cmd+B toggles bold through the command table in both modes', (
    t,
  ) async {
    final s = _sessionWith([
      core.Textbox(geometry: _geo(), text: core.Text.fromPlainText('Hello')),
    ]);
    final slide = s.presentation.slides.single;
    final id = slide.contents.single.id;
    s.select(ObjectSelection(slide.id, {id}));
    final app = AppState.forTest(s);
    final cmds = FreenoteCommands(app);

    // Whole-object mode.
    cmds.run(CommandId.bold);
    expect(_tb(s, id).text.paragraphs.single.runs.single.properties.bold, true);
    cmds.run(CommandId.bold);
    expect(
      _tb(s, id).text.paragraphs.single.runs.single.properties.bold,
      false,
    );

    // Editor-open mode: applies to selection only.
    final edit = TextEditSession(session: s, object: id, slide: slide.id);
    addTearDown(edit.dispose);
    edit.controller.selection = const TextSelection(
      baseOffset: 0,
      extentOffset: 2,
    );
    app.textEdit = edit;
    cmds.run(CommandId.bold);
    expect(edit.controller.toText().paragraphs.single.runs.first.text, 'He');
    expect(
      edit.controller.toText().paragraphs.single.runs.first.properties.bold,
      true,
    );
    expect(
      edit.controller.toText().paragraphs.single.runs.last.properties.bold,
      false,
    );
  });

  test('Cmd+B ignores locked objects when deciding on/off (T9 carry-over)', () {
    final s = _sessionWith([
      core.Textbox(
        geometry: _geo(0),
        locked: true,
        text: core.Text([
          core.Paragraph(core.ParagraphProperties(), [
            core.TextRun('Locked', core.CharacterProperties(bold: false)),
          ]),
        ]),
      ),
      core.Textbox(
        geometry: _geo(200),
        text: core.Text([
          core.Paragraph(core.ParagraphProperties(), [
            core.TextRun('Bold', core.CharacterProperties(bold: true)),
          ]),
        ]),
      ),
    ]);
    final slide = s.presentation.slides.single;
    final lockedId = slide.contents[0].id;
    final unlockedId = slide.contents[1].id;
    s.select(ObjectSelection(slide.id, {lockedId, unlockedId}));

    final app = AppState.forTest(s);
    FreenoteCommands(app).run(CommandId.bold);
    // Unlocked bold box must un-bold (locked un-bold box must not block it).
    expect(
      _tb(s, unlockedId).text.paragraphs.single.runs.single.properties.bold,
      false,
    );
    // Locked box unchanged.
    expect(
      _tb(s, lockedId).text.paragraphs.single.runs.single.properties.bold,
      false,
    );
  });
}
