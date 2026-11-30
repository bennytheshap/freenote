import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../document/document_session.dart';
import '../../document/object_commands.dart';
import '../../document/selection.dart';
import '../geometry_math.dart';
import '../text_style.dart';
import 'rich_buffer.dart';
import 'rich_text_controller.dart';
import 'text_edit_handle.dart';

/// The undo label of a text editing commit.
const kEditTextLabel = 'Edit Text';

/// The key the canvas text editor registers under in `EditorFlush`.
const kCanvasTextEditorKey = 'canvas_text';

/// One in-place text editing session on a text box or shape: its
/// [controller] and [focusNode], and the rules for writing the result back.
///
/// [commit] writes the text as ONE `Edit Text` edit (with the new height of
/// an auto-growing text box and its enclosing groups refitted), and nothing
/// when the text is unchanged. With `ending: true` a text box whose text is
/// empty is deleted in that same edit instead, unless it is a layout
/// placeholder (which stays, with its styled empty paragraph, so its prompt
/// returns). A box is never deleted for any other reason (a just-inserted
/// 'Text' placeholder stays).
///
/// While the user has uncommitted changes they win over changes arriving
/// in the store ([syncFromStore] keeps them; the next commit overwrites);
/// otherwise the editor follows the store (e.g. after flush + undo).
final class TextEditSession implements TextEditHandle {
  TextEditSession({
    required this.session,
    required this.object,
    required this.slide,
  }) {
    final o = _locate()!;
    isTextbox = o is core.Textbox;
    _baseline = _display(o);
    controller = RichTextController(
      _baseline,
      initialTypingStyle: _paragraphStyleFor(_baseline),
    );
  }

  /// The stylesheet's character properties for an empty text's paragraph
  /// style, so the first character typed matches the placeholder's theme.
  core.CharacterProperties? _paragraphStyleFor(core.Text text) {
    if (text.plainText.isNotEmpty || text.paragraphs.isEmpty) return null;
    final name = text.paragraphs.first.properties.styleName;
    if (name == null) return null;
    return session.presentation.stylesheet.paragraphStyle(name)?.character;
  }

  /// Whether the edited text box is a layout placeholder (never deleted when
  /// emptied).
  bool get isPlaceholder =>
      core.locateObject(session.presentation, object)?.object.sourceKind ==
      core.SourceKind.placeholder;

  /// Whether the edited text box shrinks its text to fit.
  bool get shrinkToFit => switch (_locate()) {
    core.Textbox(:final shrinkToFit) => shrinkToFit,
    _ => false,
  };

  final DocumentSession session;
  final core.ObjectId object;
  final core.ObjectId slide;

  late final bool isTextbox;
  late final RichTextController controller;
  final FocusNode focusNode = FocusNode(debugLabel: 'canvas text editor');

  late core.Text _baseline;
  bool _closed = false;

  /// The session has ended (committed or discarded); nothing more is
  /// written.
  bool get closed => _closed;

  /// The editor holds changes not yet written to the store.
  bool get dirty => controller.toText() != _baseline;

  /// The edited object, or null once it is gone (or no longer text-capable).
  core.CanvasObject? _locate() {
    final l = core.locateObject(session.presentation, object);
    if (l == null || l.slide?.id != slide) return null;
    final o = l.object.object;
    return o is core.Textbox || o is core.ShapeObject ? o : null;
  }

  /// Whether the object still exists on its slide.
  bool get alive => _locate() != null;

  /// What the editor shows for [o]: its text, or for a shape without text
  /// an empty centred paragraph; normalised as the editor's own output is
  /// (equal adjacent runs merged, empty runs dropped), so text that only
  /// differs in run boundaries does not count as a change.
  static core.Text _display(core.CanvasObject o) =>
      RichBuffer.fromText(_raw(o)).toText();

  static core.Text _raw(core.CanvasObject o) => switch (o) {
    core.Textbox(:final text) => text,
    core.ShapeObject(:final text?) => text,
    _ => core.Text([
      core.Paragraph(
        core.ParagraphProperties(alignment: core.ParagraphAlignment.center),
        const [],
      ),
    ]),
  };

  /// The object's geometry with the live height of an auto-growing text
  /// box; null once the object is gone.
  core.Geometry? get liveGeometry {
    final o = _locate();
    if (o == null) return null;
    final g = o.geometry;
    if (o is! core.Textbox || !o.autoGrow) return g;
    final h = _grownHeight(g.size.width);
    if (!h.isFinite) return g;
    return core.Geometry(
      position: g.position,
      size: (width: g.size.width, height: h),
      rotation: g.rotation,
      flipHorizontal: g.flipHorizontal,
      flipVertical: g.flipVertical,
      positionUnknown: g.positionUnknown,
      sizeUnknown: g.sizeUnknown,
      unknown: g.unknown,
    );
  }

