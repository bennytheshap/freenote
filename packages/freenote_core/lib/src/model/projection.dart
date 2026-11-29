import '../crdt/doc_store.dart';
import '../ids.dart';
import 'json_helpers.dart';
import 'model.dart';
import 'schema.dart';
import 'stylesheet.dart';
import 'values.dart';

/// Builds the typed model from the live nodes of [store], starting at the
/// node [kPresentationId] (a store without it projects an empty default
/// presentation).
///
/// Absent props take their documented defaults. Props with the
/// [kUnknownPrefix] go into the owning model object's `unknown` without the
/// prefix. Unprefixed props the projection does not recognise (say, written
/// by a newer client), and recognised props whose value is malformed (kept
/// raw under their own key, the field taking its default), also go into
/// `unknown`; a prefixed entry wins over an unprefixed one with the same
/// key. Seeding the result writes them all back under the prefix.
/// `geometry_ext` and `slide_object_ext` become [Geometry.unknown] and
/// [SlideObject.unknown].
/// Deleted nodes are skipped. Nodes of unknown type under `layouts` or
/// `slides` are skipped; under `contents` or `children` they project as an
/// [UnknownObject] holding their `unknown_raw` value, or (for nodes not
/// seeded from an UnknownObject) their props other than the slide object
/// ones. `theme_ext` and `placeholder_ext` become `Presentation.themeUnknown`
/// and `SlideObject.placeholderUnknown`.
Presentation projectPresentation(DocStore store) {
  final node = store.node(kPresentationId);
  if (node == null) return Presentation();
  final r = PropReader(node.props, node.type);
  final (slideSize, slideSizeUnknown) =
      r.read(Prop.slideSize, size2WithUnknownFromJson) ??
      (kDefaultSlideSize, const <String, Object?>{});
  final themeName = r.read(Prop.themeName, parseString) ?? kDefaultThemeName;
  final themeUnknown = r.read(Prop.themeExt, parseMap) ?? const {};
  final stylesheet =
      r.read(Prop.stylesheet, Stylesheet.fromJson) ?? Stylesheet.empty;
  return Presentation(
    slideSize: slideSize,
    themeName: themeName,
    slideSizeUnknown: slideSizeUnknown,
    themeUnknown: themeUnknown,
    stylesheet: stylesheet,
    layouts: [
      for (final id in store.children(kPresentationId, ListName.layouts))
        if (store.node(id)! case final n when n.type == NodeType.layout)
          _layout(store, n),
    ],
    slides: [
      for (final id in store.children(kPresentationId, ListName.slides))
        if (store.node(id)! case final n when n.type == NodeType.slide)
          _slide(store, n),
    ],
    unknown: _unknown(r),
  );
}

SlideLayout _layout(DocStore store, NodeView node) {
  final r = PropReader(node.props, node.type);
  final name = r.read(Prop.name, parseString) ?? '';
  final background = r.read(Prop.background, Fill.fromJson);
  return SlideLayout(
    id: node.id,
    name: name,
    background: background,
    contents: _objects(store, node.id, ListName.contents),
    unknown: _unknown(r),
  );
}

Slide _slide(DocStore store, NodeView node) {
  final r = PropReader(node.props, node.type);
  final layout = r.read(Prop.layout, parseString);
  final isSkipped = r.read(Prop.isSkipped, parseBool) ?? false;
  final background = r.read(Prop.background, Fill.fromJson);
  final notes = r.read(Prop.presenterNotes, Text.fromJson);
  return Slide(
    id: node.id,
    layout: layout,
    isSkipped: isSkipped,
    background: background,
    presenterNotes: notes,
    contents: _objects(store, node.id, ListName.contents),
    unknown: _unknown(r),
  );
}

List<SlideObject> _objects(DocStore store, ObjectId parent, String list) => [
  for (final id in store.children(parent, list))
    _object(store, store.node(id)!),
];

