import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/theme.dart';
import 'package:freenote/canvas/text_edit/text_edit_handle.dart';
import 'package:freenote/commands/commands.dart';
import 'package:freenote/commands/menus.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote_core/freenote_core.dart' as core;
import 'package:macos_ui/macos_ui.dart';

import '../support/presentations.dart';

/// Two slides: `s1` is [samplePresentation]'s slide, `s2` is empty.
DocumentSession sample() => sessionWith(
  core.Presentation(
    slides: [
      samplePresentation().slides.single,
      core.Slide(id: 's2'),
    ],
  ),
);

List<core.SlideObject> on(DocumentSession s, String slide) =>
    s.presentation.slides.firstWhere((sl) => sl.id == slide).contents;

core.SlideObject? obj(DocumentSession s, String id) =>
    core.locateObject(s.presentation, id)?.object;

Iterable<core.TextRun> runsOf(DocumentSession s, String id) =>
    switch (obj(s, id)!.object) {
      core.Textbox(:final text) => text.paragraphs.expand((p) => p.runs),
      core.ShapeObject(:final text?) => text.paragraphs.expand((p) => p.runs),
      _ => const [],
    };

Widget harness(AppState app, TargetPlatform p, {Widget? body}) => MacosApp(
  theme: FreenoteTheme.light(),
  home: buildMenus(
    commands: FreenoteCommands(app),
    platform: p,
    child: body ?? const SizedBox.expand(),
  ),
);

void setPlatform(TargetPlatform p) {
  debugDefaultTargetPlatformOverride = p;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
}

final class FakeTextEdit implements TextEditHandle {
  final List<core.CharacterProperties> applied = [];
  core.CharacterProperties style = core.CharacterProperties(bold: true);

  @override
  Listenable? get changes => null;
  @override
  core.CharacterProperties get selectionStyle => style;
  @override
  core.ParagraphProperties get paragraphStyle => core.ParagraphProperties();
  @override
  void applyCharacter(core.CharacterProperties patch) => applied.add(patch);
  @override
  void applyParagraph(
    core.ParagraphProperties Function(core.ParagraphProperties) update,
  ) {}
}

