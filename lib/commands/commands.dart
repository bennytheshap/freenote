import 'dart:ui' show AppExitType;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../app/app_state.dart';
import '../canvas/text_edit/rich_buffer.dart';
import '../document/document_session.dart';
import '../document/object_commands.dart';
import '../document/selection.dart';
import '../document/slide_commands.dart';

enum CommandId {
  newDocument,
  open,
  close,
  save,
  duplicate,
  saveAs,
  undo,
  redo,
  cut,
  copy,
  paste,
  delete,
  selectAll,
  newSlide,
  duplicateSlide,
  skipSlide,
  toggleNavigator,
  toggleInspector,
  toggleNotes,
  toggleToolbar,
  zoomIn,
  zoomOut,
  actualSize,
  zoomToFit,
  minimize,
  about,
  quit,
  insertText,
  insertImage,
  group,
  ungroup,
  lock,
  unlock,
  bringToFront,
  bringForward,
  sendBackward,
  sendToBack,
  bold,
  italic,
  underline,
}

/// The single table behind menus, shortcuts and toolbar buttons: what each
/// command is called, when it is enabled, and what it does.
final class FreenoteCommands {
  FreenoteCommands(this.app);

  final AppState app;

  bool isEnabled(CommandId id) {
    final s = app.session;
    // Nothing may change the document behind an alert or sheet, and no
    // second flow may start while one runs. Quit has its own guard.
    if (app.modalOpen && id != CommandId.quit) return false;
    final idle = !app.busy;
    return switch (id) {
      CommandId.newDocument || CommandId.open => idle,
      CommandId.quit => true,
      // The native menu's About panel stands in on macOS (see menus.dart);
      // there is no About window of our own yet.
      CommandId.about || CommandId.minimize => false,
      CommandId.close ||
      CommandId.save ||
      CommandId.duplicate ||
      CommandId.saveAs => idle && s != null,
      CommandId.cut => s != null && !_canvasOverSlides && !_editorBlurred,
      CommandId.copy ||
      CommandId.paste ||
      CommandId.selectAll ||
      CommandId.newSlide ||
      CommandId.toggleNavigator ||
      CommandId.toggleInspector ||
      CommandId.toggleNotes ||
      CommandId.toggleToolbar ||
      CommandId.actualSize ||
      CommandId.zoomToFit => s != null,
      CommandId.undo => s?.undo.canUndo ?? false,
      CommandId.redo => s?.undo.canRedo ?? false,
      CommandId.delete =>
        s != null &&
            !_canvasOverSlides &&
            !_editorBlurred &&
            (s.selection is ObjectSelection
                ? s.hasObjectSelection
                : s.canDeleteSlides),
      CommandId.duplicateSlide =>
        s != null &&
            (s.selection is ObjectSelection
                ? !_typing && s.hasObjectSelection
                : s.canDuplicateSlides),
      CommandId.skipSlide => s != null && s.selection is SlideSelection,
      CommandId.zoomIn => s != null && _zoomStep(up: true) != null,
      CommandId.zoomOut => s != null && _zoomStep(up: false) != null,
      CommandId.insertText || CommandId.insertImage => app.canInsertObjects,
      // Object commands stand down while the user types (a canvas text
      // editor or any other text field has focus).
      CommandId.group => !_typing && (s?.canGroup ?? false),
      CommandId.ungroup => !_typing && (s?.canUngroup ?? false),
      CommandId.lock ||
      CommandId.unlock => !_typing && (s?.hasObjectSelection ?? false),
      CommandId.bringToFront ||
      CommandId.bringForward ||
      CommandId.sendBackward ||
      CommandId.sendToBack => !_typing && (s?.canReorder ?? false),
      CommandId.bold || CommandId.italic || CommandId.underline =>
        s != null && (app.textEdit != null || s.hasObjectSelection),
    };
  }

