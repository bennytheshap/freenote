import '../edit/editor.dart';
import '../ids.dart';
import 'model.dart';
import 'schema.dart';
import 'values.dart';

/// Writes [p] into [tx] as nodes and props, keeping every object id.
///
/// The root node always gets the id [kPresentationId] (whatever [p.id]
/// says), since that is where [projectPresentation] reads it. Null optional
/// fields are not written, and each object's `unknown` entries are written
/// back as props. Two kinds of `unknown` have no place in the store and are
/// handled as follows: [SlideObject.unknown] is written onto the shared node
/// (so it projects into [CanvasObject.unknown]), and [Geometry.unknown] is
/// dropped.
void seedPresentation(TxBuilder tx, Presentation p) {
  tx.create(
    NodeType.presentation,
    id: kPresentationId,
    props: {
      ...p.unknown,
      Prop.slideSize: size2ToJson(p.slideSize),
      Prop.themeName: p.themeName,
      Prop.stylesheet: p.stylesheet,
    },
  );
  for (final layout in p.layouts) {
    tx.create(
      NodeType.layout,
      id: layout.id,
      parent: kPresentationId,
      list: ListName.layouts,
      props: {
        ...layout.unknown,
        Prop.name: layout.name,
        Prop.background: ?layout.background?.toJson(),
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
        ...slide.unknown,
        Prop.layout: ?slide.layout,
        Prop.isSkipped: slide.isSkipped,
        Prop.background: ?slide.background?.toJson(),
        Prop.presenterNotes: ?slide.presenterNotes?.toJson(),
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
    };
    tx.create(
      type,
      id: o.id,
      parent: parent,
      list: list,
      props: {
        ...o.unknown,
        ...c.unknown,
        Prop.sourceKind: o.sourceKind.name,
        Prop.placeholderType: ?o.placeholderType?.jsonName,
        Prop.isVisible: o.isVisible,
        Prop.position: vec2ToJson(c.geometry.position),
        Prop.size: size2ToJson(c.geometry.size),
        Prop.rotation: c.geometry.rotation,
        Prop.opacity: c.opacity,
        Prop.locked: c.locked,
        ...specific,
      },
    );
    if (c is Group) _seedObjects(tx, o.id, ListName.children, c.children);
  }
}