SlideObject _object(DocStore store, NodeView node) {
  final r = PropReader(node.props, node.type);
  final sourceKind =
      r.read(Prop.sourceKind, sourceKindFromJson) ?? SourceKind.user;
  final placeholderType = r.read(
    Prop.placeholderType,
    PlaceholderType.fromJson,
  );
  final placeholderUnknown = placeholderType == null
      ? const <String, Object?>{}
      : r.read(Prop.placeholderExt, parseMap) ?? const <String, Object?>{};
  final isVisible = r.read(Prop.isVisible, parseBool) ?? true;
  final slideObjectExt = r.read(Prop.slideObjectExt, parseMap) ?? const {};
  SlideObject slideObject(CanvasObject object) => SlideObject(
    id: node.id,
    sourceKind: sourceKind,
    placeholderType: placeholderType,
    placeholderUnknown: placeholderUnknown,
    isVisible: isVisible,
    object: object,
    unknown: slideObjectExt,
  );
  if (!_canvasTypes.contains(node.type)) {
    // A type from a newer version. Seeded UnknownObjects keep their value in
    // `unknown_raw`; for nodes written some other way, keep every other prop.
    final raw = node.props.containsKey(Prop.unknownRaw)
        ? node.props[Prop.unknownRaw]
        : _unknown(r);
    return slideObject(UnknownObject(variant: node.type, raw: raw));
  }
  final (position, positionUnknown) =
      r.read(Prop.position, vec2WithUnknownFromJson) ??
      ((x: 0.0, y: 0.0), const <String, Object?>{});
  final (size, sizeUnknown) =
      r.read(Prop.size, size2WithUnknownFromJson) ??
      ((width: 0.0, height: 0.0), const <String, Object?>{});
  final flip = r.read(Prop.flip, flipFromJson);
  final geometry = Geometry(
    position: position,
    size: size,
    rotation: r.read(Prop.rotation, parseDouble) ?? 0,
    flipHorizontal: flip?.horizontal ?? false,
    flipVertical: flip?.vertical ?? false,
    positionUnknown: positionUnknown,
    sizeUnknown: sizeUnknown,
    unknown: r.read(Prop.geometryExt, parseMap) ?? const {},
  );
  final opacity = r.read(Prop.opacity, parseDouble) ?? 1;
  final locked = r.read(Prop.locked, parseBool) ?? false;

  final CanvasObject object;
  switch (node.type) {
    case NodeType.textbox:
      final text = r.read(Prop.text, Text.fromJson) ?? Text(const []);
      final fill = r.read(Prop.fill, Fill.fromJson);
      final stroke = r.read(Prop.stroke, Stroke.fromJson);
      final autoGrow = r.read(Prop.autoGrow, parseBool) ?? true;
      final presetIdentifier = r.read(Prop.presetIdentifier, parseString);
      final shrinkToFit = r.read(Prop.shrinkToFit, parseBool) ?? false;
      object = Textbox(
        geometry: geometry,
        opacity: opacity,
        locked: locked,
        text: text,
        fill: fill,
        stroke: stroke,
        autoGrow: autoGrow,
        presetIdentifier: presetIdentifier,
        shrinkToFit: shrinkToFit,
        unknown: _unknown(r),
      );
    case NodeType.shape:
      final path =
          r.read(Prop.path, ShapePath.fromJson) ??
          ShapePath('rectangle', const {});
      final fill = r.read(Prop.fill, Fill.fromJson);
      final stroke = r.read(Prop.stroke, Stroke.fromJson);
      final shadow = r.read(Prop.shadow, Shadow.fromJson);
      final text = r.read(Prop.text, Text.fromJson);
      final presetIdentifier = r.read(Prop.presetIdentifier, parseString);
      final description = r.read(Prop.description, parseString);
      object = ShapeObject(
        geometry: geometry,
        opacity: opacity,
        locked: locked,
        path: path,
        fill: fill,
        stroke: stroke,
        shadow: shadow,
        text: text,
        presetIdentifier: presetIdentifier,
        description: description,
        unknown: _unknown(r),
      );
    case NodeType.image:
      // shortcut: an image without a resource projects with an empty
      // identifier; revisit if the UI needs a distinct "missing" state.
      final resource =
          r.read(Prop.resource, Resource.fromJson) ?? Resource.indirect('');
      final mask = r.read(Prop.mask, ShapePath.fromJson);
      final stroke = r.read(Prop.stroke, Stroke.fromJson);
      final shadow = r.read(Prop.shadow, Shadow.fromJson);
      final description = r.read(Prop.description, parseString);
      final crop = r.read(Prop.crop, CropRect.fromJson) ?? CropRect.full;
      final presetIdentifier = r.read(Prop.presetIdentifier, parseString);
      object = ImageObject(
        geometry: geometry,
        opacity: opacity,
        locked: locked,
        resource: resource,
        mask: mask,
        stroke: stroke,
        shadow: shadow,
        description: description,
        crop: crop,
        presetIdentifier: presetIdentifier,
        unknown: _unknown(r),
      );
    case NodeType.group:
      object = Group(
        geometry: geometry,
        opacity: opacity,
        locked: locked,
        children: _objects(store, node.id, ListName.children),
        unknown: _unknown(r),
      );
    default:
      throw StateError('unreachable: ${node.type}');
  }
  return slideObject(object);
}

const _canvasTypes = {
  NodeType.textbox,
  NodeType.shape,
  NodeType.image,
  NodeType.group,
};

/// The unconsumed props of [r] as a model `unknown` map: unprefixed keys as
/// they are, then [kUnknownPrefix]ed keys without the prefix.
Map<String, Object?> _unknown(PropReader r) {
  final rest = r.unknown;
  return {
    for (final MapEntry(:key, :value) in rest.entries)
      if (!key.startsWith(kUnknownPrefix)) key: value,
    for (final MapEntry(:key, :value) in rest.entries)
      if (key.startsWith(kUnknownPrefix))
        key.substring(kUnknownPrefix.length): value,
  };
}
