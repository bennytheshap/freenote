import 'dart:convert';

import 'package:freenote_core/freenote_core.dart';
import 'package:test/test.dart';

import '../fixtures/full_presentation.dart';

final _g = Geometry(position: (x: 1, y: 2), size: (width: 30, height: 40));

Map<String, Object?> _textboxJson(Map<String, Object?> extra) => {
  'textbox': {
    'geometry': _g.toJson(),
    'opacity': 1.0,
    'locked': false,
    'text': Text(const []).toJson(),
    ...extra,
  },
};

void main() {
  test('defaults are omitted from JSON', () {
    final j = ParagraphProperties().toJson();
    expect(j.containsKey('list_style'), isFalse);
    expect(j.containsKey('line_spacing'), isFalse);
    expect(
      (Textbox(geometry: _g, text: Text(const [])).toJson()['textbox']! as Map)
          .containsKey('auto_grow'),
      isFalse,
    );
  });

  test('list style and line spacing round-trip', () {
    final p = ParagraphProperties(
      listStyle: ListStyle.number,
      lineSpacing: 1.5,
      listLevel: 2,
    );
    final j = p.toJson();
    expect(j['list_style'], 'number');
    expect(j['line_spacing'], 1.5);
    expect(j['list_level'], 2);
    expect(ParagraphProperties.fromJson(j), p);
    expect(ParagraphProperties.fromJson(j).hashCode, p.hashCode);
    for (final s in ListStyle.values) {
      final q = ParagraphProperties(listStyle: s, lineSpacing: 0.85);
      expect(ParagraphProperties.fromJson(q.toJson()), q);
    }
    expect(ListStyle.values.map((s) => s.name), [
      'none',
      'bullet',
      'number',
      'letter',
    ]);
  });

  test('integer JSON line spacing reads as a double', () {
    final p = ParagraphProperties.fromJson({'line_spacing': 2});
    expect(p.lineSpacing, 2.0);
    expect(p.unknown, isEmpty);
  });

  for (final bad in <Object?>[0, -1, 'x', 0.0, -0.5, true]) {
    test('bad line spacing $bad is kept raw, not applied', () {
      final p = ParagraphProperties.fromJson({'line_spacing': bad});
      expect(p.lineSpacing, 1.0);
      expect(p.unknown, {'line_spacing': bad});
      expect(p.toJson()['line_spacing'], bad);
    });
  }

  test('non-finite line spacing is rejected at parse', () {
    // JSON cannot carry NaN/Infinity, but a decoded map can.
    for (final bad in [double.nan, double.infinity, double.negativeInfinity]) {
      final p = ParagraphProperties.fromJson({'line_spacing': bad});
      expect(p.lineSpacing, 1.0);
      expect(p.unknown.containsKey('line_spacing'), isTrue);
    }
  });

  test('bad line spacing survives through Paragraph and Text', () {
    final json = {
      'properties': {'alignment': 'left', 'list_level': 0, 'line_spacing': -2},
      'runs': const <Object?>[],
    };
    final paragraph = Paragraph.fromJson(json);
    expect(paragraph.properties.lineSpacing, 1.0);
    expect(paragraph.toJson(), json);
  });

  test('unknown future list_style value is preserved', () {
    final p = ParagraphProperties.fromJson({'list_style': 'roman'});
    expect(p.listStyle, ListStyle.none);
    expect(p.unknown, {'list_style': 'roman'});
    expect(p.toJson()['list_style'], 'roman');
  });

  test('auto_grow: false is written, true is omitted, bad kept raw', () {
    final off = Textbox(geometry: _g, text: Text(const []), autoGrow: false);
    expect((off.toJson()['textbox']! as Map)['auto_grow'], false);
    final back = CanvasObject.fromJson(off.toJson()) as Textbox;
    expect(back.autoGrow, isFalse);
    expect(back, off);
    expect(back == Textbox(geometry: _g, text: Text(const [])), isFalse);

    final on = CanvasObject.fromJson(_textboxJson({'auto_grow': true}));
    expect((on as Textbox).autoGrow, isTrue);

    final bad = CanvasObject.fromJson(_textboxJson({'auto_grow': 'no'}));
    expect((bad as Textbox).autoGrow, isTrue);
    expect(bad.unknown, {'auto_grow': 'no'});
    expect((bad.toJson()['textbox']! as Map)['auto_grow'], 'no');
  });

  test('files without the new keys are byte-identical after round trip', () {
    final json = _textboxJson({
      'text': {
        'paragraphs': [
          {
            'properties': {'alignment': 'center', 'list_level': 1},
            'runs': const <Object?>[],
          },
        ],
      },
    });
    final before = jsonEncode(json);
    final obj = CanvasObject.fromJson(json);
    expect(jsonEncode(obj.toJson()), before);
  });

  test('autoGrow false and paragraph fields survive seed and projection', () {
    final text = Text([
      Paragraph(
        ParagraphProperties(
          listStyle: ListStyle.letter,
          lineSpacing: 1.25,
          listLevel: 1,
        ),
        const [],
      ),
    ]);
    final p = Presentation(
      slides: [
        Slide(
          id: 's',
          contents: [
            SlideObject(
              id: 'tb',
              object: Textbox(
                geometry: _g,
                text: text,
                autoGrow: false,
                unknown: const {'future': 1},
              ),
            ),
          ],
        ),
      ],
    );
    final editor = DocumentEditor(DocStore(), LamportClock('A'));
    editor.transact('Import', (tx) => seedPresentation(tx, p));
    expect(editor.store.node('tb')!.props['auto_grow'], false);
    final projected = projectPresentation(editor.store);
    final tb = projected.slides.single.contents.single.object as Textbox;
    expect(tb.autoGrow, isFalse);
    expect(tb.text, text);
    expect(projected, p);
  });

  test('autoGrow true is not written to the store', () {
    final editor = DocumentEditor(DocStore(), LamportClock('A'));
    editor.transact('Import', (tx) => seedPresentation(tx, fullPresentation()));
    expect(
      editor.store.node('slide-1-title')!.props.containsKey('auto_grow'),
      isFalse,
    );
  });

  test('a malformed auto_grow store prop is kept in unknown', () {
    final editor = DocumentEditor(DocStore(), LamportClock('A'));
    editor.transact('Build', (tx) {
      seedPresentation(tx, fullPresentation());
      tx.set('slide-1-title', Prop.autoGrow, 'maybe');
    });
    final tb =
        projectPresentation(editor.store).slides.first.contents.first.object
            as Textbox;
    expect(tb.autoGrow, isTrue);
    expect(tb.unknown['auto_grow'], 'maybe');
  });

  test('full presentation uses the new fields and snapshots round-trip', () {
    final full = fullPresentation();
    final snapshot = jsonDecode(
      jsonEncode(presentationToSnapshot(full)),
    ) as Map<String, Object?>;
    expect(jsonEncode(snapshot), contains('"list_style":"bullet"'));
    expect(jsonEncode(snapshot), contains('"line_spacing":1.5'));
    expect(jsonEncode(snapshot), contains('"auto_grow":false'));
    expect(presentationFromSnapshot(snapshot), full);
  });
}
