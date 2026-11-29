import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/shell/editor_window.dart';

import '../support/fakes.dart';

/// Regression: shortcuts must keep working after focus leaves the notes
/// field and lands on the route's focus scope (above the old Shortcuts).
void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter/menu'),
          (_) async => null,
        );
  });

  for (final platform in [TargetPlatform.macOS, TargetPlatform.linux]) {
    testWidgets(
      'shortcuts work after the notes field loses focus ($platform)',
      (t) async {
        t.view.physicalSize = const Size(1200, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final mod = platform == TargetPlatform.macOS
            ? LogicalKeyboardKey.meta
            : LogicalKeyboardKey.control;

        final dialogs = FakeFileDialogs();
        final app = AppState.forTest(
          DocumentSession.untitled(),
          services: AppServices(dialogs: dialogs),
        );
        app.setPanels(app.panels.copyWith(notes: true));
        await t.pumpWidget(FreenoteApp(state: app, home: const EditorWindow()));
        await t.pumpAndSettle();
        await t.pump(const Duration(milliseconds: 1));

        final field = find.descendant(
          of: find.byKey(const Key('notes')),
          matching: find.byType(EditableText),
        );
        await t.tap(field);
        await t.pump(const Duration(milliseconds: 500));
        await t.enterText(field, 'Hello');
        await t.pump(const Duration(seconds: 1)); // idle commit
        expect(
          app.session!.presentation.slides[0].presenterNotes?.plainText,
          'Hello',
        );

        FocusManager.instance.primaryFocus?.unfocus();
        await t.pump();
        expect(
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<EditableText>(),
          isNull,
        );

        Future<void> chord(LogicalKeyboardKey key, {bool shift = false}) async {
          await t.sendKeyDownEvent(mod);
          if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shift);
          await t.sendKeyEvent(key);
          if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shift);
          await t.sendKeyUpEvent(mod);
          await t.pump(const Duration(milliseconds: 100));
        }

        await chord(LogicalKeyboardKey.keyZ);
        expect(
          app.session!.presentation.slides[0].presenterNotes?.plainText,
          isNot('Hello'),
          reason: 'Cmd/Ctrl+Z',
        );

        await chord(LogicalKeyboardKey.keyN, shift: true);
        expect(app.session!.presentation.slides, hasLength(2));

        await chord(LogicalKeyboardKey.keyS);
        await t.pump(const Duration(milliseconds: 100));
        expect(dialogs.suggestedNames, isNotEmpty, reason: 'Cmd/Ctrl+S');
        app.dispose();
      },
    );
  }
}
