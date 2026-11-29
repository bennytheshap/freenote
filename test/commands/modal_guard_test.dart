import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/commands/commands.dart';
import 'package:freenote/document/document_io.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/file_dialogs.dart';
import 'package:freenote/document/slide_commands.dart';
import 'package:freenote/shell/alerts.dart';
import 'package:freenote/shell/editor_window.dart';

import '../support/fakes.dart';

/// Open and Save pickers that wait until the test answers.
final class _GatedDialogs implements FileDialogs {
  final open = Completer<String?>();

  @override
  Future<String?> pickOpen({required List<String> extensions}) => open.future;

  @override
  Future<String?> pickSave({required String suggestedName}) async => null;

  @override
  Future<PickedImage?> pickImage() async => null;
}

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter/menu'),
          (_) async => null,
        );
  });

  testWidgets('document commands do nothing while an alert is up', (t) async {
    t.view.physicalSize = const Size(1200, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final dialogs = FakeFileDialogs();
    final s = DocumentSession.untitled()..newSlide();
    final app = AppState.forTest(s, services: AppServices(dialogs: dialogs));
    addTearDown(app.dispose);
    final key = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      FreenoteApp(state: app, navigatorKey: key, home: const EditorWindow()),
    );
    await t.pumpAndSettle();
    final commands = FreenoteCommands(app);

    Future<void> chord(LogicalKeyboardKey k, {bool shift = false}) async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.meta);
      if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await t.sendKeyEvent(k);
      if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await t.sendKeyUpEvent(LogicalKeyboardKey.meta);
      await t.pump(const Duration(milliseconds: 100));
    }

    // The real presenter's error alert.
    unawaited(
      showErrorAlert(
        key.currentContext!,
        const DocumentIoException(fileName: 'a.freenote', reason: 'Nope.'),
      ),
    );
    await t.pumpAndSettle();
    expect(app.modalOpen, isTrue);
    expect(commands.isEnabled(CommandId.save), isFalse);
    expect(commands.isEnabled(CommandId.newDocument), isFalse);
    expect(commands.isEnabled(CommandId.quit), isTrue);

    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.pump();
    expect(s.presentation.slides, hasLength(2), reason: 'Backspace');
    await chord(LogicalKeyboardKey.keyZ);
    expect(s.presentation.slides, hasLength(2), reason: 'Cmd+Z');
    await chord(LogicalKeyboardKey.keyN, shift: true);
    expect(s.presentation.slides, hasLength(2), reason: 'Shift+Cmd+N');
    await chord(LogicalKeyboardKey.keyS);
    expect(dialogs.suggestedNames, isEmpty, reason: 'Cmd+S');

    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(app.modalOpen, isFalse);
    await chord(LogicalKeyboardKey.keyN, shift: true);
    expect(s.presentation.slides, hasLength(3));
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.pump();
    expect(s.presentation.slides, hasLength(2));
    await chord(LogicalKeyboardKey.keyZ);
    expect(s.presentation.slides, hasLength(3));
    await chord(LogicalKeyboardKey.keyS);
    expect(dialogs.suggestedNames, isNotEmpty);
  });

  test('flows grey out New, Open, Close and saving while one runs', () async {
    final dialogs = _GatedDialogs();
    final app = AppState.forTest(
      DocumentSession.untitled(),
      services: AppServices(dialogs: dialogs),
    );
    addTearDown(app.dispose);
    final commands = FreenoteCommands(app);
    var notified = 0;
    app.addListener(() => notified++);

    final opening = app.open();
    await Future<void>.delayed(Duration.zero);
    expect(app.busy, isTrue);
    expect(notified, greaterThan(0), reason: 'menus must refresh');
    for (final id in [
      CommandId.newDocument,
      CommandId.open,
      CommandId.close,
      CommandId.save,
      CommandId.saveAs,
      CommandId.duplicate,
    ]) {
      expect(commands.isEnabled(id), isFalse, reason: '$id');
    }
    expect(commands.isEnabled(CommandId.quit), isTrue);

    dialogs.open.complete(null);
    await opening;
    expect(app.busy, isFalse);
    expect(commands.isEnabled(CommandId.newDocument), isTrue);
    expect(commands.isEnabled(CommandId.close), isTrue);
  });
}
