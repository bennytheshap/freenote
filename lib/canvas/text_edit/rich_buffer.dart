import 'package:freenote_core/freenote_core.dart' as core;

/// A pure-Dart editing model for rich text.
///
/// All offsets are UTF-16 code-unit offsets into [plain] (the paragraphs'
/// text joined by `\n`, exactly `core.Text.plainText`), so they match a
/// `TextEditingController` selection.
///
/// Offset rules, applied by every method:
/// * out-of-range offsets are clamped to `0..plain.length`;
/// * `start > end` is tolerated by swapping the two;
/// * an offset between the halves of a surrogate pair moves outward (the start
///   down, the end up) so pairs are never split. A collapsed range inside a
///   pair moves to the pair's start instead of growing into a range.
///
/// Paragraph *i* occupies `[start, end)` where `end` excludes the separating
/// `\n`; the next paragraph starts at `end + 1`. An offset therefore belongs
/// to exactly one paragraph.
///
/// Normalisation in [toText]: adjacent runs with equal properties (including
/// `unknown`) merge and empty runs are dropped. A buffer with no characters
/// and a single paragraph that has default [core.ParagraphProperties] and no
/// unknown keys yields `Text([])`; with non-default properties (alignment,
/// list settings, ...) the empty paragraph is kept so they survive.
final class RichBuffer {
  RichBuffer.fromText(core.Text t)
    : _unknown = t.unknown,
      _paras = [
        for (final p in t.paragraphs)
          _Para(p.properties, p.unknown, [
            for (final r in p.runs)
              if (r.text.isNotEmpty) _Run(r.text, r.properties, r.unknown),
          ]),
      ];

  final Map<String, Object?> _unknown;
  final List<_Para> _paras;
  String? _plain;

  /// Paragraphs joined by `\n`.
  String get plain =>
      _plain ??= _paras.map((p) => p.runs.map((r) => r.text).join()).join('\n');

  core.Text toText() {
    if (_paras.length == 1) {
      final p = _paras.first;
      if (p.length == 0 &&
          p.props == core.ParagraphProperties() &&
          p.unknown.isEmpty) {
        return core.Text(const [], unknown: _unknown);
      }
    }
    return core.Text([
      for (final p in _paras)
        core.Paragraph(p.props, [
          for (final r in _merged(p.runs))
            core.TextRun(r.text, r.props, unknown: r.unknown),
        ], unknown: p.unknown),
    ], unknown: _unknown);
  }

  /// Replaces `[start, end)` with [text]. Inserted characters take the
  /// properties of the character before the insertion point in the same
  /// paragraph, else of the one after it, else defaults. `\n` in [text]
  /// splits the paragraph; the new paragraphs copy its properties. Deleting
  /// across a paragraph boundary merges paragraphs, keeping the first's
  /// properties.
  void replaceRange(int start, int end, String text) {
    final (s, e) = _norm(start, end);
    if (s == e && text.isEmpty) return;
    _plain = null;
    if (_paras.isEmpty) _paras.add(_Para(core.ParagraphProperties(), {}, []));

    final i = _paraIndexAt(s);
    final iStart = _paraStart(i);
    final j = _paraIndexAt(e);
    final jStart = _paraStart(j);

    final (before, _) = _splitRuns(_paras[i].runs, s - iStart);
    final (_, after) = _splitRuns(_paras[j].runs, e - jStart);
    final style = before.isNotEmpty
        ? before.last
        : after.isNotEmpty
        ? after.first
        : _Run('', core.CharacterProperties(), const {});

    final lines = text.split('\n');
    final target = _paras[i];
    if (j > i) _paras.removeRange(i + 1, j + 1);

    final head = [...before];
    if (lines.first.isNotEmpty) _push(head, style.withText(lines.first));
    if (lines.length == 1) {
      for (final r in after) {
        _push(head, r);
      }
      target.runs = head;
      return;
    }
    target.runs = head;
    final created = <_Para>[];
    for (var k = 1; k < lines.length; k++) {
      final runs = <_Run>[];
      if (lines[k].isNotEmpty) _push(runs, style.withText(lines[k]));
      created.add(_Para(target.props, target.unknown, runs));
    }
    for (final r in after) {
      _push(created.last.runs, r);
    }
    _paras.insertAll(i + 1, created);
  }

