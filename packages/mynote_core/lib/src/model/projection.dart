import '../crdt/doc_store.dart';
import '../ids.dart';
import 'json_helpers.dart';
import 'model.dart';
import 'schema.dart';
import 'values.dart';

/// Builds the typed model from the live nodes of [store], starting at the
/// node [kPresentationId] (a store without it projects an empty default
/// presentation).
///
/// Absent props take their documented defaults. Props the projection does
/// not recognise, and recognised props whose value is malformed, go into the
/// owning model object's `unknown`, so seeding the result writes them back.
/// Deleted nodes and nodes of unknown type are skipped.
Presentation projectPresentation(DocStore store) {
  final node = store.node(kPresentationId);
  if (node == null) return Presentation();
  final r = _Props(node.props);
  final slideSize = r.read(Prop.slideSize, size2FromJson) ?? kDefaultSlideSize;
  final themeName = r.read(Prop.themeName, _string) ?? kDefaultThemeName;
  final stylesheet = r.read(Prop.stylesheet, _map) ?? const {};
  return Presentation(
    id: kPresentationId,
    slideSize: slideSize,
    themeName: themeName,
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
    unknown: r.unknown,
  );
}

SlideLayout _layout(DocStore store, NodeView node) {
  final r = _Props(node.props);
  final name = r.read(Prop.name, _string) ?? '';
  final background = r.read(Prop.background, Fill.fromJson);
  return SlideLayout(
    id: node.id,
    name: name,
    background: background,
    contents: _objects(store, node.id, ListName.contents),
    unknown: r.unknown,
  );
}

Slide _slide(DocStore store, NodeView node) {
  final r = _Props(node.props);
  final layout = r.read(Prop.layout, _string);
  final isSkipped = r.read(Prop.isSkipped, _bool) ?? false;
  final background = r.read(Prop.background, Fill.fromJson);
  final notes = r.read(Prop.presenterNotes, Text.fromJson);
  return Slide(
    id: node.id,
    layout: layout,
    isSkipped: isSkipped,
    background: background,
    presenterNotes: notes,
    contents: _objects(store, node.id, ListName.contents),
    unknown: r.unknown,
  );
}

List<SlideObject> _objects(DocStore store, ObjectId parent, String list) => [
  for (final id in store.children(parent, list))
    ?_object(store, store.node(id)!),
];

SlideObject? _object(DocStore store, NodeView node) {
  final r = _Props(node.props);
  final sourceKind =
      r.read(Prop.sourceKind, sourceKindFromJson) ?? SourceKind.user;
  final placeholderType = r.read(
    Prop.placeholderType,
    PlaceholderType.fromJson,
  );
  final isVisible = r.read(Prop.isVisible, _bool) ?? true;
  final geometry = Geometry(
    position: r.read(Prop.position, vec2FromJson) ?? (x: 0, y: 0),
    size: r.read(Prop.size, size2FromJson) ?? (width: 0, height: 0),
    rotation: r.read(Prop.rotation, _double) ?? 0,
  );
  final opacity = r.read(Prop.opacity, _double) ?? 1;
  final locked = r.read(Prop.locked, _bool) ?? false;

  final CanvasObject object;
  switch (node.type) {
    case NodeType.textbox:
      final text = r.read(Prop.text, Text.fromJson) ?? Text(const []);
      final fill = r.read(Prop.fill, Fill.fromJson);
      final stroke = r.read(Prop.stroke, Stroke.fromJson);
      object = Textbox(
        geometry: geometry,
        opacity: opacity,
        locked: locked,
        text: text,
        fill: fill,
        stroke: stroke,
        unknown: r.unknown,
      );
    case NodeType.shape:
      final path =
          r.read(Prop.path, ShapePath.fromJson) ??
          ShapePath('rectangle', const {});
      final fill = r.read(Prop.fill, Fill.fromJson);
      final stroke = r.read(Prop.stroke, Stroke.fromJson);
      final shadow = r.read(Prop.shadow, Shadow.fromJson);
      final text = r.read(Prop.text, Text.fromJson);
      final presetIdentifier = r.read(Prop.presetIdentifier, _string);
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
        unknown: r.unknown,
      );
    case NodeType.image:
      // shortcut: an image without a resource projects with an empty
      // identifier; revisit if the UI needs a distinct "missing" state.
      final resource =
          r.read(Prop.resource, Resource.fromJson) ?? Resource.indirect('');
      final mask = r.read(Prop.mask, ShapePath.fromJson);
      final stroke = r.read(Prop.stroke, Stroke.fromJson);
      final shadow = r.read(Prop.shadow, Shadow.fromJson);
      final description = r.read(Prop.description, _string);
      object = ImageObject(
        geometry: geometry,
        opacity: opacity,
        locked: locked,
        resource: resource,
        mask: mask,
        stroke: stroke,
        shadow: shadow,
        description: description,
        unknown: r.unknown,
      );
    case NodeType.group:
      object = Group(
        geometry: geometry,
        opacity: opacity,
        locked: locked,
        children: _objects(store, node.id, ListName.children),
        unknown: r.unknown,
      );
    default:
      // shortcut: nodes of types from newer versions are skipped; keep them
      // once the model has a generic "unknown object" variant.
      return null;
  }
  return SlideObject(
    id: node.id,
    sourceKind: sourceKind,
    placeholderType: placeholderType,
    isVisible: isVisible,
    object: object,
  );
}

String _string(Object? v) => asString(v, 'string');
bool _bool(Object? v) => asBool(v, 'bool');
double _double(Object? v) => asDouble(v, 'number');
Map<String, Object?> _map(Object? v) => asMap(v, 'object');

/// Reads a node's props, tracking which were consumed.
final class _Props {
  _Props(this._props);

  final Map<String, Object?> _props;
  final _consumed = <String>{};

  /// [parse] of prop [key]; null when absent, null, or malformed (a
  /// malformed value stays in [unknown]).
  T? read<T>(String key, T Function(Object?) parse) {
    final v = _props[key];
    if (v == null) {
      _consumed.add(key);
      return null;
    }
    try {
      final parsed = parse(v);
      _consumed.add(key);
      return parsed;
    } on FormatException {
      return null;
    }
  }

  /// Props not consumed by [read]. Call after every [read].
  Map<String, Object?> get unknown => {
    for (final MapEntry(:key, :value) in _props.entries)
      if (!_consumed.contains(key)) key: value,
  };
}
