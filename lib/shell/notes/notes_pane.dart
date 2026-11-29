import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart';
import 'package:macos_ui/macos_ui.dart';

import '../../app/app_state.dart';
import '../../app/editor_flush.dart';
import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../document/document_session.dart';
import '../../document/slide_commands.dart';

/// How long after the last keystroke typed notes are written to the document.
const Duration kNotesIdleCommit = Duration(milliseconds: 750);

/// The key the notes pane registers its flusher under in [EditorFlush].
const kNotesEditorKey = 'notes';

/// The presenter-notes editor for the focused slide.
///
/// Typing is held in the text field and committed as one undoable
/// `setNotes` call after an idle pause, on focus loss, when the focused slide
/// changes, on [EditorFlush.flushAll] (registered as [kNotesEditorKey]),
/// and when the pane is disposed.
class NotesPane extends StatefulWidget {
  const NotesPane({super.key = const Key('notes')});

  @override
  State<NotesPane> createState() => _NotesPaneState();
}

class _NotesPaneState extends State<NotesPane> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  Timer? _timer;

  AppState? _app;
  EditorFlush? _editors;
  DocumentSession? _session;
  ObjectId? _slide;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = _app = FreenoteScope.of(context);
    if (!identical(_editors, app.editors)) {
      _editors?.unregister(kNotesEditorKey, ifCurrent: _commit);
      _editors = app.editors..register(kNotesEditorKey, _commit);
    }
    final session = app.session;
    final slide = session?.focusedSlide;
    if (!identical(session, _session) || slide != _slide) {
      // Text typed for the previous slide belongs to it.
      _commit(defer: true);
      _session = session;
      _slide = slide;
      _show(_stored());
    } else if (!_dirty) {
      _show(_stored());
    }
  }

  @override
  void dispose() {
    _commit(defer: true);
    _timer?.cancel();
    _editors?.unregister(kNotesEditorKey, ifCurrent: _commit);
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  String _stored() {
    final id = _slide;
    if (id == null) return '';
    for (final s in _session!.presentation.slides) {
      if (s.id == id) return s.presenterNotes?.plainText ?? '';
    }
    return '';
  }

  void _show(String value) {
    if (_text.text == value) return;
    _text.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  void _onFocus() {
    if (!_focus.hasFocus) _commit();
  }

  void _onChanged(String _) {
    _dirty = true;
    _timer?.cancel();
    _timer = Timer(kNotesIdleCommit, _commit);
  }

  /// Writes uncommitted text to the slide it was typed for. Safe to call at
  /// any time: with nothing typed, no slide, or a replaced session.
  ///
  /// While the framework is building or unmounting ([defer]), the document
  /// cannot notify its listeners, so the write moves to a microtask; the text,
  /// slide and session are captured now.
  void _commit({bool defer = false}) {
    _timer?.cancel();
    _timer = null;
    if (!_dirty) return;
    _dirty = false;
    final session = _session;
    final slide = _slide;
    final app = _app;
    if (session == null || slide == null || app == null) return;
    final text = _text.text;
    void write() {
      // The window may have swapped (and disposed) the session meanwhile.
      if (!identical(session, app.session)) return;
      if (!session.presentation.slides.any((s) => s.id == slide)) return;
      session.setNotes(slide, text);
    }

    if (defer) {
      scheduleMicrotask(write);
    } else {
      write();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = MacosTheme.of(context);
    const base = TextStyle(
      fontFamily: FreenoteTheme.fontFamily,
      fontSize: 14,
      color: MacosColors.labelColor,
    );
    return ColoredBox(
      color: theme.canvasColor,
      child: MacosTextField.borderless(
        controller: _text,
        focusNode: _focus,
        placeholder: 'Click to add notes',
        placeholderStyle: base.copyWith(
          color: MacosColors.placeholderTextColor,
        ),
        style: base,
        maxLines: null,
        expands: true,
        textAlignVertical: TextAlignVertical.top,
        padding: const EdgeInsets.all(12),
        enabled: _slide != null,
        onChanged: _onChanged,
      ),
    );
  }
}
