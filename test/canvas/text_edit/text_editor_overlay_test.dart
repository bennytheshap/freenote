import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/canvas/geometry_math.dart';
import 'package:freenote/canvas/interaction/canvas_interaction.dart';
import 'package:freenote/canvas/text_edit/text_edit_session.dart';
import 'package:freenote/canvas/text_style.dart';
import 'package:freenote/commands/commands.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/object_commands.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/document/slide_commands.dart';
import 'package:freenote/shell/alerts.dart';
import 'package:freenote/shell/canvas/slide_view.dart';
import 'package:freenote/shell/editor_window.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../support/fakes.dart';
import '../../support/presentations.dart';
import '../interaction/canvas_interaction_test.dart' show pumpCanvas, press;

core.SlideObject textbox(
  String id,
  core.Geometry g,
  core.Text text, {
  bool locked = false,
  bool autoGrow = true,
}) => slideObject(
  id,
  core.Textbox(geometry: g, text: text, locked: locked, autoGrow: autoGrow),
);

core.Text boldHello() => core.Text([
  core.Paragraph(core.ParagraphProperties(), [
    core.TextRun('Hel', core.CharacterProperties()),
    core.TextRun('lo', core.CharacterProperties(bold: true)),
  ]),
]);

/// `tb` (textbox at 200,200 600x100, 'Hello'), shape `sh` (1000,200
/// 300x300, no text), locked textbox `lk`, unknown `uk`, fixed-size `fx`.
/// The height of `tb`: what auto-grow makes of its text.
final double tbHeight = measureTextHeight(boldHello(), 600);

DocumentSession fixture({double rotation = 0}) => sessionWith(
  oneSlide([
    textbox(
      'tb',
      geo(x: 200, y: 200, w: 600, h: tbHeight, rotation: rotation),
      boldHello(),
    ),
    rect('sh', geo(x: 1000, y: 200, w: 300, h: 300)),
    textbox(
      'lk',
      geo(x: 200, y: 600, w: 300, h: 80),
      plainText('Locked'),
      locked: true,
    ),
    unknownObject('uk', geo(x: 1400, y: 600, w: 200, h: 200)),
    textbox(
      'fx',
      geo(x: 600, y: 700, w: 300, h: 200),
      plainText('Fixed'),
      autoGrow: false,
    ),
  ]),
);

core.CanvasObject objectOf(DocumentSession s, String id) =>
    core.locateObject(s.presentation, id)!.object.object;

core.Text textOf(DocumentSession s, String id) => switch (objectOf(s, id)) {
  core.Textbox(:final text) => text,
  core.ShapeObject(:final text) => text ?? core.Text(const []),
  _ => throw StateError('no text'),
};

Finder get editor => find.descendant(
  of: find.byType(CanvasInteraction),
  matching: find.byType(EditableText),
);

/// The global screen point of slide point [p] on the canvas (not a
/// thumbnail).
Offset screenOf(WidgetTester t, Offset p) {
  final f = find.descendant(
    of: find.byType(CanvasInteraction),
    matching: find.byType(SlideView),
  );
  return t.getTopLeft(f) + p * t.widget<SlideView>(f).scale;
}

EditableTextState editorState(WidgetTester t) =>
    t.state<EditableTextState>(editor);

Future<void> click(WidgetTester t, Offset slidePoint) async {
  final g = await press(t, screenOf(t, slidePoint));
  await g.up();
  await t.pump();
}

Future<void> doubleClick(WidgetTester t, Offset slidePoint) async {
  await click(t, slidePoint);
  await t.pump(const Duration(milliseconds: 50));
  await click(t, slidePoint);
  await t.pump();
}

/// Waits out the double-click window so the next press is a single click.
Future<void> settleClicks(WidgetTester t) =>
    t.pump(const Duration(milliseconds: 600));

/// Sets the editor's whole value as the platform would.
Future<void> setValue(WidgetTester t, String text, [int? caret]) async {
  t.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
    ),
  );
  await t.pump();
}

/// Opens the editor on `tb` by double-clicking it.
Future<AppState> openTb(WidgetTester t, DocumentSession s) async {
  final app = await pumpCanvas(t, s);
  await doubleClick(t, const Offset(500, 250));
  expect(editor, findsOneWidget);
  return app;
}

