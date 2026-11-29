import 'dart:convert';

import 'package:freenote_core/freenote_core.dart';
import 'package:test/test.dart';

import '../fixtures/full_presentation.dart';

void main() {
  _seedObjectTests();
  test('seed then project is identity', () {
    final full = fullPresentation();
    final editor = DocumentEditor(DocStore(), LamportClock('A'));
    editor.transact('Import', (tx) => seedPresentation(tx, full));
    final projected = projectPresentation(editor.store);
    // Compare JSON first for a readable diff, then the values themselves.
    expect(projected.toJson(), full.toJson());
    expect(projected, full);
    expect(projected.hashCode, full.hashCode);
  });

  test('seedSlide with fresh ids duplicates contents under new ids', () {
    final full = fullPresentation();
    final editor = DocumentEditor(DocStore(), LamportClock('A'));
    editor.transact('Import', (tx) => seedPresentation(tx, full));
    late ObjectId newId;
    editor.transact(
      'Duplicate',
      (tx) => newId = seedSlide(tx, full.slides[0], index: 1),
    );
    final p = projectPresentation(editor.store);
    expect(p.slides, hasLength(full.slides.length + 1));
    expect(p.slides[1].id, newId);
    expect(p.slides[0], full.slides[0]);
    expect(p.slides[2], full.slides[1]);

    Iterable<String> ids(List<SlideObject> os) sync* {
      for (final o in os) {
        yield o.id;
        final c = o.object;
        if (c is Group) yield* ids(c.children);
      }
    }

    final original = ids(full.slides[0].contents).toList();
    final copy = ids(p.slides[1].contents).toList();
    expect(original.length, greaterThan(3));
    expect(copy, hasLength(original.length));
    expect(copy.toSet().intersection(original.toSet()), isEmpty);
    expect(copy.toSet(), hasLength(copy.length));
    expect(p.slides[1].id, isNot(full.slides[0].id));

    // Same content once ids are normalised.
    String normalised(Slide s, List<String> order) {
      var json = jsonEncode(s.toJson());
      for (var i = 0; i < order.length; i++) {
        json = json.replaceAll('"${order[i]}"', '"id-$i"');
      }
      return json.replaceAll('"${s.id}"', '"slide"');
    }

    expect(normalised(p.slides[1], copy), normalised(full.slides[0], original));
  });

  test('seedSlide appends by default and keeps ids when asked', () {
    final full = fullPresentation();
    final editor = DocumentEditor(DocStore(), LamportClock('A'));
    editor.transact('Import', (tx) => seedPresentation(tx, full));
    final slide = full.slides[0];
    editor.transact('Append', (tx) => seedSlide(tx, slide));
    expect(projectPresentation(editor.store).slides.last.id, isNot(slide.id));

    final other = DocumentEditor(DocStore(), LamportClock('B'));
    other.transact(
      'Empty',
      (tx) => seedPresentation(tx, Presentation(slides: const [])),
    );
    other.transact('Keep', (tx) {
      expect(seedSlide(tx, slide, freshIds: false), slide.id);
    });
    expect(projectPresentation(other.store).slides, [slide]);
  });

  test('seed writes the documented store layout', () {
    final full = fullPresentation();
    final store = DocStore();
    DocumentEditor(
      store,
      LamportClock('A'),
    ).transact('Import', (tx) => seedPresentation(tx, full));

    final root = store.node(kPresentationId)!;
    expect(root.type, NodeType.presentation);
    expect(root.props[Prop.slideSize], {'width': 1024, 'height': 768});
    expect(root.props[Prop.themeName], 'Gradient');
    expect(store.children(kPresentationId, ListName.layouts), [
      'layout-title',
      'layout-blank',
    ]);
    expect(store.children(kPresentationId, ListName.slides), [
      'slide-1',
      'slide-2',
      'slide-3',
    ]);
    final shape = store.node('slide-1-shape')!;
    expect(shape.type, NodeType.shape);
    expect(shape.parent, 'slide-1');
    expect(shape.list, ListName.contents);
    expect(shape.props[Prop.position], {'x': 400, 'y': 400});
    expect(shape.props[Prop.size], {'width': 200, 'height': 100});
    expect(shape.props[Prop.rotation], -30);
    expect(shape.props[Prop.locked], true);
    expect(shape.props[Prop.presetIdentifier], 'basic-shape-3');
    // Nested values are stored as their toJson shape, without type ids.
    expect(shape.props[Prop.stroke], {
      'color': {
        'rgba': {
          'color_space': 'srgb',
          'red': 1.0,
          'green': 0.0,
          'blue': 0.0,
          'alpha': 1.0,
        },
      },
      'width': 1.0,
      'pattern': 'dash',
    });
    expect(store.node('slide-1-body')!.props[Prop.stroke], 'empty');
    expect(store.node('slide-1-image')!.props[Prop.shadow], 'none');
    expect(store.node('slide-1-title')!.props[Prop.placeholderType], 'title');
    expect(store.node('slide-1-title')!.props['u:future_glow'], {'radius': 3});
    expect(store.node('slide-1-title')!.props, isNot(contains('future_glow')));
    expect(store.children('slide-1-group', ListName.children), [
      'group-shape',
      'group-inner',
    ]);
    // Geometry and slide-object unknowns have their own registers.
    expect(shape.props[Prop.geometryExt], {'skew': 0.25});
    expect(shape.props[Prop.flip], {'horizontal': true, 'vertical': false});
    expect(store.node('slide-1-body')!.props.containsKey(Prop.flip), isFalse);
    expect(store.node('slide-1-image')!.props[Prop.crop], {
      'left': 0.1,
      'top': 0.2,
      'width': 0.5,
      'height': 0.6,
    });
    expect(store.node('slide-1-shape')!.props.containsKey(Prop.crop), isFalse);
    expect(shape.props[Prop.slideObjectExt], {
      'build_in': {'effect': 'fade'},
    });
    expect(shape.props.containsKey('build_in'), isFalse);
    expect(
      store.node('slide-1-body')!.props.containsKey(Prop.geometryExt),
      isFalse,
    );
    // Absent optional fields are not written.
    expect(store.node('slide-3')!.props.containsKey(Prop.background), isFalse);
  });

  test('model JSON round-trips through fromJson and jsonEncode', () {
    final full = fullPresentation();
    final decoded =
        jsonDecode(jsonEncode(full.toJson())) as Map<String, Object?>;
    expect(Presentation.fromJson(decoded), full);
  });

  test('value JSON shapes', () {
    expect(Color(0.1, 0.2, 0.3, 0.4).toJson(), {
      'rgba': {
        'color_space': 'srgb',
        'red': 0.1,
        'green': 0.2,
        'blue': 0.3,
        'alpha': 0.4,
      },
    });
    expect(Stroke.empty().toJson(), 'empty');
    expect(Shadow.none().toJson(), 'none');
    expect(
      Shadow(
        offset: 1,
        blur: 2,
        opacity: 0.5,
        angle: 90,
        color: Color(0, 0, 0, 1),
      ).toJson(),
      isA<Map<String, Object?>>().having((m) => m.keys, 'keys', ['dropShadow']),
    );
    expect(ColorFill(Color(0, 0, 0, 1)).toJson().keys, ['color']);
    expect(GradientFill(const [], 0).toJson().keys, ['gradient']);
    expect(ImageFill(Resource.indirect('x')).toJson().keys, ['image']);
    expect(Resource.indirect('x').toJson(), {
      'indirect': {'identifier': 'x'},
    });
    expect(Resource.base64('AA==').toJson(), {
      'base64': {'data': 'AA=='},
    });
    expect(
      Geometry(
        position: (x: 1, y: 2),
        size: (width: 3, height: 4),
        rotation: 5,
      ).toJson(),
      {
        'position': {'x': 1.0, 'y': 2.0},
        'size': {'width': 3.0, 'height': 4.0},
        'rotation': 5.0,
      },
    );
    expect(
      SlideObject(
        id: 'o',
        sourceKind: SourceKind.placeholder,
        placeholderType: PlaceholderType.slideNumber,
        object: Group(
          geometry: Geometry(
            position: (x: 0, y: 0),
            size: (width: 1, height: 1),
          ),
          children: const [],
        ),
      ).toJson(),
      {
        'id': 'o',
        'source_kind': 'placeholder',
        'placeholder_info': {'type': 'slide_number'},
        'is_visible': true,
        'object': {
          'group': {
            'geometry': {
              'position': {'x': 0.0, 'y': 0.0},
              'size': {'width': 1.0, 'height': 1.0},
              'rotation': 0.0,
            },
            'opacity': 1.0,
            'locked': false,
            'children': <Object?>[],
          },
        },
      },
    );
  });

  test('fromJson rejects malformed input with FormatException', () {
    expect(
      () => Fill.fromJson({'color': {}, 'image': {}}),
      throwsFormatException,
    );
    expect(() => Fill.fromJson({'plaid': {}}), throwsFormatException);
    expect(
      () => Color.fromJson({
        'rgba': {'red': 'x'},
      }),
      throwsFormatException,
    );
    expect(() => Stroke.fromJson('dashed'), throwsFormatException);
    expect(
      () => Slide.fromJson({'id': 's', 'is_skipped': false}),
      throwsFormatException,
    );
  });

  test('presentation id is always kPresentationId', () {
    final full = fullPresentation();
    expect(full.id, kPresentationId);
    final json = {...full.toJson(), 'id': 'other-tool-id'};
    expect(Presentation.fromJson(json).id, kPresentationId);
    expect(Presentation.fromJson(json), full);
  });

  test('unknown Fill variant round-trips through fromJson and toJson', () {
    final future = {
      'pattern': {'name': 'plaid', 'scale': 2},
    };
    final json = textboxJson(fill: future);
    final object = CanvasObject.fromJson(json) as Textbox;
    expect(object.fill, isNull);
    expect(object.unknown, {'fill': future});
    expect(object.toJson(), json);
  });

  test('malformed fill: save then load still loads and keeps the value', () {
    final editor = DocumentEditor(DocStore(), LamportClock('A'));
    editor.transact('Build', (tx) {
      seedPresentation(tx, fullPresentation());
      tx.set('slide-1-title', Prop.fill, 'not a fill');
    });
    final saved = jsonEncode(projectPresentation(editor.store).toJson());
    final loaded = Presentation.fromJson(jsonDecode(saved));
    final title = loaded.slides.first.contents.first.object as Textbox;
    expect(title.fill, isNull);
    expect(title.unknown['fill'], 'not a fill');
    expect(loaded, projectPresentation(editor.store));
  });

  test('lenient subfields: stroke pattern and paragraph properties', () {
    final red = Color(1, 0, 0, 1).toJson();
    expect(
      Stroke.fromJson({'color': red, 'width': 1}),
      Stroke(color: Color(1, 0, 0, 1), width: 1),
    );
    final dashDot = {'color': red, 'width': 1.0, 'pattern': 'dash_dot'};
    final stroke = Stroke.fromJson(dashDot);
    expect(stroke.pattern, StrokePattern.solid);
    expect(stroke.unknown, {'pattern': 'dash_dot'});
    expect(stroke.toJson(), dashDot);
    // A non-sRGB colour is kept raw by the object that holds it.
    final p3 = {
      'rgba': {
        'color_space': 'display_p3',
        'red': 1,
        'green': 0,
        'blue': 0,
        'alpha': 1,
      },
    };
    final chars = CharacterProperties.fromJson({'color': p3, 'bold': true});
    expect(chars.color, isNull);
    expect(chars.bold, isTrue);
    expect(chars.toJson(), {'bold': true, 'color': p3});
  });

  test('structural errors still throw FormatException', () {
    final ok = textboxJson();
    expect(
      () => CanvasObject.fromJson({...ok, 'shape': ok['textbox']}),
      throwsFormatException,
    );
    expect(() => CanvasObject.fromJson({}), throwsFormatException);
    expect(() => SlideObject.fromJson({'object': ok}), throwsFormatException);
    expect(
      () => SlideLayout.fromJson({'id': 'l', 'name': 'L'}),
      throwsFormatException,
    );
    expect(
      () => Presentation.fromJson({'id': 'p', 'slides': <Object?>[]}),
      throwsFormatException,
    );
    expect(
      () => Presentation.fromJson({
        'layouts': <Object?>[],
        'slides': <Object?>[],
      }),
      throwsFormatException,
    );
  });

  test('equality is deep', () {
    expect(fullPresentation(), fullPresentation());
    expect(fullPresentation().hashCode, fullPresentation().hashCode);
    expect(
      ShapePath('star', const {'points': 5}),
      isNot(ShapePath('star', const {'points': 6})),
    );
  });

  test('nested unknown keys round-trip through model JSON', () {
    final json = jsonDecode(
      jsonEncode(fullPresentation().toJson()),
    ) as Map<String, Object?>;
    (json['theme']! as Map)['variant'] = 'dark';
    (json['slide_size']! as Map)['unit'] = 'pt';
    final slide = (json['slides']! as List).first as Map;
    final title = (slide['contents']! as List).first as Map;
    (title['placeholder_info']! as Map)['index'] = 2;
    final textbox = (title['object']! as Map)['textbox']! as Map;
    ((textbox['geometry']! as Map)['position']! as Map)['z'] = 1.5;
    final expected = jsonDecode(jsonEncode(json));
    final loaded = Presentation.fromJson(json);
    expect(jsonDecode(jsonEncode(loaded.toJson())), expected);
    expect(Presentation.fromJson(loaded.toJson()), loaded);
  });

  test('gradient stop extra keys round-trip', () {
    final red = Color(1, 0, 0, 1).toJson();
    final gradient = {
      'gradient': {
        'stops': [
          {'fraction': 0.0, 'color': red, 'midpoint': 0.4},
          {'fraction': 1.0, 'color': red},
        ],
        'angle': 0.0,
      },
    };
    final fill = Fill.fromJson(gradient) as GradientFill;
    expect(fill.stops.first.unknown, {'midpoint': 0.4});
    expect(fill.stops.first.fraction, 0.0);
    expect(fill.stops.last.unknown, isEmpty);
    expect(jsonDecode(jsonEncode(fill.toJson())), gradient);
    expect(Fill.fromJson(fill.toJson()), fill);
    expect(
      fill,
      isNot(
        GradientFill([
          GradientStop(0, Color(1, 0, 0, 1)),
          GradientStop(1, Color(1, 0, 0, 1)),
        ], 0),
      ),
    );

    // And through the store.
    final object = SlideObject.fromJson({
      'id': 'o',
      'object': textboxJson(fill: gradient),
    });
    final p = Presentation(
      slides: [
        Slide(id: 's', contents: [object]),
      ],
    );
    final editor = DocumentEditor(DocStore(), LamportClock('A'));
    editor.transact('Import', (tx) => seedPresentation(tx, p));
    expect(projectPresentation(editor.store), p);
  });
}

