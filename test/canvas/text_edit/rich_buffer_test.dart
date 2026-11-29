import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/canvas/text_edit/rich_buffer.dart';
import 'package:freenote_core/freenote_core.dart' as core;

core.CharacterProperties cp({
  bool? bold,
  double? size,
  bool? italic,
  Map<String, Object?> unknown = const {},
}) => core.CharacterProperties(
  bold: bold,
  fontSize: size,
  italic: italic,
  unknown: unknown,
);

core.TextRun run(String s, [core.CharacterProperties? p]) =>
    core.TextRun(s, p ?? cp());

core.Paragraph para(List<core.TextRun> runs, [core.ParagraphProperties? p]) =>
    core.Paragraph(p ?? core.ParagraphProperties(), runs);

core.ParagraphProperties center() =>
    core.ParagraphProperties(alignment: core.ParagraphAlignment.center);

void main() {
  test(
    'round trip of fromText/toText for a multi-run, multi-paragraph text',
    () {
      final t = core.Text(
        [
          para([
            run('Hello ', cp(bold: true)),
            run('world', cp(size: 20)),
          ], center()),
          para([run('second')]),
          para([], core.ParagraphProperties(listLevel: 1)),
          para([
            run('x', cp(unknown: {'k': 1})),
          ]),
        ],
        unknown: {'tx': true},
      );
      final b = RichBuffer.fromText(t);
      expect(b.toText(), t);
      expect(b.plain, t.plainText);
      expect(b.plain, 'Hello world\nsecond\n\nx');
    },
  );

  test('typing inherits the previous character style', () {
    final b = RichBuffer.fromText(
      core.Text([
        para([run('ab', cp(bold: true)), run('cd', cp(italic: true))]),
      ]),
    );
    b.replaceRange(2, 2, 'X');
    expect(b.toText().paragraphs.first.runs, [
      run('abX', cp(bold: true)),
      run('cd', cp(italic: true)),
    ]);
  });

  test('typing at offset 0 inherits the next character style', () {
    final b = RichBuffer.fromText(
      core.Text([
        para([run('ab', cp(bold: true))]),
      ]),
    );
    b.replaceRange(0, 0, 'Z');
    expect(b.toText().paragraphs.first.runs, [run('Zab', cp(bold: true))]);
  });

  test('typing at the start of a later paragraph uses its first character', () {
    final b = RichBuffer.fromText(
      core.Text([
        para([run('a', cp(bold: true))]),
        para([run('b', cp(italic: true))]),
      ]),
    );
    b.replaceRange(2, 2, 'Q');
    expect(b.toText().paragraphs[1].runs, [run('Qb', cp(italic: true))]);
  });

  test('newline splits paragraph and copies properties', () {
    final props = core.ParagraphProperties(
      alignment: core.ParagraphAlignment.right,
      listLevel: 2,
      listStyle: core.ListStyle.bullet,
      lineSpacing: 1.5,
      styleName: 'Body',
      unknown: {'u': 1},
    );
    final b = RichBuffer.fromText(
      core.Text([
        para([run('abcd', cp(bold: true))], props),
      ]),
    );
    b.replaceRange(2, 2, '\n');
    final t = b.toText();
    expect(t.paragraphs.length, 2);
    expect(t.paragraphs[0].properties, props);
    expect(t.paragraphs[1].properties, props);
    expect(t.paragraphs[0].runs, [run('ab', cp(bold: true))]);
    expect(t.paragraphs[1].runs, [run('cd', cp(bold: true))]);
    expect(b.plain, 'ab\ncd');
  });

  test(
    'deleting across paragraphs merges them and keeps the first properties',
    () {
      final b = RichBuffer.fromText(
        core.Text([
          para([run('abc', cp(bold: true))], center()),
          para([run('def')]),
          para([run('ghi')]),
        ]),
      );
      b.replaceRange(2, 5, '');
      final t = b.toText();
      expect(t.paragraphs.length, 2);
      expect(t.paragraphs[0].properties, center());
      expect(t.paragraphs[0].runs, [run('ab', cp(bold: true)), run('ef')]);
      expect(b.plain, 'abef\nghi');
    },
  );

  test('replace across paragraphs with multi-line text', () {
    final b = RichBuffer.fromText(
      core.Text([
        para([run('abc')]),
        para([run('def')]),
      ]),
    );
    b.replaceRange(1, 5, 'X\nY\nZ');
    expect(b.plain, 'aX\nY\nZef');
    expect(b.toText().paragraphs.length, 3);
  });

  test('surrogate pairs never split', () {
    final b = RichBuffer.fromText(core.Text.fromPlainText('a👋b'));
    b.replaceRange(2, 2, 'X');
    expect(b.plain, 'aX👋b');
    final c = RichBuffer.fromText(core.Text.fromPlainText('a👋b'));
    c.replaceRange(2, 3, '');
    expect(c.plain, 'ab');
    final d = RichBuffer.fromText(core.Text.fromPlainText('a👋b'));
    d.replaceRange(0, 2, '');
    expect(d.plain, 'b');
  });

  test('applyCharacter bold on a sub-range splits runs and merges equal '
      'neighbours', () {
    final b = RichBuffer.fromText(core.Text.fromPlainText('abcdef'));
    b.applyCharacter(2, 4, cp(bold: true));
    expect(b.toText().paragraphs.first.runs, [
      run('ab'),
      run('cd', cp(bold: true)),
      run('ef'),
    ]);
    b.applyCharacter(0, 6, cp(bold: true));
    expect(b.toText().paragraphs.first.runs, [run('abcdef', cp(bold: true))]);
  });

  test('applyCharacter across several paragraphs and runs', () {
    final b = RichBuffer.fromText(
      core.Text([
        para([run('ab', cp(size: 10)), run('cd', cp(size: 12))]),
        para([run('ef')]),
      ]),
    );
    b.applyCharacter(1, 6, cp(italic: true));
    final t = b.toText();
    expect(t.paragraphs[0].runs, [
      run('a', cp(size: 10)),
      run('b', cp(size: 10, italic: true)),
      run('cd', cp(size: 12, italic: true)),
    ]);
    expect(t.paragraphs[1].runs, [run('e', cp(italic: true)), run('f')]);
  });

  test('applyCharacter keeps unknown keys', () {
    final b = RichBuffer.fromText(
      core.Text([
        para([
          core.TextRun('abc', cp(unknown: {'a': 1}), unknown: {'runKey': 'v'}),
        ]),
      ]),
    );
    b.applyCharacter(0, 3, cp(bold: true, unknown: {'b': 2}));
    final r = b.toText().paragraphs.first.runs.single;
    expect(r.properties, cp(bold: true, unknown: {'a': 1, 'b': 2}));
    expect(r.unknown, {'runKey': 'v'});
    b.applyCharacter(1, 1, cp(italic: true));
    expect(b.toText().paragraphs.first.runs.length, 1);
  });

  test('characterAt reports null for mixed fields and the value for uniform '
      'ranges', () {
    final b = RichBuffer.fromText(
      core.Text([
        para([
          run('ab', cp(bold: true, size: 10)),
          run('cd', cp(bold: true, size: 12)),
        ]),
        para([run('e', cp(bold: true, size: 12))]),
      ]),
    );
    final mixed = b.characterAt(0, 4);
    expect(mixed.bold, true);
    expect(mixed.fontSize, isNull);
    expect(b.characterAt(2, 5).fontSize, 12);
    expect(b.characterAt(2, 2).fontSize, 10, reason: 'caret: previous char');
    expect(b.characterAt(0, 0).fontSize, 10, reason: 'offset 0: next char');
    final u = RichBuffer.fromText(
      core.Text([
        para([
          run('a', cp(unknown: {'k': 1})),
          run('b', cp(bold: true, unknown: {'k': 1})),
        ]),
      ]),
    );
    expect(u.characterAt(0, 2).unknown, {'k': 1});
    expect(
      RichBuffer.fromText(
        core.Text([
          para([
            run('a', cp(unknown: {'k': 1})),
            run('b'),
          ]),
        ]),
      ).characterAt(0, 2).unknown,
      isEmpty,
    );
  });

  test('applyParagraph on a caret affects only its paragraph', () {
    final b = RichBuffer.fromText(
      core.Text([
        para([run('ab')]),
        para([run('cd')]),
        para([run('ef')]),
      ]),
    );
    b.applyParagraph(
      7,
      7,
      (p) => core.ParagraphProperties(
        alignment: core.ParagraphAlignment.center,
        listLevel: p.listLevel,
      ),
    );
    final t = b.toText();
    expect(t.paragraphs[0].properties, core.ParagraphProperties());
    expect(t.paragraphs[1].properties, core.ParagraphProperties());
    expect(t.paragraphs[2].properties, center());
    expect(b.paragraphAt(7), center());
    expect(b.paragraphAt(8), center(), reason: 'end of text: last paragraph');
  });

  test('applyParagraph over a range covers every intersecting paragraph', () {
    final b = RichBuffer.fromText(
      core.Text([
        para([run('ab')]),
        para([run('cd')]),
        para([run('ef')]),
      ]),
    );
    b.applyParagraph(1, 4, (_) => center());
    expect(b.toText().paragraphs.map((p) => p.properties), [
      center(),
      center(),
      core.ParagraphProperties(),
    ]);
    // A range ending exactly at the start of a paragraph excludes it.
    final c = RichBuffer.fromText(
      core.Text([
        para([run('ab')]),
        para([run('cd')]),
      ]),
    );
    c.applyParagraph(0, 3, (_) => center());
    expect(c.toText().paragraphs[1].properties, core.ParagraphProperties());
  });

  test('paragraphRanges exclude the newline', () {
    final b = RichBuffer.fromText(
      core.Text([
        para([run('ab')]),
        para([]),
        para([run('efg')]),
      ]),
    );
    expect(b.paragraphRanges(), [(0, 2), (3, 3), (4, 7)]);
  });

  test('empty buffer yields Text([])', () {
    expect(RichBuffer.fromText(core.Text([])).toText(), core.Text([]));
    final b = RichBuffer.fromText(core.Text.fromPlainText('abc'));
    b.replaceRange(0, 3, '');
    expect(b.toText(), core.Text([]));
    expect(b.plain, '');
    // Typing into an empty buffer works.
    b.replaceRange(0, 0, 'hi');
    expect(b.toText(), core.Text.fromPlainText('hi'));
  });

  test(
    'an empty paragraph is kept only when it has non-default properties',
    () {
      final kept = core.Text([para([], center())]);
      expect(RichBuffer.fromText(kept).toText(), kept);
      final b = RichBuffer.fromText(
        core.Text([
          para([run('a')], center()),
        ]),
      );
      b.replaceRange(0, 1, '');
      expect(b.toText(), kept);
      // Return pressed in an empty box: two default empty paragraphs survive.
      final two = RichBuffer.fromText(core.Text([]));
      two.replaceRange(0, 0, '\n');
      expect(two.toText().paragraphs.length, 2);
      expect(two.plain, '\n');
    },
  );

  test('out-of-range offsets clamp and reversed ranges swap', () {
    final b = RichBuffer.fromText(core.Text.fromPlainText('abcd'));
    b.replaceRange(-5, 99, 'x');
    expect(b.plain, 'x');
    final c = RichBuffer.fromText(core.Text.fromPlainText('abcd'));
    c.replaceRange(3, 1, '');
    expect(c.plain, 'ad');
    expect(c.characterAt(-3, 50), isNotNull);
  });

  test('RTL, CJK and combining marks survive replace and toText', () {
    const s = 'مرحبا 你好 é 👋';
    final b = RichBuffer.fromText(core.Text.fromPlainText(s));
    b.replaceRange(6, 6, '́');
    b.replaceRange(6, 7, '');
    expect(b.plain, s);
    b.replaceRange(b.plain.length, b.plain.length, '\n$s');
    expect(b.toText().plainText, '$s\n$s');
    expect(b.toText().paragraphs.last.runs.single.text, s);
  });

  test('repeated edits keep plain consistent with toText().plainText', () {
    final b = RichBuffer.fromText(
      core.Text([
        para([run('one ', cp(bold: true)), run('two')]),
        para([run('three')]),
      ]),
    );
    var seed = 7;
    int next(int n) => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) % n;
    for (var i = 0; i < 300; i++) {
      final n = b.plain.length;
      final s = next(n + 1);
      final e = s + next(4);
      b.replaceRange(s, e, ['', 'a', '\n', 'é👋', 'xy\nz'][next(5)]);
      if (i % 5 == 0) b.applyCharacter(s, e + 2, cp(italic: true));
      expect(b.toText().plainText, b.plain);
      final ranges = b.paragraphRanges();
      expect(ranges.last.$2, b.plain.length);
    }
  });

  test('very large text (200k chars) edits in under 200 ms', () {
    final line = '${'x' * 79}\n';
    final text = line * 2500; // 200k chars, 2500 paragraphs
    final b = RichBuffer.fromText(core.Text.fromPlainText(text));
    final sw = Stopwatch()..start();
    b.replaceRange(100000, 100000, 'a');
    b.replaceRange(100000, 100001, '');
    b.applyCharacter(50000, 150000, cp(bold: true));
    expect(b.toText().plainText.length, text.length);
    sw.stop();
    expect(sw.elapsedMilliseconds, lessThan(200));
  }, tags: ['perf']);
}
