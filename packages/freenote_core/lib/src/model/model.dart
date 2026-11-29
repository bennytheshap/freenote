// JSON conventions: see the comment at the top of values.dart. Structural
// errors that still throw [FormatException]: a missing `id` (slide, layout,
// slide object) or `layouts`/`slides`/`contents`/`children` list, and a
// canvas object that does not have exactly one variant key. An unrecognised
// single variant key becomes an [UnknownObject].

import 'json_helpers.dart';
import 'schema.dart';
import 'stylesheet.dart';
import 'values.dart';

/// The shape presets [ShapePath.preset] knows. Other names are kept as-is
/// (for files from newer versions) but have no built-in geometry.
const kShapePresets = [
  'rectangle',
  'rounded_rectangle',
  'ellipse',
  'triangle',
  'right_triangle',
  'arrow',
  'double_arrow',
  'star',
  'polygon',
  'callout',
  'line',
];

/// A parametric shape outline. JSON: `{"preset", "params": {name: number}}`.
final class ShapePath {
  ShapePath(
    this.preset,
    Map<String, double> params, {
    Map<String, Object?> unknown = const {},
  }) : params = Map.unmodifiable(params),
       unknown = Map.unmodifiable(unknown);

  factory ShapePath.fromJson(Object? json) {
    final r = PropReader(asMap(json, 'path'), 'path');
    return ShapePath(
      r.need('preset', parseString),
      r.read(
            'params',
            (v) => {
              for (final MapEntry(:key, :value) in asMap(v, 'params').entries)
                key: asDouble(value, 'param $key'),
            },
          ) ??
          const {},
      unknown: r.unknown,
    );
  }

  final String preset;
  final Map<String, double> params;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    'preset': preset,
    'params': {...params},
    ...unknown,
  };

  @override
  bool operator ==(Object other) =>
      other is ShapePath &&
      other.preset == preset &&
      deepEquality.equals(other.params, params) &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode =>
      Object.hash(preset, deepEquality.hash(params), unknownHash(unknown));

  @override
  String toString() => 'ShapePath($preset, $params)';
}

enum SourceKind { user, placeholder, layout }

enum PlaceholderType {
  title('title'),
  body('body'),
  object('object'),
  slideNumber('slide_number');

  const PlaceholderType(this.jsonName);

  /// The name used in JSON and the store.
  final String jsonName;

  static PlaceholderType fromJson(Object? json) => enumByName(
    PlaceholderType.values,
    (e) => e.jsonName,
    json,
    'placeholder type',
  );
}

SourceKind sourceKindFromJson(Object? json) =>
    enumByName(SourceKind.values, (e) => e.name, json, 'source kind');

/// The whole document.
///
/// JSON: `{"id", "slide_size": {"width", "height"}, "theme": {"name"},
/// "stylesheet", "layouts", "slides"}`. Other keys inside `slide_size` and
/// `theme` are kept in [slideSizeUnknown] and [themeUnknown].
///
/// [id] is always [kPresentationId], the id of the store's root node:
/// [Presentation.fromJson] requires an `id` but normalises any value to it.
final class Presentation {
  Presentation({
    this.slideSize = kDefaultSlideSize,
    this.themeName = kDefaultThemeName,
    Stylesheet? stylesheet,
    List<SlideLayout> layouts = const [],
    List<Slide> slides = const [],
    Map<String, Object?> slideSizeUnknown = const {},
    Map<String, Object?> themeUnknown = const {},
    Map<String, Object?> unknown = const {},
  }) : slideSizeUnknown = Map.unmodifiable(slideSizeUnknown),
       themeUnknown = Map.unmodifiable(themeUnknown),
       stylesheet = stylesheet ?? Stylesheet.empty,
       layouts = List.unmodifiable(layouts),
       slides = List.unmodifiable(slides),
       unknown = Map.unmodifiable(unknown);

