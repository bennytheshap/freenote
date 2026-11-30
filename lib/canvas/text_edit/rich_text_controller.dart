import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../text_style.dart';
import 'rich_buffer.dart';

/// A [TextEditingController] over a [RichBuffer]: the editable text is the
/// buffer's [RichBuffer.plain], painted with the same run styles as the
/// committed text.
///
/// Every value the framework sets (typing, IME, paste, delete) is applied to
/// the buffer as one change: the old and new text are diffed by common
/// prefix and suffix (the prefix capped at the caret, so a repeated
/// character goes where it was typed; never between the halves of a
/// surrogate pair). The value itself is stored exactly as given, so an IME
/// composing region is never rewritten.
///
/// Inserted text takes the style of the first replaced character when it
/// replaces text, else [RichBuffer.replaceRange]'s rule (the previous
/// character in the paragraph). A *pending typing style* refines that:
/// * a toggle on a collapsed caret ([applyCharacter]) styles the next text
///   typed there;
/// * Enter at the end of a paragraph gives the new, empty paragraph the
///   style of the previous paragraph's last character;
/// * deleting text so the caret's paragraph is empty keeps the style of the
///   first deleted character.
/// It is cleared when the caret moves or the selection changes, and kept
/// through an IME composition that starts at it.
class RichTextController extends TextEditingController {
  /// With [initialTypingStyle] and no text, the first text typed gets that
  /// style (an empty placeholder's paragraph style), until the caret moves.
  RichTextController(
    core.Text text, {
    core.CharacterProperties? initialTypingStyle,
  }) : _buffer = RichBuffer.fromText(text) {
    super.value = TextEditingValue(
      text: _buffer.plain,
      selection: TextSelection.collapsed(offset: _buffer.plain.length),
    );
    if (initialTypingStyle != null && _buffer.plain.isEmpty) {
      _setPending(initialTypingStyle, 0);
    }
  }

  /// Multiplies every painted font size (shrink-to-fit while editing); the
  /// stored properties are never changed. Set before the editor builds.
  double fontScale = 1.0;

  RichBuffer _buffer;
  core.CharacterProperties? _pending;
  int _pendingAt = -1;
  int _replaceCount = 0;

  /// Buffer changes made so far, one per text change (for tests).
  @visibleForTesting
  int get replaceCount => _replaceCount;

  /// The rich text being edited.
  core.Text toText() => _buffer.toText();

  /// Replaces the content with [t] (keeping the caret, clamped) and drops
  /// the pending style. Not used while composing.
  void load(core.Text t) {
    _buffer = RichBuffer.fromText(t);
    _clearPending();
    final n = _buffer.plain.length;
    final sel = value.selection;
    super.value = TextEditingValue(
      text: _buffer.plain,
      selection: sel.isValid
          ? TextSelection(
              baseOffset: sel.baseOffset.clamp(0, n),
              extentOffset: sel.extentOffset.clamp(0, n),
            )
          : TextSelection.collapsed(offset: n),
    );
  }

  @override
  set value(TextEditingValue newValue) {
    final old = value;
    if (newValue.text != _buffer.plain) {
      _applyDiff(old, newValue);
    } else if (newValue.selection != old.selection &&
        !newValue.composing.isValid) {
      // Only a caret that moved ends the pending style; the same caret
      // re-announced (focus, affinity) does not.
      final sel = newValue.selection;
      if (!(sel.isValid && sel.isCollapsed && sel.baseOffset == _pendingAt)) {
        _clearPending();
      }
    }
    super.value = newValue;
  }

  void _applyDiff(TextEditingValue old, TextEditingValue next) {
    final a = _buffer.plain;
    final b = next.text;
    final minLen = a.length < b.length ? a.length : b.length;
    var p = 0;
    while (p < minLen && a.codeUnitAt(p) == b.codeUnitAt(p)) {
      p++;
    }
    // Cap the prefix at the caret so the change lands where it was made.
    final sel = next.selection;
    if (sel.isValid && sel.isCollapsed) {
      final grow = b.length - a.length;
      final cap = sel.baseOffset - (grow > 0 ? grow : 0);
      if (cap >= 0 && cap < p) p = cap;
    }
    if (p > 0 && _isHigh(a.codeUnitAt(p - 1))) p--;
    var s = 0;
    while (s < minLen - p &&
        a.codeUnitAt(a.length - 1 - s) == b.codeUnitAt(b.length - 1 - s)) {
      s++;
    }
    if (s > 0 &&
        a.length - s < a.length &&
        _isLow(a.codeUnitAt(a.length - s))) {
      s--;
    }
    final start = p;
    final end = a.length - s;
    final inserted = b.substring(p, b.length - s);

    final carried = _pending;
    final deletedStyle = end > start && a.codeUnitAt(start) != 0x0A
        ? _buffer.characterAt(start, start + _charLen(a, start))
        : null;

    _replaceCount++;
    if (end > start && inserted.isNotEmpty && a.codeUnitAt(start) != 0x0A) {
      // Inherit exactly from the first replaced character: insert right
      // after it, then remove it.
      final k = _charLen(a, start);
      _buffer.replaceRange(start + k, end, inserted);
      _buffer.replaceRange(start, start + k, '');
    } else {
      _buffer.replaceRange(start, end, inserted);
    }

    if (carried != null && start == _pendingAt && inserted.isNotEmpty) {
      _buffer.applyCharacter(start, start + inserted.length, carried);
    }
    final composing = next.composing;
    if (carried != null && composing.isValid && composing.start == _pendingAt) {
      return; // Keep it through the composition.
    }
    _clearPending();

    // New pending styles for an empty paragraph at the caret.
    if (!sel.isValid || !sel.isCollapsed) return;
    final c = sel.baseOffset;
    if (!_emptyParagraphAt(c)) return;
    if (inserted.endsWith('\n')) {
      final prevEmpty = c >= 1 && _emptyParagraphAt(c - 1);
      final style = prevEmpty
          ? (carried ?? deletedStyle)
          : _buffer.characterAt(c - 1, c - 1);
      if (style != null) _setPending(style, c);
    } else if (inserted.isEmpty) {
      final style = deletedStyle ?? carried;
      if (style != null) _setPending(style, c);
    }
  }