  /// Overrides the covered runs' properties with the non-null fields of
  /// [patch] (splitting runs at the range edges) and merges `patch.unknown`
  /// into theirs. An empty range does nothing.
  void applyCharacter(int start, int end, core.CharacterProperties patch) {
    final (s, e) = _norm(start, end);
    if (s == e) return;
    _plain = null;
    var ps = 0;
    for (final p in _paras) {
      final pe = ps + p.length;
      final ls = (s - ps).clamp(0, p.length);
      final le = (e - ps).clamp(0, p.length);
      if (le > ls) {
        final (a, rest) = _splitRuns(p.runs, ls);
        final (mid, b) = _splitRuns(rest, le - ls);
        final out = [...a];
        for (final r in mid) {
          _push(out, r.withProps(_patched(r.props, patch)));
        }
        for (final r in b) {
          _push(out, r);
        }
        p.runs = out;
      }
      ps = pe + 1;
      if (ps > e) break;
    }
  }

  /// Applies [update] to the properties of every paragraph intersecting the
  /// range. An empty range affects the paragraph containing the offset. A
  /// non-empty range ending exactly at a paragraph's start does not include
  /// that paragraph.
  void applyParagraph(
    int start,
    int end,
    core.ParagraphProperties Function(core.ParagraphProperties) update,
  ) {
    if (_paras.isEmpty) return;
    final (s, e) = _norm(start, end);
    final first = _paraIndexAt(s);
    var last = _paraIndexAt(e);
    if (e > s && last > first && _paraStart(last) == e) last--;
    for (var k = first; k <= last; k++) {
      _paras[k].props = update(_paras[k].props);
    }
  }

  /// Caret: the properties of the previous character in the paragraph (the
  /// next one at the paragraph start, defaults if the paragraph is empty).
  /// Range: each field's common value, null where mixed; `unknown` only when
  /// identical across the range.
  core.CharacterProperties characterAt(int start, int end) {
    if (_paras.isEmpty) return core.CharacterProperties();
    final (s, e) = _norm(start, end);
    if (s == e) {
      final i = _paraIndexAt(s);
      final (before, after) = _splitRuns(_paras[i].runs, s - _paraStart(i));
      if (before.isNotEmpty) return before.last.props;
      if (after.isNotEmpty) return after.first.props;
      return core.CharacterProperties();
    }
    core.CharacterProperties? acc;
    var ps = 0;
    for (final p in _paras) {
      final ls = (s - ps).clamp(0, p.length);
      final le = (e - ps).clamp(0, p.length);
      if (le > ls) {
        final (_, rest) = _splitRuns(p.runs, ls);
        final (mid, _) = _splitRuns(rest, le - ls);
        for (final r in mid) {
          acc = acc == null ? r.props : _common(acc, r.props);
        }
      }
      ps += p.length + 1;
      if (ps > e) break;
    }
    return acc ?? core.CharacterProperties();
  }

  /// Properties of the paragraph containing [offset] (default properties for
  /// an empty buffer).
  core.ParagraphProperties paragraphAt(int offset) {
    if (_paras.isEmpty) return core.ParagraphProperties();
    final (s, _) = _norm(offset, offset);
    return _paras[_paraIndexAt(s)].props;
  }

  /// `(start, end)` of every paragraph, excluding the separating `\n`.
  List<(int, int)> paragraphRanges() {
    final out = <(int, int)>[];
    var ps = 0;
    for (final p in _paras) {
      out.add((ps, ps + p.length));
      ps += p.length + 1;
    }
    return out;
  }

