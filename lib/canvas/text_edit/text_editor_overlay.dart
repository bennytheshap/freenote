import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../app/theme.dart';
import '../object_views/objects_layer.dart' show objectMatrix;
import '../text_style.dart';
import 'text_edit_session.dart';

/// Width of the editor's caret.
const kEditorCursorWidth = 2.0;

/// The extra width [EditableText] keeps for its caret (`RenderEditable`
/// lays text out `1 + cursorWidth` narrower than itself), given back so
/// the editor wraps exactly where the painted text does.
const kEditorCaretMargin = 1.0 + kEditorCursorWidth;

/// How a text editor opens: with everything selected, the word under a
/// global point selected (a double click), or the caret at the end.
sealed class EditorStart {
  const EditorStart();
}

final class StartSelectAll extends EditorStart {
  const StartSelectAll();
}

final class StartAtEnd extends EditorStart {
  const StartAtEnd();
}

final class StartAtPoint extends EditorStart {
  const StartAtPoint(this.global);
  final Offset global;
}

/// Sets [c]'s selection for [start]: everything, or the caret at the end
/// ([StartAtPoint] selects its word once the editor is laid out). Call it
/// before the editor is built, not during a build.
void applyEditorStart(TextEditingController c, EditorStart start) {
  c.selection = start is StartSelectAll
      ? TextSelection(baseOffset: 0, extentOffset: c.text.length)
      : TextSelection.collapsed(offset: c.text.length);
}

/// An [EditableText] over the edited object, in the slide's coordinate
/// space: positioned, sized, rotated and flipped exactly as the objects
/// layer paints the object ([objectMatrix]), inset by [kTextInset] like
/// the painted text, vertically centred in a shape. It fills the
/// slide-sized box it is given at [scale].
///
/// The painted text underneath is hidden by the canvas (`hiddenText`).
/// Known limitation: one [EditableText] has one alignment and one strut, so
/// the editor uses the first paragraph's alignment and line spacing and the
/// largest font size for the strut, and shows no list markers; mixed
/// paragraphs look exact again once committed.
class TextEditorOverlay extends StatefulWidget {
  const TextEditorOverlay({
    super.key,
    required this.edit,
    required this.scale,
    required this.slideSize,
    this.start = const StartAtEnd(),
  });

  final TextEditSession edit;
  final double scale;
  final core.Size2 slideSize;
  final EditorStart start;

  @override
  State<TextEditorOverlay> createState() => _TextEditorOverlayState();
}

class _TextEditorOverlayState extends State<TextEditorOverlay>
    implements TextSelectionGestureDetectorBuilderDelegate {
  @override
  final GlobalKey<EditableTextState> editableTextKey =
      GlobalKey<EditableTextState>();

  @override
  bool get forcePressEnabled => false;

  @override
  bool get selectionEnabled => true;

  late final TextSelectionGestureDetectorBuilder _gestures =
      TextSelectionGestureDetectorBuilder(delegate: this);

  @override
  void initState() {
    super.initState();
    // The initial selection is set by whoever opens the editor (see
    // [applyEditorStart]); a word under a point needs layout first.
    widget.edit.controller.addListener(_changed);
    // Autofocus does nothing when the canvas already holds focus in this
    // scope (Return, Insert Text Box): take it explicitly.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !widget.edit.closed) widget.edit.focusNode.requestFocus();
    });
    if (widget.start case StartAtPoint(:final global)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final r = editableTextKey.currentState?.renderEditable;
        if (r == null || !r.attached) return;
        r.selectWordsInRange(
          from: global,
          cause: SelectionChangedCause.doubleTap,
        );
      });
    }
  }

  @override
  void didUpdateWidget(TextEditorOverlay old) {
    super.didUpdateWidget(old);
    if (!identical(old.edit, widget.edit)) {
      old.edit.controller.removeListener(_changed);
      widget.edit.controller.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.edit.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final edit = widget.edit;
    final g = edit.liveGeometry;
    if (g == null) return const SizedBox.shrink();
    final w = g.size.width, h = g.size.height;
    if (!(w.isFinite && h.isFinite && g.position.x.isFinite) ||
        !g.position.y.isFinite) {
      return const SizedBox.shrink();
    }
    final text = edit.controller.toText();
    final first = text.paragraphs.firstOrNull?.properties;
    final spacing = first?.lineSpacing ?? 1.0;
    var size = kDefaultTextSize;
    for (final p in text.paragraphs) {
      for (final r in p.runs) {
        size = math.max(size, r.properties.fontSize ?? 0);
      }
    }
    // Shrink-to-fit scales the painted sizes live; stored ones are untouched.
    final scale = edit.shrinkToFit
        ? computeShrinkScale(text, Size(w - 2 * kTextInset, h - 2 * kTextInset))
        : 1.0;
    edit.controller.fontScale = scale;
    size *= scale;
    final base = baseTextStyle();
    final style = base.copyWith(
      fontSize: (base.fontSize ?? kDefaultTextSize) * scale,
      height: kLineHeight * spacing,
    );
    final editable = EditableText(
      key: editableTextKey,
      controller: edit.controller,
      focusNode: edit.focusNode,
      style: style,
      strutStyle: StrutStyle(
        fontFamily: base.fontFamily,
        fontSize: size,
        height: kLineHeight * spacing,
      ),
      textAlign: alignOf(first?.alignment ?? core.ParagraphAlignment.left),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
      cursorColor: FreenoteTheme.selectionAccent,
      cursorWidth: kEditorCursorWidth,
      backgroundCursorColor: const Color(0xFF8E8E93),
      selectionColor: FreenoteTheme.selectionAccent.withValues(alpha: 0.3),
      maxLines: null,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      autofocus: true,
      autocorrect: false,
      enableSuggestions: false,
      scrollPhysics: const NeverScrollableScrollPhysics(),
      rendererIgnoresPointer: true,
      showSelectionHandles: false,
      enableInteractiveSelection: true,
    );
    final centered = !edit.isTextbox;
    final box = Padding(
      padding: const EdgeInsets.fromLTRB(
        kTextInset,
        kTextInset,
        kTextInset - kEditorCaretMargin,
        kTextInset,
      ),
      child: OverflowBox(
        alignment: centered ? Alignment.center : Alignment.topLeft,
        minHeight: 0,
        maxHeight: double.infinity,
        child: MouseRegion(
          cursor: SystemMouseCursors.text,
          child: _gestures.buildGestureDetector(
            behavior: HitTestBehavior.translucent,
            child: editable,
          ),
        ),
      ),
    );
    final slide = widget.slideSize;
    // Laid out at slide size, then scaled (the scale inside the overflow
    // box, so hit testing compares slide points with the slide's size).
    return OverflowBox(
      alignment: Alignment.topLeft,
      minWidth: slide.width,
      maxWidth: slide.width,
      minHeight: slide.height,
      maxHeight: slide.height,
      child: Transform.scale(
        scale: widget.scale,
        alignment: Alignment.topLeft,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              key: const ValueKey('text_editor_box'),
              left: g.position.x,
              top: g.position.y,
              width: math.max(0, w),
              height: math.max(0, h),
              child: Transform(
                alignment: Alignment.center,
                transform: objectMatrix(g),
                child: box,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