  factory Presentation.fromJson(Object? json) {
    final r = PropReader(asMap(json, 'presentation'), 'presentation');
    r.need('id', (v) => v);
    final (slideSize, slideSizeUnknown) =
        r.read('slide_size', size2WithUnknownFromJson) ??
        (kDefaultSlideSize, const <String, Object?>{});
    final (themeName, themeUnknown) =
        r.read('theme', themeFromJson) ??
        (kDefaultThemeName, const <String, Object?>{});
    return Presentation(
      slideSize: slideSize,
      themeName: themeName,
      slideSizeUnknown: slideSizeUnknown,
      themeUnknown: themeUnknown,
      stylesheet: r.read('stylesheet', Stylesheet.fromJson) ?? Stylesheet.empty,
      layouts: r.need(
        'layouts',
        (v) => [for (final l in asList(v, 'layouts')) SlideLayout.fromJson(l)],
      ),
      slides: r.need(
        'slides',
        (v) => [for (final s in asList(v, 'slides')) Slide.fromJson(s)],
      ),
      unknown: r.unknown,
    );
  }

  String get id => kPresentationId;
  final Size2 slideSize;
  final String themeName;

  /// Keys inside `slide_size` other than `width` and `height`.
  final Map<String, Object?> slideSizeUnknown;

  /// Keys inside `theme` other than `name`.
  final Map<String, Object?> themeUnknown;

  /// The palette, named paragraph styles and object styles.
  final Stylesheet stylesheet;
  final List<SlideLayout> layouts;
  final List<Slide> slides;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    'id': id,
    'slide_size': size2WithUnknownToJson(slideSize, slideSizeUnknown),
    'theme': {...themeUnknown, 'name': themeName},
    'stylesheet': stylesheet.toJson(),
    'layouts': [for (final l in layouts) l.toJson()],
    'slides': [for (final s in slides) s.toJson()],
    ...unknown,
  };

  @override
  bool operator ==(Object other) =>
      other is Presentation &&
      other.slideSize == slideSize &&
      other.themeName == themeName &&
      sameUnknown(other.slideSizeUnknown, slideSizeUnknown) &&
      sameUnknown(other.themeUnknown, themeUnknown) &&
      other.stylesheet == stylesheet &&
      deepEquality.equals(other.layouts, layouts) &&
      deepEquality.equals(other.slides, slides) &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(
    slideSize,
    themeName,
    unknownHash(slideSizeUnknown),
    unknownHash(themeUnknown),
    stylesheet,
    deepEquality.hash(layouts),
    deepEquality.hash(slides),
    unknownHash(unknown),
  );
}

/// The theme name and the other keys of a `theme` object.
(String, Map<String, Object?>) themeFromJson(Object? json) {
  final m = asMap(json, 'theme');
  return (
    asString(field(m, 'name', 'theme'), 'theme name'),
    unknownOf(m, const {'name'}),
  );
}

/// The placeholder type and the other keys of a `placeholder_info` object.
(PlaceholderType, Map<String, Object?>) placeholderInfoFromJson(Object? json) {
  final m = asMap(json, 'placeholder_info');
  return (
    PlaceholderType.fromJson(field(m, 'type', 'placeholder_info')),
    unknownOf(m, const {'type'}),
  );
}

List<SlideObject> _objectList(Object? v) => [
  for (final o in asList(v, 'objects')) SlideObject.fromJson(o),
];

/// A slide layout (master). Slides refer to it by [name].
///
/// JSON: `{"id", "name", "background"?, "contents"}`.
final class SlideLayout {
  SlideLayout({
    required this.id,
    required this.name,
    this.background,
    List<SlideObject> contents = const [],
    Map<String, Object?> unknown = const {},
  }) : contents = List.unmodifiable(contents),
       unknown = Map.unmodifiable(unknown);

  factory SlideLayout.fromJson(Object? json) {
    final r = PropReader(asMap(json, 'slide layout'), 'slide layout');
    return SlideLayout(
      id: r.need('id', parseString),
      name: r.read('name', parseString) ?? '',
      background: r.read('background', Fill.fromJson),
      contents: r.need('contents', _objectList),
      unknown: r.unknown,
    );
  }