  void run(CommandId id) {
    if (!isEnabled(id)) return;
    final s = app.session;
    switch (id) {
      case CommandId.newDocument:
        app.newDocument();
      case CommandId.open:
        app.open();
      case CommandId.close:
        app.close();
      case CommandId.save:
        app.save();
      case CommandId.duplicate:
        app.duplicate();
      case CommandId.saveAs:
        app.saveAs();
      case CommandId.undo:
        // Commit text held by editors (notes, canvas text) first, so it
        // is the step undone (as one edit) rather than the change before it.
        app.editors.flushAll();
        s!.undoLast();
      case CommandId.redo:
        app.editors.flushAll();
        s!.redoLast();
      // Edit commands go to a focused text field first, then to objects
      // (an object selection, or the canvas holding focus), then slides.
      case CommandId.cut:
        const intent = CopySelectionTextIntent.cut(
          SelectionChangedCause.keyboard,
        );
        if (_editingText) {
          _toFocus(intent);
        } else if (s!.selection is ObjectSelection) {
          app.clipboard.cut(s);
        } else {
          _toFocus(intent);
        }
      case CommandId.copy:
        const intent = CopySelectionTextIntent.copy;
        if (_editingText) {
          _toFocus(intent);
        } else if (s!.selection is ObjectSelection) {
          app.clipboard.copy(s);
        } else {
          _toFocus(intent);
        }
      case CommandId.paste:
        // Like Keynote, objects paste onto the current slide even when
        // slides (not objects) are selected.
        const intent = PasteTextIntent(SelectionChangedCause.keyboard);
        if (_editingText) {
          _toFocus(intent);
        } else if (app.clipboard.hasContent && s!.focusedSlide != null) {
          app.clipboard.paste(s);
        } else {
          _toFocus(intent);
        }
      case CommandId.selectAll:
        const intent = SelectAllTextIntent(SelectionChangedCause.keyboard);
        if (_editingText) {
          _toFocus(intent);
        } else if (s!.selection is ObjectSelection || app.canvasFocused) {
          _selectAllObjects(s);
        } else if (!_toFocus(intent)) {
          final all = [for (final sl in s.presentation.slides) sl.id];
          if (all.isNotEmpty) {
            s.select(SlideSelection(all, focus: s.focusedSlide));
          }
        }
      case CommandId.delete:
        // Backspace is also the delete shortcut; in a text field it must
        // edit the text instead.
        if (_editingText) {
          _toFocus(const DeleteCharacterIntent(forward: false));
        } else if (s!.selection is ObjectSelection) {
          s.deleteObjects();
        } else {
          s.deleteSlides();
        }
      case CommandId.newSlide:
        s!.newSlide();
      case CommandId.duplicateSlide:
        if (s!.selection is ObjectSelection) {
          s.duplicateObjects();
        } else {
          s.duplicateSlides();
        }
      case CommandId.skipSlide:
        s!.toggleSkip();
      case CommandId.toggleNavigator:
        app.setPanels(app.panels.copyWith(navigator: !app.panels.navigator));
      case CommandId.toggleInspector:
        app.setPanels(app.panels.copyWith(inspector: !app.panels.inspector));
      case CommandId.toggleNotes:
        app.setPanels(app.panels.copyWith(notes: !app.panels.notes));
      case CommandId.toggleToolbar:
        app.setPanels(app.panels.copyWith(toolbar: !app.panels.toolbar));
      case CommandId.zoomIn:
        app.zoom = ZoomPercent(_zoomStep(up: true)!);
      case CommandId.zoomOut:
        app.zoom = ZoomPercent(_zoomStep(up: false)!);
      case CommandId.actualSize:
        app.zoom = const ZoomPercent(1.0);
      case CommandId.zoomToFit:
        app.zoom = const ZoomFit();
      case CommandId.minimize:
      case CommandId.about:
        break; // Never enabled: the native menu provides both on macOS.
      case CommandId.quit:
        ServicesBinding.instance.exitApplication(AppExitType.cancelable);
      case CommandId.insertText:
        // Straight into editing, the placeholder selected.
        app.requestTextEdit(s!.insertTextbox(), selectAll: true);
      case CommandId.insertImage:
        app.insertImageFromPicker();
      case CommandId.group:
        s!.groupSelected();
      case CommandId.ungroup:
        s!.ungroupSelected();
      case CommandId.lock:
        s!.setLocked(true);
      case CommandId.unlock:
        s!.setLocked(false);
      case CommandId.bringToFront:
        s!.bringToFront();
      case CommandId.bringForward:
        s!.bringForward();
      case CommandId.sendBackward:
        s!.sendBackward();
      case CommandId.sendToBack:
        s!.sendToBack();
      case CommandId.bold:
        _toggleStyle(
          s!,
          'Bold',
          (p) => p.bold,
          (v) => core.CharacterProperties(bold: v),
        );
      case CommandId.italic:
        _toggleStyle(
          s!,
          'Italic',
          (p) => p.italic,
          (v) => core.CharacterProperties(italic: v),
        );
      case CommandId.underline:
        _toggleStyle(
          s!,
          'Underline',
          (p) => p.underline,
          (v) => core.CharacterProperties(underline: v),
        );
    }
  }

