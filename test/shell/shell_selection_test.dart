import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/shell/toolbar.dart';
import 'package:freenote/shell/window_shell.dart';

void main() {
  test('shellFor picks MacosShell on macOS and PlainShell elsewhere', () {
    expect(shellFor(TargetPlatform.macOS), isA<MacosShell>());
    expect(shellFor(TargetPlatform.linux), isA<PlainShell>());
    expect(shellFor(TargetPlatform.windows), isA<PlainShell>());
  });

  test('toolbar entries are defined once and identical for both shells', () {
    final s = DocumentSession.untitled();
    final app = AppState.forTest(s);
    final entries = buildToolbarEntries(app);
    final macActions = FreenoteToolBar(app: app).actions!;

    // Every entry produces one toolbar item on macOS.
    expect(macActions.length, entries.length);
    final labels = [
      for (final e in entries)
        if (e.label.isNotEmpty) e.label,
    ];
    expect(labels, ['View', 'Zoom', 'Add Slide', 'Text', 'Shape', 'Image']);
    expect(entries.where((e) => e.kind == ToolbarKind.spacer), hasLength(1));
    expect(
      entries.where((e) => e.kind == ToolbarKind.modeToggle),
      hasLength(1),
    );
  });
}