  final String id;
  final String name;
  final Fill? background;
  final List<SlideObject> contents;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'background': ?background?.toJson(),
    'contents': [for (final o in contents) o.toJson()],
    ...unknown,
  };

  @override
  bool operator ==(Object other) =>
      other is SlideLayout &&
      other.id == id &&
      other.name == name &&
      other.background == background &&
      deepEquality.equals(other.contents, contents) &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(
    id,
    name,
    background,
    deepEquality.hash(contents),
    unknownHash(unknown),
  );
}

/// JSON: `{"id", "layout"?, "is_skipped", "background"?, "presenter_notes"?,
/// "contents"}`. [layout] is a layout name.
final class Slide {
  Slide({
    required this.id,
    this.layout,
    this.isSkipped = false,
    this.background,
    this.presenterNotes,
    List<SlideObject> contents = const [],
    Map<String, Object?> unknown = const {},
  }) : contents = List.unmodifiable(contents),
       unknown = Map.unmodifiable(unknown);

  factory Slide.fromJson(Object? json) {
    final r = PropReader(asMap(json, 'slide'), 'slide');
    return Slide(
      id: r.need('id', parseString),
      layout: r.read('layout', parseString),
      isSkipped: r.read('is_skipped', parseBool) ?? false,
      background: r.read('background', Fill.fromJson),
      presenterNotes: r.read('presenter_notes', Text.fromJson),
      contents: r.need('contents', _objectList),
      unknown: r.unknown,
    );
  }

  final String id;
  final String? layout;
  final bool isSkipped;
  final Fill? background;
  final Text? presenterNotes;
  final List<SlideObject> contents;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    'id': id,
    'layout': ?layout,
    'is_skipped': isSkipped,
    'background': ?background?.toJson(),
    'presenter_notes': ?presenterNotes?.toJson(),
    'contents': [for (final o in contents) o.toJson()],
    ...unknown,
  };

  @override
  bool operator ==(Object other) =>
      other is Slide &&
      other.id == id &&
      other.layout == layout &&
      other.isSkipped == isSkipped &&
      other.background == background &&
      other.presenterNotes == presenterNotes &&
      deepEquality.equals(other.contents, contents) &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(
    id,
    layout,
    isSkipped,
    background,
    presenterNotes,
    deepEquality.hash(contents),
    unknownHash(unknown),
  );
}

/// An object placed on a slide, layout or in a group, with its placement
/// metadata.
///
/// JSON: `{"id", "source_kind", "placeholder_info": {"type"}?, "is_visible",
/// "object": CanvasObject}`. Other keys inside `placeholder_info` are kept
/// in [placeholderUnknown].
///
/// In the store a slide object and its [object] share one node; [unknown]
/// is kept there in the `slide_object_ext` register and
/// [placeholderUnknown] in `placeholder_ext`.
final class SlideObject {
  SlideObject({
    required this.id,
    this.sourceKind = SourceKind.user,
    this.placeholderType,
    this.isVisible = true,
    required this.object,
    Map<String, Object?> placeholderUnknown = const {},
    Map<String, Object?> unknown = const {},
  }) : placeholderUnknown = Map.unmodifiable(placeholderUnknown),
       unknown = Map.unmodifiable(unknown);

  factory SlideObject.fromJson(Object? json) {
    final r = PropReader(asMap(json, 'slide object'), 'slide object');
    final placeholder = r.read('placeholder_info', placeholderInfoFromJson);
    return SlideObject(
      id: r.need('id', parseString),
      sourceKind: r.read('source_kind', sourceKindFromJson) ?? SourceKind.user,
      placeholderType: placeholder?.$1,
      placeholderUnknown: placeholder?.$2 ?? const {},
      isVisible: r.read('is_visible', parseBool) ?? true,
      object: r.need('object', CanvasObject.fromJson),
      unknown: r.unknown,
    );
  }

  final String id;
  final SourceKind sourceKind;
  final PlaceholderType? placeholderType;
  final bool isVisible;
  final CanvasObject object;