  /// Selects every visible, known top-level object of the focused slide;
  /// does nothing when there is none.
  void _selectAllObjects(DocumentSession s) {
    final slideId = s.focusedSlide;
    final slide = s.presentation.slides
        .where((sl) => sl.id == slideId)
        .firstOrNull;
    if (slide == null) return;
    final ids = {
      for (final o in slide.contents)
        if (o.isVisible && o.object is! core.UnknownObject) o.id,
    };
    if (ids.isNotEmpty) s.select(ObjectSelection(slide.id, ids));
  }

  /// Bold, Italic, Underline: turns the property off when it is already on
  /// everywhere it applies, else on. An active text editor
  /// ([AppState.textEdit]) takes it for its selection; otherwise it applies
  /// to every run of the selected text boxes and shapes with text (inside
  /// selected groups too) as one edit labelled [label]. With focus in some
  /// other text field (the notes) it does nothing.
  void _toggleStyle(
    DocumentSession s,
    String label,
    bool? Function(core.CharacterProperties) get,
    core.CharacterProperties Function(bool) patch,
  ) {
    final editor = app.textEdit;
    if (editor != null) {
      editor.applyCharacter(patch(get(editor.selectionStyle) != true));
      return;
    }
    if (_editingText) return;
    final sel = s.selection;
    if (sel is! ObjectSelection) return;
    final texts = <core.ObjectId, core.Text>{};
    void collect(core.SlideObject o) {
      if (o.object.locked) return;
      switch (o.object) {
        case core.Textbox(:final text):
          texts[o.id] = text;
        case core.ShapeObject(:final text?):
          texts[o.id] = text;
        case core.Group(:final children):
          children.forEach(collect);
        default:
      }
    }

    for (final id in sel.objects) {
      final l = core.locateObject(s.presentation, id);
      if (l == null || l.ancestors.any((a) => a.object.locked)) continue;
      collect(l.object);
    }
    final runs = [
      for (final t in texts.values)
        for (final p in t.paragraphs)
          for (final r in p.runs)
            if (r.text.isNotEmpty) r,
    ];
    if (runs.isEmpty) return;
    final on = !runs.every((r) => get(r.properties) == true);
    final value = patch(on);
    s.setTextProps(label, texts.keys.toSet(), (o) {
      final t = texts[o.id];
      if (t == null) return const {};
      final b = RichBuffer.fromText(t)..applyCharacter(0, 1 << 30, value);
      return {core.Prop.text: b.toText().toJson()};
    });
  }

