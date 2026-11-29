import 'json_helpers.dart';
import 'schema.dart';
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
    final m = asMap(json, 'path');
    return ShapePath(asString(field(m, 'preset', 'path'), 'preset'), {
      for (final MapEntry(:key, :value) in asMap(
        m['params'] ?? const <String, Object?>{},
        'params',
      ).entries)
        key: asDouble(value, 'param $key'),
    }, unknown: unknownOf(m, const {'preset', 'params'}));
  }

  final String preset;
  final Map<String, double> params;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    ...unknown,
    'preset': preset,
    'params': {...params},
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
/// "stylesheet", "layouts", "slides"}`.
final class Presentation {
  Presentation({
    this.id = kPresentationId,
    this.slideSize = kDefaultSlideSize,
    this.themeName = kDefaultThemeName,
    Map<String, Object?> stylesheet = const {},
    List<SlideLayout> layouts = const [],
    List<Slide> slides = const [],
    Map<String, Object?> unknown = const {},
  }) : stylesheet = Map.unmodifiable(stylesheet),
       layouts = List.unmodifiable(layouts),
       slides = List.unmodifiable(slides),
       unknown = Map.unmodifiable(unknown);

  factory Presentation.fromJson(Object? json) {
    final m = asMap(json, 'presentation');
    const what = 'presentation';
    return Presentation(
      id: asString(field(m, 'id', what), 'id'),
      slideSize: optional(m, 'slide_size', size2FromJson) ?? kDefaultSlideSize,
      themeName:
          optional(
            m,
            'theme',
            (v) => asString(field(asMap(v, 'theme'), 'name', 'theme'), 'name'),
          ) ??
          kDefaultThemeName,
      stylesheet:
          optional(m, 'stylesheet', (v) => asMap(v, 'stylesheet')) ?? const {},
      layouts: [
        for (final l in asList(field(m, 'layouts', what), 'layouts'))
          SlideLayout.fromJson(l),
      ],
      slides: [
        for (final s in asList(field(m, 'slides', what), 'slides'))
          Slide.fromJson(s),
      ],
      unknown: unknownOf(m, const {
        'id',
        'slide_size',
        'theme',
        'stylesheet',
        'layouts',
        'slides',
      }),
    );
  }

  final String id;
  final Size2 slideSize;
  final String themeName;

  /// Named paragraph/character styles; opaque JSON in this plan.
  final Map<String, Object?> stylesheet;
  final List<SlideLayout> layouts;
  final List<Slide> slides;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    ...unknown,
    'id': id,
    'slide_size': size2ToJson(slideSize),
    'theme': {'name': themeName},
    'stylesheet': stylesheet,
    'layouts': [for (final l in layouts) l.toJson()],
    'slides': [for (final s in slides) s.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is Presentation &&
      other.id == id &&
      other.slideSize == slideSize &&
      other.themeName == themeName &&
      deepEquality.equals(other.stylesheet, stylesheet) &&
      deepEquality.equals(other.layouts, layouts) &&
      deepEquality.equals(other.slides, slides) &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(
    id,
    slideSize,
    themeName,
    deepEquality.hash(stylesheet),
    deepEquality.hash(layouts),
    deepEquality.hash(slides),
    unknownHash(unknown),
  );
}

List<SlideObject> _contentsFromJson(Map<String, Object?> m, String what) => [
  for (final o in asList(field(m, 'contents', what), 'contents'))
    SlideObject.fromJson(o),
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
    final m = asMap(json, 'slide layout');
    const what = 'slide layout';
    return SlideLayout(
      id: asString(field(m, 'id', what), 'id'),
      name: asString(field(m, 'name', what), 'name'),
      background: optional(m, 'background', Fill.fromJson),
      contents: _contentsFromJson(m, what),
      unknown: unknownOf(m, const {'id', 'name', 'background', 'contents'}),
    );
  }