  // -- internals ------------------------------------------------------------

  (int, int) _norm(int start, int end) {
    final text = plain;
    final n = text.length;
    var s = start.clamp(0, n);
    var e = end.clamp(0, n);
    if (s > e) (s, e) = (e, s);
    final collapsed = s == e;
    if (_splitsPair(text, s)) s--;
    if (collapsed) {
      e = s;
    } else if (_splitsPair(text, e)) {
      e++;
    }
    return (s, e);
  }

  static bool _splitsPair(String t, int o) {
    if (o <= 0 || o >= t.length) return false;
    final hi = t.codeUnitAt(o - 1);
    final lo = t.codeUnitAt(o);
    return hi >= 0xD800 && hi <= 0xDBFF && lo >= 0xDC00 && lo <= 0xDFFF;
  }

  int _paraStart(int index) {
    var ps = 0;
    for (var k = 0; k < index; k++) {
      ps += _paras[k].length + 1;
    }
    return ps;
  }

  int _paraIndexAt(int offset) {
    var ps = 0;
    for (var k = 0; k < _paras.length; k++) {
      final pe = ps + _paras[k].length;
      if (offset <= pe) return k;
      ps = pe + 1;
    }
    return _paras.length - 1;
  }

  static (List<_Run>, List<_Run>) _splitRuns(List<_Run> runs, int at) {
    final before = <_Run>[];
    final after = <_Run>[];
    var pos = 0;
    for (final r in runs) {
      final len = r.text.length;
      if (pos + len <= at) {
        before.add(r);
      } else if (pos >= at) {
        after.add(r);
      } else {
        before.add(r.withText(r.text.substring(0, at - pos)));
        after.add(r.withText(r.text.substring(at - pos)));
      }
      pos += len;
    }
    return (before, after);
  }

  static void _push(List<_Run> out, _Run r) {
    if (r.text.isEmpty) return;
    if (out.isNotEmpty && out.last.sameStyle(r)) {
      out[out.length - 1] = out.last.withText(out.last.text + r.text);
    } else {
      out.add(r);
    }
  }

  static List<_Run> _merged(List<_Run> runs) {
    final out = <_Run>[];
    for (final r in runs) {
      _push(out, r);
    }
    return out;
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

  static core.CharacterProperties _common(
    core.CharacterProperties a,
    core.CharacterProperties b,
  ) => core.CharacterProperties(
    fontName: a.fontName == b.fontName ? a.fontName : null,
    fontSize: a.fontSize == b.fontSize ? a.fontSize : null,
    bold: a.bold == b.bold ? a.bold : null,
    italic: a.italic == b.italic ? a.italic : null,
    underline: a.underline == b.underline ? a.underline : null,
    color: a.color == b.color ? a.color : null,
    styleName: a.styleName == b.styleName ? a.styleName : null,
    unknown: _sameMap(a.unknown, b.unknown) ? a.unknown : const {},
  );
}

bool _sameMap(Map<String, Object?> a, Map<String, Object?> b) {
  if (a.isEmpty && b.isEmpty) return true;
  // TextRun equality compares unknown maps deeply.
  final props = core.CharacterProperties();
  return core.TextRun('', props, unknown: a) ==
      core.TextRun('', props, unknown: b);
}

final class _Run {
  const _Run(this.text, this.props, this.unknown);

  final String text;
  final core.CharacterProperties props;
  final Map<String, Object?> unknown;

  _Run withText(String t) => _Run(t, props, unknown);
  _Run withProps(core.CharacterProperties p) => _Run(text, p, unknown);

  bool sameStyle(_Run o) => props == o.props && _sameMap(unknown, o.unknown);
}

final class _Para {
  _Para(this.props, this.unknown, this.runs);

  core.ParagraphProperties props;
  final Map<String, Object?> unknown;
  List<_Run> runs;

  int get length {
    var n = 0;
    for (final r in runs) {
      n += r.text.length;
    }
    return n;
  }
}