  String label(CommandId id) {
    final s = app.session;
    final p = app.panels;
    String showHide(bool on, String what) => '${on ? 'Hide' : 'Show'} $what';
    return switch (id) {
      CommandId.newDocument => 'New',
      CommandId.open => 'Open…',
      CommandId.close => 'Close',
      CommandId.save => 'Save',
      CommandId.duplicate => 'Duplicate',
      CommandId.saveAs => 'Save As…',
      CommandId.undo => _withLabel('Undo', s?.undo.undoLabel),
      CommandId.redo => _withLabel('Redo', s?.undo.redoLabel),
      CommandId.cut => 'Cut',
      CommandId.copy => 'Copy',
      CommandId.paste => 'Paste',
      CommandId.delete => 'Delete',
      CommandId.selectAll => 'Select All',
      CommandId.newSlide => 'New Slide',
      CommandId.duplicateSlide =>
        s?.selection is ObjectSelection ? 'Duplicate' : 'Duplicate Slide',
      CommandId.skipSlide => _allSkipped(s) ? "Don't Skip Slide" : 'Skip Slide',
      CommandId.toggleNavigator => showHide(p.navigator, 'Navigator'),
      CommandId.toggleInspector => showHide(p.inspector, 'Inspector'),
      CommandId.toggleNotes => showHide(p.notes, 'Presenter Notes'),
      CommandId.toggleToolbar => showHide(p.toolbar, 'Toolbar'),
      CommandId.zoomIn => 'Zoom In',
      CommandId.zoomOut => 'Zoom Out',
      CommandId.actualSize => 'Actual Size',
      CommandId.zoomToFit => 'Zoom to Fit',
      CommandId.minimize => 'Minimize',
      CommandId.about => 'About Freenote',
      CommandId.quit => 'Quit Freenote',
      CommandId.insertText => 'Text Box',
      CommandId.insertImage => 'Image…',
      CommandId.group => 'Group',
      CommandId.ungroup => 'Ungroup',
      CommandId.lock => 'Lock',
      CommandId.unlock => 'Unlock',
      CommandId.bringToFront => 'Bring to Front',
      CommandId.bringForward => 'Bring Forward',
      CommandId.sendBackward => 'Send Backward',
      CommandId.sendToBack => 'Send to Back',
      CommandId.bold => 'Bold',
      CommandId.italic => 'Italic',
      CommandId.underline => 'Underline',
    };
  }

  /// Whether a toggle is on; null for commands that are not toggles.
  bool? isChecked(CommandId id) => switch (id) {
    CommandId.toggleNavigator => app.panels.navigator,
    CommandId.toggleInspector => app.panels.inspector,
    CommandId.toggleNotes => app.panels.notes,
    CommandId.toggleToolbar => app.panels.toolbar,
    _ => null,
  };

