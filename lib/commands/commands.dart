import 'dart:ui' show AppExitType;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../app/app_state.dart';
import '../document/document_session.dart';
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
      CommandId.cut ||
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
      CommandId.delete => s?.canDeleteSlides ?? false,
      CommandId.duplicateSlide => s?.canDuplicateSlides ?? false,
      CommandId.skipSlide => s != null && s.selection is SlideSelection,
      CommandId.zoomIn => s != null && _zoomStep(up: true) != null,
      CommandId.zoomOut => s != null && _zoomStep(up: false) != null,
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
      case CommandId.cut:
        _toFocus(CopySelectionTextIntent.cut(SelectionChangedCause.keyboard));
      case CommandId.copy:
        _toFocus(CopySelectionTextIntent.copy);
      case CommandId.paste:
        _toFocus(const PasteTextIntent(SelectionChangedCause.keyboard));
      case CommandId.selectAll:
        if (!_toFocus(
          const SelectAllTextIntent(SelectionChangedCause.keyboard),
        )) {
          final all = [for (final sl in s!.presentation.slides) sl.id];
          if (all.isNotEmpty) {
            s.select(SlideSelection(all, focus: s.focusedSlide));
          }
        }
      case CommandId.delete:
        // Backspace is also the delete-slide shortcut; in a text field it
        // must edit the text instead.
        if (_editingText) {
          _toFocus(const DeleteCharacterIntent(forward: false));
        } else {
          s!.deleteSlides();
        }
      case CommandId.newSlide:
        s!.newSlide();
      case CommandId.duplicateSlide:
        s!.duplicateSlides();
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
    }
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
      CommandId.duplicateSlide => 'Duplicate Slide',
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
      CommandId.skipSlide ||
      CommandId.toggleNavigator ||
      CommandId.toggleNotes ||
      CommandId.about => null,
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
  bool get _editingText {
    final context = primaryFocus?.context;
    return context != null &&
        context.findAncestorWidgetOfExactType<EditableText>() != null;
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
