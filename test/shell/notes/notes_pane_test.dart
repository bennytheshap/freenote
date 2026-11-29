import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/commands/commands.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/document/slide_commands.dart';
import 'package:freenote/shell/editor_window.dart';
import 'package:freenote_core/freenote_core.dart';

const _idle = Duration(milliseconds: 750);

/// macos_window_utils schedules zero-length timers while building the
/// sidebar; fire them so none is pending when the test ends.
Future<void> settle(WidgetTester t) async {
  await t.pumpAndSettle();
  await t.pump(const Duration(milliseconds: 1));
}

/// An app with [slides] slides and the notes pane showing.
Future<(AppState, DocumentSession, List<ObjectId>)> pumpNotes(
  WidgetTester t, {
  int slides = 2,
}) async {
  t.view.physicalSize = const Size(1200, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  final session = DocumentSession.untitled();
  session.edit('Add', (tx) {
    for (var i = 1; i < slides; i++) {
      seedSlide(tx, Slide(id: ''));
    }
  });
  final app = AppState.forTest(session);
  app.setPanels(app.panels.copyWith(notes: true));
  await t.pumpWidget(FreenoteApp(state: app, home: const EditorWindow()));
  await settle(t);
  return (app, session, [for (final s in session.presentation.slides) s.id]);
}

String? notesOf(DocumentSession s, int i) =>
    s.presentation.slides[i].presenterNotes?.plainText;

Finder get field => find.descendant(
  of: find.byKey(const Key('notes')),
  matching: find.byType(EditableText),
);

String fieldText(WidgetTester t) =>
    t.widget<EditableText>(field).controller.text;

/// Focuses the field; the pump lets the tap's gesture timers expire.
Future<void> tapField(WidgetTester t) async {
  await t.tap(field);
  await t.pump(const Duration(milliseconds: 500));
}

Future<void> typeSlowly(WidgetTester t, String text) async {
  await tapField(t);
  var shown = '';
  for (final ch in text.split('')) {
    shown += ch;
    await t.enterText(field, shown);
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('shows placeholder and the focused slide notes', (t) async {
    final (_, s, l) = await pumpNotes(t);
    expect(find.text('Click to add notes'), findsOneWidget);
    s.setNotes(l[0], 'existing');
    await settle(t);
    expect(fieldText(t), 'existing');
    expect(find.text('Click to add notes'), findsNothing);
  });

  testWidgets('typing commits once after 750 ms idle', (t) async {
    final (_, s, _) = await pumpNotes(t);
    final before = s.undo.undoLabel;
    await typeSlowly(t, 'hello');
    expect(notesOf(s, 0), isNull);
    expect(s.undo.undoLabel, before);
    await t.pump(const Duration(milliseconds: 649));
    expect(notesOf(s, 0), isNull);
    await t.pump(const Duration(milliseconds: 1));
    expect(notesOf(s, 0), 'hello');
    expect(s.undo.undoLabel, 'Change Presenter Notes');
    s.undoLast();
    await settle(t);
    // Exactly one step: undo returns to no notes.
    expect(notesOf(s, 0), isNull);
    expect(s.undo.undoLabel, before);
  });

  testWidgets('notes commit on flush', (t) async {
    final (app, s, _) = await pumpNotes(t);
    await tapField(t);
    await t.enterText(field, 'x');
    await t.pump();
    expect(notesOf(s, 0), isNull);
    expect(app.editors.isRegistered('notes'), isTrue);
    app.editors.flushAll();
    expect(notesOf(s, 0), 'x');
    app.editors.flushAll(); // idempotent, no second undo step
    s.undoLast();
    expect(notesOf(s, 0), isNull);
    await t.pump(_idle); // the cancelled timer must not commit again
    expect(notesOf(s, 0), isNull);
    await settle(t);
  });

  testWidgets('notes commit on focus loss', (t) async {
    final (_, s, _) = await pumpNotes(t);
    await tapField(t);
    await t.enterText(field, 'blur me');
    await t.pump();
    expect(notesOf(s, 0), isNull);
    FocusManager.instance.primaryFocus!.unfocus();
    await t.pump();
    expect(notesOf(s, 0), 'blur me');
    await settle(t);
  });

  testWidgets('switching slides commits to the original slide', (t) async {
    final (_, s, l) = await pumpNotes(t);
    await tapField(t);
    await t.enterText(field, 'for one');
    await t.pump();
    s.select(SlideSelection([l[1]]));
    await settle(t);
    expect(notesOf(s, 0), 'for one');
    expect(notesOf(s, 1), isNull);
    expect(fieldText(t), '');
    await t.pump(_idle);
    expect(notesOf(s, 1), isNull);
    s.select(SlideSelection([l[0]]));
    await settle(t);
    expect(fieldText(t), 'for one');
    await settle(t);
  });

  testWidgets('undo updates the field', (t) async {
    final (_, s, l) = await pumpNotes(t);
    s.setNotes(l[0], 'first');
    s.setNotes(l[0], 'second');
    await settle(t);
    expect(fieldText(t), 'second');
    s.undoLast();
    await settle(t);
    expect(fieldText(t), 'first');
    s.redoLast();
    await settle(t);
    expect(fieldText(t), 'second');
  });

  testWidgets('uncommitted text wins over a store change and commits later', (
    t,
  ) async {
    final (_, s, l) = await pumpNotes(t);
    s.setNotes(l[0], 'stored');
    await settle(t);
    await tapField(t);
    await t.enterText(field, 'typed');
    await t.pump();
    s.undoLast();
    await t.pump();
    expect(fieldText(t), 'typed');
    expect(notesOf(s, 0), isNull);
    await t.pump(_idle);
    expect(notesOf(s, 0), 'typed');
    await settle(t);
  });

  testWidgets('unicode notes round-trip', (t) async {
    final (app, s, _) = await pumpNotes(t);
    const text = '👋 مرحبا\n你好';
    await tapField(t);
    await t.enterText(field, text);
    await t.pump();
    app.editors.flushAll();
    expect(notesOf(s, 0), text);
    await settle(t);
    expect(fieldText(t), text);
  });

  testWidgets('hiding the pane flushes typed text', (t) async {
    final (app, s, _) = await pumpNotes(t);
    await tapField(t);
    await t.enterText(field, 'keep me');
    await t.pump();
    FreenoteCommands(app).run(CommandId.toggleNotes);
    await settle(t);
    expect(find.byKey(const Key('notes')), findsNothing);
    expect(notesOf(s, 0), 'keep me');
    expect(app.editors.isRegistered('notes'), isFalse);
    app.editors.flushAll(); // never throws after dispose
    await t.pump(_idle);
    await settle(t);
  });

  testWidgets('flush is safe with no slide focused or nothing typed', (
    t,
  ) async {
    final (app, s, _) = await pumpNotes(t);
    app.editors.flushAll();
    s.select(const NoSelection());
    await settle(t);
    expect(fieldText(t), '');
    app.editors.flushAll();
    expect(s.undo.undoLabel, isNot('Change Presenter Notes'));
  });

  group('global shortcuts do not leak into the notes field', () {
    Future<void> focusWith(WidgetTester t, String text) async {
      await tapField(t);
      await t.enterText(field, text);
      await t.pump();
    }

    testWidgets('Backspace deletes a character, not slides', (t) async {
      final (_, s, l) = await pumpNotes(t, slides: 3);
      s.select(SlideSelection([l[1]]));
      await settle(t);
      await focusWith(t, 'abc');
      await t.sendKeyEvent(LogicalKeyboardKey.backspace);
      await t.pump();
      expect(fieldText(t), 'ab');
      expect(s.presentation.slides.length, 3);
      expect(s.selection, SlideSelection([l[1]]));
    });

    testWidgets('Backspace in an empty field does not delete slides', (
      t,
    ) async {
      final (_, s, l) = await pumpNotes(t, slides: 3);
      s.select(SlideSelection([l[1]]));
      await settle(t);
      await tapField(t);
      await t.sendKeyEvent(LogicalKeyboardKey.backspace);
      await t.pump();
      expect(s.presentation.slides.length, 3);
      expect(s.selection, SlideSelection([l[1]]));
    });

    testWidgets('Delete removes the next character, not slides', (t) async {
      final (_, s, l) = await pumpNotes(t, slides: 3);
      s.select(SlideSelection([l[1]]));
      await settle(t);
      await focusWith(t, 'abc');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.delete);
      await t.pump();
      expect(fieldText(t), 'ab');
      expect(s.presentation.slides.length, 3);
      expect(s.selection, SlideSelection([l[1]]));
    });

    testWidgets('Ctrl+A selects the text, not all slides', (t) async {
      final (_, s, l) = await pumpNotes(t, slides: 3);
      s.select(SlideSelection([l[1]]));
      await settle(t);
      await focusWith(t, 'abc');
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyA);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pump();
      final sel = t.widget<EditableText>(field).controller.selection;
      expect((sel.start, sel.end), (0, 3));
      expect(s.selection, SlideSelection([l[1]]));
    });

    testWidgets('Delete menu command with the field focused edits text', (
      t,
    ) async {
      final (app, s, l) = await pumpNotes(t, slides: 3);
      s.select(SlideSelection([l[1]]));
      await settle(t);
      await focusWith(t, 'abc');
      FreenoteCommands(app).run(CommandId.delete);
      await t.pump();
      expect(fieldText(t), 'ab');
      expect(s.presentation.slides.length, 3);
    });
  });
}
