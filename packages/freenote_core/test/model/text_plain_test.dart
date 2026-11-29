import 'package:freenote_core/freenote_core.dart';
import 'package:test/test.dart';

void main() {
  test('plainText round-trip', () {
    expect(Text.fromPlainText('a\nb').plainText, 'a\nb');
    expect(Text.fromPlainText('').paragraphs, isEmpty);
    expect(Text.fromPlainText('').plainText, '');
    expect(Text.fromPlainText('👋 مرحبا\n你好').plainText, '👋 مرحبا\n你好');
  });

  test('fromPlainText keeps style of styleFrom', () {
    final styleFrom = Text([
      Paragraph(
        ParagraphProperties(alignment: ParagraphAlignment.center, listLevel: 1),
        [TextRun('x', CharacterProperties(fontSize: 18, bold: true))],
      ),
    ]);
    final t = Text.fromPlainText('a\nb', styleFrom: styleFrom);
    expect(t.paragraphs, hasLength(2));
    for (final p in t.paragraphs) {
      expect(p.properties, styleFrom.paragraphs.first.properties);
      expect(p.runs, hasLength(1));
      expect(p.runs.single.properties.fontSize, 18);
      expect(p.runs.single.properties.bold, isTrue);
    }
  });

  test('fromPlainText uses the last styled paragraph for extra lines', () {
    final styleFrom = Text([
      Paragraph(ParagraphProperties(listLevel: 0), [
        TextRun('x', CharacterProperties(fontSize: 10)),
      ]),
      Paragraph(ParagraphProperties(listLevel: 2), [
        TextRun('y', CharacterProperties(fontSize: 20)),
      ]),
    ]);
    final t = Text.fromPlainText('a\nb\nc', styleFrom: styleFrom);
    expect([for (final p in t.paragraphs) p.properties.listLevel], [0, 2, 2]);
    expect(
      [for (final p in t.paragraphs) p.runs.single.properties.fontSize],
      [10, 20, 20],
    );
  });

  test('fromPlainText defaults without styleFrom or runs', () {
    final t = Text.fromPlainText('a');
    expect(t.paragraphs.single.properties, ParagraphProperties());
    expect(t.paragraphs.single.runs.single.properties, CharacterProperties());
    final empty = Text([Paragraph(ParagraphProperties(listLevel: 3), [])]);
    final u = Text.fromPlainText('a', styleFrom: empty);
    expect(u.paragraphs.single.properties.listLevel, 3);
    expect(u.paragraphs.single.runs.single.properties, CharacterProperties());
    expect(Text.fromPlainText('a', styleFrom: Text([])), t);
  });
}
