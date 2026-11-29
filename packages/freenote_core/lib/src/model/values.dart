// JSON conventions for every model class:
// - `toJson()` writes `unknown` last, so a raw value kept in `unknown` under
//   a known key (because it could not be parsed) wins over the field's
//   default and is written back unchanged.
// - `fromJson` throws [FormatException] only for values it cannot represent
//   at all (a missing required subfield, an unrecognised union variant, a
//   non-sRGB colour). The class holding that value as a property catches it
//   and keeps the raw value in its own `unknown` under the property's key.

import 'json_helpers.dart';

/// A point or offset in points (origin top-left, Y down).
typedef Vec2 = ({double x, double y});

/// A width and height in points.
typedef Size2 = ({double width, double height});

Map<String, Object?> vec2ToJson(Vec2 v) => {'x': v.x, 'y': v.y};

Vec2 vec2FromJson(Object? json) {
  final m = asMap(json, 'position');
  return (
    x: asDouble(field(m, 'x', 'position'), 'x'),
    y: asDouble(field(m, 'y', 'position'), 'y'),
  );
}

/// A [Vec2] and the other keys of its JSON object (kept so newer files
/// round-trip).
(Vec2, Map<String, Object?>) vec2WithUnknownFromJson(Object? json) =>
    (vec2FromJson(json), unknownOf(asMap(json, 'position'), const {'x', 'y'}));

/// [v] as JSON, after the [unknown] keys it was read with.
Map<String, Object?> vec2WithUnknownToJson(
  Vec2 v,
  Map<String, Object?> unknown,
) => {...unknown, ...vec2ToJson(v)};

Map<String, Object?> size2ToJson(Size2 s) => {
  'width': s.width,
  'height': s.height,
};

Size2 size2FromJson(Object? json) {
  final m = asMap(json, 'size');
  return (
    width: asDouble(field(m, 'width', 'size'), 'width'),
    height: asDouble(field(m, 'height', 'size'), 'height'),
  );
}

/// A [Size2] and the other keys of its JSON object (kept so newer files
/// round-trip).
(Size2, Map<String, Object?>) size2WithUnknownFromJson(Object? json) => (
  size2FromJson(json),
  unknownOf(asMap(json, 'size'), const {'width', 'height'}),
);

/// [s] as JSON, after the [unknown] keys it was read with.
Map<String, Object?> size2WithUnknownToJson(
  Size2 s,
  Map<String, Object?> unknown,
) => {...unknown, ...size2ToJson(s)};

/// An sRGB colour; every channel is 0–1.
///
/// JSON: `{"rgba": {"color_space": "srgb", "red", "green", "blue", "alpha"}}`.
/// Another colour space is a [FormatException], so the owner of the colour
/// keeps it raw rather than misreading its channels as sRGB.
final class Color {
  Color(
    this.red,
    this.green,
    this.blue,
    this.alpha, {
    Map<String, Object?> unknown = const {},
  }) : unknown = Map.unmodifiable(unknown);

  factory Color.fromJson(Object? json) {
    final (variant, value) = oneKeyUnion(json, 'color');
    if (variant != 'rgba') badShape('an "rgba" color', json);
    final r = PropReader(asMap(value, 'rgba'), 'rgba');
    final space = r.need('color_space', (v) => v);
    if (space != 'srgb') badShape('color_space "srgb"', space);
    return Color(
      r.need('red', parseDouble),
      r.need('green', parseDouble),
      r.need('blue', parseDouble),
      r.need('alpha', parseDouble),
      unknown: r.unknown,
    );
  }

  final double red, green, blue, alpha;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    'rgba': {
      'color_space': 'srgb',
      'red': red,
      'green': green,
      'blue': blue,
      'alpha': alpha,
      ...unknown,
    },
  };

  @override
  bool operator ==(Object other) =>
      other is Color &&
      other.red == red &&
      other.green == green &&
      other.blue == blue &&
      other.alpha == alpha &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode =>
      Object.hash(red, green, blue, alpha, unknownHash(unknown));

  @override
  String toString() => 'Color($red, $green, $blue, $alpha)';
}

/// Where image data lives: a file in the package (`indirect`) or inline
/// base64 bytes.
///
/// JSON: `{"indirect": {"identifier"}}` or `{"base64": {"data"}}`.
sealed class Resource {
  const Resource();