  /// Keys inside `placeholder_info` other than `type`. Written only with a
  /// [placeholderType].
  final Map<String, Object?> placeholderUnknown;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    'id': id,
    'source_kind': sourceKind.name,
    if (placeholderType case final type?)
      'placeholder_info': {...placeholderUnknown, 'type': type.jsonName},
    'is_visible': isVisible,
    'object': object.toJson(),
    ...unknown,
  };

  @override
  bool operator ==(Object other) =>
      other is SlideObject &&
      other.id == id &&
      other.sourceKind == sourceKind &&
      other.placeholderType == placeholderType &&
      other.isVisible == isVisible &&
      other.object == object &&
      sameUnknown(other.placeholderUnknown, placeholderUnknown) &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(
    id,
    sourceKind,
    placeholderType,
    isVisible,
    object,
    unknownHash(placeholderUnknown),
    unknownHash(unknown),
  );
}

/// Something drawn on the canvas. JSON is a one-key union:
/// `{"textbox"|"shape"|"image"|"group": {"geometry", "opacity", "locked", …}}`.
/// Any other single key (a variant from a newer version) is an
/// [UnknownObject], kept verbatim.
sealed class CanvasObject {
  CanvasObject({
    required this.geometry,
    this.opacity = 1,
    this.locked = false,
    Map<String, Object?> unknown = const {},
  }) : unknown = Map.unmodifiable(unknown);

  factory CanvasObject.fromJson(Object? json) {
    final (variant, value) = oneKeyUnion(json, 'canvas object');
    if (!_knownVariants.contains(variant)) {
      return UnknownObject(variant: variant, raw: value);
    }
    final r = PropReader(asMap(value, variant), variant);
    final geometry =
        r.read('geometry', Geometry.fromJson) ??
        Geometry(position: (x: 0, y: 0), size: (width: 0, height: 0));
    final opacity = r.read('opacity', parseDouble) ?? 1.0;
    final locked = r.read('locked', parseBool) ?? false;
    switch (variant) {
      case 'textbox':
        final text = r.read('text', Text.fromJson) ?? Text(const []);
        final fill = r.read('fill', Fill.fromJson);
        final stroke = r.read('stroke', Stroke.fromJson);
        final autoGrow = r.read('auto_grow', parseBool) ?? true;
        final presetIdentifier = r.read('preset_identifier', parseString);
        final shrinkToFit = r.read('shrink_to_fit', parseBool) ?? false;
        return Textbox(
          geometry: geometry,
          opacity: opacity,
          locked: locked,
          text: text,
          fill: fill,
          stroke: stroke,
          autoGrow: autoGrow,
          presetIdentifier: presetIdentifier,
          shrinkToFit: shrinkToFit,
          unknown: r.unknown,
        );
      case 'shape':
        final path =
            r.read('path', ShapePath.fromJson) ??
            ShapePath('rectangle', const {});
        final fill = r.read('fill', Fill.fromJson);
        final stroke = r.read('stroke', Stroke.fromJson);
        final shadow = r.read('shadow', Shadow.fromJson);
        final text = r.read('text', Text.fromJson);
        final presetIdentifier = r.read('preset_identifier', parseString);
        final description = r.read('description', parseString);
        return ShapeObject(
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
          unknown: r.unknown,
        );
      case 'image':
        // shortcut: an image without a resource gets an empty identifier;
        // revisit if the UI needs a distinct "missing" state.
        final resource =
            r.read('resource', Resource.fromJson) ?? Resource.indirect('');
        final mask = r.read('mask', ShapePath.fromJson);
        final stroke = r.read('stroke', Stroke.fromJson);
        final shadow = r.read('shadow', Shadow.fromJson);
        final description = r.read('description', parseString);
        final crop = r.read('crop', CropRect.fromJson) ?? CropRect.full;
        final presetIdentifier = r.read('preset_identifier', parseString);
        return ImageObject(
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
          unknown: r.unknown,
        );
      case 'group':
        final children = r.need('children', _objectList);
        return Group(
          geometry: geometry,
          opacity: opacity,
          locked: locked,
          children: children,
          unknown: r.unknown,
        );
      default:
        throw StateError('unreachable: $variant');
    }
  }

  static const _knownVariants = {'textbox', 'shape', 'image', 'group'};