Map<String, Object?> textboxJson({Object? fill}) => {
  'textbox': {
    'geometry': {
      'position': {'x': 0.0, 'y': 0.0},
      'size': {'width': 1.0, 'height': 1.0},
      'rotation': 0.0,
    },
    'opacity': 1.0,
    'locked': false,
    'text': {'paragraphs': <Object?>[]},
    'fill': ?fill,
  },
};

void _seedObjectTests() {
  Presentation deck() => fullPresentation();

  DocumentEditor imported() {
    final editor = DocumentEditor(DocStore(), LamportClock('A'));
    editor.transact('Import', (tx) => seedPresentation(tx, deck()));
    return editor;
  }

  SlideObject textbox(String id) => SlideObject(
    id: id,
    object: Textbox(
      geometry: Geometry(position: (x: 0, y: 0), size: (width: 5, height: 5)),
      text: Text(const []),
    ),
  );

  test('seedObject appends or inserts at index and keeps/renews ids', () {
    final editor = imported();
    late ObjectId appended, inserted, kept;
    editor.transact('Add', (tx) {
      appended = seedObject(tx, 'slide-2', ListName.contents, textbox('x'));
      inserted = seedObject(
        tx,
        'slide-2',
        ListName.contents,
        textbox('y'),
        index: 0,
      );
      kept = seedObject(
        tx,
        'slide-2',
        ListName.contents,
        textbox('z'),
        index: 1,
        freshIds: false,
      );
    });
    expect(appended, isNot('x'));
    expect(kept, 'z');
    final ids = editor.store.children('slide-2', ListName.contents);
    expect(ids.first, inserted);
    expect(ids[1], 'z');
    expect(ids.last, appended);
    expect(ids, hasLength(deck().slides[1].contents.length + 3));
  });

  test('seedObject renews ids of a nested group and seeds into a group', () {
    final editor = imported();
    final group = deck().slides[0].contents.firstWhere(
      (o) => o.id == 'slide-1-group',
    );
    late ObjectId copy;
    editor.transact(
      'Dup',
      (tx) => copy = seedObject(tx, 'slide-3', ListName.contents, group),
    );
    final p = projectPresentation(editor.store);
    final seeded = p.slides[2].contents.single;
    expect(seeded.id, copy);
    expect(copy, isNot(group.id));
    Iterable<String> ids(SlideObject o) sync* {
      yield o.id;
      final c = o.object;
      if (c is Group) {
        for (final k in c.children) {
          yield* ids(k);
        }
      }
    }

    final a = ids(group).toList(), b = ids(seeded).toList();
    expect(b, hasLength(a.length));
    expect(a.length, greaterThan(3));
    expect(b.toSet().intersection(a.toSet()), isEmpty);
    expect(seeded.toJson().toString().contains('group-inner'), isFalse);

    // Into an existing group's children list, at an index.
    editor.transact(
      'Into group',
      (tx) => seedObject(
        tx,
        'slide-1-group',
        ListName.children,
        textbox('n'),
        index: 0,
      ),
    );
    final g =
        projectPresentation(editor.store).slides[0].contents
                .firstWhere((o) => o.id == 'slide-1-group')
                .object
            as Group;
    expect(g.children.first.id, isNot('n'));
    expect(g.children, hasLength(3));
  });

  test('seedObject keeps ids, props and unknown objects exactly', () {
    final editor = imported();
    final src = deck().slides[0].contents;
    final other = DocumentEditor(DocStore(), LamportClock('B'));
    other.transact(
      'Empty',
      (tx) => seedPresentation(tx, Presentation(slides: [Slide(id: 'only')])),
    );
    other.transact('Copy', (tx) {
      for (final o in src) {
        seedObject(tx, 'only', ListName.contents, o, freshIds: false);
      }
    });
    expect(projectPresentation(other.store).slides.single.contents, src);
    expect(editor.store, isNotNull);
  });
}