  factory Resource.indirect(String identifier, {Map<String, Object?> unknown}) =
      IndirectResource;

  factory Resource.base64(String data, {Map<String, Object?> unknown}) =
      Base64Resource;

  factory Resource.fromJson(Object? json) {
    final (variant, value) = oneKeyUnion(json, 'resource');
    final r = PropReader(asMap(value, variant), variant);
    return switch (variant) {
      'indirect' => IndirectResource(
        r.need('identifier', parseString),
        unknown: r.unknown,
      ),
      'base64' => Base64Resource(
        r.need('data', parseString),
        unknown: r.unknown,
      ),
      _ => badShape('resource variant indirect|base64', variant),
    };
  }

  Map<String, Object?> get unknown;

  Map<String, Object?> toJson();
}

final class IndirectResource extends Resource {
  IndirectResource(this.identifier, {Map<String, Object?> unknown = const {}})
    : unknown = Map.unmodifiable(unknown);

  /// The media identifier (file name under `Data/` in a package).
  final String identifier;
  @override
  final Map<String, Object?> unknown;

  @override
  Map<String, Object?> toJson() => {
    'indirect': {'identifier': identifier, ...unknown},
  };

  @override
  bool operator ==(Object other) =>
      other is IndirectResource &&
      other.identifier == identifier &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(identifier, unknownHash(unknown));

  @override
  String toString() => 'Resource.indirect($identifier)';
}

final class Base64Resource extends Resource {
  Base64Resource(this.data, {Map<String, Object?> unknown = const {}})
    : unknown = Map.unmodifiable(unknown);

  final String data;
  @override
  final Map<String, Object?> unknown;

  @override
  Map<String, Object?> toJson() => {
    'base64': {'data': data, ...unknown},
  };

  @override
  bool operator ==(Object other) =>
      other is Base64Resource &&
      other.data == data &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(data, unknownHash(unknown));

  @override
  String toString() => 'Resource.base64(${data.length} chars)';
}

/// How an area is painted. JSON is a one-key union: `color`, `gradient` or
/// `image`. An unrecognised variant is a [FormatException]; the owner keeps
/// it raw.
sealed class Fill {
  const Fill();

  factory Fill.fromJson(Object? json) {
    final (variant, value) = oneKeyUnion(json, 'fill');
    switch (variant) {
      case 'color':
        return ColorFill(Color.fromJson(value));
      case 'gradient':
        final r = PropReader(asMap(value, 'gradient'), 'gradient');
        return GradientFill(
          r.need(
            'stops',
            (v) => [
              for (final s in asList(v, 'stops')) GradientStop.fromJson(s),
            ],
          ),
          r.need('angle', parseDouble),
          unknown: r.unknown,
        );
      case 'image':
        final r = PropReader(asMap(value, 'image'), 'image');
        return ImageFill(
          r.need('resource', Resource.fromJson),
          unknown: r.unknown,
        );
      default:
        badShape('fill variant color|gradient|image', variant);
    }
  }

  Map<String, Object?> get unknown;

  Map<String, Object?> toJson();
}

/// JSON: `{"color": <Color>}`.
final class ColorFill extends Fill {
  const ColorFill(this.color);

  final Color color;

  /// Always empty: `{"color": …}` has no level of its own, so unknown keys
  /// live on [color].
  @override
  Map<String, Object?> get unknown => const {};

  @override
  Map<String, Object?> toJson() => {'color': color.toJson()};

  @override
  bool operator ==(Object other) => other is ColorFill && other.color == color;

  @override
  int get hashCode => color.hashCode;

  @override
  String toString() => 'ColorFill($color)';
}

/// One colour stop of a [GradientFill].
///
/// JSON: `{"fraction", "color"}`; other keys are kept in [unknown].
final class GradientStop {
  GradientStop(
    this.fraction,
    this.color, {
    Map<String, Object?> unknown = const {},
  }) : unknown = Map.unmodifiable(unknown);

  factory GradientStop.fromJson(Object? json) {
    final r = PropReader(asMap(json, 'gradient stop'), 'gradient stop');
    return GradientStop(
      r.need('fraction', parseDouble),
      r.need('color', Color.fromJson),
      unknown: r.unknown,
    );
  }