  final Geometry geometry;

  /// 0–1.
  final double opacity;
  final bool locked;
  final Map<String, Object?> unknown;

  /// The union key: `textbox`, `shape`, `image` or `group` (or, for an
  /// [UnknownObject], whatever key the file used).
  String get variant;

  /// The variant-specific fields, without the common ones or [unknown].
  Map<String, Object?> variantJson();

  Map<String, Object?> toJson() => {
    variant: {
      'geometry': geometry.toJson(),
      'opacity': opacity,
      'locked': locked,
      ...variantJson(),
      ...unknown,
    },
  };

  bool _sameCommon(CanvasObject other) =>
      other.geometry == geometry &&
      other.opacity == opacity &&
      other.locked == locked &&
      sameUnknown(other.unknown, unknown);

  int get _commonHash =>
      Object.hash(geometry, opacity, locked, unknownHash(unknown));
}

final class Textbox extends CanvasObject {
  Textbox({
    required super.geometry,
    super.opacity,
    super.locked,
    required this.text,
    this.fill,
    this.stroke,
    this.autoGrow = true,
    this.presetIdentifier,
    this.shrinkToFit = false,
    super.unknown,
  });

  final Text text;
  final Fill? fill;
  final Stroke? stroke;

  /// Whether the box grows in height to fit its text. JSON `auto_grow` is
  /// written only when false.
  final bool autoGrow;

  /// The layout/preset entry this text box came from, if any. JSON
  /// `preset_identifier`, omitted when null.
  final String? presetIdentifier;

  /// Whether text is scaled down to fit the box. JSON `shrink_to_fit` is
  /// written only when true.
  final bool shrinkToFit;

  @override
  String get variant => 'textbox';

  @override
  Map<String, Object?> variantJson() => {
    'text': text.toJson(),
    'fill': ?fill?.toJson(),
    'stroke': ?stroke?.toJson(),
    if (!autoGrow) 'auto_grow': false,
    'preset_identifier': ?presetIdentifier,
    if (shrinkToFit) 'shrink_to_fit': true,
  };

  @override
  bool operator ==(Object other) =>
      other is Textbox &&
      _sameCommon(other) &&
      other.text == text &&
      other.fill == fill &&
      other.stroke == stroke &&
      other.autoGrow == autoGrow &&
      other.presetIdentifier == presetIdentifier &&
      other.shrinkToFit == shrinkToFit;

  @override
  int get hashCode => Object.hash(
    _commonHash,
    text,
    fill,
    stroke,
    autoGrow,
    presetIdentifier,
    shrinkToFit,
  );
}

final class ShapeObject extends CanvasObject {
  ShapeObject({
    required super.geometry,
    super.opacity,
    super.locked,
    required this.path,
    this.fill,
    this.stroke,
    this.shadow,
    this.text,
    this.presetIdentifier,
    this.description,
    super.unknown,
  });

  final ShapePath path;
  final Fill? fill;
  final Stroke? stroke;
  final Shadow? shadow;
  final Text? text;

  /// The shape-library entry this shape came from, if any.
  final String? presetIdentifier;

  /// Accessibility description.
  final String? description;

  @override
  String get variant => 'shape';

  @override
  Map<String, Object?> variantJson() => {
    'path': path.toJson(),
    'fill': ?fill?.toJson(),
    'stroke': ?stroke?.toJson(),
    'shadow': ?shadow?.toJson(),
    'text': ?text?.toJson(),
    'preset_identifier': ?presetIdentifier,
    'description': ?description,
  };

  @override
  bool operator ==(Object other) =>
      other is ShapeObject &&
      _sameCommon(other) &&
      other.path == path &&
      other.fill == fill &&
      other.stroke == stroke &&
      other.shadow == shadow &&
      other.text == text &&
      other.presetIdentifier == presetIdentifier &&
      other.description == description;

  @override
  int get hashCode => Object.hash(
    _commonHash,
    path,
    fill,
    stroke,
    shadow,
    text,
    presetIdentifier,
    description,
  );
}

