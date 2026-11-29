import 'package:freenote_core/freenote_core.dart';
import 'package:test/test.dart';

Stylesheet _full() => Stylesheet(
  palette: [Color(0.1, 0.2, 0.8, 1)],
  paragraphStyles: [
    ParagraphStyleDef(
      name: 'Title',
      character: CharacterProperties(
        fontName: 'Inter',
        fontSize: 64,
        bold: true,
        color: Color(0, 0, 0, 1),
      ),
      paragraph: ParagraphProperties(alignment: ParagraphAlignment.center),
    ),
  ],
  objectStyles: {
    ObjectStyleKind.shape: [
      ObjectStyleDef(
        id: 'shape_1',
        name: 'Blue filled shape',
        fill: ColorFill(Color(0.1, 0.2, 0.8, 1)),
        textColor: Color(1, 1, 1, 1),
      ),
    ],
  },
);

void main() {
  test('empty stylesheet serializes to empty map and round-trips '
      'byte-identically', () {
    expect(Stylesheet.empty.toJson(), isEmpty);
    final p = Presentation();
    final snap = presentationToSnapshot(p);
    expect(snap['stylesheet'], equals(<String, Object?>{}));
    expect((snap['stylesheet'] as Map).containsKey('type_identifier'), isFalse);
    expect(presentationFromSnapshot(snap), equals(p));
  });

  test('palette, paragraph styles and object styles round-trip through JSON, '
      'snapshot and store', () {
    final p = Presentation(stylesheet: _full());
    expect(Stylesheet.fromJson(_full().toJson()), equals(_full()));
    final snap = presentationToSnapshot(p);
    final ss = snap['stylesheet'] as Map<String, Object?>;
    expect(ss.containsKey('type_identifier'), isFalse);
    expect(
      ((ss['palette'] as List).single as Map)['type_identifier'],
      '${kTypeIdentifierPrefix}color',
    );
    expect(presentationFromSnapshot(snap), equals(p));
    final store = DocStore();
    DocumentEditor(
      store,
      LamportClock('A'),
    ).transact('Import', (tx) => seedPresentation(tx, p));
    expect(projectPresentation(store), equals(p));
  });

  test('unknown keys inside stylesheet, paragraph style and object style are '
      'preserved', () {
    final json = <String, Object?>{
      'x_top': 1,
      'paragraph_styles': [
        {'name': 'A', 'x_ps': true},
      ],
      'object_styles': {
        'text': [
          {
            'id': 't',
            'x_os': [1, 2],
          },
        ],
      },
    };
    final ss = Stylesheet.fromJson(json);
    expect(ss.unknown, {'x_top': 1});
    expect(ss.paragraphStyle('A')!.unknown, {'x_ps': true});
    expect(ss.objectStyle(ObjectStyleKind.text, 't')!.unknown, {
      'x_os': [1, 2],
    });
    expect(ss.toJson()['x_top'], 1);
    final p = Presentation(stylesheet: ss);
    expect(presentationFromSnapshot(presentationToSnapshot(p)), equals(p));
  });

  test('malformed stylesheet entries stay raw in unknown without throwing on '
      'open', () {
    final json = <String, Object?>{
      'palette': 'nope',
      'object_styles': {
        'shape': [
          {'id': 's', 'opacity': 2},
        ],
      },
      'paragraph_styles': [
        {'name': 'Ok'},
      ],
    };
    final ss = Stylesheet.fromJson(json);
    expect(ss.palette, isEmpty);
    expect(ss.objectStyles, isEmpty);
    expect(ss.paragraphStyle('Ok'), isNotNull);
    expect(ss.unknown['palette'], 'nope');
    expect(ss.unknown.containsKey('object_styles'), isTrue);
    expect(Stylesheet.fromJson(ss.toJson()), equals(ss));
    expect(
      () => ObjectStyleDef.fromJson({'id': 'x', 'opacity': 1.5}),
      throwsFormatException,
    );
    expect(
      () => ObjectStyleDef.fromJson({'id': 'x', 'opacity': double.nan}),
      throwsFormatException,
    );
  });

  test('withParagraphStyle and withObjectStyle replace in place preserving '
      'order and unknown', () {
    var ss = Stylesheet(
      paragraphStyles: [
        ParagraphStyleDef(name: 'A'),
        ParagraphStyleDef(name: 'B'),
      ],
      objectStyles: {
        ObjectStyleKind.line: [
          ObjectStyleDef(id: '1'),
          ObjectStyleDef(id: '2'),
        ],
      },
      unknown: {'x': 1},
    );
    ss = ss.withParagraphStyle(
      ParagraphStyleDef(name: 'A', character: CharacterProperties(bold: true)),
    );
    expect([for (final s in ss.paragraphStyles) s.name], ['A', 'B']);
    expect(ss.paragraphStyle('A')!.character.bold, isTrue);
    ss = ss.withObjectStyle(
      ObjectStyleKind.line,
      ObjectStyleDef(id: '1', opacity: 0.5),
    );
    expect(
      [for (final s in ss.objectStylesFor(ObjectStyleKind.line)) s.id],
      ['1', '2'],
    );
    expect(ss.objectStyle(ObjectStyleKind.line, '1')!.opacity, 0.5);
    ss = ss.withObjectStyle(ObjectStyleKind.image, ObjectStyleDef(id: 'i'));
    expect(ss.objectStylesFor(ObjectStyleKind.image), hasLength(1));
    expect(ss.unknown, {'x': 1});
    expect(ss.isEmpty, isFalse);
    expect(Stylesheet.empty.isEmpty, isTrue);
  });

  test('withParagraphStyle appends a new style keeping order and unknown', () {
    final ss = Stylesheet(
      paragraphStyles: [ParagraphStyleDef(name: 'A')],
      unknown: {'x': 1},
    ).withParagraphStyle(ParagraphStyleDef(name: 'B'));
    expect([for (final s in ss.paragraphStyles) s.name], ['A', 'B']);
    expect(ss.unknown, {'x': 1});
    final fromEmpty = Stylesheet.empty.withParagraphStyle(
      ParagraphStyleDef(name: 'Z'),
    );
    expect(fromEmpty.paragraphStyles.single.name, 'Z');
  });

  test('unknown keys appear unchanged and untagged in the snapshot', () {
    final p = Presentation(
      stylesheet: Stylesheet.fromJson({
        'paragraph_styles': [
          {'name': 'A', 'x_ps': true},
        ],
        'object_styles': {
          'text': [
            {
              'id': 't',
              'x_os': {
                'k': [1, 2],
              },
            },
          ],
        },
      }),
    );
    final ss = presentationToSnapshot(p)['stylesheet'] as Map<String, Object?>;
    final ps = (ss['paragraph_styles'] as List).single as Map;
    expect(ps['x_ps'], true);
    expect(ps['type_identifier'], '${kTypeIdentifierPrefix}paragraph-style');
    final os = ((ss['object_styles'] as Map)['text'] as List).single as Map;
    expect(os['x_os'], {
      'k': [1, 2],
    });
    expect(os['type_identifier'], '${kTypeIdentifierPrefix}object-style');
  });

  test('malformed stylesheet values survive Presentation, snapshot and store '
      'and are written back raw', () {
    final raw = <String, Object?>{
      'palette': 'nope',
      'object_styles': {
        'shape': [
          {'id': 's', 'opacity': 2},
        ],
      },
    };
    final p = Presentation.fromJson({
      'id': 'x',
      'stylesheet': raw,
      'layouts': <Object?>[],
      'slides': <Object?>[],
    });
    expect(p.stylesheet.toJson(), raw);
    expect(
      (p.toJson()['stylesheet'] as Map<String, Object?>)['palette'],
      'nope',
    );
    expect(
      presentationFromSnapshot(presentationToSnapshot(p)).stylesheet.toJson(),
      raw,
    );
    final store = DocStore();
    DocumentEditor(
      store,
      LamportClock('A'),
    ).transact('Import', (tx) => seedPresentation(tx, p));
    expect(projectPresentation(store).stylesheet.toJson(), raw);
  });

  test('ObjectStyleDef constructor rejects invalid opacity', () {
    for (final bad in [-0.1, 1.5, double.nan, double.infinity]) {
      expect(() => ObjectStyleDef(id: 'x', opacity: bad), throwsArgumentError);
    }
    expect(ObjectStyleDef(id: 'x', opacity: 0).opacity, 0);
  });
}