  /// Position along the gradient, 0–1.
  final double fraction;
  final Color color;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    'fraction': fraction,
    'color': color.toJson(),
    ...unknown,
  };

  @override
  bool operator ==(Object other) =>
      other is GradientStop &&
      other.fraction == fraction &&
      other.color == color &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(fraction, color, unknownHash(unknown));

  @override
  String toString() => 'GradientStop($fraction, $color)';
}

/// JSON: `{"gradient": {"stops": [<GradientStop>], "angle"}}`.
/// [angle] is in degrees, counter-clockwise.
final class GradientFill extends Fill {
  GradientFill(
    List<GradientStop> stops,
    this.angle, {
    Map<String, Object?> unknown = const {},
  }) : stops = List.unmodifiable(stops),
       unknown = Map.unmodifiable(unknown);

  /// The colour stops, in order.
  final List<GradientStop> stops;
  final double angle;
  @override
  final Map<String, Object?> unknown;

  @override
  Map<String, Object?> toJson() => {
    'gradient': {
      'stops': [for (final stop in stops) stop.toJson()],
      'angle': angle,
      ...unknown,
    },
  };

  @override
  bool operator ==(Object other) =>
      other is GradientFill &&
      deepEquality.equals(other.stops, stops) &&
      other.angle == angle &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode =>
      Object.hash(deepEquality.hash(stops), angle, unknownHash(unknown));

  @override
  String toString() => 'GradientFill($stops, $angle)';
}

/// JSON: `{"image": {"resource": <Resource>}}`.
final class ImageFill extends Fill {
  ImageFill(this.resource, {Map<String, Object?> unknown = const {}})
    : unknown = Map.unmodifiable(unknown);

  final Resource resource;
  @override
  final Map<String, Object?> unknown;

  @override
  Map<String, Object?> toJson() => {
    'image': {'resource': resource.toJson(), ...unknown},
  };

  @override
  bool operator ==(Object other) =>
      other is ImageFill &&
      other.resource == resource &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(resource, unknownHash(unknown));

  @override
  String toString() => 'ImageFill($resource)';
}

enum StrokePattern { solid, dash, dot }

/// An outline, or the explicit "no stroke" ([Stroke.empty]).
///
/// JSON: `{"color", "width", "pattern"}` or the string `"empty"`. A missing
/// `pattern` reads as solid; an unrecognised one is kept in [unknown].
final class Stroke {
  Stroke({
    required Color this.color,
    required this.width,
    this.pattern = StrokePattern.solid,
    Map<String, Object?> unknown = const {},
  }) : isEmpty = false,
       unknown = Map.unmodifiable(unknown);

  Stroke.empty()
    : color = null,
      width = 0,
      pattern = StrokePattern.solid,
      isEmpty = true,
      unknown = const {};

  factory Stroke.fromJson(Object? json) {
    if (json == 'empty') return Stroke.empty();
    final r = PropReader(asMap(json, 'stroke or "empty"'), 'stroke');
    return Stroke(
      color: r.need('color', Color.fromJson),
      width: r.need('width', parseDouble),
      pattern:
          r.read(
            'pattern',
            (v) => enumByName(
              StrokePattern.values,
              (e) => e.name,
              v,
              'stroke pattern',
            ),
          ) ??
          StrokePattern.solid,
      unknown: r.unknown,
    );
  }

  /// Null only for [Stroke.empty].
  final Color? color;
  final double width;
  final StrokePattern pattern;
  final bool isEmpty;
  final Map<String, Object?> unknown;

  Object toJson() => isEmpty
      ? 'empty'
      : {
          'color': color!.toJson(),
          'width': width,
          'pattern': pattern.name,
          ...unknown,
        };

  @override
  bool operator ==(Object other) =>
      other is Stroke &&
      other.isEmpty == isEmpty &&
      other.color == color &&
      other.width == width &&
      other.pattern == pattern &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode =>
      Object.hash(isEmpty, color, width, pattern, unknownHash(unknown));

  @override
  String toString() => isEmpty ? 'Stroke.empty()' : 'Stroke(${toJson()})';
}

/// A drop shadow, or the explicit "no shadow" ([Shadow.none]).
///
/// JSON: `{"dropShadow": {"offset", "blur", "opacity", "angle", "color"}}` or
/// the string `"none"`. [offset] and [blur] are in points, [angle] in degrees.
final class Shadow {
  Shadow({
    required this.offset,
    required this.blur,
    required this.opacity,
    required this.angle,
    required Color this.color,
    Map<String, Object?> unknown = const {},
  }) : isNone = false,
       unknown = Map.unmodifiable(unknown);