  final String id;
  final String name;
  final Fill? background;
  final List<SlideObject> contents;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    ...unknown,
    'id': id,
    'name': name,
    'background': ?background?.toJson(),
    'contents': [for (final o in contents) o.toJson()],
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
    final m = asMap(json, 'slide');
    const what = 'slide';
    return Slide(
      id: asString(field(m, 'id', what), 'id'),
      layout: optional(m, 'layout', (v) => asString(v, 'layout')),
      isSkipped:
          optional(m, 'is_skipped', (v) => asBool(v, 'is_skipped')) ?? false,
      background: optional(m, 'background', Fill.fromJson),
      presenterNotes: optional(m, 'presenter_notes', Text.fromJson),
      contents: _contentsFromJson(m, what),
      unknown: unknownOf(m, const {
        'id',
        'layout',
        'is_skipped',
        'background',
        'presenter_notes',
        'contents',
      }),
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
    ...unknown,
    'id': id,
    'layout': ?layout,
    'is_skipped': isSkipped,
    'background': ?background?.toJson(),
    'presenter_notes': ?presenterNotes?.toJson(),
    'contents': [for (final o in contents) o.toJson()],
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
/// "object": CanvasObject}`.
///
/// In the store a slide object and its [object] share one node, so
/// [unknown] here is kept by JSON round trips only; the projection puts
/// unrecognised node props on [CanvasObject.unknown].
final class SlideObject {
  SlideObject({
    required this.id,
    this.sourceKind = SourceKind.user,
    this.placeholderType,
    this.isVisible = true,
    required this.object,
    Map<String, Object?> unknown = const {},
  }) : unknown = Map.unmodifiable(unknown);

  factory SlideObject.fromJson(Object? json) {
    final m = asMap(json, 'slide object');
    const what = 'slide object';
    return SlideObject(
      id: asString(field(m, 'id', what), 'id'),
      sourceKind:
          optional(m, 'source_kind', sourceKindFromJson) ?? SourceKind.user,
      placeholderType: optional(
        m,
        'placeholder_info',
        (v) => PlaceholderType.fromJson(
          field(asMap(v, 'placeholder_info'), 'type', 'placeholder_info'),
        ),
      ),
      isVisible:
          optional(m, 'is_visible', (v) => asBool(v, 'is_visible')) ?? true,
      object: CanvasObject.fromJson(field(m, 'object', what)),
      unknown: unknownOf(m, const {
        'id',
        'source_kind',
        'placeholder_info',
        'is_visible',
        'object',
      }),
    );
  }

  final String id;
  final SourceKind sourceKind;
  final PlaceholderType? placeholderType;
  final bool isVisible;
  final CanvasObject object;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    ...unknown,
    'id': id,
    'source_kind': sourceKind.name,
    if (placeholderType case final type?)
      'placeholder_info': {'type': type.jsonName},
    'is_visible': isVisible,
    'object': object.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is SlideObject &&
      other.id == id &&
      other.sourceKind == sourceKind &&
      other.placeholderType == placeholderType &&
      other.isVisible == isVisible &&
      other.object == object &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(
    id,
    sourceKind,
    placeholderType,
    isVisible,
    object,
    unknownHash(unknown),
  );
}

/// Something drawn on the canvas. JSON is a one-key union:
/// `{"textbox"|"shape"|"image"|"group": {"geometry", "opacity", "locked", …}}`.
sealed class CanvasObject {
  CanvasObject({
    required this.geometry,
    this.opacity = 1,
    this.locked = false,
    Map<String, Object?> unknown = const {},
  }) : unknown = Map.unmodifiable(unknown);

  factory CanvasObject.fromJson(Object? json) {
    final (variant, value) = oneKeyUnion(json, 'canvas object');
    final m = asMap(value, variant);
    final geometry = Geometry.fromJson(field(m, 'geometry', variant));
    final opacity =
        optional(m, 'opacity', (v) => asDouble(v, 'opacity')) ?? 1.0;
    final locked = optional(m, 'locked', (v) => asBool(v, 'locked')) ?? false;
    Map<String, Object?> rest(Set<String> keys) =>
        unknownOf(m, {'geometry', 'opacity', 'locked', ...keys});
    return switch (variant) {
      'textbox' => Textbox(
        geometry: geometry,
        opacity: opacity,
        locked: locked,
        text: Text.fromJson(field(m, 'text', variant)),
        fill: optional(m, 'fill', Fill.fromJson),
        stroke: optional(m, 'stroke', Stroke.fromJson),
        unknown: rest(const {'text', 'fill', 'stroke'}),
      ),
      'shape' => ShapeObject(
        geometry: geometry,
        opacity: opacity,
        locked: locked,
        path: ShapePath.fromJson(field(m, 'path', variant)),
        fill: optional(m, 'fill', Fill.fromJson),
        stroke: optional(m, 'stroke', Stroke.fromJson),
        shadow: optional(m, 'shadow', Shadow.fromJson),
        text: optional(m, 'text', Text.fromJson),
        presetIdentifier: optional(
          m,
          'preset_identifier',
          (v) => asString(v, 'preset_identifier'),
        ),
        unknown: rest(const {
          'path',
          'fill',
          'stroke',
          'shadow',
          'text',
          'preset_identifier',
        }),
      ),
      'image' => ImageObject(
        geometry: geometry,
        opacity: opacity,
        locked: locked,
        resource: Resource.fromJson(field(m, 'resource', variant)),
        mask: optional(m, 'mask', ShapePath.fromJson),
        stroke: optional(m, 'stroke', Stroke.fromJson),
        shadow: optional(m, 'shadow', Shadow.fromJson),
        description: optional(
          m,
          'description',
          (v) => asString(v, 'description'),
        ),
        unknown: rest(const {
          'resource',
          'mask',
          'stroke',
          'shadow',
          'description',
        }),
      ),
      'group' => Group(
        geometry: geometry,
        opacity: opacity,
        locked: locked,
        children: [
          for (final c in asList(field(m, 'children', variant), 'children'))
            SlideObject.fromJson(c),
        ],
        unknown: rest(const {'children'}),
      ),
      _ => badShape('canvas object variant', variant),
    };
  }

  final Geometry geometry;

  /// 0–1.
  final double opacity;
  final bool locked;
  final Map<String, Object?> unknown;

  /// The union key: `textbox`, `shape`, `image` or `group`.
  String get variant;

  /// The variant-specific fields, without the common ones or [unknown].
  Map<String, Object?> variantJson();

  Map<String, Object?> toJson() => {
    variant: {
      ...unknown,
      'geometry': geometry.toJson(),
      'opacity': opacity,
      'locked': locked,
      ...variantJson(),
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
    super.unknown,
  });

  final Text text;
  final Fill? fill;
  final Stroke? stroke;

  @override
  String get variant => 'textbox';

  @override
  Map<String, Object?> variantJson() => {
    'text': text.toJson(),
    'fill': ?fill?.toJson(),
    'stroke': ?stroke?.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is Textbox &&
      _sameCommon(other) &&
      other.text == text &&
      other.fill == fill &&
      other.stroke == stroke;

  @override
  int get hashCode => Object.hash(_commonHash, text, fill, stroke);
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
    super.unknown,
  });

  final ShapePath path;
  final Fill? fill;
  final Stroke? stroke;
  final Shadow? shadow;
  final Text? text;

  /// The shape-library entry this shape came from, if any.
  final String? presetIdentifier;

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
      other.presetIdentifier == presetIdentifier;

  @override
  int get hashCode => Object.hash(
    _commonHash,
    path,
    fill,
    stroke,
    shadow,
    text,
    presetIdentifier,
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
    super.unknown,
  });

  final Resource resource;
  final ShapePath? mask;
  final Stroke? stroke;
  final Shadow? shadow;

  /// Accessibility description.
  final String? description;

  @override
  String get variant => 'image';

  @override
  Map<String, Object?> variantJson() => {
    'resource': resource.toJson(),
    'mask': ?mask?.toJson(),
    'stroke': ?stroke?.toJson(),
    'shadow': ?shadow?.toJson(),
    'description': ?description,
  };

  @override
  bool operator ==(Object other) =>
      other is ImageObject &&
      _sameCommon(other) &&
      other.resource == resource &&
      other.mask == mask &&
      other.stroke == stroke &&
      other.shadow == shadow &&
      other.description == description;

  @override
  int get hashCode =>
      Object.hash(_commonHash, resource, mask, stroke, shadow, description);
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
