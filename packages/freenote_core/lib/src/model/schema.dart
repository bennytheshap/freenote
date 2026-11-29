/// Store layout of a presentation: node types, list names and prop keys.
///
/// Every model object's `unknown` is written back as props of its node,
/// each key prefixed with [kUnknownPrefix].
/// Nested values (fill, stroke, shadow, text, path, resource, …) are stored
/// as single registers holding the value class's `toJson()` shape.
library;

import 'values.dart';

/// Prefix of every store prop that holds an entry of a model object's
/// `unknown` map: unknown key `k` is stored as `u:k`, so it can never
/// collide with a known prop or a reserved key such as `$deleted`.
const kUnknownPrefix = 'u:';

/// The id of the root `presentation` node.
const kPresentationId = 'presentation';

const Size2 kDefaultSlideSize = (width: 1920, height: 1080);
const kDefaultThemeName = 'Basic White';

/// Node `type`s.
abstract final class NodeType {
  static const presentation = 'presentation';
  static const layout = 'layout';
  static const slide = 'slide';
  static const textbox = 'textbox';
  static const shape = 'shape';
  static const image = 'image';
  static const group = 'group';
}

/// Child list names.
abstract final class ListName {
  /// Presentation → layouts.
  static const layouts = 'layouts';

  /// Presentation → slides.
  static const slides = 'slides';

  /// Slide or layout → canvas objects, in z-order (back to front).
  static const contents = 'contents';

  /// Group → canvas objects, in z-order.
  static const children = 'children';
}

/// Property keys.
abstract final class Prop {
  // Presentation.
  static const slideSize = 'slide_size';
  static const themeName = 'theme_name';

  /// Map: `Presentation.themeUnknown`. Written only when non-empty.
  /// (`Presentation.slideSizeUnknown` lives inside the [slideSize] map.)
  static const themeExt = 'theme_ext';
  static const stylesheet = 'stylesheet';

  // Layout and slide.
  static const name = 'name';
  static const background = 'background';
  static const layout = 'layout';
  static const isSkipped = 'is_skipped';
  static const presenterNotes = 'presenter_notes';

  // Every canvas object.
  static const sourceKind = 'source_kind';
  static const placeholderType = 'placeholder_type';

  /// Map: `SlideObject.placeholderUnknown`. Written only when non-empty.
  static const placeholderExt = 'placeholder_ext';
  static const isVisible = 'is_visible';
  static const position = 'position';
  static const size = 'size';
  static const rotation = 'rotation';
  static const opacity = 'opacity';
  static const locked = 'locked';

  /// Map: [Geometry.unknown] (geometry itself is split into [position],
  /// [size] and [rotation]; [Geometry.positionUnknown] and
  /// [Geometry.sizeUnknown] live inside those maps). Written only when
  /// non-empty.
  static const geometryExt = 'geometry_ext';

  /// Map `{"horizontal": bool, "vertical": bool}`: [Geometry.flipHorizontal]
  /// and [Geometry.flipVertical], an independent register so a concurrent
  /// move and flip do not clobber each other. Written only when at least one
  /// is true.
  static const flip = 'flip';

  /// Map: `SlideObject.unknown` (a slide object shares its node with its
  /// canvas object, whose unknown props are the node's other props).
  /// Written only when non-empty.
  static const slideObjectExt = 'slide_object_ext';

  // Textbox, shape and image.
  static const text = 'text';

  /// Bool, textbox only. Written only when false.
  static const autoGrow = 'auto_grow';

  /// Bool, textbox only. Written only when true.
  static const shrinkToFit = 'shrink_to_fit';
  static const fill = 'fill';
  static const stroke = 'stroke';
  static const shadow = 'shadow';
  static const path = 'path';
  static const presetIdentifier = 'preset_identifier';
  static const resource = 'resource';
  static const mask = 'mask';
  static const description = 'description';

  /// Map: `ImageObject.crop` (`CropRect.toJson`). Image only. Written only
  /// when not the full image.
  static const crop = 'crop';

  // Unknown canvas-object variant.

  /// Any JSON: `UnknownObject.raw`, on a node whose type is the variant.
  static const unknownRaw = 'unknown_raw';
}