  Shadow.none()
    : offset = 0,
      blur = 0,
      opacity = 0,
      angle = 0,
      color = null,
      isNone = true,
      unknown = const {};

  factory Shadow.fromJson(Object? json) {
    if (json == 'none') return Shadow.none();
    final (variant, value) = oneKeyUnion(json, 'shadow or "none"');
    if (variant != 'dropShadow') badShape('a "dropShadow"', json);
    final r = PropReader(asMap(value, 'dropShadow'), 'dropShadow');
    return Shadow(
      offset: r.need('offset', parseDouble),
      blur: r.need('blur', parseDouble),
      opacity: r.need('opacity', parseDouble),
      angle: r.need('angle', parseDouble),
      color: r.need('color', Color.fromJson),
      unknown: r.unknown,
    );
  }

  final double offset, blur, opacity, angle;

  /// Null only for [Shadow.none].
  final Color? color;
  final bool isNone;
  final Map<String, Object?> unknown;

  Object toJson() => isNone
      ? 'none'
      : {
          'dropShadow': {
            'offset': offset,
            'blur': blur,
            'opacity': opacity,
            'angle': angle,
            'color': color!.toJson(),
            ...unknown,
          },
        };

  @override
  bool operator ==(Object other) =>
      other is Shadow &&
      other.isNone == isNone &&
      other.offset == offset &&
      other.blur == blur &&
      other.opacity == opacity &&
      other.angle == angle &&
      other.color == color &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(
    isNone,
    offset,
    blur,
    opacity,
    angle,
    color,
    unknownHash(unknown),
  );

  @override
  String toString() => isNone ? 'Shadow.none()' : 'Shadow(${toJson()})';
}

/// Position (top-left corner), size and rotation (degrees CCW about the
/// centre) of a canvas object.
///
/// JSON: `{"position": {"x", "y"}, "size": {"width", "height"}, "rotation"}`.
/// In the store these are three registers, with [unknown] in a fourth
/// (`geometry_ext`). Other keys inside `position` and `size` are kept in
/// [positionUnknown] and [sizeUnknown] (and in the store inside the
/// `position` and `size` registers).
final class Geometry {
  Geometry({
    required this.position,
    required this.size,
    this.rotation = 0,
    this.flipHorizontal = false,
    this.flipVertical = false,
    Map<String, Object?> positionUnknown = const {},
    Map<String, Object?> sizeUnknown = const {},
    Map<String, Object?> unknown = const {},
  }) : positionUnknown = Map.unmodifiable(positionUnknown),
       sizeUnknown = Map.unmodifiable(sizeUnknown),
       unknown = Map.unmodifiable(unknown);

  factory Geometry.fromJson(Object? json) {
    final r = PropReader(asMap(json, 'geometry'), 'geometry');
    final (position, positionUnknown) = r.need(
      'position',
      vec2WithUnknownFromJson,
    );
    final (size, sizeUnknown) = r.need('size', size2WithUnknownFromJson);
    return Geometry(
      position: position,
      size: size,
      rotation: r.read('rotation', parseDouble) ?? 0,
      flipHorizontal: r.read('flip_horizontal', parseBool) ?? false,
      flipVertical: r.read('flip_vertical', parseBool) ?? false,
      positionUnknown: positionUnknown,
      sizeUnknown: sizeUnknown,
      unknown: r.unknown,
    );
  }

  final Vec2 position;
  final Size2 size;
  final double rotation;

  /// Mirrored left-right / top-bottom (about the object's centre, before
  /// rotation). JSON `flip_horizontal` / `flip_vertical`, omitted when false.
  /// In the store both live in one `flip` register, separate from
  /// position, size and rotation, so a concurrent move and flip both apply.
  final bool flipHorizontal, flipVertical;

  /// Keys inside `position` other than `x` and `y`.
  final Map<String, Object?> positionUnknown;

