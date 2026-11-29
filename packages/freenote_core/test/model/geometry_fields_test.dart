import 'dart:convert';

import 'package:freenote_core/freenote_core.dart';
import 'package:test/test.dart';

import '../fixtures/full_presentation.dart';

Geometry _g({bool h = false, bool v = false, Map<String, Object?>? ext}) =>
    Geometry(
      position: (x: 1, y: 2),
      size: (width: 30, height: 40),
      flipHorizontal: h,
      flipVertical: v,
      unknown: ext ?? const {},
    );

Map<String, Object?> _imageJson(Map<String, Object?> extra) => {
  'image': {
    'geometry': _g().toJson(),
    'opacity': 1.0,
    'locked': false,
    'resource': Resource.indirect('a.png').toJson(),
    ...extra,
  },
};

Map<String, Object?> _imageBody(Map<String, Object?> json) =>
    json['image']! as Map<String, Object?>;

void main() {
  group('flip', () {
    test('defaults to false and is omitted from JSON', () {
      final j = _g().toJson();
      expect(j.containsKey('flip_horizontal'), isFalse);
      expect(j.containsKey('flip_vertical'), isFalse);
      expect(Geometry.fromJson(j).flipHorizontal, isFalse);
      expect(Geometry.fromJson(j).flipVertical, isFalse);
    });

    test('round-trips each combination', () {
      for (final (h, v) in [(true, false), (false, true), (true, true)]) {
        final g = _g(h: h, v: v);
        final j = g.toJson();
        expect(j.containsKey('flip_horizontal'), h);
        expect(j.containsKey('flip_vertical'), v);
        expect(Geometry.fromJson(j), g);
        expect(Geometry.fromJson(j).hashCode, g.hashCode);
      }
      expect(_g(h: true), isNot(_g()));
      expect(_g(v: true), isNot(_g(h: true)));
    });

    test('unknown geometry keys are preserved next to flip', () {
      final g = Geometry.fromJson({
        ..._g(h: true).toJson(),
        'skew': 0.5,
        'flip_diagonal': true,
      });
      expect(g.flipHorizontal, isTrue);
      expect(g.unknown, {'skew': 0.5, 'flip_diagonal': true});
      expect(g.toJson()['skew'], 0.5);
      expect(g.toJson()['flip_diagonal'], true);
    });

    test('a malformed flip value is kept raw and reads as false', () {
      final g = Geometry.fromJson({..._g().toJson(), 'flip_horizontal': 'yes'});
      expect(g.flipHorizontal, isFalse);
      expect(g.unknown, {'flip_horizontal': 'yes'});
      expect(g.toJson()['flip_horizontal'], 'yes');
    });

    test('store register is written only when a flip is set', () {
      final store = DocStore();
      DocumentEditor(store, LamportClock('A')).transact('Seed', (tx) {
        tx.create(NodeType.presentation, id: kPresentationId);
        final slide = tx.create(
          NodeType.slide,
          id: 's',
          parent: kPresentationId,
          list: ListName.slides,
        );
        for (final (id, g) in [
          ('plain', _g()),
          ('h', _g(h: true)),
          ('hv', _g(h: true, v: true)),
        ]) {
          seedObject(
            tx,
            slide,
            ListName.contents,
            SlideObject(
              id: id,
              object: Textbox(geometry: g, text: Text(const [])),
            ),
            freshIds: false,
          );
        }
      });
      expect(store.node('plain')!.props.containsKey(Prop.flip), isFalse);
      expect(store.node('h')!.props[Prop.flip], {
        'horizontal': true,
        'vertical': false,
      });
      expect(store.node('hv')!.props[Prop.flip], {
        'horizontal': true,
        'vertical': true,
      });
      final p = projectPresentation(store);
      final objs = p.slides.single.contents;
      expect(objs[0].object.geometry, _g());
      expect(objs[1].object.geometry, _g(h: true));
      expect(objs[2].object.geometry, _g(h: true, v: true));
    });

    test('malformed flip register is kept raw in the object unknown', () {
      final store = DocStore();
      DocumentEditor(store, LamportClock('A')).transact('Seed', (tx) {
        tx.create(NodeType.presentation, id: kPresentationId);
        final slide = tx.create(
          NodeType.slide,
          parent: kPresentationId,
          list: ListName.slides,
        );
        tx.create(
          NodeType.shape,
          id: 'o',
          parent: slide,
          list: ListName.contents,
          props: {Prop.flip: 'sideways'},
        );
      });
      final o = projectPresentation(store).slides.single.contents.single;
      expect(o.object.geometry.flipHorizontal, isFalse);
      expect(o.object.unknown, {'flip': 'sideways'});
    });

    test('concurrent move and flip both survive', () {
      final a = DocumentEditor(DocStore(), LamportClock('A'));
      a.transact('Seed', (tx) {
        tx.create(NodeType.presentation, id: kPresentationId);
        final slide = tx.create(
          NodeType.slide,
          id: 's',
          parent: kPresentationId,
          list: ListName.slides,
        );
        seedObject(
          tx,
          slide,
          ListName.contents,
          SlideObject(
            id: 'o',
            object: Textbox(geometry: _g(), text: Text(const [])),
          ),
          freshIds: false,
        );
      });
      final b = DocumentEditor(DocStore(), LamportClock('B'));
      b.applyRemote(a.store.log);
      final ta = a.transact(
        'Move',
        (tx) => tx.set('o', Prop.position, {'x': 5.0, 'y': 6.0}),
      );
      final tb = b.transact(
        'Flip',
        (tx) => tx.set('o', Prop.flip, {'horizontal': true, 'vertical': false}),
      );
      a.applyRemote(tb.ops);
      b.applyRemote(ta.ops);
      for (final e in [a, b]) {
        final g = projectPresentation(e.store)
            .slides
            .single
            .contents
            .single
            .object
            .geometry;
        expect(g.position, (x: 5.0, y: 6.0));
        expect(g.flipHorizontal, isTrue);
      }
    });
  });

  group('CropRect', () {
    test('full is the default and is omitted from image JSON', () {
      expect(const CropRect(), CropRect.full);
      final img = ImageObject(
        geometry: _g(),
        resource: Resource.indirect('a.png'),
      );
      expect(img.crop, CropRect.full);
      expect(_imageBody(img.toJson()).containsKey('crop'), isFalse);
    });

    test('round-trips and is written when not full', () {
      const crop = CropRect(left: 0.1, top: 0.25, width: 0.5, height: 0.5);
      final img = ImageObject(
        geometry: _g(),
        resource: Resource.indirect('a.png'),
        crop: crop,
      );
      final j = img.toJson();
      expect(_imageBody(j)['crop'], {
        'left': 0.1,
        'top': 0.25,
        'width': 0.5,
        'height': 0.5,
      });
      final back = CanvasObject.fromJson(j) as ImageObject;
      expect(back, img);
      expect(back.hashCode, img.hashCode);
      expect(back.crop, crop);
      expect(back, isNot(ImageObject(geometry: _g(), resource: img.resource)));
    });

    test('boundary values are accepted', () {
      for (final j in <Map<String, Object?>>[
        {'left': 0, 'top': 0, 'width': 1, 'height': 1},
        {'left': 0.7, 'top': 0, 'width': 0.3, 'height': 1},
        {'left': 0, 'top': 0.7, 'width': 1, 'height': 0.3},
        {'left': 0.999999, 'top': 0.5, 'width': 1e-6, 'height': 0.5},
        {'left': 1, 'top': 0, 'width': 1e-12, 'height': 1}, // 1 + tiny
      ]) {
        expect(CropRect.fromJson(j).isValid, isTrue, reason: '$j');
      }
      expect(CropRect.fromJson({'width': 0.5}).left, 0);
    });

    test('invalid crop is rejected: width 0, left+width>1, NaN', () {
      for (final j in <Object?>[
        {'left': 0, 'top': 0, 'width': 0, 'height': 1},
        {'left': 0, 'top': 0, 'width': 1, 'height': 0},
        {'left': 0, 'top': 0, 'width': -0.5, 'height': 1},
        {'left': 0.6, 'top': 0, 'width': 0.5, 'height': 1},
        {'left': 0, 'top': 0.6, 'width': 1, 'height': 0.5},
        {'left': -0.1, 'top': 0, 'width': 0.5, 'height': 1},
        {'left': 0, 'top': -0.1, 'width': 1, 'height': 0.5},
        {'left': double.nan, 'top': 0, 'width': 1, 'height': 1},
        {'left': 0, 'top': 0, 'width': double.infinity, 'height': 1},
        {'left': 0, 'top': 0, 'width': 1, 'height': double.nan},
        {'left': 'a', 'top': 0, 'width': 1, 'height': 1},
        'full',
        [1, 2],
      ]) {
        expect(() => CropRect.fromJson(j), throwsFormatException, reason: '$j');
      }
    });

    test('unknown keys inside crop survive fromJson/toJson', () {
      final j = {
        'left': 0.1,
        'top': 0,
        'width': 0.5,
        'height': 1,
        'rotation': 90,
        'nested': {'a': 1},
      };
      final c = CropRect.fromJson(j);
      expect(c.unknown, {
        'rotation': 90,
        'nested': {'a': 1},
      });
      expect(c.toJson()['rotation'], 90);
      expect(c.toJson()['nested'], {'a': 1});
      expect(c.toJson()['left'], 0.1);
      expect(CropRect.fromJson(c.toJson()), c);
      expect(CropRect.fromJson(c.toJson()).hashCode, c.hashCode);
      expect(c, isNot(const CropRect(left: 0.1, width: 0.5)));
      // Known keys win over an unknown map that names them.
      expect(const CropRect(unknown: {'left': 9}).toJson()['left'], 0);
    });

    test('a full crop with unknown keys is not omitted and not equal full', () {
      final c = CropRect.fromJson({
        'left': 0,
        'top': 0,
        'width': 1,
        'height': 1,
        'hint': 'x',
      });
      expect(c, isNot(CropRect.full));
      expect(const CropRect(), CropRect.full);
      final img = ImageObject(
        geometry: _g(),
        resource: Resource.indirect('a.png'),
        crop: c,
      );
      expect(_imageBody(img.toJson())['crop'], containsPair('hint', 'x'));
      expect(CanvasObject.fromJson(img.toJson()), img);
    });

    test('unknown crop keys round-trip through store and snapshot', () {
      const crop = CropRect(
        left: 0.2,
        width: 0.4,
        height: 0.5,
        unknown: {'rotation': 90},
      );
      final p = Presentation(
        slides: [
          Slide(
            id: 's',
            contents: [
              SlideObject(
                id: 'i',
                object: ImageObject(
                  geometry: _g(),
                  resource: Resource.indirect('a'),
                  crop: crop,
                ),
              ),
            ],
          ),
        ],
      );
      final editor = DocumentEditor(DocStore(), LamportClock('A'));
      editor.transact('Import', (tx) => seedPresentation(tx, p));
      expect(
        editor.store.node('i')!.props[Prop.crop],
        containsPair('rotation', 90),
      );
      final projected = projectPresentation(editor.store);
      expect(projected, p);
      final snap = jsonEncode(presentationToSnapshot(p));
      expect(snap, contains('"rotation":90'));
      final back = presentationFromSnapshot(
        jsonDecode(snap) as Map<String, Object?>,
      );
      expect(back, p);
      expect(jsonEncode(presentationToSnapshot(back)), snap);
    });

    test('isValid mirrors the fromJson rules', () {
      expect(CropRect.full.isValid, isTrue);
      expect(const CropRect(width: 0).isValid, isFalse);
      expect(const CropRect(left: 0.6, width: 0.5).isValid, isFalse);
      expect(const CropRect(left: 0.7, width: 0.3).isValid, isTrue);
      expect(CropRect(left: double.nan).isValid, isFalse);
    });

    test('an invalid crop is kept raw by the image and reads as full', () {
      final raw = {'left': 0.6, 'top': 0, 'width': 0.5, 'height': 1};
      final img = CanvasObject.fromJson(_imageJson({'crop': raw}));
      expect((img as ImageObject).crop, CropRect.full);
      expect(img.unknown, {'crop': raw});
      expect(_imageBody(img.toJson())['crop'], raw);
    });

    test('store round trip, omitted when full, bad register kept raw', () {
      const crop = CropRect(left: 0.2, width: 0.4, height: 0.5);
      final store = DocStore();
      DocumentEditor(store, LamportClock('A')).transact('Seed', (tx) {
        tx.create(NodeType.presentation, id: kPresentationId);
        final slide = tx.create(
          NodeType.slide,
          parent: kPresentationId,
          list: ListName.slides,
        );
        seedObject(
          tx,
          slide,
          ListName.contents,
          SlideObject(
            id: 'full',
            object: ImageObject(
              geometry: _g(),
              resource: Resource.indirect('a'),
            ),
          ),
          freshIds: false,
        );
        seedObject(
          tx,
          slide,
          ListName.contents,
          SlideObject(
            id: 'cropped',
            object: ImageObject(
              geometry: _g(),
              resource: Resource.indirect('a'),
              crop: crop,
            ),
          ),
          freshIds: false,
        );
        tx.create(
          NodeType.image,
          id: 'bad',
          parent: slide,
          list: ListName.contents,
          props: {
            Prop.crop: {'left': 2, 'top': 0, 'width': 1, 'height': 1},
          },
        );
      });
      expect(store.node('full')!.props.containsKey(Prop.crop), isFalse);
      expect(store.node('cropped')!.props[Prop.crop], crop.toJson());
      final objs = projectPresentation(store).slides.single.contents;
      expect((objs[0].object as ImageObject).crop, CropRect.full);
      expect((objs[1].object as ImageObject).crop, crop);
      final bad = objs[2].object as ImageObject;
      expect(bad.crop, CropRect.full);
      expect(bad.unknown, {
        'crop': {'left': 2, 'top': 0, 'width': 1, 'height': 1},
      });
    });
  });

  test('older file without flip/crop is byte-identical after round trip', () {
    // The shared fixture carries flip and crop; use a deck without them.
    final plain = Presentation(
      slides: [
        Slide(
          id: 's1',
          contents: [
            SlideObject(
              id: 'o1',
              object: ImageObject(
                geometry: _g(ext: const {'skew': 1}),
                resource: Resource.indirect('a.png'),
              ),
            ),
            SlideObject(
              id: 'o2',
              object: Group(geometry: _g(), children: const []),
            ),
          ],
        ),
      ],
    );
    final before = jsonEncode(presentationToSnapshot(plain));
    expect(before, isNot(contains('flip')));
    expect(before, isNot(contains('crop')));
    final editor = DocumentEditor(DocStore(), LamportClock('A'));
    editor.transact('Import', (tx) => seedPresentation(tx, plain));
    final after = jsonEncode(
      presentationToSnapshot(projectPresentation(editor.store)),
    );
    expect(after, before);
    final parsed = presentationFromSnapshot(
      jsonDecode(before) as Map<String, Object?>,
    );
    expect(jsonEncode(presentationToSnapshot(parsed)), before);
  });

  test('snapshot round trip of the fixture keeps flip and crop', () {
    final full = fullPresentation();
    final back = presentationFromSnapshot(
      jsonDecode(jsonEncode(presentationToSnapshot(full)))
          as Map<String, Object?>,
    );
    expect(back, full);
  });
}
