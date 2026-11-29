import '../edit/editor.dart';
import '../ids.dart';
import 'model.dart';
import 'schema.dart';
import 'values.dart';

/// Writes [p] into [tx] as nodes and props, keeping every object id.
///
/// The root node gets the id [kPresentationId]. Null optional fields are not
/// written. Each object's `unknown` entries are written as props with the
/// [kUnknownPrefix] (`u:<key>`), so they never collide with known or
/// reserved props. [Geometry.unknown] and [SlideObject.unknown] go into the
/// `geometry_ext` and `slide_object_ext` registers when non-empty. An
/// [UnknownObject] becomes a node whose type is its variant, with its slide
/// object props and [UnknownObject.raw] in the `unknown_raw` register.
/// `themeUnknown` and `placeholderUnknown` go into `theme_ext` and
/// `placeholder_ext`; the other nested unknowns stay inside their maps.
void seedPresentation(TxBuilder tx, Presentation p) {
  tx.create(
    NodeType.presentation,
    id: kPresentationId,
    props: {
      Prop.slideSize: size2WithUnknownToJson(p.slideSize, p.slideSizeUnknown),
      Prop.themeName: p.themeName,
      if (p.themeUnknown.isNotEmpty) Prop.themeExt: p.themeUnknown,
      Prop.stylesheet: p.stylesheet,
      ..._prefixed(p.unknown),
    },
  );
  for (final layout in p.layouts) {
    tx.create(
      NodeType.layout,
      id: layout.id,
      parent: kPresentationId,
      list: ListName.layouts,
      props: {
        Prop.name: layout.name,
        Prop.background: ?layout.background?.toJson(),
        ..._prefixed(layout.unknown),
      },
    );
    _seedObjects(tx, layout.id, ListName.contents, layout.contents);
  }
  for (final slide in p.slides) {
    seedSlide(tx, slide, freshIds: false);
  }
}

/// Creates [slide] and all its contents under [kPresentationId]'s
/// [ListName.slides], at [index] (null appends), and returns the slide's id.
///
/// With [freshIds] the slide and every object, group children included, get
/// new ids; otherwise all ids are kept. `unknown` maps are copied unchanged.
ObjectId seedSlide(
  TxBuilder tx,
  Slide slide, {
  int? index,
  bool freshIds = true,
}) {
  final id = tx.create(
    NodeType.slide,
    id: freshIds ? null : slide.id,
    parent: kPresentationId,
    list: ListName.slides,
    index: index,
    props: {
      Prop.layout: ?slide.layout,
      Prop.isSkipped: slide.isSkipped,
      Prop.background: ?slide.background?.toJson(),
      Prop.presenterNotes: ?slide.presenterNotes?.toJson(),
      ..._prefixed(slide.unknown),
    },
  );
  _seedObjects(tx, id, ListName.contents, slide.contents, freshIds: freshIds);
  return id;
}

void _seedObjects(
  TxBuilder tx,
  ObjectId parent,
  String list,
  List<SlideObject> objects, {
  bool freshIds = false,
}) {
  for (final o in objects) {
    final c = o.object;
    final slideObjectProps = {
      Prop.sourceKind: o.sourceKind.name,
      Prop.placeholderType: ?o.placeholderType?.jsonName,
      if (o.placeholderType != null && o.placeholderUnknown.isNotEmpty)
        Prop.placeholderExt: o.placeholderUnknown,
      Prop.isVisible: o.isVisible,
      if (o.unknown.isNotEmpty) Prop.slideObjectExt: o.unknown,
    };
    if (c is UnknownObject) {
      tx.create(
        c.variant,
        id: freshIds ? null : o.id,
        parent: parent,
        list: list,
        props: {...slideObjectProps, Prop.unknownRaw: c.raw},
      );
      continue;
    }
    final (String type, Map<String, Object?> specific) = switch (c) {
      Textbox() => (
        NodeType.textbox,
        {
          Prop.text: c.text.toJson(),
          Prop.fill: ?c.fill?.toJson(),
          Prop.stroke: ?c.stroke?.toJson(),
          if (!c.autoGrow) Prop.autoGrow: false,
        },
      ),
      ShapeObject() => (
        NodeType.shape,
        {
          Prop.path: c.path.toJson(),
          Prop.fill: ?c.fill?.toJson(),
          Prop.stroke: ?c.stroke?.toJson(),
          Prop.shadow: ?c.shadow?.toJson(),
          Prop.text: ?c.text?.toJson(),
          Prop.presetIdentifier: ?c.presetIdentifier,
        },
      ),
      ImageObject() => (
        NodeType.image,
        {
          Prop.resource: c.resource.toJson(),
          Prop.mask: ?c.mask?.toJson(),
          Prop.stroke: ?c.stroke?.toJson(),
          Prop.shadow: ?c.shadow?.toJson(),
          Prop.description: ?c.description,
        },
      ),
      Group() => (NodeType.group, const <String, Object?>{}),
      UnknownObject() => throw StateError('handled above'),
    };
    final id = tx.create(
      type,
      id: freshIds ? null : o.id,
      parent: parent,
      list: list,
      props: {
        ...slideObjectProps,
        Prop.position: vec2WithUnknownToJson(
          c.geometry.position,
          c.geometry.positionUnknown,
        ),
        Prop.size: size2WithUnknownToJson(
          c.geometry.size,
          c.geometry.sizeUnknown,
        ),
        Prop.rotation: c.geometry.rotation,
        Prop.opacity: c.opacity,
        Prop.locked: c.locked,
        if (c.geometry.unknown.isNotEmpty) Prop.geometryExt: c.geometry.unknown,
        ...specific,
        ..._prefixed(c.unknown),
      },
    );
    if (c is Group) {
      _seedObjects(tx, id, ListName.children, c.children, freshIds: freshIds);
    }
  }
}

/// [unknown] with every key prefixed by [kUnknownPrefix].
Map<String, Object?> _prefixed(Map<String, Object?> unknown) => {
  for (final MapEntry(:key, :value) in unknown.entries)
    '$kUnknownPrefix$key': value,
};