const _objectIds = [
  CommandId.insertText,
  CommandId.insertImage,
  CommandId.group,
  CommandId.ungroup,
  CommandId.lock,
  CommandId.unlock,
  CommandId.bringToFront,
  CommandId.bringForward,
  CommandId.sendBackward,
  CommandId.sendToBack,
  CommandId.bold,
  CommandId.italic,
  CommandId.underline,
];

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter/menu'),
          (_) async => null,
        );
  });

  test('every CommandId has a label, an enablement and a shortcut entry', () {
    for (final s in [null, sample()]) {
      final c = FreenoteCommands(AppState.forTest(s));
      for (final id in CommandId.values) {
        expect(c.label(id), isNotEmpty, reason: '$id');
        c.isEnabled(id);
        for (final p in TargetPlatform.values) {
          c.shortcut(id, p);
        }
      }
    }
    for (final id in _objectIds) {
      expect(CommandId.values, contains(id));
    }
  });

  test('no two commands share a shortcut on any platform', () {
    final c = FreenoteCommands(AppState.forTest(null));
    for (final p in [TargetPlatform.macOS, TargetPlatform.linux]) {
      final seen = <String, CommandId>{};
      for (final id in CommandId.values) {
        final a = c.shortcut(id, p);
        if (a == null) continue;
        final key =
            '${a.trigger.keyId}:${a.control}:${a.alt}:${a.shift}:${a.meta}';
        expect(seen[key], isNull, reason: '$id collides with ${seen[key]}');
        seen[key] = id;
      }
    }
  });

  test('object command shortcuts (Cmd is Ctrl off macOS)', () {
    final c = FreenoteCommands(AppState.forTest(null));
    SingleActivator mac(
      LogicalKeyboardKey k, {
      bool shift = false,
      bool alt = false,
    }) => SingleActivator(k, meta: true, shift: shift, alt: alt);
    final g = LogicalKeyboardKey.keyG;
    (LogicalKeyboardKey, bool, bool, bool, bool) parts(SingleActivator? a) =>
        (a!.trigger, a.meta, a.control, a.alt, a.shift);
    expect(
      parts(c.shortcut(CommandId.group, TargetPlatform.macOS)),
      parts(mac(g, alt: true)),
    );
    expect(
      parts(c.shortcut(CommandId.ungroup, TargetPlatform.macOS)),
      parts(mac(g, alt: true, shift: true)),
    );
    expect(
      parts(c.shortcut(CommandId.group, TargetPlatform.linux)),
      parts(SingleActivator(g, control: true, alt: true)),
    );
    final expected = {
      CommandId.lock: mac(LogicalKeyboardKey.keyL),
      CommandId.unlock: mac(LogicalKeyboardKey.keyL, alt: true),
      CommandId.bringToFront: mac(LogicalKeyboardKey.keyF, shift: true),
      CommandId.sendToBack: mac(LogicalKeyboardKey.keyB, shift: true),
      CommandId.bringForward: mac(LogicalKeyboardKey.keyF, alt: true),
      CommandId.sendBackward: mac(LogicalKeyboardKey.keyB, alt: true),
      CommandId.bold: mac(LogicalKeyboardKey.keyB),
      CommandId.italic: mac(LogicalKeyboardKey.keyI),
      CommandId.underline: mac(LogicalKeyboardKey.keyU),
    };
    for (final MapEntry(:key, :value) in expected.entries) {
      final a = c.shortcut(key, TargetPlatform.macOS)!;
      expect(
        (a.trigger, a.meta, a.control, a.alt, a.shift),
        (value.trigger, value.meta, value.control, value.alt, value.shift),
        reason: '$key',
      );
    }
    expect(c.shortcut(CommandId.insertText, TargetPlatform.macOS), isNull);
    expect(c.shortcut(CommandId.insertImage, TargetPlatform.macOS), isNull);
  });

  testWidgets('group shortcut Alt+Cmd+G and ungroup Alt+Shift+Cmd+G', (
    t,
  ) async {
    setPlatform(TargetPlatform.macOS);
    final s = sample()..select(ObjectSelection('s1', {'tb', 'sh'}));
    await t.pumpWidget(harness(AppState.forTest(s), TargetPlatform.macOS));
    await t.pump();
    Future<void> chord(List<LogicalKeyboardKey> mods) async {
      for (final m in mods) {
        await t.sendKeyDownEvent(m);
      }
      await t.sendKeyDownEvent(LogicalKeyboardKey.keyG);
      await t.sendKeyUpEvent(LogicalKeyboardKey.keyG);
      for (final m in mods.reversed) {
        await t.sendKeyUpEvent(m);
      }
    }

    await chord([LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.altLeft]);
    expect(s.undo.undoLabel, 'Group');
    expect(core.locateObject(s.presentation, 'tb')!.ancestors, hasLength(1));
    await chord([
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.shiftLeft,
    ]);
    expect(s.undo.undoLabel, 'Ungroup');
  });

  test('Arrange commands are disabled without an object selection and while '
      'a modal is open', () {
    final s = sample();
    final app = AppState.forTest(s);
    final c = FreenoteCommands(app);
    const arrange = [
      CommandId.group,
      CommandId.ungroup,
      CommandId.lock,
      CommandId.unlock,
      CommandId.bringToFront,
      CommandId.bringForward,
      CommandId.sendBackward,
      CommandId.sendToBack,
      CommandId.bold,
      CommandId.italic,
      CommandId.underline,
    ];
    for (final id in arrange) {
      expect(c.isEnabled(id), isFalse, reason: '$id');
    }
    expect(c.isEnabled(CommandId.insertText), isTrue);
    expect(c.isEnabled(CommandId.insertImage), isTrue);
    s.select(ObjectSelection('s1', {'tb', 'sh', 'gr'}));
    for (final id in arrange) {
      expect(c.isEnabled(id), isTrue, reason: '$id');
    }
    app.modalShown();
    for (final id in [...arrange, CommandId.insertText]) {
      expect(c.isEnabled(id), isFalse, reason: '$id behind a modal');
    }
    app.modalHidden();
    s.select(const NoSelection());
    expect(c.isEnabled(CommandId.insertText), isFalse, reason: 'no slide');
  });

  test('arrange commands run the object commands', () {
    final s = sample()..select(ObjectSelection('s1', {'tb'}));
    final c = FreenoteCommands(AppState.forTest(s));
    c.run(CommandId.bringToFront);
    expect(on(s, 's1').last.id, 'tb');
    c.run(CommandId.sendToBack);
    expect(on(s, 's1').first.id, 'tb');
    c.run(CommandId.bringForward);
    expect(on(s, 's1')[1].id, 'tb');
    c.run(CommandId.sendBackward);
    expect(on(s, 's1').first.id, 'tb');
    c.run(CommandId.lock);
    expect(obj(s, 'tb')!.object.locked, isTrue);
    c.run(CommandId.unlock);
    expect(obj(s, 'tb')!.object.locked, isFalse);
    c.run(CommandId.insertText);
    expect(s.undo.undoLabel, 'Insert Text');
  });

  test('bold toggles every run of the selected text objects, groups '
      'included; italic and underline likewise', () {
    final s = sample()..select(ObjectSelection('s1', {'tb', 'rot'}));
    final c = FreenoteCommands(AppState.forTest(s));
    c.run(CommandId.bold); // tb is partly bold: all become bold
    expect(runsOf(s, 'tb').every((r) => r.properties.bold == true), isTrue);
    expect(runsOf(s, 'rot').every((r) => r.properties.bold == true), isTrue);
    expect(s.undo.undoLabel, 'Bold');
    c.run(CommandId.bold); // all bold: all off
    expect(runsOf(s, 'tb').every((r) => r.properties.bold == false), isTrue);
    c.run(CommandId.italic);
    c.run(CommandId.underline);
    expect(runsOf(s, 'rot').single.properties.italic, isTrue);
    expect(runsOf(s, 'rot').single.properties.underline, isTrue);
    expect(s.undo.undoLabel, 'Underline');
  });

  test('bold goes to an active text editor first', () {
    final s = sample();
    final app = AppState.forTest(s);
    final c = FreenoteCommands(app);
    final edit = FakeTextEdit();
    expect(c.isEnabled(CommandId.bold), isFalse);
    app.textEdit = edit;
    expect(c.isEnabled(CommandId.bold), isTrue);
    c.run(CommandId.bold); // selection is bold: turns it off
    expect(edit.applied.single.bold, isFalse);
    edit.style = core.CharacterProperties();
    c.run(CommandId.italic);
    expect(edit.applied.last.italic, isTrue);
  });

  group('routing', () {
    test('delete routes to objects, slides or text depending on selection '
        'and focus', () {
      final s = sample();
      final c = FreenoteCommands(AppState.forTest(s));
      s.select(ObjectSelection('s1', {'sh'}));
      expect(c.isEnabled(CommandId.delete), isTrue);
      c.run(CommandId.delete);
      expect(obj(s, 'sh'), isNull);
      expect(s.presentation.slides, hasLength(2));
      s.select(SlideSelection(['s2']));
      c.run(CommandId.delete);
      expect(s.presentation.slides, hasLength(1));
    });

    testWidgets('delete in a focused text field edits the text even with '
        'objects selected', (t) async {
      setPlatform(TargetPlatform.linux);
      final s = sample()..select(ObjectSelection('s1', {'sh'}));
      final app = AppState.forTest(s);
      final controller = TextEditingController(text: 'hello');
      final focus = FocusNode();
      addTearDown(focus.dispose);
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
      controller.selection = const TextSelection.collapsed(offset: 5);
      FreenoteCommands(app).run(CommandId.delete);
      expect(controller.text, 'hell');
      expect(obj(s, 'sh'), isNotNull);
      FreenoteCommands(app).run(CommandId.selectAll);
      expect(
        controller.selection,
        const TextSelection(baseOffset: 0, extentOffset: 4),
      );
      expect(s.selection, ObjectSelection('s1', {'sh'}));
    });

    test('select all selects objects when an object is selected, slides '
        'otherwise', () {
      final s = sample();
      final app = AppState.forTest(s);
      final c = FreenoteCommands(app);
      s.select(ObjectSelection('s1', {'sh'}));
      c.run(CommandId.selectAll);
      // Visible, known, top-level: not the hidden shape or group children.
      expect(
        s.selection,
        ObjectSelection('s1', {'tb', 'sh', 'im', 'gr', 'rot'}),
      );
      s.select(SlideSelection(['s1']));
      c.run(CommandId.selectAll);
      expect(s.selection, SlideSelection(['s1', 's2'], focus: 's1'));
      app.canvasFocused = true;
      c.run(CommandId.selectAll);
      expect(s.selection, isA<ObjectSelection>());
    });

    test('duplicate command duplicates objects when objects are selected, '
        'slide otherwise', () {
      final s = sample();
      final c = FreenoteCommands(AppState.forTest(s));
      expect(c.label(CommandId.duplicateSlide), 'Duplicate Slide');
      c.run(CommandId.duplicateSlide);
      expect(s.presentation.slides, hasLength(3));
      s.select(ObjectSelection('s1', {'sh'}));
      expect(c.label(CommandId.duplicateSlide), 'Duplicate');
      expect(c.isEnabled(CommandId.duplicateSlide), isTrue);
      final n = on(s, 's1').length;
      c.run(CommandId.duplicateSlide);
      expect(on(s, 's1'), hasLength(n + 1));
      expect(s.presentation.slides, hasLength(3));
      expect(s.undo.undoLabel, 'Duplicate');
    });

    test('copy, cut and paste use the object clipboard; paste works from a '
        'slide selection; copy of slides is a no-op', () {
      final s = sample();
      final app = AppState.forTest(s);
      final c = FreenoteCommands(app);
      c.run(CommandId.copy); // slides selected: nothing
      expect(app.clipboard.hasContent, isFalse);
      c.run(CommandId.paste);
      expect(on(s, 's2'), isEmpty);
      s.select(ObjectSelection('s1', {'sh'}));
      c.run(CommandId.copy);
      expect(app.clipboard.hasContent, isTrue);
      s.select(SlideSelection(['s2']));
      c.run(CommandId.paste);
      expect(on(s, 's2'), hasLength(1));
      expect(s.undo.undoLabel, 'Paste');
      s.select(ObjectSelection('s1', {'tb'}));
      c.run(CommandId.cut);
      expect(obj(s, 'tb'), isNull);
      expect(s.undo.undoLabel, 'Cut');
      c.run(CommandId.paste);
      expect(
        on(s, 's1').last.object,
        isA<core.Textbox>(),
        reason: 'pasted back',
      );
    });
  });

  group('menus', () {
    List<String> labelsOf(List<PlatformMenuItem> items) => [
      for (final i in items)
        if (i is PlatformMenuItemGroup) ...labelsOf(i.members) else i.label,
    ];

    PlatformMenu sub(List<PlatformMenuItem> items, String label) {
      for (final i in items) {
        if (i is PlatformMenuItemGroup) {
          for (final m in i.members) {
            if (m is PlatformMenu && m.label == label) return m;
          }
        }
      }
      throw StateError('no $label');
    }

    testWidgets('Insert and Arrange menus exist on macOS and in-window menu, '
        'with shape and align submenus', (t) async {
      setPlatform(TargetPlatform.macOS);
      final s = sample();
      await t.pumpWidget(harness(AppState.forTest(s), TargetPlatform.macOS));
      final bar = t.widget<PlatformMenuBar>(find.byType(PlatformMenuBar));
      final tops = [for (final m in bar.menus) m.label];
      expect(
        tops,
        containsAllInOrder(['Edit', 'Slide', 'Insert', 'Arrange', 'View']),
      );
      expect(tops.indexOf('View'), tops.indexOf('Arrange') + 1);
      expect(tops.indexOf('Insert'), tops.indexOf('Slide') + 1);
      final insert = bar.menus.firstWhere((m) => m.label == 'Insert');
      final arrange = bar.menus.firstWhere((m) => m.label == 'Arrange');
      final insertItems = (insert as PlatformMenu).menus;
      expect(labelsOf(insertItems), ['Text Box', 'Image…', 'Shape']);
      expect(labelsOf(sub(insertItems, 'Shape').menus), [
        'Rectangle',
        'Rounded Rectangle',
        'Ellipse',
        'Triangle',
        'Arrow',
        'Star',
        'Line',
      ]);
      final arrangeItems = (arrange as PlatformMenu).menus;
      expect(arrangeItems, hasLength(4), reason: 'three dividers');
      expect(labelsOf(arrangeItems), [
        'Bring to Front',
        'Bring Forward',
        'Send Backward',
        'Send to Back',
        'Group',
        'Ungroup',
        'Lock',
        'Unlock',
        'Align Objects',
        'Distribute Objects',
      ]);
      expect(labelsOf(sub(arrangeItems, 'Align Objects').menus), [
        'Left',
        'Center',
        'Right',
        'Top',
        'Middle',
        'Bottom',
      ]);
      expect(labelsOf(sub(arrangeItems, 'Distribute Objects').menus), [
        'Horizontally',
        'Vertically',
      ]);
      // Nothing selected: arrange items are off, Insert items are on.
      final group = (arrangeItems[1] as PlatformMenuItemGroup).members.first;
      expect(group.label, 'Group');
      expect(group.onSelected, isNull);
      final star =
          (sub(insertItems, 'Shape').menus.single as PlatformMenuItemGroup)
              .members
              .firstWhere((m) => m.label == 'Star');
      star.onSelected!();
      expect(on(s, 's1').last.object, isA<core.ShapeObject>());
      await t.pump();
      final fresh = t.widget<PlatformMenuBar>(find.byType(PlatformMenuBar));
      final arrangeNow = (fresh.menus.firstWhere(
        (m) => m.label == 'Arrange',
      ) as PlatformMenu).menus;
      final left =
          (sub(arrangeNow, 'Align Objects').menus.single
                  as PlatformMenuItemGroup)
              .members
              .first;
      expect(left.onSelected, isNotNull, reason: 'the star is selected');

      // In-window bar.
      setPlatform(TargetPlatform.linux);
      final s2 = sample();
      await t.pumpWidget(harness(AppState.forTest(s2), TargetPlatform.linux));
      expect(find.text('Insert'), findsOneWidget);
      expect(find.text('Arrange'), findsOneWidget);
      expect(
        t.getTopLeft(find.text('Insert')).dx,
        lessThan(t.getTopLeft(find.text('Arrange')).dx),
      );
      expect(
        t.getTopLeft(find.text('Arrange')).dx,
        lessThan(t.getTopLeft(find.text('View')).dx),
      );
      await t.tap(find.text('Insert'));
      await t.pumpAndSettle();
      expect(find.text('Text Box'), findsOneWidget);
      await t.tap(find.text('Shape'));
      await t.pumpAndSettle();
      await t.tap(find.text('Ellipse'));
      await t.pumpAndSettle();
      final added = on(s2, 's1').last.object as core.ShapeObject;
      expect(added.path.preset, 'ellipse');
      expect(find.text('Text Box'), findsNothing, reason: 'menu closed');

      await t.tap(find.text('Arrange'));
      await t.pumpAndSettle();
      expect(find.text('Ctrl+Alt+G'), findsOneWidget);
      await t.tap(find.text('Align Objects'));
      await t.pumpAndSettle();
      await t.tap(find.text('Left'));
      await t.pumpAndSettle();
      expect(s2.undo.undoLabel, 'Align Objects');
    });
  });
}