  SingleActivator? shortcut(CommandId id, TargetPlatform platform) {
    final mac = platform == TargetPlatform.macOS;
    SingleActivator cmd(
      LogicalKeyboardKey key, {
      bool shift = false,
      bool alt = false,
    }) =>
        SingleActivator(key, meta: mac, control: !mac, shift: shift, alt: alt);
    return switch (id) {
      CommandId.newDocument => cmd(LogicalKeyboardKey.keyN),
      CommandId.open => cmd(LogicalKeyboardKey.keyO),
      CommandId.close => cmd(LogicalKeyboardKey.keyW),
      CommandId.save => cmd(LogicalKeyboardKey.keyS),
      CommandId.duplicate => cmd(LogicalKeyboardKey.keyS, shift: true),
      CommandId.saveAs => cmd(LogicalKeyboardKey.keyS, shift: true, alt: true),
      CommandId.undo => cmd(LogicalKeyboardKey.keyZ),
      CommandId.redo => cmd(LogicalKeyboardKey.keyZ, shift: true),
      CommandId.cut => cmd(LogicalKeyboardKey.keyX),
      CommandId.copy => cmd(LogicalKeyboardKey.keyC),
      CommandId.paste => cmd(LogicalKeyboardKey.keyV),
      CommandId.delete => const SingleActivator(LogicalKeyboardKey.backspace),
      CommandId.selectAll => cmd(LogicalKeyboardKey.keyA),
      CommandId.newSlide => cmd(LogicalKeyboardKey.keyN, shift: true),
      CommandId.duplicateSlide => cmd(LogicalKeyboardKey.keyD),
      CommandId.toggleInspector => cmd(LogicalKeyboardKey.keyI, alt: true),
      CommandId.toggleToolbar => cmd(LogicalKeyboardKey.keyT, alt: true),
      CommandId.zoomIn => cmd(LogicalKeyboardKey.period, shift: true),
      CommandId.zoomOut => cmd(LogicalKeyboardKey.comma, shift: true),
      CommandId.actualSize => cmd(LogicalKeyboardKey.digit0),
      CommandId.zoomToFit => cmd(LogicalKeyboardKey.digit0, shift: true),
      CommandId.minimize => cmd(LogicalKeyboardKey.keyM),
      CommandId.quit => cmd(LogicalKeyboardKey.keyQ),
      CommandId.group => cmd(LogicalKeyboardKey.keyG, alt: true),
      CommandId.ungroup => cmd(LogicalKeyboardKey.keyG, alt: true, shift: true),
      CommandId.lock => cmd(LogicalKeyboardKey.keyL),
      CommandId.unlock => cmd(LogicalKeyboardKey.keyL, alt: true),
      CommandId.bringToFront => cmd(LogicalKeyboardKey.keyF, shift: true),
      CommandId.sendToBack => cmd(LogicalKeyboardKey.keyB, shift: true),
      CommandId.bringForward => cmd(LogicalKeyboardKey.keyF, alt: true),
      CommandId.sendBackward => cmd(LogicalKeyboardKey.keyB, alt: true),
      CommandId.bold => cmd(LogicalKeyboardKey.keyB),
      CommandId.italic => cmd(LogicalKeyboardKey.keyI),
      CommandId.underline => cmd(LogicalKeyboardKey.keyU),
      CommandId.skipSlide ||
      CommandId.toggleNavigator ||
      CommandId.toggleNotes ||
      CommandId.about ||
      CommandId.insertText ||
      CommandId.insertImage => null,
    };
  }

  static String _withLabel(String verb, String? what) =>
      what == null ? verb : '$verb $what';

  bool _allSkipped(DocumentSession? session) {
    if (session == null) return false;
    final sel = session.selection;
    if (sel is! SlideSelection) return false;
    final chosen = [
      for (final sl in session.presentation.slides)
        if (sel.slides.contains(sl.id)) sl,
    ];
    return chosen.isNotEmpty && chosen.every((sl) => sl.isSkipped);
  }

  /// The next [kZoomLevels] value above (or below) the current scale, or
  /// null at the end of the range.
  double? _zoomStep({required bool up}) {
    final z = app.zoom;
    final now = z is ZoomPercent ? z.scale : app.fitScale;
    const eps = 1e-9;
    if (up) {
      return kZoomLevels.where((l) => l > now + eps).firstOrNull;
    }
    return kZoomLevels.where((l) => l < now - eps).lastOrNull;
  }

  /// Whether keyboard focus is in an editable text field.
  /// The canvas holds focus (no text field inside it) while slides, not
  /// objects, are selected: Delete and Cut then do nothing, as in Keynote,
  /// rather than act on slides the user is not looking at.
  bool get _canvasOverSlides =>
      app.canvasFocused &&
      app.session?.selection is SlideSelection &&
      !_editingText;

  /// A canvas text editor is open while focus is on some other control
  /// (not a text field): Delete and Cut must not act on the edited object.
  bool get _editorBlurred => app.textEdit != null && !_editingText;

  /// A canvas text editor is open or a text field has focus.
  bool get _typing => app.textEdit != null || _editingText;

  bool get _editingText {
    final context = primaryFocus?.context;
    if (context == null) return false;
    try {
      return context.findAncestorWidgetOfExactType<EditableText>() != null;
    } on FlutterError {
      // The focused element is being deactivated (menus asking isEnabled
      // mid-rebuild): it is no text field anyone is typing in.
      return false;
    }
  }

  /// Sends [intent] to the focused widget; false if nothing there handles it.
  bool _toFocus(Intent intent) {
    final context = primaryFocus?.context;
    if (context == null) return false;
    final handler = Actions.handler(context, intent);
    if (handler == null) return false;
    handler();
    return true;
  }
}
