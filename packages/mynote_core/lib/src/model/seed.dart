import '../edit/editor.dart';
import '../ids.dart';
import 'model.dart';
import 'schema.dart';
import 'values.dart';

/// Writes [p] into [tx] as nodes and props, keeping every object id.
///
/// The root node gets the id [kPresentationId]. Null optional fields are not
/// written. Each object's `unknown` entries are written as props after its
/// known fields, so a raw value kept under a known key wins over the
/// field's default. [Geometry.unknown] and [SlideObject.unknown] go into the
/// `geometry_ext` and `slide_object_ext` registers when non-empty. An
/// [UnknownObject] becomes a node whose type is its variant, with its slide
/// object props and the entries of [UnknownObject.raw] as props.
void seedPresentation(TxBuilder tx, Presentation p) {
  tx.create(
    NodeType.presentation,
    id: kPresentationId,
    props: {
      Prop.slideSize: size2ToJson(p.slideSize),
      Prop.themeName: p.themeName,
      Prop.stylesheet: p.stylesheet,
      ...p.unknown,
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
        ...layout.unknown,
      },
    );
    _seedObjects(tx, layout.id, ListName.contents, layout.contents);
  }
  for (final slide in p.slides) {
    tx.create(
      NodeType.slide,
      id: slide.id,
      parent: kPresentationId,
      list: ListName.slides,
      props: {
        Prop.layout: ?slide.layout,
        Prop.isSkipped: slide.isSkipped,
        Prop.background: ?slide.background?.toJson(),
        Prop.presenterNotes: ?slide.presenterNotes?.toJson(),
        ...slide.unknown,
      },
    );
    _seedObjects(tx, slide.id, ListName.contents, slide.contents);
  }
}

void _seedObjects(
  TxBuilder tx,
  ObjectId parent,
  String list,
  List<SlideObject> objects,
) {
  for (final o in objects) {
    final c = o.object;
    final slideObjectProps = {
      Prop.sourceKind: o.sourceKind.name,
      Prop.placeholderType: ?o.placeholderType?.jsonName,
      Prop.isVisible: o.isVisible,
      if (o.unknown.isNotEmpty) Prop.slideObjectExt: o.unknown,
    };
    if (c is UnknownObject) {
      // The raw entries are the node's props, as they were in the file.
      tx.create(
        c.variant,
        id: o.id,
        parent: parent,
        list: list,
        props: {...slideObjectProps, ...c.raw},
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
    tx.create(
      type,
      id: o.id,
      parent: parent,
      list: list,
      props: {
        ...slideObjectProps,
        Prop.position: vec2ToJson(c.geometry.position),
        Prop.size: size2ToJson(c.geometry.size),
        Prop.rotation: c.geometry.rotation,
        Prop.opacity: c.opacity,
        Prop.locked: c.locked,
        if (c.geometry.unknown.isNotEmpty) Prop.geometryExt: c.geometry.unknown,
        ...specific,
        ...c.unknown,
      },
    );
    if (c is Group) _seedObjects(tx, o.id, ListName.children, c.children);
  }
}
