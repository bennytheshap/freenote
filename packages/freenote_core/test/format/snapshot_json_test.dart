import 'dart:convert';
import 'dart:io';

import 'package:json_schema/json_schema.dart';
import 'package:freenote_core/freenote_core.dart';
import 'package:test/test.dart';

import '../fixtures/full_presentation.dart';

const _prefix = 'org.getdown.freenote.content.';

/// A JSON-only deep copy (also turns the codec output into what a file
/// read with `jsonDecode` would give).
Map<String, Object?> _copy(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

JsonSchema _loadSchema() => JsonSchema.create(
  File('schema/freenote-1.0.schema.json').readAsStringSync(),
);

Map<String, Object?> _slide(Map<String, Object?> snapshot, int i) =>
    (snapshot['slides']! as List)[i] as Map<String, Object?>;

Map<String, Object?> _object(Map<String, Object?> slide, int i) =>
    (slide['contents']! as List)[i] as Map<String, Object?>;

void main() {
  test('snapshot round-trip is identity', () {
    final full = fullPresentation();
    final snapshot = presentationToSnapshot(full);
    final decoded = _copy(snapshot);
    final back = presentationFromSnapshot(decoded);
    expect(back.toJson(), full.toJson());
    expect(back, full);
    expect(presentationToSnapshot(back), decoded);
  });

  test('snapshot has the documented shape and type identifiers', () {
    final snapshot = _copy(presentationToSnapshot(fullPresentation()));
    expect(snapshot.keys.toSet(), {
      'type_identifier',
      'id',
      'slide_size',
      'theme',
      'stylesheet',
      'layouts',
      'slides',
      'extensions',
    });
    expect(snapshot['type_identifier'], '${_prefix}presentation');
    expect(snapshot['id'], kPresentationId);
    expect(snapshot['theme'], {
      'type_identifier': '${_prefix}theme',
      'name': 'Gradient',
    });
    // Freenote-only data stays as it was, untagged.
    expect(snapshot['extensions'], {
      'org.getdown.freenote': {'version': 1},
    });

    final layout = (snapshot['layouts']! as List).first as Map;
    expect(layout['type_identifier'], '${_prefix}slide-layout');

    final slide = _slide(snapshot, 0);
    expect(slide['type_identifier'], '${_prefix}slide');

    final title = _object(slide, 0);
    expect(title.keys.toSet(), {
      'type_identifier',
      'id',
      'source_kind',
      'placeholder_info',
      'is_visible',
      'object',
    });
    expect(title['type_identifier'], '${_prefix}slide-object');
    expect(title['placeholder_info'], {
      'type_identifier': '${_prefix}placeholder-info',
      'type': 'title',
    });
    final union = title['object']! as Map;
    expect(union.keys.toSet(), {'type_identifier', 'textbox'});
    expect(union['type_identifier'], '${_prefix}canvas-object');
    final textbox = union['textbox']! as Map;
    expect(textbox['type_identifier'], '${_prefix}textbox');
    expect(
      (textbox['geometry']! as Map)['type_identifier'],
      '${_prefix}geometry',
    );
    // Opaque unknown values are written back untouched.
    expect(textbox['future_glow'], {'radius': 3});
    final fill = textbox['fill']! as Map;
    expect(fill['type_identifier'], '${_prefix}fill');
    final color = fill['color']! as Map;
    expect(color['type_identifier'], '${_prefix}color');
    expect((color['rgba']! as Map)['type_identifier'], '${_prefix}color.rgba');

    final shapeUnion = _object(slide, 2)['object']! as Map;
    final shape = shapeUnion['shape']! as Map;
    expect(shape['type_identifier'], '${_prefix}shape');
    expect((shape['path']! as Map)['type_identifier'], '${_prefix}path');
    // A parameter dictionary is not an object type: no identifier.
    expect((shape['path']! as Map)['params'], {'corner_radius': 8});

    final group = (_object(slide, 5)['object']! as Map)['group']! as Map;
    expect(group['type_identifier'], '${_prefix}group');
    final child = (group['children']! as List).first as Map;
    expect(child['type_identifier'], '${_prefix}slide-object');
  });

  test('snapshot validates against freenote-1.0.schema.json', () {
    final schema = _loadSchema();
    final snapshot = _copy(presentationToSnapshot(fullPresentation()));
    final result = schema.validate(snapshot);
    expect(result.errors, isEmpty);
    expect(result.isValid, isTrue);
  });

  test('schema rejects structural errors', () {
    final schema = _loadSchema();
    final good = _copy(presentationToSnapshot(fullPresentation()));

    final noContents = _copy(good);
    _slide(noContents, 0).remove('contents');
    expect(schema.validate(noContents).isValid, isFalse);

    final twoVariants = _copy(good);
    final union = _object(_slide(twoVariants, 0), 0)['object']! as Map;
    // A valid second variant, so only the one-key rule can reject it.
    union['chart'] = <String, Object?>{};
    expect(schema.validate(twoVariants).isValid, isFalse);

    // Deep inside text → run → character properties → colour.
    final wrongId = _copy(good);
    final textbox =
        (_object(_slide(wrongId, 0), 0)['object']! as Map)['textbox']! as Map;
    final paragraph = ((textbox['text']! as Map)['paragraphs']! as List).first;
    final run = ((paragraph as Map)['runs']! as List).first as Map;
    final color = (run['properties']! as Map)['color']! as Map;
    (color['rgba']! as Map)['type_identifier'] = '${_prefix}color.cmyk';
    expect(schema.validate(wrongId).isValid, isFalse);

    final noVariant = _copy(good);
    (_object(_slide(noVariant, 0), 0)['object']! as Map).remove('textbox');
    expect(schema.validate(noVariant).isValid, isFalse);
  });

  test('unknown properties round-trip', () {
    final json = _copy(presentationToSnapshot(fullPresentation()));
    json['future_top_level'] = {
      'nested': [1, 2, 3],
    };
    json['extensions'] = {
      'org.getdown.freenote': {
        'version': 2,
        'grid': {'spacing': 8},
      },
      'com.example.plugin': {'x': true},
    };
    final shape =
        (_object(_slide(json, 0), 2)['object']! as Map)['shape']!
            as Map<String, Object?>;
    shape['future_shape_key'] = {'corner_style': 'squircle'};
    _slide(json, 1)['future_slide_key'] = 'kept';
    // Extra keys inside nested known objects.
    (json['theme']! as Map)['variant'] = 'dark';
    (json['slide_size']! as Map)['unit'] = 'pt';
    (_object(_slide(json, 0), 0)['placeholder_info']! as Map)['index'] = 2;
    ((shape['geometry']! as Map)['position']! as Map)['z'] = 1.5;
    ((shape['geometry']! as Map)['size']! as Map)['depth'] = 3;

    final expected = _copy(json);
    final loaded = presentationFromSnapshot(json);
    expect(loaded.unknown['future_top_level'], {
      'nested': [1, 2, 3],
    });
    expect(loaded.themeUnknown, {'variant': 'dark'});
    expect(loaded.slideSizeUnknown, {'unit': 'pt'});
    final title = loaded.slides[0].contents[0];
    expect(title.placeholderUnknown, {'index': 2});
    final geometry = loaded.slides[0].contents[2].object.geometry;
    expect(geometry.positionUnknown, {'z': 1.5});
    expect(geometry.sizeUnknown, {'depth': 3});
    expect(_copy(presentationToSnapshot(loaded)), expected);
    expect(_loadSchema().validate(expected).isValid, isTrue);

    // And through the store.
    final editor = DocumentEditor(DocStore(), LamportClock('A'));
    editor.transact('Import', (tx) => seedPresentation(tx, loaded));
    final projected = projectPresentation(editor.store);
    expect(projected, loaded);
    expect(_copy(presentationToSnapshot(projected)), expected);
  });

  group('unknown keys that look like store keys', () {
    /// Loads [json] through the store (seed, then project) and saves it.
    Map<String, Object?> throughStore(Map<String, Object?> json) {
      final editor = DocumentEditor(DocStore(), LamportClock('A'));
      editor.transact(
        'Import',
        (tx) => seedPresentation(tx, presentationFromSnapshot(json)),
      );
      return _copy(presentationToSnapshot(projectPresentation(editor.store)));
    }

    test(r'slide unknown $deleted and $position do not delete or move', () {
      final json = _copy(presentationToSnapshot(fullPresentation()));
      _slide(json, 0)[r'$deleted'] = true;
      _slide(json, 0)[r'$position'] = {
        'parent': kPresentationId,
        'list': ListName.slides,
        'key': 'zzzz',
      };
      _slide(json, 1)[r'$deleted'] = true;
      final expected = _copy(json);

      final saved = throughStore(json);
      expect(
        [for (final s in saved['slides']! as List) (s as Map)['id']],
        ['slide-1', 'slide-2', 'slide-3'],
      );
      expect(_slide(saved, 0)[r'$deleted'], true);
      expect(_slide(saved, 0)[r'$position'], {
        'parent': kPresentationId,
        'list': ListName.slides,
        'key': 'zzzz',
      });
      expect(saved, expected);
    });

    test('canvas unknown slide-object and geometry keys change nothing', () {
      final json = _copy(presentationToSnapshot(fullPresentation()));
      final slideObject = _object(_slide(json, 0), 2);
      final shape =
          (slideObject['object']! as Map)['shape']! as Map<String, Object?>;
      shape['source_kind'] = 'placeholder';
      shape['is_visible'] = false;
      shape['slide_object_ext'] = {'build_in': 'wipe'};
      shape['rotation'] = 90;
      final expected = _copy(json);

      final saved = throughStore(json);
      final savedObject = _object(_slide(saved, 0), 2);
      expect(savedObject['source_kind'], slideObject['source_kind']);
      expect(savedObject['is_visible'], slideObject['is_visible']);
      final savedShape = (savedObject['object']! as Map)['shape']! as Map;
      expect((savedShape['geometry']! as Map)['rotation'], -30);
      expect(savedShape['rotation'], 90);
      expect(saved, expected);
      final loaded = presentationFromSnapshot(saved);
      final o = loaded.slides[0].contents[2];
      expect(o.sourceKind, SourceKind.user);
      expect(o.isVisible, isTrue);
      expect(o.unknown, fullPresentation().slides[0].contents[2].unknown);
      expect(o.object.geometry.rotation, -30);
    });

    test('presentation unknown theme_ext does not become theme content', () {
      final json = _copy(presentationToSnapshot(fullPresentation()));
      json['theme_ext'] = {'variant': 'dark'};
      final expected = _copy(json);

      final saved = throughStore(json);
      expect(saved['theme'], {
        'type_identifier': '${_prefix}theme',
        'name': 'Gradient',
      });
      expect(saved['theme_ext'], {'variant': 'dark'});
      expect(saved, expected);
    });

    test('unknown keys are stored with the u: prefix', () {
      final json = _copy(presentationToSnapshot(fullPresentation()));
      json['theme_ext'] = 1;
      _slide(json, 0)[r'$deleted'] = true;
      ((_object(_slide(json, 0), 2)['object']! as Map)['shape']!
              as Map)['rotation'] =
          90;
      final editor = DocumentEditor(DocStore(), LamportClock('A'));
      editor.transact(
        'Import',
        (tx) => seedPresentation(tx, presentationFromSnapshot(json)),
      );
      final store = editor.store;
      expect(kUnknownPrefix, 'u:');
      expect(store.valueOf(kPresentationId, 'u:theme_ext'), 1);
      expect(store.valueOf(kPresentationId, Prop.themeExt), isNull);
      expect(store.valueOf('slide-1', r'u:$deleted'), true);
      expect(store.node('slide-1')!.deleted, isFalse);
      expect(store.valueOf('slide-1-shape', 'u:rotation'), 90);
      expect(store.valueOf('slide-1-shape', Prop.rotation), -30);
    });
  });

  test('missing type identifiers are accepted on read', () {
    // A hand-written file may omit them; the position decides the type.
    final plain = _copy(fullPresentation().toJson());
    expect(presentationFromSnapshot(plain), fullPresentation());
  });

  test('missing required field throws FreenoteFormatException', () {
    final json = _copy(presentationToSnapshot(fullPresentation()));
    _slide(json, 0).remove('contents');
    expect(
      () => presentationFromSnapshot(json),
      throwsA(isA<FreenoteFormatException>()),
    );

    final noSlides = _copy(presentationToSnapshot(fullPresentation()))
      ..remove('slides');
    expect(
      () => presentationFromSnapshot(noSlides),
      throwsA(
        isA<FreenoteFormatException>().having(
          (e) => e.message,
          'message',
          contains('slides'),
        ),
      ),
    );
  });

  test('wrong union shape throws FreenoteFormatException', () {
    final json = _copy(presentationToSnapshot(fullPresentation()));
    final union = _object(_slide(json, 0), 0)['object']! as Map;
    union['shape'] = union['textbox'];
    expect(
      () => presentationFromSnapshot(json),
      throwsA(isA<FreenoteFormatException>()),
    );

    final empty = _copy(presentationToSnapshot(fullPresentation()));
    (_object(_slide(empty, 0), 0)['object']! as Map).remove('textbox');
    expect(
      () => presentationFromSnapshot(empty),
      throwsA(isA<FreenoteFormatException>()),
    );
  });

  test('unknown object variant round-trips', () {
    final chart = <String, Object?>{
      'type_identifier': '${_prefix}chart',
      'geometry': {
        'type_identifier': '${_prefix}geometry',
        'position': {'x': 10, 'y': 20},
        'size': {'width': 300, 'height': 200},
        'rotation': 0,
      },
      'series': [
        {'label': 'Q1', 'value': 3},
      ],
    };
    final json = _copy(presentationToSnapshot(fullPresentation()));
    (_slide(json, 2)['contents']! as List).add({
      'type_identifier': '${_prefix}slide-object',
      'id': 'slide-3-chart',
      'source_kind': 'user',
      'is_visible': true,
      'object': {'type_identifier': '${_prefix}canvas-object', 'chart': chart},
    });
    final expected = _copy(json);

    final loaded = presentationFromSnapshot(json);
    final object = loaded.slides[2].contents.single.object;
    expect(object, isA<UnknownObject>());
    object as UnknownObject;
    expect(object.variant, 'chart');
    expect(object.raw, chart);
    expect(object.geometry.size, (width: 300, height: 200));

    expect(_copy(presentationToSnapshot(loaded)), expected);
    expect(_loadSchema().validate(expected).isValid, isTrue);
  });

  test('unknown object variant with a non-object value round-trips', () {
    final json = _copy(presentationToSnapshot(fullPresentation()));
    (_slide(json, 2)['contents']! as List).add({
      'type_identifier': '${_prefix}slide-object',
      'id': 'slide-3-chart',
      'source_kind': 'user',
      'is_visible': true,
      'object': {
        'type_identifier': '${_prefix}canvas-object',
        'chart': 'default',
      },
    });
    final expected = _copy(json);

    final loaded = presentationFromSnapshot(json);
    final object = loaded.slides[2].contents.single.object as UnknownObject;
    expect(object.variant, 'chart');
    expect(object.raw, 'default');
    expect(_copy(presentationToSnapshot(loaded)), expected);
    expect(_loadSchema().validate(expected).isValid, isTrue);
  });
}