/// The global top-left and top-right corners of each text box.
List<(Offset, Offset)> globalTops(RenderBox box, List<TextBox> boxes) => [
  for (final b in boxes)
    (
      box.localToGlobal(Offset(b.left, b.top)),
      box.localToGlobal(Offset(b.right, b.top)),
    ),
];

/// The real app on Linux (Ctrl shortcuts) showing [s].
Future<AppState> pumpApp(
  WidgetTester t,
  DocumentSession s, {
  AppServices? services,
}) async {
  t.view.physicalSize = const Size(1400, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  final app = AppState.forTest(s, services: services);
  await t.pumpWidget(FreenoteApp(state: app, home: const EditorWindow()));
  await t.pumpAndSettle();
  await t.pump(const Duration(milliseconds: 1));
  return app;
}

Future<void> ctrl(
  WidgetTester t,
  LogicalKeyboardKey key, {
  bool shift = false,
  bool alt = false,
}) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.control);
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shift);
  if (alt) await t.sendKeyDownEvent(LogicalKeyboardKey.alt);
  await t.sendKeyEvent(key);
  if (alt) await t.sendKeyUpEvent(LogicalKeyboardKey.alt);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shift);
  await t.sendKeyUpEvent(LogicalKeyboardKey.control);
  await t.pump();
}

