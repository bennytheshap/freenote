import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/commands/commands.dart';
import 'package:freenote/document/mac_atomic_writer.dart';
import 'package:freenote/shell/plain_shell.dart';
import 'package:freenote/shell/toolbar.dart';
import 'package:integration_test/integration_test.dart';
import 'package:macos_ui/macos_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../test/support/fakes.dart';
import 'support/harness.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late Directory support;
  late FakeFileDialogs dialogs;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    tmp = Directory.systemTemp.createTempSync('freenote_flow');
    support = Directory(p.join(tmp.path, 'support'))..createSync();
    dialogs = FakeFileDialogs();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  testWidgets('new → edit → save → close → reopen from recents', (t) async {
    final file = p.join(tmp.path, 'Talk.freenote');
    dialogs.saveAnswers.add(file);
    final state = await launch(t, support: support, dialogs: dialogs);

    expect(find.text('New'), findsOneWidget);
    await t.tap(find.text('New'));
    await t.pump(const Duration(milliseconds: 300));
    expect(state.session!.presentation.slides, hasLength(1));

    await chord(t, LogicalKeyboardKey.keyN, shift: true);
    await chord(t, LogicalKeyboardKey.keyN, shift: true);
    expect(state.session!.presentation.slides, hasLength(3));

    // View > Notes has no shortcut; run its command from the command table.
    FreenoteCommands(state).run(CommandId.toggleNotes);
    await t.pump(const Duration(milliseconds: 300));
    final notes = find.byKey(const Key('notes'));
    expect(notes, findsOneWidget);
    await t.tap(notes);
    await t.pump(const Duration(milliseconds: 100));
    await t.enterText(
      find.descendant(of: notes, matching: find.byType(EditableText)),
      'Hello',
    );
    await t.pump(const Duration(seconds: 1));
    String notesOf(int i) =>
        state.session!.presentation.slides[i].presenterNotes?.plainText ?? '';
    expect(notesOf(2), 'Hello');

    await chord(t, LogicalKeyboardKey.keyS);
    await waitFor(t, () => File(file).existsSync() && !state.session!.isDirty);
    expect(FreenoteToolBar.titleFor(state), 'Talk');

    // Focus leaves the notes field; global shortcuts must still work.
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump(const Duration(milliseconds: 100));
    await chord(t, LogicalKeyboardKey.keyZ);
    expect(notesOf(2), '');
    expect(FreenoteToolBar.titleFor(state), 'Talk — Edited');
    await chord(t, LogicalKeyboardKey.keyZ, shift: true);
    expect(notesOf(2), 'Hello');

    // Redo returns to the saved content; save again so close is silent.
    await chord(t, LogicalKeyboardKey.keyS);
    await waitFor(t, () => !state.session!.isDirty);
    await chord(t, LogicalKeyboardKey.keyW);
    await waitFor(t, () => state.session == null);
    expect(find.text('Talk'), findsOneWidget); // listed under Recent

    await t.tap(find.text('Talk'));
    await waitFor(t, () => state.session != null);
    expect(state.session!.presentation.slides, hasLength(3));
    expect(notesOf(2), 'Hello');
    state.dispose();
  });

  testWidgets('crash recovery reopens an unsaved deck', (t) async {
    final first = await launch(t, support: support, dialogs: dialogs);
    await t.tap(find.text('New'));
    await t.pump(const Duration(milliseconds: 300));
    await chord(t, LogicalKeyboardKey.keyN, shift: true);
    expect(first.session!.presentation.slides, hasLength(2));
    // Let the autosaver write the recovery file.
    final recovery = Directory(p.join(support.path, 'Autosave'));
    await waitFor(
      t,
      () =>
          recovery.existsSync() &&
          recovery.listSync().any((e) => e.path.endsWith('.freenote')),
    );

    // "Crash": throw the running app away without any quit flow, and start
    // again from scratch with the same support directory.
    await t.pumpWidget(const SizedBox.shrink());
    // Its timers (autosave) must not outlive it into the relaunch.
    first.dispose();
    final second = await launch(t, support: support, dialogs: dialogs);
    expect(second.session, isNotNull);
    expect(second.session!.presentation.slides, hasLength(2));
    expect(FreenoteToolBar.titleFor(second), 'Untitled — Edited');
    expect(
      defaultTargetPlatform == TargetPlatform.macOS
          ? find.byType(MacosWindow)
          : find.byType(PlainToolbar),
      findsWidgets,
    );
    second.dispose();
  });

  testWidgets(
    'the native writer creates, replaces and reports errors',
    (t) async {
      // Must reach the Runner's channel: no fallback to the Dart writer.
      final writer = MacAtomicWriter(
        fallback: (_, _) => throw StateError('native writer not registered'),
      );
      final path = p.join(tmp.path, 'w.freenote');
      await writer.write(path, Uint8List.fromList([1, 2, 3]));
      expect(File(path).readAsBytesSync(), [1, 2, 3]);
      await writer.write(path, Uint8List.fromList([4, 5]));
      expect(File(path).readAsBytesSync(), [4, 5]);
      // Nothing is left beside the file.
      expect(tmp.listSync().map((e) => p.basename(e.path)).toSet(), {
        'support',
        'w.freenote',
      });
      await expectLater(
        writer.write(p.join(tmp.path, 'missing', 'w.freenote'), Uint8List(1)),
        throwsA(isA<FileSystemException>()),
      );
    },
    // macOS only: the channel is registered only by the macOS Runner;
    // Windows and Linux use the Dart writer, covered by freenote_core's
    // atomic_write_test. (testWidgets' skip takes no reason string.)
    skip: !Platform.isMacOS,
  );
}
