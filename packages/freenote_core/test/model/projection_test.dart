import 'package:freenote_core/freenote_core.dart';
import 'package:test/test.dart';

DocumentEditor newEditor() => DocumentEditor(DocStore(), LamportClock('A'));

/// Creates the presentation node and one slide; returns the slide id.
ObjectId addDeckWithSlide(TxBuilder tx) {
  tx.create(NodeType.presentation, id: kPresentationId);
  return tx.create(
    NodeType.slide,
    parent: kPresentationId,
    list: ListName.slides,
  );
}

Map<String, Object?> textJson(String s) => Text([
  Paragraph(ParagraphProperties(), [TextRun(s, CharacterProperties())]),
]).toJson();

void main() {
  test('empty store projects default presentation', () {
    final editor = newEditor();
    editor.transact(
      'New',
      (tx) => tx.create(NodeType.presentation, id: kPresentationId),
    );
    final p = projectPresentation(editor.store);
    expect(p.id, kPresentationId);
    expect(p.slideSize, (width: 1920.0, height: 1080.0));
    expect(p.themeName, 'Basic White');
    expect(p.stylesheet.isEmpty, isTrue);
    expect(p.layouts, isEmpty);
    expect(p.slides, isEmpty);
    expect(p.unknown, isEmpty);

    // A store without even the presentation node projects the same.
    expect(projectPresentation(DocStore()), p);
  });

  test('slide with textbox and shape projects in z-order', () {
    final editor = newEditor();
    editor.transact('Build', (tx) {
      final slide = addDeckWithSlide(tx);
      tx.create(
        NodeType.textbox,
        parent: slide,
        list: ListName.contents,
        props: {Prop.text: textJson('hi')},
      );
      tx.create(
        NodeType.shape,
        parent: slide,
        list: ListName.contents,
        props: {Prop.path: ShapePath('ellipse', const {}).toJson()},
      );
    });
    final p = projectPresentation(editor.store);
    expect(p.slides, hasLength(1));
    final objects = p.slides.single.contents.map((o) => o.object).toList();
    expect(objects, [isA<Textbox>(), isA<ShapeObject>()]);
    final textbox = objects[0] as Textbox;
    expect(textbox.text.paragraphs.single.runs.single.text, 'hi');
    expect((objects[1] as ShapeObject).path.preset, 'ellipse');

    // Defaults for absent props.
    final first = p.slides.single.contents.first;
    expect(first.sourceKind, SourceKind.user);
    expect(first.placeholderType, isNull);
    expect(first.isVisible, isTrue);
    expect(textbox.opacity, 1.0);
    expect(textbox.locked, isFalse);
    expect(textbox.geometry.rotation, 0.0);
    expect(p.slides.single.isSkipped, isFalse);
  });

  test('geometry assembled from separate registers', () {
    final editor = newEditor();
    late ObjectId shape;
    editor.transact('Build', (tx) {
      final slide = addDeckWithSlide(tx);
      shape = tx.create(
        NodeType.shape,
        parent: slide,
        list: ListName.contents,
        props: {Prop.path: ShapePath('rectangle', const {}).toJson()},
      );
    });
    editor.transact(
      'Move',
      (tx) => tx.set(shape, Prop.position, {'x': 10, 'y': 20}),
    );
    editor.transact(
      'Resize',
      (tx) => tx.set(shape, Prop.size, {'width': 300, 'height': 150.5}),
    );
    editor.transact('Rotate', (tx) => tx.set(shape, Prop.rotation, 45));

    final object = projectPresentation(editor.store)
        .slides
        .single
        .contents
        .single
        .object;
    expect(
      object.geometry,
      Geometry(
        position: (x: 10, y: 20),
        size: (width: 300, height: 150.5),
        rotation: 45,
      ),
    );
  });

  test('deleted slide is not projected', () {
    final editor = newEditor();
    late ObjectId s1, s2;
    editor.transact('Build', (tx) {
      s1 = addDeckWithSlide(tx);
      s2 = tx.create(
        NodeType.slide,
        parent: kPresentationId,
        list: ListName.slides,
      );
    });
    editor.transact('Delete', (tx) => tx.delete(s1));
    final slides = projectPresentation(editor.store).slides;
    expect(slides.map((s) => s.id), [s2]);
  });

  test('group children projected recursively', () {
    final editor = newEditor();
    late ObjectId group, inner, leaf, sibling;
    editor.transact('Build', (tx) {
      final slide = addDeckWithSlide(tx);
      group = tx.create(NodeType.group, parent: slide, list: ListName.contents);
      inner = tx.create(NodeType.group, parent: group, list: ListName.children);
      leaf = tx.create(
        NodeType.textbox,
        parent: inner,
        list: ListName.children,
        props: {Prop.text: textJson('leaf')},
      );
      sibling = tx.create(
        NodeType.image,
        parent: group,
        list: ListName.children,
        props: {Prop.resource: Resource.indirect('a.png').toJson()},
      );
    });
    final top = projectPresentation(editor.store).slides.single.contents.single;
    expect(top.id, group);
    final g = top.object as Group;
    expect(g.children.map((c) => c.id), [inner, sibling]);
    final innerGroup = g.children.first.object as Group;
    expect(innerGroup.children.single.id, leaf);
    expect(innerGroup.children.single.object, isA<Textbox>());
    expect(
      (g.children.last.object as ImageObject).resource,
      Resource.indirect('a.png'),
    );
  });

  test('unknown props are kept in .unknown', () {
    final editor = newEditor();
    late ObjectId slide, shape;
    editor.transact('Build', (tx) {
      slide = addDeckWithSlide(tx);
      shape = tx.create(
        NodeType.shape,
        parent: slide,
        list: ListName.contents,
        props: {
          Prop.path: ShapePath('star', const {'points': 5}).toJson(),
        },
      );
    });
    editor.transact('Future', (tx) {
      tx.set(shape, 'future_glow', {'radius': 3});
      tx.set(slide, 'future_transition', 'swirl');
      tx.set(kPresentationId, 'future_meta', [1, 2]);
    });
    final p = projectPresentation(editor.store);
    final object = p.slides.single.contents.single.object as ShapeObject;
    expect(object.unknown, {
      'future_glow': {'radius': 3},
    });
    expect(p.slides.single.unknown, {'future_transition': 'swirl'});
    expect(p.unknown, {
      'future_meta': [1, 2],
    });
  });

  test('u:-prefixed props project into .unknown without the prefix', () {
    final editor = newEditor();
    editor.transact('Build', (tx) {
      final slide = addDeckWithSlide(tx);
      tx.create(
        NodeType.group,
        parent: slide,
        list: ListName.contents,
        props: {'u:rotation': 90, 'u:u:x': 1, 'future': 2},
      );
      tx.set(slide, r'u:$deleted', true);
    });
    final p = projectPresentation(editor.store);
    expect(p.slides.single.unknown, {r'$deleted': true});
    final object = p.slides.single.contents.single.object;
    expect(object.geometry.rotation, 0);
    expect(object.unknown, {'rotation': 90, 'u:x': 1, 'future': 2});
  });

  test('malformed known props are kept in .unknown instead of throwing', () {
    final editor = newEditor();
    editor.transact('Build', (tx) {
      final slide = addDeckWithSlide(tx);
      final shape = tx.create(
        NodeType.shape,
        parent: slide,
        list: ListName.contents,
      );
      tx.set(shape, Prop.fill, 'not a fill');
      tx.set(shape, Prop.opacity, 0.25);
      tx.set(shape, Prop.stroke, null);
    });
    final object =
        projectPresentation(editor.store).slides.single.contents.single.object
            as ShapeObject;
    expect(object.fill, isNull);
    expect(object.stroke, isNull);
    expect(object.opacity, 0.25);
    expect(object.path, ShapePath('rectangle', const {}));
    expect(object.unknown, {Prop.fill: 'not a fill'});
  });

  test('malformed defaulted props survive seed then project', () {
    final editor = newEditor();
    late ObjectId textbox;
    editor.transact('Build', (tx) {
      final slide = addDeckWithSlide(tx);
      textbox = tx.create(
        NodeType.textbox,
        parent: slide,
        list: ListName.contents,
        props: {
          Prop.opacity: 'x',
          Prop.text: 5,
          Prop.isVisible: 'yes',
          Prop.position: [1, 2],
        },
      );
      tx.set(slide, Prop.isSkipped, 'maybe');
      tx.set(kPresentationId, Prop.slideSize, 'huge');
    });
    final projected = projectPresentation(editor.store);
    final slideObject = projected.slides.single.contents.single;
    final object = slideObject.object as Textbox;
    // Fields take their defaults; the raw values stay under their own keys.
    expect(object.opacity, 1.0);
    expect(object.text, Text(const []));
    expect(slideObject.isVisible, isTrue);
    expect(object.unknown, {
      Prop.opacity: 'x',
      Prop.text: 5,
      Prop.isVisible: 'yes',
      Prop.position: [1, 2],
    });

    // Seeding writes the defaults under the known keys and keeps the raw
    // values under the unknown prefix.
    final copy = newEditor();
    copy.transact('Import', (tx) => seedPresentation(tx, projected));
    final node = copy.store.node(textbox)!;
    expect(node.props[Prop.opacity], 1.0);
    expect(node.props['u:${Prop.opacity}'], 'x');
    expect(node.props['u:${Prop.text}'], 5);
    expect(node.props['u:${Prop.isVisible}'], 'yes');
    expect(node.props['u:${Prop.position}'], [1, 2]);
    expect(
      copy.store.valueOf(projected.slides.single.id, 'u:${Prop.isSkipped}'),
      'maybe',
    );
    expect(copy.store.valueOf(kPresentationId, 'u:${Prop.slideSize}'), 'huge');
    expect(projectPresentation(copy.store), projected);
  });

  test('geometry_ext and slide_object_ext project onto the right objects', () {
    final editor = newEditor();
    editor.transact('Build', (tx) {
      final slide = addDeckWithSlide(tx);
      tx.create(
        NodeType.group,
        parent: slide,
        list: ListName.contents,
        props: {
          Prop.geometryExt: {'flip': true},
          Prop.slideObjectExt: {'build': 'fade'},
          'other': 1,
        },
      );
    });
    final o = projectPresentation(editor.store).slides.single.contents.single;
    expect(o.unknown, {'build': 'fade'});
    expect(o.object.geometry.unknown, {'flip': true});
    expect(o.object.unknown, {'other': 1});
  });

  test('nodes of unknown type in a list project as UnknownObject', () {
    final editor = newEditor();
    editor.transact('Build', (tx) {
      final slide = addDeckWithSlide(tx);
      tx.create(
        'chart',
        parent: slide,
        list: ListName.contents,
        props: {
          Prop.sourceKind: 'placeholder',
          Prop.placeholderType: 'object',
          Prop.isVisible: false,
          Prop.slideObjectExt: {'build': 'fade'},
          'series': [1, 2],
        },
      );
      tx.create(NodeType.group, parent: slide, list: ListName.contents);
    });
    final contents = projectPresentation(editor.store).slides.single.contents;
    expect(contents.map((o) => o.object), [isA<UnknownObject>(), isA<Group>()]);
    final chart = contents.first;
    expect(chart.sourceKind, SourceKind.placeholder);
    expect(chart.placeholderType, PlaceholderType.object);
    expect(chart.isVisible, isFalse);
    expect(chart.unknown, {'build': 'fade'});
    final object = chart.object as UnknownObject;
    expect(object.variant, 'chart');
    expect(object.raw, {
      'series': [1, 2],
    });
  });

  test('unknown object variant round-trips through seed and project', () {
    final chart = SlideObject(
      id: 'chart-1',
      placeholderType: PlaceholderType.object,
      sourceKind: SourceKind.placeholder,
      unknown: const {'build_in': 'wipe'},
      object: UnknownObject(
        variant: 'chart',
        raw: const {
          'type_identifier': 'org.getdown.freenote.content.chart',
          'geometry': {
            'position': {'x': 1, 'y': 2},
            'size': {'width': 3, 'height': 4},
            'rotation': 0,
          },
          'series': [
            {'label': 'Q1', 'value': 3},
          ],
        },
      ),
    );
    final deck = Presentation(
      slides: [
        Slide(id: 'slide-1', contents: [chart]),
      ],
    );
    final editor = newEditor();
    editor.transact('Import', (tx) => seedPresentation(tx, deck));
    final node = editor.store.node('chart-1')!;
    expect(node.type, 'chart');
    expect(node.props[Prop.unknownRaw], (chart.object as UnknownObject).raw);
    expect(node.props.containsKey('series'), isFalse);
    expect(node.props.containsKey(Prop.position), isFalse);
    final projected = projectPresentation(editor.store);
    expect(projected.toJson(), deck.toJson());
    expect(projected, deck);
  });

  test('unknown object raw keys cannot collide with slide object props', () {
    final chart = SlideObject(
      id: 'chart-1',
      object: UnknownObject(
        variant: 'chart',
        raw: const {'is_visible': false, 'source_kind': 'layout'},
      ),
    );
    final scalar = SlideObject(
      id: 'chart-2',
      object: UnknownObject(variant: 'chart', raw: 'default'),
    );
    final deck = Presentation(
      slides: [
        Slide(id: 'slide-1', contents: [chart, scalar]),
      ],
    );
    final editor = newEditor();
    editor.transact('Import', (tx) => seedPresentation(tx, deck));
    expect(editor.store.node('chart-1')!.props[Prop.isVisible], isTrue);
    final projected = projectPresentation(editor.store);
    final contents = projected.slides.single.contents;
    expect(contents.first.isVisible, isTrue);
    expect(contents.first.sourceKind, SourceKind.user);
    expect((contents.first.object as UnknownObject).raw, {
      'is_visible': false,
      'source_kind': 'layout',
    });
    expect((contents.last.object as UnknownObject).raw, 'default');
    expect(projected, deck);
  });

  test('nested unknowns use theme_ext, placeholder_ext and the value maps', () {
    final deck = Presentation(
      slideSizeUnknown: const {'unit': 'pt'},
      themeUnknown: const {'variant': 'dark'},
      slides: [
        Slide(
          id: 'slide-1',
          contents: [
            SlideObject(
              id: 'title',
              placeholderType: PlaceholderType.title,
              placeholderUnknown: const {'index': 2},
              object: Textbox(
                geometry: Geometry(
                  position: (x: 1, y: 2),
                  size: (width: 3, height: 4),
                  positionUnknown: const {'z': 1.5},
                  sizeUnknown: const {'depth': 3},
                ),
                text: Text(const []),
              ),
            ),
          ],
        ),
      ],
    );
    final editor = newEditor();
    editor.transact('Import', (tx) => seedPresentation(tx, deck));
    final root = editor.store.node(kPresentationId)!;
    expect(root.props[Prop.slideSize], {
      'unit': 'pt',
      'width': 1920,
      'height': 1080,
    });
    expect(root.props[Prop.themeExt], {'variant': 'dark'});
    final title = editor.store.node('title')!;
    expect(title.props[Prop.placeholderExt], {'index': 2});
    expect(title.props[Prop.position], {'z': 1.5, 'x': 1, 'y': 2});
    expect(title.props[Prop.size], {'depth': 3, 'width': 3, 'height': 4});
    expect(projectPresentation(editor.store), deck);
  });
}
