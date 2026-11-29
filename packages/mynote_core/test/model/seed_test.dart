import 'dart:convert';

import 'package:mynote_core/mynote_core.dart';
import 'package:test/test.dart';

import '../fixtures/full_presentation.dart';

void main() {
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
    expect(store.node('slide-1-title')!.props['future_glow'], {'radius': 3});
    expect(store.children('slide-1-group', ListName.children), [
      'group-shape',
      'group-inner',
    ]);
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

  test('equality is deep', () {
    expect(fullPresentation(), fullPresentation());
    expect(fullPresentation().hashCode, fullPresentation().hashCode);
    expect(
      ShapePath('star', const {'points': 5}),
      isNot(ShapePath('star', const {'points': 6})),
    );
  });
}