  /// Keys inside `size` other than `width` and `height`.
  final Map<String, Object?> sizeUnknown;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    'position': vec2WithUnknownToJson(position, positionUnknown),
    'size': size2WithUnknownToJson(size, sizeUnknown),
    'rotation': rotation,
    if (flipHorizontal) 'flip_horizontal': true,
    if (flipVertical) 'flip_vertical': true,
    ...unknown,
  };

  @override
  bool operator ==(Object other) =>
      other is Geometry &&
      other.position == position &&
      other.size == size &&
      other.rotation == rotation &&
      other.flipHorizontal == flipHorizontal &&
      other.flipVertical == flipVertical &&
      sameUnknown(other.positionUnknown, positionUnknown) &&
      sameUnknown(other.sizeUnknown, sizeUnknown) &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(
    position,
    size,
    rotation,
    flipHorizontal,
    flipVertical,
    unknownHash(positionUnknown),
    unknownHash(sizeUnknown),
    unknownHash(unknown),
  );

  @override
  String toString() =>
      'Geometry($position, $size, $rotation'
      '${flipHorizontal ? ', flipH' : ''}${flipVertical ? ', flipV' : ''})';
}

/// The `flip` store register: `{"horizontal": bool, "vertical": bool}`
/// (a missing key reads as false; other keys are ignored).
({bool horizontal, bool vertical}) flipFromJson(Object? json) {
  final m = asMap(json, 'flip');
  return (
    horizontal: m['horizontal'] == null
        ? false
        : asBool(m['horizontal'], 'horizontal'),
    vertical: m['vertical'] == null ? false : asBool(m['vertical'], 'vertical'),
  );
}

/// The visible part of an image, as fractions (0–1) of the source image.
///
/// JSON: `{"left", "top", "width", "height"}`. [fromJson] throws
/// [FormatException] unless every value is finite, `width` and `height` are
/// above 0 and the rectangle lies inside the image (a 1e-9 tolerance absorbs
/// float error, so 0.7 + 0.3 is fine). The image keeps an invalid value raw.
final class CropRect {
  const CropRect({
    this.left = 0,
    this.top = 0,
    this.width = 1,
    this.height = 1,
    this.unknown = const {},
  });

  factory CropRect.fromJson(Object? json) {
    final r = PropReader(asMap(json, 'crop'), 'crop');
    double read(String key, double fallback) =>
        r.json[key] == null ? fallback : r.need(key, parseDouble);
    final c = CropRect(
      left: read('left', 0),
      top: read('top', 0),
      width: read('width', 1),
      height: read('height', 1),
    );
    if (!c.isValid) badShape('a crop inside the image', json);
    // Marks the absent keys consumed too, so only extra keys are unknown.
    for (final k in const ['left', 'top', 'width', 'height']) {
      r.skip(k);
    }
    return CropRect(
      left: c.left,
      top: c.top,
      width: c.width,
      height: c.height,
      unknown: Map.unmodifiable(r.unknown),
    );
  }

  /// The whole image.
  static const full = CropRect();

  static const _tolerance = 1e-9;

  final double left, top, width, height;

  /// Other keys of the JSON object (from a newer writer), written back
  /// unchanged; the known keys win on a clash.
  final Map<String, Object?> unknown;

  /// Whether this rectangle is finite, non-empty and inside the image.
  bool get isValid =>
      left.isFinite &&
      top.isFinite &&
      width.isFinite &&
      height.isFinite &&
      left >= 0 &&
      top >= 0 &&
      width > 0 &&
      height > 0 &&
      left + width <= 1 + _tolerance &&
      top + height <= 1 + _tolerance;

  Map<String, Object?> toJson() =>
      {'left': left, 'top': top, 'width': width, 'height': height}
        ..addEntries(unknown.entries.where((e) => !_knownKeys.contains(e.key)));

  static const _knownKeys = {'left', 'top', 'width', 'height'};

  @override
  bool operator ==(Object other) =>
      other is CropRect &&
      other.left == left &&
      other.top == top &&
      other.width == width &&
      other.height == height &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode =>
      Object.hash(left, top, width, height, unknownHash(unknown));

  @override
  String toString() => 'CropRect($left, $top, $width, $height)';
}

enum ParagraphAlignment { left, center, right, justified }

/// The marker style of a list paragraph. JSON names are the enum names.
/// An unrecognised name from a newer version reads as [none] and stays in
/// the paragraph's `unknown`.
enum ListStyle { none, bullet, number, letter }

/// A line spacing multiplier: finite and greater than zero.
double _parseLineSpacing(Object? v) {
  final d = asDouble(v, 'line spacing');
  if (!d.isFinite || d <= 0) badShape('a finite line spacing above 0', v);
  return d;
}