void main() {
  for (final rotation in [0.0, 30.0]) {
    testWidgets(
      'double-click a textbox opens the editor over it and hides the painted '
      'text (rotation $rotation)',
      (t) async {
        final s = fixture(rotation: rotation);
        final app = await pumpCanvas(t, s);
        // Where the painted glyphs are.
        final painted = t.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byKey(const ValueKey('text_block_tb')),
            matching: find.byType(RichText),
          ),
        );
        final sel = const TextSelection(baseOffset: 0, extentOffset: 5);
        final before = globalTops(painted, painted.getBoxesForSelection(sel));

        await doubleClick(t, const Offset(500, 250));
        expect(editor, findsOneWidget);
        expect(app.textEdit, isNotNull);
        expect(
          t
              .widget<SlideView>(
                find.descendant(
                  of: find.byType(CanvasInteraction),
                  matching: find.byType(SlideView),
                ),
              )
              .hiddenText,
          'tb',
        );
        expect(find.byKey(const ValueKey('text_block_tb')), findsNothing);
        expect(editorState(t).widget.focusNode.hasFocus, isTrue);

        final r = editorState(t).renderEditable;
        final after = globalTops(r, r.getBoxesForSelection(sel));
        expect(after, hasLength(before.length));
        // Glyph tops match (bottoms differ by design: the editor's
        // selection boxes span the full line height).
        for (var i = 0; i < after.length; i++) {
          for (final (a, b) in [
            (after[i].$1, before[i].$1),
            (after[i].$2, before[i].$2),
          ]) {
            expect((a - b).distance, lessThan(0.01), reason: '$a vs $b');
          }
        }
        // The editor wraps at the painted width: same box width.
        expect(r.size.width - 3, moreOrLessEquals(600 - 2 * kTextInset));
      },
    );
  }

  testWidgets('a double click on a word selects it', (t) async {
    final s = fixture();
    await pumpCanvas(t, s);
    await doubleClick(t, const Offset(260, 225)); // on 'Hello'
    expect(
      editorState(t).widget.controller.selection,
      const TextSelection(baseOffset: 0, extentOffset: 5),
    );
  });

  testWidgets('typing then Esc commits one undo step Edit Text', (t) async {
    final s = fixture();
    final app = await openTb(t, s);
    final depthLabel = s.undo.undoLabel;
    await setValue(t, 'Hello world');
    expect(textOf(s, 'tb').plainText, 'Hello', reason: 'not yet written');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(editor, findsNothing);
    expect(app.textEdit, isNull);
    expect(app.editors.isRegistered(kCanvasTextEditorKey), isFalse);
    expect(textOf(s, 'tb').plainText, 'Hello world');
    // Run styles survive: ' world' continues the bold run.
    expect(textOf(s, 'tb').paragraphs.single.runs.last.properties.bold, true);
    expect(s.selection, ObjectSelection('s1', {'tb'}));
    expect(s.undo.undoLabel, kEditTextLabel);
    s.undoLast();
    expect(textOf(s, 'tb'), boldHello());
    expect(s.undo.undoLabel, depthLabel);
    await t.pump();
  });

  testWidgets('blur commits once', (t) async {
    final s = fixture();
    await openTb(t, s);
    final focus = editorState(t).widget.focusNode;
    await setValue(t, 'Hi');
    // Focus leaves (to an inspector field, another app): commits, the
    // editor stays.
    focus.unfocus();
    await t.pump();
    expect(focus.hasFocus, isFalse);
    expect(textOf(s, 'tb').plainText, 'Hi');
    expect(editor, findsOneWidget);
    final revision = s.revision;
    focus.requestFocus();
    await t.pump();
    focus.unfocus();
    await t.pump();
    expect(s.revision, revision, reason: 'second blur writes nothing');
    s.undoLast();
    await t.pump();
    expect(textOf(s, 'tb'), boldHello(), reason: 'exactly one step');
  });

  testWidgets('click outside commits and selects the clicked object', (
    t,
  ) async {
    final s = fixture();
    await openTb(t, s);
    await setValue(t, 'Bye');
    await settleClicks(t);
    await click(t, const Offset(1100, 300));
    expect(editor, findsNothing);
    expect(textOf(s, 'tb').plainText, 'Bye');
    expect(s.selection, ObjectSelection('s1', {'sh'}));
    expect(s.undo.undoLabel, kEditTextLabel);
  });

  testWidgets('a click inside the editor does not end editing', (t) async {
    final s = fixture();
    await openTb(t, s);
    await settleClicks(t);
    await click(t, const Offset(260, 230));
    expect(editor, findsOneWidget);
    expect(s.selection, ObjectSelection('s1', {'tb'}));
    await settleClicks(t);
  });

  testWidgets('quit flushes open editor', (t) async {
    final s = fixture();
    final alerts = RecordingAlerts()..keepAnswers.add(KeepChoice.cancel);
    final app = await pumpCanvas(t, s, services: AppServices(alerts: alerts));
    await doubleClick(t, const Offset(500, 250));
    await setValue(t, 'Typed before quit');
    final ok = await app.prepareToQuit();
    expect(ok, isFalse, reason: 'the keep sheet was cancelled');
    expect(textOf(s, 'tb').plainText, 'Typed before quit');
    expect(s.undo.undoLabel, kEditTextLabel);
    await t.pump();
  });

  testWidgets('empty new textbox is removed', (t) async {
    final s = fixture();
    final app = await pumpCanvas(t, s);
    final count = s.presentation.slides.single.contents.length;
    FreenoteCommands(app).run(CommandId.insertText);
    await t.pump();
    await t.pump();
    expect(editor, findsOneWidget);
    expect(s.presentation.slides.single.contents.length, count + 1);
    // All text selected: typing would replace the placeholder.
    final c = editorState(t).widget.controller;
    expect(c.selection, const TextSelection(baseOffset: 0, extentOffset: 4));
    expect(editorState(t).widget.focusNode.hasFocus, isTrue);
    final id = (s.selection as ObjectSelection).objects.single;
    // Delete the selected placeholder, then Esc: the box goes, in the
    // same 'Edit Text' edit.
    await setValue(t, '');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(editor, findsNothing);
    expect(s.presentation.slides.single.contents.length, count);
    expect(s.undo.undoLabel, kEditTextLabel);
    // Undo Edit Text brings the box back with its old text; undo Insert
    // Text removes it: nothing else.
    s.undoLast();
    expect(s.presentation.slides.single.contents.length, count + 1);
    expect(textOf(s, id).plainText, 'Text');
    expect(s.undo.undoLabel, 'Insert Text');
    s.undoLast();
    expect(s.presentation.slides.single.contents.length, count);
    await t.pump();

    // An existing box emptied by Backspace goes too.
    await settleClicks(t);
    await doubleClick(t, const Offset(500, 250));
    await setValue(t, '');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(core.locateObject(s.presentation, 'tb'), isNull);
    s.undoLast();
    expect(textOf(s, 'tb'), boldHello());
    await t.pump();
  });

  testWidgets('a new placeholder box is never deleted on its own', (t) async {
    final s = fixture();
    final app = await pumpCanvas(t, s);
    final count = s.presentation.slides.single.contents.length;
    FreenoteCommands(app).run(CommandId.insertText);
    await t.pump();
    await t.pump();
    final id = (s.selection as ObjectSelection).objects.single;
    // Esc without typing keeps the 'Text' box: one 'Insert Text' step.
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(s.presentation.slides.single.contents.length, count + 1);
    expect(textOf(s, id).plainText, 'Text');
    expect(s.undo.undoLabel, 'Insert Text');

    // A formatted placeholder survives Esc with its formatting.
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(editor, findsOneWidget);
    final c = editorState(t).widget.controller;
    c.selection = const TextSelection(baseOffset: 0, extentOffset: 4);
    await t.pump();
    FreenoteCommands(app).run(CommandId.bold);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(core.locateObject(s.presentation, id), isNotNull);
    final run = textOf(s, id).paragraphs.single.runs.single;
    expect((run.text, run.properties.bold), ('Text', true));
    expect(s.undo.undoLabel, kEditTextLabel);
  });

  testWidgets('unnormalised stored text opened and left writes nothing', (
    t,
  ) async {
    final split = core.Text([
      core.Paragraph(core.ParagraphProperties(), [
        core.TextRun('He', core.CharacterProperties()),
        core.TextRun('', core.CharacterProperties(bold: true)),
        core.TextRun('llo', core.CharacterProperties()),
      ]),
    ]);
    final s = sessionWith(
      oneSlide([
        textbox('tb', geo(x: 200, y: 200, w: 600, h: tbHeight), split),
      ]),
    );
    await pumpCanvas(t, s);
    await doubleClick(t, const Offset(500, 220));
    expect(editor, findsOneWidget);
    final rev = s.revision;
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(s.revision, rev);
    expect(textOf(s, 'tb'), split);
    // A remote change still reaches the untouched editor.
    await settleClicks(t);
    await doubleClick(t, const Offset(500, 220));
    s.setProps('Remote', {
      'tb',
    }, (_) => {core.Prop.text: plainText('Theirs').toJson()});
    await t.pump();
    expect(editorState(t).widget.controller.text, 'Theirs');
  });

  for (final nested in [false, true]) {
    testWidgets('autoGrow inside a ${nested ? 'nested ' : ''}group refits '
        'the groups in one step', (t) async {
      final child = textbox(
        'tb',
        geo(x: 200, y: 200, w: 600, h: tbHeight),
        boldHello(),
      );
      final other = rect('r', geo(x: 900, y: 200, w: 100, h: 100));
      final inner = groupOf('gi', [child, other]);
      final outer = nested
          ? groupOf('go', [inner, rect('r2', geo(x: 100, y: 150))])
          : inner;
      final s = sessionWith(oneSlide([outer]));
      final before = s.presentation;
      await pumpCanvas(t, s);
      s.select(ObjectSelection('s1', {'tb'}));
      await t.pump();
      await click(t, const Offset(1800, 1000));
      s.select(ObjectSelection('s1', {'tb'}));
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(editor, findsOneWidget);
      await setValue(t, 'one\ntwo\nthree\nfour');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(s.undo.undoLabel, kEditTextLabel);
      final tbH = objectOf(s, 'tb').geometry.size.height;
      expect(tbH, greaterThan(tbHeight));
      for (final g in ['gi', if (nested) 'go']) {
        final group = core.locateObject(s.presentation, g)!.object;
        final kids = (group.object as core.Group).children;
        final box = boundingGeometry([for (final k in kids) k.object.geometry]);
        expect(group.object.geometry.position, box.position, reason: g);
        expect(group.object.geometry.size, box.size, reason: g);
      }
      s.undoLast();
      expect(
        s.presentation.slides.single.contents,
        before.slides.single.contents,
      );
      await t.pump();
    });
  }

  testWidgets('Backspace does nothing while the open editor is blurred', (
    t,
  ) async {
    final s = fixture();
    final app = await pumpApp(t, s);
    await doubleClick(t, const Offset(500, 250));
    expect(editor, findsOneWidget);
    editorState(t).widget.focusNode.unfocus();
    await t.pump();
    expect(app.textEdit, isNotNull);
    expect(FreenoteCommands(app).isEnabled(CommandId.delete), isFalse);
    expect(FreenoteCommands(app).isEnabled(CommandId.cut), isFalse);
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.pump();
    expect(core.locateObject(s.presentation, 'tb'), isNotNull);
    expect(s.presentation.slides, hasLength(1));
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('insertTextbox enters edit mode and typing replaces the '
      'placeholder', (t) async {
    final s = fixture();
    final app = await pumpCanvas(t, s);
    FreenoteCommands(app).run(CommandId.insertText);
    await t.pump();
    await t.pump();
    await setValue(t, 'Title');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    final sel = s.selection as ObjectSelection;
    expect(textOf(s, sel.objects.single).plainText, 'Title');
  });

  testWidgets('autoGrow height follows content while typing and is '
      'committed', (t) async {
    final s = fixture();
    await openTb(t, s);
    const lines = 'one\ntwo\nthree';
    await setValue(t, lines);
    final expected = measureTextHeight(core.Text.fromPlainText(lines), 600);
    final box = t.getSize(find.byKey(const ValueKey('text_editor_box')));
    expect(box.height, moreOrLessEquals(expected));
    // The painted box follows it too (override).
    expect(
      t
          .widget<SlideView>(
            find.descendant(
              of: find.byType(CanvasInteraction),
              matching: find.byType(SlideView),
            ),
          )
          .overrides['tb']!
          .size
          .height,
      moreOrLessEquals(expected),
    );
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    final g = objectOf(s, 'tb').geometry;
    expect(g.size.height, moreOrLessEquals(expected));
    expect(g.size.width, 600);
    expect(g.position, (x: 200.0, y: 200.0), reason: 'top edge fixed');
    s.undoLast();
    expect(objectOf(s, 'tb').geometry.size.height, tbHeight);
    await t.pump();
  });

  testWidgets('a fixed-size box keeps its size', (t) async {
    final s = fixture();
    await pumpCanvas(t, s);
    await doubleClick(t, const Offset(750, 800));
    expect(editor, findsOneWidget);
    await setValue(t, 'a\nb\nc\nd\ne');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(textOf(s, 'fx').plainText, 'a\nb\nc\nd\ne');
    expect(objectOf(s, 'fx').geometry.size, (width: 300.0, height: 200.0));
  });

  testWidgets('unicode, emoji, RTL and CJK round-trip through the editor', (
    t,
  ) async {
    final s = fixture();
    await openTb(t, s);
    const typed = '👋 مرحبا 你好';
    await setValue(t, typed);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(textOf(s, 'tb').plainText, typed);
    await settleClicks(t);
    await doubleClick(t, const Offset(500, 250));
    expect(editorState(t).widget.controller.text, typed);
  });

  testWidgets('shape text is centred and commits to Prop.text', (t) async {
    final s = fixture();
    await pumpCanvas(t, s);
    await doubleClick(t, const Offset(1150, 350));
    expect(editor, findsOneWidget);
    expect(editorState(t).widget.textAlign, TextAlign.center);
    // Vertically centred in the shape.
    final top = t.getTopLeft(editor);
    final bottom = t.getBottomLeft(editor);
    final mid = screenOf(t, const Offset(1150, 350));
    expect(((top.dy + bottom.dy) / 2 - mid.dy).abs(), lessThan(0.5));
    await setValue(t, 'Label');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    final text = textOf(s, 'sh');
    expect(text.plainText, 'Label');
    expect(
      text.paragraphs.single.properties.alignment,
      core.ParagraphAlignment.center,
    );
    expect(s.undo.undoLabel, kEditTextLabel);
    // A shape opened and left without typing writes nothing.
    await settleClicks(t);
    final rev = s.revision;
    s.setProps('Clear', {'sh'}, (_) => {core.Prop.text: null});
    await t.pump();
    await doubleClick(t, const Offset(1150, 350));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(s.revision, rev + 1);
    expect((objectOf(s, 'sh') as core.ShapeObject).text, isNull);
  });

  testWidgets('typing while an undo arrives keeps the typed text', (t) async {
    final s = fixture();
    await openTb(t, s);
    await setValue(t, 'Mine');
    // A change to the same text arrives (remote op / undo of an earlier
    // edit) while the user has typed: the typed text wins.
    s.setProps('Remote', {
      'tb',
    }, (_) => {core.Prop.text: plainText('Theirs').toJson()});
    await t.pump();
    expect(editorState(t).widget.controller.text, 'Mine');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(textOf(s, 'tb').plainText, 'Mine');
  });

  testWidgets('with nothing typed the editor follows the store', (t) async {
    final s = fixture();
    await openTb(t, s);
    s.setProps('Remote', {
      'tb',
    }, (_) => {core.Prop.text: plainText('Theirs').toJson()});
    await t.pump();
    expect(editorState(t).widget.controller.text, 'Theirs');
  });

  testWidgets('editor closes without writing when the object vanishes', (
    t,
  ) async {
    final s = fixture();
    final app = await openTb(t, s);
    await setValue(t, 'lost');
    final rev = s.revision;
    s.edit('Remote delete', (tx) => tx.delete('tb'));
    await t.pump();
    expect(editor, findsNothing);
    expect(app.textEdit, isNull);
    expect(app.editors.isRegistered(kCanvasTextEditorKey), isFalse);
    expect(s.revision, rev + 1, reason: 'nothing but the delete');
    app.editors.flushAll();
    expect(s.revision, rev + 1);
  });

  testWidgets('a session swap closes the editor without writing to it', (
    t,
  ) async {
    final s = fixture();
    final alerts = RecordingAlerts()..keepAnswers.add(KeepChoice.delete);
    final app = await pumpCanvas(t, s, services: AppServices(alerts: alerts));
    await doubleClick(t, const Offset(500, 250));
    await setValue(t, 'flushed');
    final swap = app.newDocument();
    await t.pump();
    await swap;
    await t.pump();
    await t.pump();
    expect(app.session, isNot(same(s)));
    // The swap flow flushed the typing into the old session first.
    expect(textOf(s, 'tb').plainText, 'flushed');
    expect(editor, findsNothing);
    expect(app.textEdit, isNull);
    expect(app.editors.isRegistered(kCanvasTextEditorKey), isFalse);
  });

  testWidgets('Cmd+Z while editing commits the typing and undoes it', (
    t,
  ) async {
    final s = fixture();
    final app = await pumpApp(t, s);
    await doubleClick(t, const Offset(500, 250));
    expect(editor, findsOneWidget);
    await setValue(t, 'Undo me');
    await ctrl(t, LogicalKeyboardKey.keyZ);
    expect(textOf(s, 'tb'), boldHello());
    expect(editorState(t).widget.controller.text, 'Hello');
    expect(app.textEdit, isNotNull, reason: 'still editing');
    expect(s.undo.redoLabel, kEditTextLabel);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('Backspace and Cmd+A edit text and never delete objects or '
      'select all objects', (t) async {
    final s = fixture();
    final app = await pumpApp(t, s);
    await doubleClick(t, const Offset(500, 250));
    expect(editor, findsOneWidget);
    final c = editorState(t).widget.controller;
    c.selection = TextSelection.collapsed(offset: c.text.length);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.pump();
    expect(c.text, 'Hell');
    expect(core.locateObject(s.presentation, 'tb'), isNotNull);
    await ctrl(t, LogicalKeyboardKey.keyA);
    expect(c.selection, const TextSelection(baseOffset: 0, extentOffset: 4));
    expect(s.selection, ObjectSelection('s1', {'tb'}));
    expect(app.textEdit, isNotNull);
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.pump();
    expect(c.text, '');
    expect(core.locateObject(s.presentation, 'tb'), isNotNull);
    expect(s.presentation.slides, hasLength(1));
    // Arrow keys move the caret, not the object.
    await setValue(t, 'ab');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    expect(c.selection, const TextSelection.collapsed(offset: 1));
    expect(objectOf(s, 'tb').geometry.position, (x: 200.0, y: 200.0));
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('object commands do nothing while editing; Cmd+B bolds the '
      'editor selection', (t) async {
    final s = fixture();
    final app = await pumpApp(t, s);
    await doubleClick(t, const Offset(500, 250));
    expect(editor, findsOneWidget);
    final cmds = FreenoteCommands(app);
    for (final id in [
      CommandId.lock,
      CommandId.unlock,
      CommandId.group,
      CommandId.bringToFront,
      CommandId.sendBackward,
      CommandId.duplicateSlide,
    ]) {
      expect(cmds.isEnabled(id), isFalse, reason: '$id');
    }
    final rev = s.revision;
    final count = s.presentation.slides.single.contents.length;
    await ctrl(t, LogicalKeyboardKey.keyL); // lock
    await ctrl(t, LogicalKeyboardKey.keyG, alt: true); // group
    await ctrl(t, LogicalKeyboardKey.keyF, shift: true); // bring to front
    await ctrl(t, LogicalKeyboardKey.keyB, alt: true); // send backward
    await ctrl(t, LogicalKeyboardKey.keyD); // duplicate
    expect(s.revision, rev);
    expect(s.presentation.slides.single.contents.length, count);
    expect(objectOf(s, 'tb').locked, isFalse);

    // Cmd+B on 'Hel' (plain): bold, only inside the selection.
    final c = editorState(t).widget.controller;
    c.selection = const TextSelection(baseOffset: 0, extentOffset: 3);
    await t.pump();
    await ctrl(t, LogicalKeyboardKey.keyB);
    expect(textOf(s, 'tb'), boldHello(), reason: 'not written yet');
    expect(app.textEdit!.selectionStyle.bold, true);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    final runs = textOf(s, 'tb').paragraphs.single.runs;
    expect(runs.single.text, 'Hello');
    expect(runs.single.properties.bold, true);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('object commands do nothing while the notes field has focus', (
    t,
  ) async {
    final s = fixture();
    final app = await pumpApp(t, s);
    app.setPanels(app.panels.copyWith(notes: true));
    await t.pumpAndSettle();
    s.select(ObjectSelection('s1', {'tb', 'sh'}));
    await t.pump();
    final notes = find.descendant(
      of: find.byKey(const Key('notes')),
      matching: find.byType(EditableText),
    );
    await t.tap(notes);
    await t.pump(const Duration(milliseconds: 500));
    final rev = s.revision;
    final count = s.presentation.slides.single.contents.length;
    await ctrl(t, LogicalKeyboardKey.keyL);
    await ctrl(t, LogicalKeyboardKey.keyG, alt: true);
    await ctrl(t, LogicalKeyboardKey.keyF, shift: true);
    await ctrl(t, LogicalKeyboardKey.keyB, alt: true);
    await ctrl(t, LogicalKeyboardKey.keyD);
    expect(s.revision, rev);
    expect(s.presentation.slides.single.contents.length, count);
    // Unfocused, Lock works again.
    primaryFocus?.unfocus();
    await t.pump();
    expect(FreenoteCommands(app).isEnabled(CommandId.lock), isTrue);
    await t.pumpAndSettle();
  });

  testWidgets('Return enters edit mode for one selected textbox', (t) async {
    final s = fixture();
    final app = await pumpCanvas(t, s);
    await click(t, const Offset(500, 250));
    expect(s.selection, ObjectSelection('s1', {'tb'}));
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(editor, findsOneWidget);
    expect(app.textEdit, isNotNull);
    final c = editorState(t).widget.controller;
    expect(c.selection, const TextSelection.collapsed(offset: 5));
    expect(editorState(t).widget.focusNode.hasFocus, isTrue);
  });

  testWidgets('locked and unknown objects never enter edit mode', (t) async {
    final s = fixture();
    final app = await pumpCanvas(t, s);
    await doubleClick(t, const Offset(300, 640)); // locked textbox
    expect(editor, findsNothing);
    await settleClicks(t);
    s.select(ObjectSelection('s1', {'lk'}));
    await t.pump();
    await click(t, const Offset(1800, 1000)); // focus the canvas
    s.select(ObjectSelection('s1', {'lk'}));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(editor, findsNothing);
    s.select(ObjectSelection('s1', {'uk'}));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(editor, findsNothing);
    await settleClicks(t);
    await doubleClick(t, const Offset(1500, 700)); // unknown: not hittable
    expect(editor, findsNothing);
    expect(app.textEdit, isNull);
  });

  testWidgets('switching slides commits the editor', (t) async {
    final s = fixture();
    await openTb(t, s);
    await setValue(t, 'Before switch');
    s.newSlide();
    await t.pump();
    expect(editor, findsNothing);
    expect(textOf(s, 'tb').plainText, 'Before switch');
  });

  testWidgets('removing the canvas mid-edit commits in a microtask', (t) async {
    final s = fixture();
    final app = await openTb(t, s);
    await setValue(t, 'Unmounted');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    expect(textOf(s, 'tb').plainText, 'Unmounted');
    expect(s.undo.undoLabel, kEditTextLabel);
    expect(app.textEdit, isNull);
    expect(app.editors.isRegistered(kCanvasTextEditorKey), isFalse);
  });

  testWidgets('flush commits synchronously and keeps the editor open', (
    t,
  ) async {
    final s = fixture();
    final app = await openTb(t, s);
    expect(app.editors.isRegistered(kCanvasTextEditorKey), isTrue);
    await setValue(t, 'Saved');
    app.editors.flushAll();
    expect(textOf(s, 'tb').plainText, 'Saved');
    expect(editor, findsOneWidget);
    final rev = s.revision;
    app.editors.flushAll();
    expect(s.revision, rev);
  });

  testWidgets('pasting very large text stays responsive', (t) async {
    final s = fixture();
    await openTb(t, s);
    final big = List.filled(2000, '${'x' * 99}\n').join();
    final sw = Stopwatch()..start();
    await setValue(t, big);
    sw.stop();
    expect(editorState(t).widget.controller.text.length, big.length);
    expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
  });

  // --- Placeholders -------------------------------------------------------

  final titleStyle = core.ParagraphStyleDef(
    name: 'Title',
    character: core.CharacterProperties(
      fontName: 'Playfair Display',
      fontSize: 64,
      bold: true,
      color: core.Color(0.1, 0.2, 0.3, 1),
    ),
  );

  core.SlideObject placeholder(
    String id,
    core.PlaceholderType type,
    core.Text text,
  ) => core.SlideObject(
    id: id,
    sourceKind: core.SourceKind.placeholder,
    placeholderType: type,
    placeholderUnknown: const {'prompt': 'Title'},
    object: core.Textbox(
      geometry: geo(x: 200, y: 200, w: 600, h: 100),
      autoGrow: false,
      shrinkToFit: true,
      text: text,
    ),
  );

  core.Text emptyTitle() => core.Text([
    core.Paragraph(core.ParagraphProperties(styleName: 'Title'), const []),
  ]);

  DocumentSession placeholderSession(
    core.PlaceholderType type,
    core.Text text,
  ) {
    final s = sessionWith(
      core.Presentation(
        slides: [
          core.Slide(id: 's1', contents: [placeholder('ph', type, text)]),
        ],
      ),
    );
    s.edit('Seed styles', (tx) {
      tx.set(
        core.kPresentationId,
        core.Prop.stylesheet,
        core.Stylesheet(paragraphStyles: [titleStyle]).toJson(),
      );
    });
    return s;
  }

  testWidgets('clearing placeholder text keeps placeholder with styleName', (
    t,
  ) async {
    final s = placeholderSession(core.PlaceholderType.title, emptyTitle());
    await pumpCanvas(t, s);
    await doubleClick(t, const Offset(500, 250));
    expect(editor, findsOneWidget);

    await setValue(t, 'Hello');
    await setValue(t, '');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();

    expect(core.locateObject(s.presentation, 'ph'), isNotNull);
    final text = textOf(s, 'ph');
    expect(text.plainText, '');
    expect(text.paragraphs.single.properties.styleName, 'Title');
  });

  testWidgets('typing into an empty placeholder inherits the paragraph style', (
    t,
  ) async {
    final s = placeholderSession(core.PlaceholderType.title, emptyTitle());
    await pumpCanvas(t, s);
    await doubleClick(t, const Offset(500, 250));
    await setValue(t, 'Hi');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();

    final run = textOf(s, 'ph').paragraphs.single.runs.single;
    expect(run.text, 'Hi');
    expect(run.properties.fontName, 'Playfair Display');
    expect(run.properties.fontSize, 64);
    expect(run.properties.bold, isTrue);
    expect(run.properties.color, core.Color(0.1, 0.2, 0.3, 1));
  });

  testWidgets('double-click on slide number does not open the editor', (
    t,
  ) async {
    final s = placeholderSession(
      core.PlaceholderType.slideNumber,
      core.Text([
        core.Paragraph(core.ParagraphProperties(styleName: 'Title'), [
          core.TextRun('#', core.CharacterProperties()),
        ]),
      ]),
    );
    final app = await pumpCanvas(t, s);
    await doubleClick(t, const Offset(500, 250));
    expect(editor, findsNothing);
    expect(app.textEdit, isNull);
  });

  testWidgets('shrinkToFit text scales live while editing without changing '
      'stored sizes', (t) async {
    final s = placeholderSession(core.PlaceholderType.title, emptyTitle());
    await pumpCanvas(t, s);
    await doubleClick(t, const Offset(500, 250));
    await setValue(t, 'word ' * 80);
    final spanStyle = editorState(t).buildTextSpan();
    double sizeOf(InlineSpan span) {
      var found = 0.0;
      span.visitChildren((c) {
        if (c is TextSpan && c.style?.fontSize != null) {
          found = c.style!.fontSize!;
          return false;
        }
        return true;
      });
      return found;
    }

    expect(sizeOf(spanStyle), lessThan(64));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    final run = textOf(s, 'ph').paragraphs.single.runs.single;
    expect(run.properties.fontSize, 64);
  });
}
