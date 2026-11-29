import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/app.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/app/theme.dart';
import 'package:freenote/commands/commands.dart';
import 'package:freenote/commands/menus.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/slide_commands.dart';
import 'package:macos_ui/macos_ui.dart';

Widget harness(AppState app, TargetPlatform p, {Widget? body}) => MacosApp(
  theme: FreenoteTheme.light(),
  home: buildMenus(
    commands: FreenoteCommands(app),
    platform: p,
    child: body ?? const Text('body'),
  ),
);

List<String> labels(PlatformMenuBar bar) {
  final out = <String>[];
  void walk(List<PlatformMenuItem> items) {
    for (final i in items) {
      out.add(i.label);
      walk(i.menus);
    }
  }

  walk(bar.menus);
  return out;
}

extension on PlatformMenuItem {
  List<PlatformMenuItem> get menus => switch (this) {
    PlatformMenu(:final menus) => menus,
    PlatformMenuItemGroup(:final members) => members,
    _ => const [],
  };
}

/// Overrides the platform and restores it before the binding's invariant
/// check, which runs ahead of group tearDowns.
void setPlatform(TargetPlatform p) {
  debugDefaultTargetPlatformOverride = p;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
}

void main() {
  scopeTests();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter/menu'),
          (_) async => null,
        );
  });

  testWidgets('About is the native item on macOS, disabled elsewhere', (
    t,
  ) async {
    setPlatform(TargetPlatform.macOS);
    final app = AppState.forTest(DocumentSession.untitled());
    await t.pumpWidget(harness(app, TargetPlatform.macOS));
    final bar = t.widget<PlatformMenuBar>(find.byType(PlatformMenuBar));
    final appMenu = bar.menus.first as PlatformMenu;
    final first = (appMenu.menus.first as PlatformMenuItemGroup).members.single;
    expect(
      first,
      isA<PlatformProvidedMenuItem>().having(
        (i) => i.type,
        'type',
        PlatformProvidedMenuItemType.about,
      ),
    );
    // No About panel of our own: off where the platform gives none.
    expect(FreenoteCommands(app).isEnabled(CommandId.about), isFalse);
  });

  testWidgets('Cmd+Shift+N adds a slide on macOS', (t) async {
    setPlatform(TargetPlatform.macOS);
    final s = DocumentSession.untitled();
    await t.pumpWidget(harness(AppState.forTest(s), TargetPlatform.macOS));
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyN);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyN);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    expect(s.presentation.slides, hasLength(2));
  });

  testWidgets('Ctrl+Shift+N adds a slide on Linux', (t) async {
    setPlatform(TargetPlatform.linux);
    final s = DocumentSession.untitled();
    await t.pumpWidget(harness(AppState.forTest(s), TargetPlatform.linux));
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyN);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyN);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(s.presentation.slides, hasLength(2));
  });

  testWidgets('disabled command shortcut does nothing', (t) async {
    setPlatform(TargetPlatform.linux);
    final app = AppState.forTest(null);
    await t.pumpWidget(harness(app, TargetPlatform.linux));
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(app.session, isNull);
  });

  testWidgets('in-window menu bar appears on Linux, not on macOS', (t) async {
    setPlatform(TargetPlatform.linux);
    await t.pumpWidget(
      harness(
        AppState.forTest(DocumentSession.untitled()),
        TargetPlatform.linux,
      ),
    );
    for (final m in ['Freenote', 'File', 'Edit', 'Slide', 'View']) {
      expect(find.text(m), findsOneWidget, reason: m);
    }
    expect(find.byType(PlatformMenuBar), findsNothing);
    expect(find.text('body'), findsOneWidget);

    setPlatform(TargetPlatform.macOS);
    await t.pumpWidget(
      harness(
        AppState.forTest(DocumentSession.untitled()),
        TargetPlatform.macOS,
      ),
    );
    expect(find.byType(InWindowMenuBar), findsNothing);
    expect(find.text('File'), findsNothing);
    expect(find.byType(PlatformMenuBar), findsOneWidget);
    expect(find.text('body'), findsOneWidget);
  });

  testWidgets('in-window menu opens, shows hints and runs an item', (t) async {
    setPlatform(TargetPlatform.linux);
    final s = DocumentSession.untitled();
    await t.pumpWidget(harness(AppState.forTest(s), TargetPlatform.linux));
    await t.tap(find.text('Slide'));
    await t.pumpAndSettle();
    expect(find.text('New Slide'), findsOneWidget);
    expect(find.text('Ctrl+Shift+N'), findsOneWidget);
    await t.tap(find.text('New Slide'));
    await t.pumpAndSettle();
    expect(s.presentation.slides, hasLength(2));
    expect(find.text('Duplicate Slide'), findsNothing); // menu closed
  });

  testWidgets('in-window Edit menu undo label updates and disables', (t) async {
    setPlatform(TargetPlatform.linux);
    final s = DocumentSession.untitled();
    await t.pumpWidget(harness(AppState.forTest(s), TargetPlatform.linux));
    await t.tap(find.text('Edit'));
    await t.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget);
    await t.tapAt(const Offset(700, 500));
    await t.pumpAndSettle();
    s.newSlide();
    await t.pump();
    await t.tap(find.text('Edit'));
    await t.pumpAndSettle();
    expect(find.text('Undo New Slide'), findsOneWidget);
  });

  testWidgets('Edit > Undo label updates in the macOS menu bar', (t) async {
    setPlatform(TargetPlatform.macOS);
    final s = DocumentSession.untitled();
    await t.pumpWidget(harness(AppState.forTest(s), TargetPlatform.macOS));
    var bar = t.widget<PlatformMenuBar>(find.byType(PlatformMenuBar));
    expect(labels(bar), contains('Undo'));
    expect(labels(bar), isNot(contains('Undo New Slide')));
    expect(
      bar.menus.map((m) => m.label),
      containsAllInOrder([
        'Freenote',
        'File',
        'Edit',
        'Slide',
        'View',
        'Window',
      ]),
    );
    s.newSlide();
    await t.pump();
    bar = t.widget<PlatformMenuBar>(find.byType(PlatformMenuBar));
    expect(labels(bar), contains('Undo New Slide'));
    expect(
      labels(bar),
      containsAllInOrder(['Open…', 'Open Recent', 'Clear Menu']),
    );
  });

  testWidgets('Select All reaches a focused text field', (t) async {
    setPlatform(TargetPlatform.linux);
    final app = AppState.forTest(DocumentSession.untitled());
    final controller = TextEditingController(text: 'hello');
    final focus = FocusNode();
    await t.pumpWidget(
      harness(
        app,
        TargetPlatform.linux,
        body: EditableText(
          controller: controller,
          focusNode: focus,
          style: const TextStyle(fontSize: 14),
          cursorColor: const Color(0xFF000000),
          backgroundCursorColor: const Color(0xFF000000),
        ),
      ),
    );
    focus.requestFocus();
    await t.pump();
    FreenoteCommands(app).run(CommandId.selectAll);
    expect(
      controller.selection,
      const TextSelection(baseOffset: 0, extentOffset: 5),
    );
  });
}

void scopeTests() {
  testWidgets('FreenoteApp with state provides the scope and menus', (t) async {
    setPlatform(TargetPlatform.linux);
    final app = AppState.forTest(DocumentSession.untitled());
    late AppState seen;
    await t.pumpWidget(
      FreenoteApp(
        state: app,
        home: Builder(
          builder: (context) {
            seen = FreenoteScope.of(context);
            FreenoteScope.servicesOf(context);
            return const Text('body');
          },
        ),
      ),
    );
    expect(seen, same(app));
    expect(find.text('File'), findsOneWidget);
  });
}