  bool _emptyParagraphAt(int offset) {
    for (final (s, e) in _buffer.paragraphRanges()) {
      if (offset >= s && offset <= e) return s == e;
    }
    return false;
  }

  void _setPending(core.CharacterProperties p, int at) {
    _pending = p;
    _pendingAt = at;
  }

  void _clearPending() {
    _pending = null;
    _pendingAt = -1;
  }

  static bool _isHigh(int u) => u >= 0xD800 && u <= 0xDBFF;
  static bool _isLow(int u) => u >= 0xDC00 && u <= 0xDFFF;

  static int _charLen(String s, int at) =>
      at + 1 < s.length &&
          _isHigh(s.codeUnitAt(at)) &&
          _isLow(s.codeUnitAt(at + 1))
      ? 2
      : 1;

  // ------------------------------------------------------------ formatting

  TextSelection get _sel {
    final s = value.selection;
    if (s.isValid) return s;
    return TextSelection.collapsed(offset: _buffer.plain.length);
  }

  /// The selection's character properties (each field's common value, null
  /// where mixed); for a caret, what typing there would produce.
  core.CharacterProperties get selectionStyle {
    final s = _sel;
    final base = _buffer.characterAt(s.start, s.end);
    final pending = _pending;
    if (!s.isCollapsed || pending == null || s.start != _pendingAt) {
      return base;
    }
    return _patched(base, pending);
  }

  /// The properties of the paragraph holding the selection's start.
  core.ParagraphProperties get paragraphStyle =>
      _buffer.paragraphAt(_sel.start);

  /// Applies [patch] to the selection; on a caret it becomes (part of) the
  /// pending typing style.
  void applyCharacter(core.CharacterProperties patch) {
    final s = _sel;
    if (s.isCollapsed) {
      final current = _pending != null && _pendingAt == s.start
          ? _pending!
          : core.CharacterProperties();
      _setPending(_patched(current, patch), s.start);
    } else {
      _buffer.applyCharacter(s.start, s.end, patch);
    }
    notifyListeners();
  }

  /// Replaces the properties of every paragraph the selection touches.
  void applyParagraph(
    core.ParagraphProperties Function(core.ParagraphProperties) update,
  ) {
    final s = _sel;
    _buffer.applyParagraph(s.start, s.end, update);
    notifyListeners();
  }

  static core.CharacterProperties _patched(
    core.CharacterProperties o,
    core.CharacterProperties p,
  ) => core.CharacterProperties(
    fontName: p.fontName ?? o.fontName,
    fontSize: p.fontSize ?? o.fontSize,
    bold: p.bold ?? o.bold,
    italic: p.italic ?? o.italic,
    underline: p.underline ?? o.underline,
    color: p.color ?? o.color,
    styleName: p.styleName ?? o.styleName,
    unknown: p.unknown.isEmpty ? o.unknown : {...o.unknown, ...p.unknown},
  );

  // ----------------------------------------------------------------- spans

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) => buildSpanTree(style: style, withComposing: withComposing);

  /// The text as spans: per run the painted run style, per paragraph its
  /// line height, and the composing range underlined when [withComposing].
  TextSpan buildSpanTree({TextStyle? style, bool withComposing = false}) {
    final t = _buffer.toText();
    final segments = <(String, TextStyle)>[];
    for (var i = 0; i < t.paragraphs.length; i++) {
      final p = t.paragraphs[i];
      final ps = TextStyle(height: kLineHeight * p.properties.lineSpacing);
      if (i > 0) segments.add(('\n', segments.lastOrNull?.$2 ?? ps));
      for (final r in p.runs) {
        if (r.text.isEmpty) continue;
        segments.add((
          r.text,
          ps.merge(runStyle(r.properties, scale: fontScale)),
        ));
      }
    }
    final composing = value.composing;
    final mark = withComposing && value.isComposingRangeValid
        ? composing
        : null;
    final children = <TextSpan>[];
    var pos = 0;
    for (final (text, st) in segments) {
      final end = pos + text.length;
      if (mark == null || mark.end <= pos || mark.start >= end) {
        children.add(TextSpan(text: text, style: st));
      } else {
        final a = (mark.start - pos).clamp(0, text.length);
        final b = (mark.end - pos).clamp(0, text.length);
        if (a > 0) {
          children.add(TextSpan(text: text.substring(0, a), style: st));
        }
        children.add(
          TextSpan(
            text: text.substring(a, b),
            style: st.merge(
              const TextStyle(decoration: TextDecoration.underline),
            ),
          ),
        );
        if (b < text.length) {
          children.add(TextSpan(text: text.substring(b), style: st));
        }
      }
      pos = end;
    }
    return TextSpan(style: style, children: children);
  }
}