/// JSON: `{"alignment", "list_level", "list_style"?, "line_spacing"?,
/// "style_name"?}`. `list_style` is written only when not `none` and
/// `line_spacing` only when not 1.0.
final class ParagraphProperties {
  ParagraphProperties({
    this.alignment = ParagraphAlignment.left,
    this.listLevel = 0,
    this.listStyle = ListStyle.none,
    this.lineSpacing = 1.0,
    this.styleName,
    Map<String, Object?> unknown = const {},
  }) : unknown = Map.unmodifiable(unknown);

  factory ParagraphProperties.fromJson(Object? json) {
    final r = PropReader(asMap(json, 'paragraph properties'), 'paragraph');
    return ParagraphProperties(
      alignment:
          r.read(
            'alignment',
            (v) => enumByName(
              ParagraphAlignment.values,
              (e) => e.name,
              v,
              'alignment',
            ),
          ) ??
          ParagraphAlignment.left,
      listLevel: r.read('list_level', parseInt) ?? 0,
      listStyle:
          r.read(
            'list_style',
            (v) => enumByName(ListStyle.values, (e) => e.name, v, 'list style'),
          ) ??
          ListStyle.none,
      lineSpacing: r.read('line_spacing', _parseLineSpacing) ?? 1.0,
      styleName: r.read('style_name', parseString),
      unknown: r.unknown,
    );
  }

  final ParagraphAlignment alignment;
  final int listLevel;
  final ListStyle listStyle;

  /// Line height as a multiple of the font's natural line height.
  final double lineSpacing;

  /// Null means no named paragraph style.
  final String? styleName;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    'alignment': alignment.name,
    'list_level': listLevel,
    if (listStyle != ListStyle.none) 'list_style': listStyle.name,
    if (lineSpacing != 1.0) 'line_spacing': lineSpacing,
    'style_name': ?styleName,
    ...unknown,
  };

  @override
  bool operator ==(Object other) =>
      other is ParagraphProperties &&
      other.alignment == alignment &&
      other.listLevel == listLevel &&
      other.listStyle == listStyle &&
      other.lineSpacing == lineSpacing &&
      other.styleName == styleName &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(
    alignment,
    listLevel,
    listStyle,
    lineSpacing,
    styleName,
    unknownHash(unknown),
  );
}

/// Character formatting. A null field means "inherit"; null fields are left
/// out of the JSON.
///
/// JSON: `{"font_name"?, "font_size"?, "bold"?, "italic"?, "underline"?,
/// "color"?, "style_name"?}`.
final class CharacterProperties {
  CharacterProperties({
    this.fontName,
    this.fontSize,
    this.bold,
    this.italic,
    this.underline,
    this.color,
    this.styleName,
    Map<String, Object?> unknown = const {},
  }) : unknown = Map.unmodifiable(unknown);

  factory CharacterProperties.fromJson(Object? json) {
    final r = PropReader(asMap(json, 'character properties'), 'character');
    return CharacterProperties(
      fontName: r.read('font_name', parseString),
      fontSize: r.read('font_size', parseDouble),
      bold: r.read('bold', parseBool),
      italic: r.read('italic', parseBool),
      underline: r.read('underline', parseBool),
      color: r.read('color', Color.fromJson),
      styleName: r.read('style_name', parseString),
      unknown: r.unknown,
    );
  }

  final String? fontName;

  /// In points.
  final double? fontSize;
  final bool? bold, italic, underline;
  final Color? color;
  final String? styleName;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    'font_name': ?fontName,
    'font_size': ?fontSize,
    'bold': ?bold,
    'italic': ?italic,
    'underline': ?underline,
    'color': ?color?.toJson(),
    'style_name': ?styleName,
    ...unknown,
  };

  @override
  bool operator ==(Object other) =>
      other is CharacterProperties &&
      other.fontName == fontName &&
      other.fontSize == fontSize &&
      other.bold == bold &&
      other.italic == italic &&
      other.underline == underline &&
      other.color == color &&
      other.styleName == styleName &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(
    fontName,
    fontSize,
    bold,
    italic,
    underline,
    color,
    styleName,
    unknownHash(unknown),
  );
}