  double _grownHeight(double width) =>
      math.max(measureTextHeight(controller.toText(), width), kMinObjectSize);

  /// Follows a store change to the object's text when nothing is typed (and
  /// no IME composition runs); keeps the typed text otherwise.
  void syncFromStore() {
    if (_closed) return;
    final o = _locate();
    if (o == null) return;
    final stored = _display(o);
    if (stored == _baseline) return;
    if (dirty || controller.value.composing.isValid) return;
    _baseline = stored;
    controller.load(stored);
  }

  /// Writes the editor's text to the object (see the class comment). Safe
  /// to call repeatedly: an unchanged text writes nothing. With [ending] the
  /// session is closed afterwards.
  void commit({bool ending = false}) {
    if (_closed) return;
    if (ending) _closed = true;
    final o = _locate();
    if (o == null) return;
    final text = controller.toText();
    if (ending &&
        o is core.Textbox &&
        text.plainText.isEmpty &&
        !isPlaceholder) {
      _delete();
      return;
    }
    final props = <String, Object?>{};
    final stored = switch (o) {
      core.Textbox(:final text) => text,
      core.ShapeObject(:final text) => text,
      _ => null,
    };
    final empty = text.plainText.isEmpty;
    final changed = o is core.ShapeObject && empty
        ? stored != null && stored.plainText.isNotEmpty
        : text !=
              (stored == null ? null : RichBuffer.fromText(stored).toText());
    core.Geometry? grown;
    if (changed) {
      props[core.Prop.text] = o is core.ShapeObject && empty
          ? null
          : text.toJson();
      if (o is core.Textbox && o.autoGrow) {
        final g = o.geometry;
        final h = _grownHeight(g.size.width);
        if (h.isFinite && (h - g.size.height).abs() > 1e-9) {
          grown = liveGeometry;
        }
      }
    }
    _baseline = text;
    if (props.isEmpty) return;
    try {
      session.setPropsAndGeometry(
        kEditTextLabel,
        object,
        props,
        geometry: grown,
      );
    } on ArgumentError {
      // Nothing was written.
    }
  }

  /// Deletes the (empty) text box as the `Edit Text` step, keeping any
  /// selection the user has made meanwhile.
  void _delete() {
    final keep = session.selection;
    session.select(ObjectSelection(slide, {object}));
    session.deleteObjects(label: kEditTextLabel);
    if (keep is ObjectSelection &&
        !(keep.objects.length == 1 && keep.objects.contains(object))) {
      final rest = {
        for (final id in keep.objects)
          if (id != object &&
              core.locateObject(session.presentation, id) != null)
            id,
      };
      session.select(
        rest.isEmpty
            ? SlideSelection([keep.slide])
            : ObjectSelection(keep.slide, rest),
      );
    } else if (keep is SlideSelection) {
      session.select(keep);
    }
  }

  /// [commit] (ending) later, in a microtask, then [dispose]: for when the
  /// editor goes away while the tree is locked (build, unmount). The write
  /// is skipped if [stillCurrent] says the document session was replaced,
  /// and when the object is gone. The caller must not dispose this.
  void commitLater(bool Function() stillCurrent) {
    scheduleMicrotask(() {
      if (stillCurrent()) commit(ending: true);
      _closed = true;
      // The editor widget may hold the controller until the next frame.
      WidgetsBinding.instance.addPostFrameCallback((_) => dispose());
      WidgetsBinding.instance.ensureVisualUpdate();
    });
  }

  /// Closes without writing.
  void discard() => _closed = true;

  // ---------------------------------------------------------- TextEditHandle

  @override
  Listenable get changes => controller;

  @override
  core.CharacterProperties get selectionStyle => controller.selectionStyle;

  @override
  core.ParagraphProperties get paragraphStyle => controller.paragraphStyle;

  @override
  void applyCharacter(core.CharacterProperties patch) {
    if (_closed) return;
    controller.applyCharacter(patch);
    _afterFormat();
  }

  @override
  void applyParagraph(
    core.ParagraphProperties Function(core.ParagraphProperties) update,
  ) {
    if (_closed) return;
    controller.applyParagraph(update);
    _afterFormat();
  }

  /// A format change made from outside the editor (the inspector) is
  /// committed at once: no focus loss will commit it later.
  void _afterFormat() {
    if (!focusNode.hasFocus) commit();
  }

  bool _disposed = false;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    controller.dispose();
    focusNode.dispose();
  }
}