final class ImageObject extends CanvasObject {
  ImageObject({
    required super.geometry,
    super.opacity,
    super.locked,
    required this.resource,
    this.mask,
    this.stroke,
    this.shadow,
    this.description,
    this.crop = CropRect.full,
    this.presetIdentifier,
    super.unknown,
  });

  final Resource resource;
  final ShapePath? mask;
  final Stroke? stroke;
  final Shadow? shadow;

  /// Accessibility description.
  final String? description;

  /// The visible part of the source image; JSON `crop`, omitted when full.
  final CropRect crop;

  /// The layout placeholder this image came from, if any. JSON
  /// `preset_identifier`, omitted when null.
  final String? presetIdentifier;

  @override
  String get variant => 'image';

  @override
  Map<String, Object?> variantJson() => {
    'resource': resource.toJson(),
    'mask': ?mask?.toJson(),
    'stroke': ?stroke?.toJson(),
    'shadow': ?shadow?.toJson(),
    'description': ?description,
    if (crop != CropRect.full) 'crop': crop.toJson(),
    'preset_identifier': ?presetIdentifier,
  };

  @override
  bool operator ==(Object other) =>
      other is ImageObject &&
      _sameCommon(other) &&
      other.resource == resource &&
      other.mask == mask &&
      other.stroke == stroke &&
      other.shadow == shadow &&
      other.description == description &&
      other.crop == crop &&
      other.presetIdentifier == presetIdentifier;

  @override
  int get hashCode => Object.hash(
    _commonHash,
    resource,
    mask,
    stroke,
    shadow,
    description,
    crop,
    presetIdentifier,
  );
}

final class Group extends CanvasObject {
  Group({
    required super.geometry,
    super.opacity,
    super.locked,
    List<SlideObject> children = const [],
    super.unknown,
  }) : children = List.unmodifiable(children);

  final List<SlideObject> children;

  @override
  String get variant => 'group';

  @override
  Map<String, Object?> variantJson() => {
    'children': [for (final c in children) c.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is Group &&
      _sameCommon(other) &&
      deepEquality.equals(other.children, children);

  @override
  int get hashCode => Object.hash(_commonHash, deepEquality.hash(children));
}

/// A canvas object of a variant this version does not know (for example
/// `{"chart": {…}}` from a newer 1.x file), kept so it is written back
/// unchanged.
///
/// JSON: `{variant: raw}`, exactly as read; [raw] may be any JSON value. In
/// the store it is a node whose type is [variant], with [raw] in the
/// `unknown_raw` register.
///
/// When [raw] is an object, [geometry], [opacity] and [locked] are read
/// leniently from it (with their usual defaults) so a UI can at least show
/// where the object is; they are not written separately and [unknown] is
/// always empty.
final class UnknownObject extends CanvasObject {
  factory UnknownObject({required String variant, required Object? raw}) {
    final r = PropReader(raw is Map<String, Object?> ? raw : const {}, variant);
    return UnknownObject._(
      variant,
      raw,
      geometry:
          r.read('geometry', Geometry.fromJson) ??
          Geometry(position: (x: 0, y: 0), size: (width: 0, height: 0)),
      opacity: r.read('opacity', parseDouble) ?? 1,
      locked: r.read('locked', parseBool) ?? false,
    );
  }

  UnknownObject._(
    this.variant,
    this.raw, {
    required super.geometry,
    required super.opacity,
    required super.locked,
  });

  @override
  final String variant;

  /// The variant's value exactly as read. Treat it as read-only.
  final Object? raw;

  /// [raw] when it is an object, otherwise empty. [toJson] writes [raw]
  /// itself.
  @override
  Map<String, Object?> variantJson() =>
      raw is Map<String, Object?> ? {...raw as Map<String, Object?>} : {};

  @override
  Map<String, Object?> toJson() => {variant: raw};

  @override
  bool operator ==(Object other) =>
      other is UnknownObject &&
      other.variant == variant &&
      deepEquality.equals(other.raw, raw);

  @override
  int get hashCode => Object.hash(variant, deepEquality.hash(raw));

  @override
  String toString() => 'UnknownObject($variant, $raw)';
}