/// A run of text sharing one set of character properties.
///
/// JSON: `{"text", "properties": <CharacterProperties>}`.
final class TextRun {
  TextRun(this.text, this.properties, {Map<String, Object?> unknown = const {}})
    : unknown = Map.unmodifiable(unknown);

  factory TextRun.fromJson(Object? json) {
    final r = PropReader(asMap(json, 'text run'), 'text run');
    return TextRun(
      r.need('text', parseString),
      r.read('properties', CharacterProperties.fromJson) ??
          CharacterProperties(),
      unknown: r.unknown,
    );
  }

  final String text;
  final CharacterProperties properties;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    'text': text,
    'properties': properties.toJson(),
    ...unknown,
  };

  @override
  bool operator ==(Object other) =>
      other is TextRun &&
      other.text == text &&
      other.properties == properties &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(text, properties, unknownHash(unknown));
}

/// JSON: `{"properties": <ParagraphProperties>, "runs": [<TextRun>]}`.
final class Paragraph {
  Paragraph(
    this.properties,
    List<TextRun> runs, {
    Map<String, Object?> unknown = const {},
  }) : runs = List.unmodifiable(runs),
       unknown = Map.unmodifiable(unknown);

  factory Paragraph.fromJson(Object? json) {
    final r = PropReader(asMap(json, 'paragraph'), 'paragraph');
    return Paragraph(
      r.read('properties', ParagraphProperties.fromJson) ??
          ParagraphProperties(),
      r.need(
        'runs',
        (v) => [for (final x in asList(v, 'runs')) TextRun.fromJson(x)],
      ),
      unknown: r.unknown,
    );
  }

  final ParagraphProperties properties;
  final List<TextRun> runs;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    'properties': properties.toJson(),
    'runs': [for (final r in runs) r.toJson()],
    ...unknown,
  };

  @override
  bool operator ==(Object other) =>
      other is Paragraph &&
      other.properties == properties &&
      deepEquality.equals(other.runs, runs) &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode =>
      Object.hash(properties, deepEquality.hash(runs), unknownHash(unknown));
}

/// Rich text. JSON: `{"paragraphs": [<Paragraph>]}`.
final class Text {
  Text(List<Paragraph> paragraphs, {Map<String, Object?> unknown = const {}})
    : paragraphs = List.unmodifiable(paragraphs),
      unknown = Map.unmodifiable(unknown);

  factory Text.fromJson(Object? json) {
    final r = PropReader(asMap(json, 'text'), 'text');
    return Text(
      r.need(
        'paragraphs',
        (v) => [for (final p in asList(v, 'paragraphs')) Paragraph.fromJson(p)],
      ),
      unknown: r.unknown,
    );
  }

  /// Plain [s] split on `\n` into one paragraph per line, one run each.
  ///
  /// Paragraph *i* copies its [ParagraphProperties] from
  /// `styleFrom.paragraphs[min(i, last)]` and its [CharacterProperties] from
  /// that paragraph's first run. Without [styleFrom] (or where it has no
  /// paragraphs or runs) defaults are used. The empty string gives `Text([])`.
  factory Text.fromPlainText(String s, {Text? styleFrom}) {
    if (s.isEmpty) return Text(const []);
    final styles = styleFrom?.paragraphs ?? const <Paragraph>[];
    final lines = s.split('\n');
    return Text([
      for (var i = 0; i < lines.length; i++)
        () {
          final style = styles.isEmpty
              ? null
              : styles[i < styles.length ? i : styles.length - 1];
          return Paragraph(style?.properties ?? ParagraphProperties(), [
            TextRun(
              lines[i],
              style == null || style.runs.isEmpty
                  ? CharacterProperties()
                  : style.runs.first.properties,
            ),
          ]);
        }(),
    ]);
  }

  final List<Paragraph> paragraphs;
  final Map<String, Object?> unknown;

  /// The runs' text joined, with paragraphs joined by `\n`.
  String get plainText =>
      paragraphs.map((p) => p.runs.map((r) => r.text).join()).join('\n');

  Map<String, Object?> toJson() => {
    'paragraphs': [for (final p in paragraphs) p.toJson()],
    ...unknown,
  };

  @override
  bool operator ==(Object other) =>
      other is Text &&
      deepEquality.equals(other.paragraphs, paragraphs) &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode =>
      Object.hash(deepEquality.hash(paragraphs), unknownHash(unknown));
}
