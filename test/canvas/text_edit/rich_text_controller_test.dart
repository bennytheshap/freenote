import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/canvas/text_edit/rich_text_controller.dart';
import 'package:freenote_core/freenote_core.dart' as core;

core.CharacterProperties cp({bool? bold, bool? italic, double? size}) =>
    core.CharacterProperties(bold: bold, italic: italic, fontSize: size);

core.TextRun run(String s, [core.CharacterProperties? p]) =>
    core.TextRun(s, p ?? cp());

core.Text text(List<List<core.TextRun>> paras) => core.Text([
  for (final p in paras) core.Paragraph(core.ParagraphProperties(), p),
]);

/// Simulates the platform typing [s] at the collapsed caret.
void type(RichTextController c, String s) {
  final sel = c.selection;
  final t = c.text.replaceRange(sel.start, sel.end, s);
  c.value = TextEditingValue(
    text: t,
    selection: TextSelection.collapsed(offset: sel.start + s.length),
  );
}

void caret(RichTextController c, int at) =>
    c.selection = TextSelection.collapsed(offset: at);

List<(String, bool?)> runsOf(core.Text t, [int para = 0]) => [
  for (final r in t.paragraphs[para].runs) (r.text, r.properties.bold),
];

void main() {
  test('typing diffs into a single replaceRange and keeps run styles', () {
    final c = RichTextController(
      text([
        [run('Hel'), run('lo', cp(bold: true))],
      ]),
    );
    caret(c, 3);
    type(c, 'X'); // inherits the plain run before it
    caret(c, 6);
    type(c, 'Y'); // inherits the bold run before it
    expect(c.text, 'HelXloY');
    expect(runsOf(c.toText()), [('HelX', null), ('loY', true)]);
    expect(c.replaceCount, 2, reason: 'one buffer change per value update');
    // Backspace.
    c.value = const TextEditingValue(
      text: 'HelloY',
      selection: TextSelection.collapsed(offset: 3),
    );
    expect(runsOf(c.toText()), [('Hel', null), ('loY', true)]);
    expect(c.replaceCount, 3);
  });

  test('a repeated character is inserted at the caret, not after it', () {
    final c = RichTextController(
      text([
        [run('a'), run('a', cp(bold: true))],
      ]),
    );
    caret(c, 1);
    type(c, 'a');
    expect(runsOf(c.toText()), [('aa', null), ('a', true)]);
  });

  test('typing over a selection takes the style of the replaced text', () {
    final c = RichTextController(
      text([
        [run('ab', cp(bold: true)), run('cd')],
      ]),
    );
    c.selection = const TextSelection(baseOffset: 2, extentOffset: 4);
    type(c, 'X');
    expect(runsOf(c.toText()), [('ab', true), ('X', null)]);
  });

  test('selection-level bold splits runs only inside the selection', () {
    final c = RichTextController(
      text([
        [run('Hello world')],
      ]),
    );
    c.selection = const TextSelection(baseOffset: 6, extentOffset: 11);
    c.applyCharacter(cp(bold: true));
    expect(runsOf(c.toText()), [('Hello ', null), ('world', true)]);
    expect(c.selectionStyle.bold, true);
    c.selection = const TextSelection(baseOffset: 0, extentOffset: 11);
    expect(c.selectionStyle.bold, isNull, reason: 'mixed');
  });

  test('a toggle on a collapsed caret styles the next typed text only', () {
    final c = RichTextController(
      text([
        [run('ab')],
      ]),
    );
    caret(c, 1);
    c.applyCharacter(cp(bold: true));
    expect(
      c.toText(),
      text([
        [run('ab')],
      ]),
      reason: 'nothing changes until typing',
    );
    expect(c.selectionStyle.bold, true);
    type(c, 'X');
    type(c, 'Y');
    expect(runsOf(c.toText()), [('a', null), ('XY', true), ('b', null)]);
    // Moving the caret clears the pending style.
    caret(c, 0);
    c.applyCharacter(cp(italic: true));
    caret(c, 1);
    type(c, 'Z');
    expect(c.toText().paragraphs[0].runs.first.properties.italic, isNull);
  });

  test('pending style: Enter at the end of a bold line keeps bold', () {
    final c = RichTextController(
      text([
        [run('Title', cp(bold: true))],
      ]),
    );
    caret(c, 5);
    type(c, '\n');
    expect(c.selectionStyle.bold, true);
    type(c, 'x');
    final t = c.toText();
    expect(t.paragraphs, hasLength(2));
    expect(runsOf(t, 1), [('x', true)]);
    // A second Enter on the (still bold) new line carries it on.
    type(c, '\n');
    type(c, '\n');
    type(c, 'y');
    expect(runsOf(c.toText(), 3), [('y', true)]);
  });

  test('pending style: deleting everything keeps the deleted style', () {
    final c = RichTextController(
      text([
        [run('abc', cp(bold: true, size: 20))],
      ]),
    );
    c.selection = const TextSelection(baseOffset: 0, extentOffset: 3);
    c.value = const TextEditingValue(
      text: '',
      selection: TextSelection.collapsed(offset: 0),
    );
    type(c, 'n');
    final p = c.toText().paragraphs.single.runs.single.properties;
    expect(p.bold, true);
    expect(p.fontSize, 20);
  });

  test('IME composing range is never rewritten', () {
    final c = RichTextController(
      text([
        [run('A', cp(bold: true))],
      ]),
    );
    caret(c, 1);
    c.applyCharacter(cp(bold: false)); // pending: not bold
    var notified = 0;
    c.addListener(() => notified++);
    final steps = [('An', 1, 2), ('Ani', 1, 3), ('Aに', 1, 2)];
    for (final (s, cs, ce) in steps) {
      final v = TextEditingValue(
        text: s,
        selection: TextSelection.collapsed(offset: ce),
        composing: TextRange(start: cs, end: ce),
      );
      c.value = v;
      // The value the platform sent is kept as is (composing intact).
      expect(c.value, v);
      expect(c.text, s);
    }
    expect(runsOf(c.toText()), [('A', true), ('に', false)]);
    // Commit the composition.
    c.value = const TextEditingValue(
      text: 'Aに',
      selection: TextSelection.collapsed(offset: 2),
    );
    expect(c.value.composing, TextRange.empty);
    expect(runsOf(c.toText()), [('A', true), ('に', false)]);
    expect(notified, 4);
  });

  test('the composing range is underlined in the built span', () {
    final c = RichTextController(text([[]]));
    c.value = const TextEditingValue(
      text: 'ab',
      selection: TextSelection.collapsed(offset: 2),
      composing: TextRange(start: 1, end: 2),
    );
    final spans = <(String, TextDecoration?)>[];
    c.buildSpanTree(withComposing: true).visitChildren((s) {
      final ts = s as TextSpan;
      if (ts.text != null && ts.text!.isNotEmpty) {
        spans.add((ts.text!, ts.style?.decoration));
      }
      return true;
    });
    expect(spans.last, ('b', TextDecoration.underline));
    expect(spans.map((e) => e.$1).join(), 'ab');
  });

  test('surrogate pairs never split (editor level)', () {
    final c = RichTextController(
      text([
        [run('👋👋')],
      ]),
    );
    // A selection between the halves of the first pair grows outward.
    c.selection = const TextSelection(baseOffset: 1, extentOffset: 3);
    c.applyCharacter(cp(bold: true));
    final runs = c.toText().paragraphs.single.runs;
    expect(runs.single.text, '👋👋');
    expect(runs.single.properties.bold, true);
    // A platform update that replaces one emoji by another shares a high
    // surrogate with it; the diff still replaces the whole pair.
    c.value = const TextEditingValue(
      text: '👋😀',
      selection: TextSelection.collapsed(offset: 4),
    );
    for (final r in c.toText().paragraphs.single.runs) {
      final first = r.text.codeUnitAt(0);
      expect(first >= 0xDC00 && first <= 0xDFFF, isFalse);
    }
    expect(c.toText().plainText, '👋😀');
  });

  test('unicode, emoji, RTL and CJK round-trip', () {
    final c = RichTextController(text([[]]));
    const s = '👋 مرحبا 你好\n👨‍👩‍👧 é';
    type(c, s);
    expect(c.toText().plainText, s);
    expect(RichTextController(c.toText()).text, s);
  });

  test('pasting 200k characters is one change and fast', () {
    final c = RichTextController(
      text([
        [run('ab')],
      ]),
    );
    caret(c, 1);
    final big = List.filled(2000, '${'x' * 99}\n').join();
    final sw = Stopwatch()..start();
    type(c, big);
    final t = c.toText();
    sw.stop();
    expect(t.plainText.length, 2 + big.length);
    expect(c.replaceCount, 1);
    expect(sw.elapsed, lessThan(const Duration(seconds: 1)));
  });

  test('applyParagraph acts on the caret paragraph', () {
    final c = RichTextController(
      text([
        [run('a')],
        [run('b')],
      ]),
    );
    caret(c, 3);
    c.applyParagraph(
      (p) => core.ParagraphProperties(alignment: core.ParagraphAlignment.right),
    );
    final t = c.toText();
    expect(t.paragraphs[0].properties.alignment, core.ParagraphAlignment.left);
    expect(t.paragraphs[1].properties.alignment, core.ParagraphAlignment.right);
    expect(c.paragraphStyle.alignment, core.ParagraphAlignment.right);
  });

  test('load replaces the content and resets the pending style', () {
    final c = RichTextController(
      text([
        [run('a')],
      ]),
    );
    caret(c, 1);
    c.applyCharacter(cp(bold: true));
    c.load(
      text([
        [run('new')],
      ]),
    );
    expect(c.text, 'new');
    expect(c.selection, const TextSelection.collapsed(offset: 1));
    expect(c.selectionStyle.bold, isNull);
  });
}
