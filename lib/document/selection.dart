import 'package:flutter/foundation.dart';
import 'package:freenote_core/freenote_core.dart';

/// What is selected in the document window.
sealed class Selection {
  const Selection();
}

/// Nothing is selected.
final class NoSelection extends Selection {
  const NoSelection();

  @override
  bool operator ==(Object other) => other is NoSelection;

  @override
  int get hashCode => (NoSelection).hashCode;
}

/// One or more slides, in deck order, with one of them focused (shown on
/// the canvas).
final class SlideSelection extends Selection {
  /// [slides] must be non-empty and in deck order. [focus] defaults to the
  /// last id and must be in [slides].
  SlideSelection(List<ObjectId> slides, {ObjectId? focus})
    : slides = List.unmodifiable(slides),
      focus = focus ?? (slides.isEmpty ? '' : slides.last) {
    if (slides.isEmpty) {
      throw ArgumentError.value(slides, 'slides', 'must not be empty');
    }
    if (!slides.contains(this.focus)) {
      throw ArgumentError.value(focus, 'focus', 'must be one of slides');
    }
  }

  final List<ObjectId> slides;
  final ObjectId focus;

  @override
  bool operator ==(Object other) =>
      other is SlideSelection &&
      other.focus == focus &&
      listEquals(other.slides, slides);

  @override
  int get hashCode => Object.hash(focus, Object.hashAll(slides));

  @override
  String toString() => 'SlideSelection($slides, focus: $focus)';
}

/// Objects on one slide.
final class ObjectSelection extends Selection {
  ObjectSelection(this.slide, Set<ObjectId> objects)
    : objects = Set.unmodifiable(objects);

  final ObjectId slide;
  final Set<ObjectId> objects;

  @override
  bool operator ==(Object other) =>
      other is ObjectSelection &&
      other.slide == slide &&
      setEquals(other.objects, objects);

  @override
  int get hashCode => Object.hash(slide, Object.hashAllUnordered(objects));

  @override
  String toString() => 'ObjectSelection($slide, $objects)';
}
