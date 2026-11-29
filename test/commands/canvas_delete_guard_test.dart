import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/canvas/interaction/canvas_interaction.dart';
import 'package:freenote/commands/commands.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote/document/slide_commands.dart';
import 'package:freenote/shell/editor_window.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../support/presentations.dart';

/// Two slides; `s1` holds rect `a`.
DocumentSession twoSlides() {
  final s = sessionWith(
    core.Presentation(
      slides: [
        core.Slide(id: 's1', contents: [rect('a', geo(x: 100, y: 100))]),
        core.Slide(id: 's2'),
      ],
    ),
  );
  s.select(SlideSelection(['s1']));
  return s;
}

void main() {
  group('Delete and Cut with the canvas focused', () {
    test('a slide selection is not deleted while the canvas has focus', () {
      final s = twoSlides();
      final app = AppState.forTest(s)..canvasFocused = true;
      final c = FreenoteCommands(app);
      expect(c.isEnabled(CommandId.delete), isFalse);
      expect(c.isEnabled(CommandId.cut), isFalse);
      c.run(CommandId.delete);
      c.run(CommandId.cut);
      expect(s.presentation.slides, hasLength(2));
    });

    test('slides are deleted when the canvas does not have focus', () {
      final s = twoSlides();
      final c = FreenoteCommands(AppState.forTest(s));
      expect(c.isEnabled(CommandId.delete), isTrue);
      c.run(CommandId.delete);
      expect(s.presentation.slides, hasLength(1));
    });

    test('objects are still deleted with the canvas focused', () {
      final s = twoSlides()..select(ObjectSelection('s1', {'a'}));
      final app = AppState.forTest(s)..canvasFocused = true;
      final c = FreenoteCommands(app);
      expect(c.isEnabled(CommandId.delete), isTrue);
      c.run(CommandId.delete);
      expect(s.presentation.slides.first.contents, isEmpty);
      expect(s.presentation.slides, hasLength(2));
    });
  });

  testWidgets('Backspace after clicking empty canvas keeps the slides', (
    t,
  ) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter/menu'),
          (_) async => null,
        );
    t.view.physicalSize = const Size(1200, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final s = DocumentSession.untitled()..newSlide();
    final app = AppState.forTest(s);
    addTearDown(app.dispose);
    await t.pumpWidget(FreenoteApp(state: app, home: const EditorWindow()));
    await t.pumpAndSettle();

    final canvas = find.byType(CanvasInteraction);
    final g = await t.startGesture(
      t.getBottomRight(canvas) - const Offset(5, 5),
      kind: PointerDeviceKind.mouse,
    );
    await g.up();
    await t.pump();
    expect(app.canvasFocused, isTrue);
    expect(s.selection, isA<SlideSelection>());
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.pump();
    expect(s.presentation.slides, hasLength(2));

    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
    expect(app.canvasFocused, isFalse);
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.pump();
    expect(s.presentation.slides, hasLength(1));
    await t.pump(const Duration(seconds: 1));
  });
}
