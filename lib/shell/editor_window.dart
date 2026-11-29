import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart' show MacosTheme;

import '../app/scope.dart';
import 'canvas/canvas_viewport.dart';
import 'inspector/inspector.dart';
import 'navigator/slide_navigator.dart';
import 'notes/notes_pane.dart';
import 'window_shell.dart';

const double _kNotesDefaultHeight = 140;
const double _kNotesMinHeight = 80;
const double _kNotesDividerHeight = 7;

/// The Keynote-style document window: navigator on the left, canvas in the
/// middle with the notes pane below it, inspector on the right.
///
/// Chooses [MacosShell] on macOS and [PlainShell] elsewhere via [shellFor];
/// pass [shell] to override in tests.
class EditorWindow extends StatelessWidget {
  const EditorWindow({super.key, this.shell});

  final WindowShell? shell;

  @override
  Widget build(BuildContext context) {
    final app = FreenoteScope.of(context);
    final chosen = shell ?? shellFor(defaultTargetPlatform);
    return chosen.build(
      context,
      ShellParts(
        navigator: const SlideNavigator(),
        canvasColumn: const _ContentColumn(),
        inspector: const Inspector(),
        panels: app.panels,
        title: documentTitleFor(app),
        toolbar: buildToolbarEntries(app),
      ),
    );
  }
}

/// Canvas on top, notes below behind a draggable divider.
class _ContentColumn extends StatefulWidget {
  const _ContentColumn();

  @override
  State<_ContentColumn> createState() => _ContentColumnState();
}

class _ContentColumnState extends State<_ContentColumn> {
  double _notesHeight = _kNotesDefaultHeight;

  @override
  Widget build(BuildContext context) {
    final showNotes = FreenoteScope.of(context).panels.notes;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxNotes = math.max(_kNotesMinHeight, constraints.maxHeight / 2);
        final notes = _notesHeight.clamp(_kNotesMinHeight, maxNotes).toDouble();
        return Column(
          key: const Key('content_column'),
          children: [
            const Expanded(child: CanvasViewport()),
            if (showNotes) ...[
              MouseRegion(
                cursor: SystemMouseCursors.resizeRow,
                child: GestureDetector(
                  key: const Key('notes_divider'),
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: (d) => setState(() {
                    _notesHeight = (notes - d.delta.dy)
                        .clamp(_kNotesMinHeight, maxNotes)
                        .toDouble();
                  }),
                  child: SizedBox(
                    height: _kNotesDividerHeight,
                    child: Center(
                      child: ColoredBox(
                        color: MacosTheme.of(context).dividerColor,
                        child: const SizedBox(
                          height: 1,
                          width: double.infinity,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: notes, child: const NotesPane()),
            ],
          ],
        );
      },
    );
  }
}
