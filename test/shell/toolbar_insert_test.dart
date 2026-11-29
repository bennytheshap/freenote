import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/document/document_io.dart';
import 'package:freenote/document/file_dialogs.dart';
import 'package:freenote/shell/alerts.dart';
import 'package:freenote/shell/editor_window.dart';
import 'package:freenote/shell/macos_shell.dart';
import 'package:freenote/app/icons.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/document/slide_commands.dart';
import 'package:freenote/shell/toolbar.dart';
import 'package:macos_ui/macos_ui.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../support/fakes.dart';
import '../support/images.dart';
import 'editor_window_test.dart' show pumpApp, settle, useWindow;

/// Alerts whose keep-new-presentation question stays open until answered.
final class PendingAlerts implements AlertPresenter {
  final Completer<KeepChoice> answer = Completer();

  @override
  Future<KeepChoice> keepNewPresentation() => answer.future;
  @override
  Future<void> error(DocumentIoException e) async {}
  @override
  Future<void> notFound(String displayName) async {}
  @override
  Future<void> fidelity(String fileName, core.FidelityReport r) async {}
  @override
  Future<void> message(String title, String detail) async {}
}

Future<AppState> pumpWith(
  WidgetTester t,
  DocumentSession s,
  AppServices services,
) async {
  useWindow(t);
  final app = AppState.forTest(s, services: services);
  await t.pumpWidget(
    FreenoteApp(
      state: app,
      home: const EditorWindow(shell: MacosShell()),
    ),
  );
  await settle(t);
  return app;
}

Finder icon(IconData i) =>
    find.byWidgetPredicate((w) => w is MacosIcon && w.icon == i);

List<ToolbarItem> actions(AppState app) => FreenoteToolBar(app: app).actions!;

void main() {
  testWidgets('Text, Shape and Image follow Add Slide, in order', (t) async {
    final app = await pumpApp(t);
    final labels = [
      for (final a in actions(app))
        switch (a) {
          ToolBarIconButton(:final label) => label,
          ToolBarPullDownButton(:final label) => label,
          _ => '',
        },
    ];
    expect(labels.sublist(2, 6), ['Add Slide', 'Text', 'Shape', 'Image']);
    expect(find.text('Text'), findsWidgets);
  });

  testWidgets('Text inserts a text box and enters edit mode', (t) async {
    final s = DocumentSession.untitled();
    final app = await pumpApp(t, session: s);
    await t.tap(icon(FreenoteIcons.text));
    await settle(t);
    final o = s.presentation.slides.first.contents.single;
    expect(o.object, isA<core.Textbox>());
    expect(s.selection, ObjectSelection(s.focusedSlide!, {o.id}));
    expect(s.undo.undoLabel, 'Insert Text');
    expect(app.textEdit, isNotNull, reason: 'editing the new box');
    expect(
      find.descendant(
        of: find.byKey(const Key('canvas')),
        matching: find.byType(EditableText),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the shape pull-down lists seven presets and inserts one', (
    t,
  ) async {
    final s = DocumentSession.untitled();
    await pumpApp(t, session: s);
    await t.tap(icon(FreenoteIcons.shape).first);
    await settle(t);
    for (final label in [
      'Rectangle',
      'Rounded Rectangle',
      'Ellipse',
      'Triangle',
      'Arrow',
      'Star',
      'Line',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    await t.tap(find.text('Star'));
    await settle(t);
    final o = s.presentation.slides.first.contents.single.object;
    expect((o as core.ShapeObject).path.preset, 'star');
    expect(s.undo.undoLabel, 'Insert Shape');
  });

  testWidgets('every preset maps to its own key', (t) async {
    final s = DocumentSession.untitled();
    await pumpApp(t, session: s);
    const labels = {
      'Rectangle': 'rectangle',
      'Rounded Rectangle': 'rounded_rectangle',
      'Ellipse': 'ellipse',
      'Triangle': 'triangle',
      'Arrow': 'arrow',
      'Star': 'star',
      'Line': 'line',
    };
    for (final e in labels.entries) {
      await t.tap(icon(FreenoteIcons.shape).first);
      await settle(t);
      await t.tap(find.text(e.key));
      await settle(t);
      final o = s.presentation.slides.first.contents.last.object;
      expect((o as core.ShapeObject).path.preset, e.value);
    }
  });

  testWidgets('Image runs the picker flow', (t) async {
    final s = DocumentSession.untitled();
    final dialogs = FakeFileDialogs()
      ..imageAnswers.add(PickedImage('dot.png', kTinyPng));
    await pumpWith(
      t,
      s,
      AppServices(
        io: DocumentIo(write: (path, bytes) async {}),
        dialogs: dialogs,
        alerts: RecordingAlerts(),
      ),
    );
    await t.runAsync(() async {
      await t.tap(icon(FreenoteIcons.image));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await settle(t);
    expect(dialogs.imageAnswers, isEmpty, reason: 'the picker was opened');
    expect(s.media.keys, ['dot.png']);
    expect(s.presentation.slides.first.contents, hasLength(1));
    expect(s.undo.undoLabel, 'Insert Image');
  });

  testWidgets('the insert buttons are disabled while the app is busy', (
    t,
  ) async {
    final s = DocumentSession.untitled()..newSlide();
    final alerts = PendingAlerts();
    final app = await pumpWith(
      t,
      s,
      AppServices(
        io: DocumentIo(write: (path, bytes) async {}),
        dialogs: FakeFileDialogs(),
        alerts: alerts,
      ),
    );
    final closing = app.close();
    await settle(t);
    expect(app.busy, isTrue);
    for (final a in actions(app).whereType<ToolBarIconButton>()) {
      if (a.label == 'Text' || a.label == 'Image') {
        expect(a.onPressed, isNull, reason: a.label);
      }
    }
    expect(actions(app).whereType<ToolBarPullDownButton>().last.items, isNull);
    alerts.answer.complete(KeepChoice.cancel);
    await closing;
    await settle(t);
    expect(app.busy, isFalse);
  });

  testWidgets('the insert buttons are disabled with a modal open', (t) async {
    final s = DocumentSession.untitled();
    final app = await pumpApp(t, session: s);
    bool enabled() => [
      for (final a in actions(app).whereType<ToolBarIconButton>())
        if (a.label == 'Text' || a.label == 'Image') a.onPressed != null,
    ].every((e) => e);
    expect(enabled(), isTrue);
    app.modalShown();
    await settle(t);
    final items = actions(app);
    for (final a in items.whereType<ToolBarIconButton>()) {
      if (a.label == 'Text' || a.label == 'Image') {
        expect(a.onPressed, isNull, reason: a.label);
      }
    }
    final shape = items.whereType<ToolBarPullDownButton>().singleWhere(
      (a) => a.label == 'Shape',
    );
    expect(shape.items, isNull);
    await t.tap(icon(FreenoteIcons.text), warnIfMissed: false);
    expect(s.presentation.slides.first.contents, isEmpty);
  });

  testWidgets('the insert buttons are disabled without a focused slide', (
    t,
  ) async {
    final s = DocumentSession.untitled()..select(const NoSelection());
    final app = await pumpApp(t, session: s);
    for (final a in actions(app).whereType<ToolBarIconButton>()) {
      if (a.label == 'Text' || a.label == 'Image') {
        expect(a.onPressed, isNull, reason: a.label);
      }
    }
    expect(actions(app).whereType<ToolBarPullDownButton>().last.items, isNull);
  });
}
