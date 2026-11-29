import '../ids.dart';
import 'model.dart';

/// Where a canvas object sits in a [Presentation].
final class ObjectLocation {
  const ObjectLocation({
    this.slide,
    this.layout,
    this.ancestors = const [],
    required this.object,
    required this.index,
  });

  /// The slide holding the object, or null when it is on a layout.
  final Slide? slide;

  /// The layout holding the object, or null when it is on a slide.
  final SlideLayout? layout;

  /// The enclosing groups, outermost first. Empty for a top-level object.
  final List<SlideObject> ancestors;

  final SlideObject object;

  /// The object's position in its immediate parent's list (the slide's or
  /// layout's contents, or the innermost group's children).
  final int index;
}

/// Finds the canvas object with [id] on any slide or layout of [p], at any
/// group depth. Null for an unknown id (deleted objects are not part of a
/// projected [Presentation], so they are never found) or an id that names
/// something other than a canvas object.
ObjectLocation? locateObject(Presentation p, ObjectId id) {
  for (final slide in p.slides) {
    final hit = _find(slide.contents, id, const []);
    if (hit != null) {
      return ObjectLocation(
        slide: slide,
        ancestors: hit.$1,
        object: hit.$2,
        index: hit.$3,
      );
    }
  }
  for (final layout in p.layouts) {
    final hit = _find(layout.contents, id, const []);
    if (hit != null) {
      return ObjectLocation(
        layout: layout,
        ancestors: hit.$1,
        object: hit.$2,
        index: hit.$3,
      );
    }
  }
  return null;
}

(List<SlideObject>, SlideObject, int)? _find(
  List<SlideObject> objects,
  ObjectId id,
  List<SlideObject> ancestors,
) {
  for (final (i, o) in objects.indexed) {
    if (o.id == id) return (ancestors, o, i);
    final c = o.object;
    if (c is Group) {
      final hit = _find(c.children, id, [...ancestors, o]);
      if (hit != null) return hit;
    }
  }
  return null;
}

/// Every object below [o], depth-first with children in z-order (back to
/// front); [o] itself is not included. Empty unless [o] is a group.
Iterable<SlideObject> descendants(SlideObject o) sync* {
  final c = o.object;
  if (c is! Group) return;
  for (final child in c.children) {
    yield child;
    yield* descendants(child);
  }
}

/// [contents] and all their descendants, depth-first: each object is
/// followed by its descendants before the next sibling.
Iterable<SlideObject> flattenObjects(List<SlideObject> contents) sync* {
  for (final o in contents) {
    yield o;
    yield* descendants(o);
  }
}
