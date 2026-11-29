import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/commands/commands.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/document/slide_commands.dart';

/// [SingleActivator] has no value equality, so compare its fields.
Matcher activator(
  LogicalKeyboardKey key, {
  bool control = false,
  bool meta = false,
  bool shift = false,
  bool alt = false,
}) => isA<SingleActivator>()
    .having((a) => a.trigger, 'trigger', key)
    .having((a) => a.control, 'control', control)
    .having((a) => a.meta, 'meta', meta)
    .having((a) => a.shift, 'shift', shift)
    .having((a) => a.alt, 'alt', alt);

FreenoteCommands cmds([DocumentSession? s]) =>
    FreenoteCommands(AppState.forTest(s));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('shortcuts use meta on macOS and control elsewhere', () {
    final c = cmds(DocumentSession.untitled());
    expect(
      c.shortcut(CommandId.save, TargetPlatform.macOS),
      activator(LogicalKeyboardKey.keyS, meta: true),
    );
    expect(
      c.shortcut(CommandId.save, TargetPlatform.linux),
      activator(LogicalKeyboardKey.keyS, control: true),
    );
    expect(
      c.shortcut(CommandId.saveAs, TargetPlatform.macOS),
      activator(LogicalKeyboardKey.keyS, meta: true, shift: true, alt: true),
    );
    expect(
      c.shortcut(CommandId.delete, TargetPlatform.macOS),
      activator(LogicalKeyboardKey.backspace),
    );
    expect(c.shortcut(CommandId.skipSlide, TargetPlatform.macOS), isNull);
    expect(c.shortcut(CommandId.toggleNavigator, TargetPlatform.macOS), isNull);
    expect(c.shortcut(CommandId.toggleNotes, TargetPlatform.macOS), isNull);
  });

  test('undo commits typed notes first and undoes them as one step', () {
    final s = DocumentSession.untitled()..newSlide();
    final app = AppState.forTest(s);
    // The notes pane holds typed text; flushing commits it as one edit.
    app.editors.register('test', () {
      s.newSlide();
      app.editors.unregister('test');
    });
    FreenoteCommands(app).run(CommandId.undo);
    expect(app.editors.isRegistered('test'), isFalse);
    expect(s.presentation.slides, hasLength(2), reason: 'typed edit undone');
    FreenoteCommands(app).run(CommandId.redo);
    expect(s.presentation.slides, hasLength(3));
  });

  test('undo label and enablement follow the session', () {
    final s = DocumentSession.untitled();
    final c = cmds(s);
    expect(c.isEnabled(CommandId.undo), isFalse);
    expect(c.label(CommandId.undo), 'Undo');
    expect(c.label(CommandId.redo), 'Redo');
    s.newSlide();
    expect(c.isEnabled(CommandId.undo), isTrue);
    expect(c.label(CommandId.undo), 'Undo New Slide');
    c.run(CommandId.undo);
    expect(s.presentation.slides, hasLength(1));
    expect(c.isEnabled(CommandId.redo), isTrue);
    expect(c.label(CommandId.redo), 'Redo New Slide');
    c.run(CommandId.redo);
    expect(s.presentation.slides, hasLength(2));
  });

  test('no session disables document commands', () {
    final c = cmds();
    for (final id in [
      CommandId.save,
      CommandId.saveAs,
      CommandId.close,
      CommandId.duplicate,
      CommandId.newSlide,
      CommandId.undo,
      CommandId.redo,
      CommandId.delete,
      CommandId.zoomIn,
    ]) {
      expect(c.isEnabled(id), isFalse, reason: '$id');
    }
    expect(c.isEnabled(CommandId.newDocument), isTrue);
    expect(c.isEnabled(CommandId.open), isTrue);
    expect(c.isEnabled(CommandId.quit), isTrue);
  });

  test('slide commands run against the session', () {
    final s = DocumentSession.untitled();
    final c = cmds(s);
    c.run(CommandId.newSlide);
    expect(s.presentation.slides, hasLength(2));
    c.run(CommandId.duplicateSlide);
    expect(s.presentation.slides, hasLength(3));
    c.run(CommandId.skipSlide);
    expect(c.label(CommandId.skipSlide), "Don't Skip Slide");
    c.run(CommandId.delete);
    expect(s.presentation.slides, hasLength(2));
    s.select(const NoSelection());
    expect(c.isEnabled(CommandId.duplicateSlide), isFalse);
    expect(c.isEnabled(CommandId.skipSlide), isFalse);
    expect(c.isEnabled(CommandId.delete), isFalse);
  });

  test('toggles flip panels and report checked state', () {
    final c = cmds(DocumentSession.untitled());
    expect(c.isChecked(CommandId.toggleNavigator), isTrue);
    expect(c.isChecked(CommandId.toggleNotes), isFalse);
    expect(c.label(CommandId.toggleInspector), 'Hide Inspector');
    expect(c.label(CommandId.toggleNotes), 'Show Presenter Notes');
    c.run(CommandId.toggleInspector);
    c.run(CommandId.toggleNotes);
    c.run(CommandId.toggleToolbar);
    c.run(CommandId.toggleNavigator);
    final p = c.app.panels;
    expect(
      [p.navigator, p.inspector, p.notes, p.toolbar],
      [false, false, true, false],
    );
    expect(c.label(CommandId.toggleInspector), 'Show Inspector');
    expect(c.isChecked(CommandId.newSlide), isNull);
  });

  test('panel defaults', () {
    const p = PanelState();
    expect(
      [p.navigator, p.inspector, p.notes, p.toolbar],
      [true, true, false, true],
    );
    expect(p.mode, InspectorMode.format);
    expect(p.copyWith(notes: true).notes, isTrue);
  });

  test('zoomIn and zoomOut step through kZoomLevels from fit', () {
    final c = cmds(DocumentSession.untitled());
    c.app.fitScale = 0.6;
    c.run(CommandId.zoomIn);
    expect(c.app.zoom, const ZoomPercent(0.75));
    c.app.zoom = const ZoomFit();
    c.run(CommandId.zoomOut);
    expect(c.app.zoom, const ZoomPercent(0.5));
    c.app.fitScale = 0.5; // exactly on a level: strictly greater / smaller
    c.app.zoom = const ZoomFit();
    c.run(CommandId.zoomIn);
    expect(c.app.zoom, const ZoomPercent(0.75));
    c.app.zoom = const ZoomFit();
    c.run(CommandId.zoomOut);
    expect(c.app.zoom, const ZoomPercent(0.25));
  });

  test('zoom limits disable zoomIn at 4.0 and zoomOut at 0.25', () {
    final c = cmds(DocumentSession.untitled());
    c.app.zoom = const ZoomPercent(4.0);
    expect(c.isEnabled(CommandId.zoomIn), isFalse);
    expect(c.isEnabled(CommandId.zoomOut), isTrue);
    c.app.zoom = const ZoomPercent(0.25);
    expect(c.isEnabled(CommandId.zoomOut), isFalse);
    expect(c.isEnabled(CommandId.zoomIn), isTrue);
    c.app.zoom = const ZoomPercent(1.0);
    c.run(CommandId.zoomIn);
    expect(c.app.zoom, const ZoomPercent(1.25));
    c.run(CommandId.zoomToFit);
    expect(c.app.zoom, const ZoomFit());
    c.run(CommandId.actualSize);
    expect(c.app.zoom, const ZoomPercent(1.0));
  });

  test('Select All with nothing focused selects every slide', () {
    final s = DocumentSession.untitled();
    s.newSlide();
    final c = cmds(s);
    c.run(CommandId.selectAll);
    final sel = s.selection as SlideSelection;
    expect(sel.slides, hasLength(2));
  });

  test('newDocument replaces the session', () async {
    final app = AppState.forTest(null);
    await app.newDocument();
    expect(app.session, isNotNull);
    final first = app.session;
    await app.newDocument();
    expect(app.session, isNot(same(first)));
  });

  test('app state notifies when the session changes', () {
    final s = DocumentSession.untitled();
    final app = AppState.forTest(s);
    var n = 0;
    app.addListener(() => n++);
    s.newSlide();
    expect(n, greaterThan(0));
  });
}
