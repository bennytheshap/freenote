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

/// An sRGB colour; every channel is 0–1.
///
/// JSON: `{"rgba": {"color_space": "srgb", "red", "green", "blue", "alpha"}}`.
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
    final m = asMap(value, 'rgba');
    final space = field(m, 'color_space', 'rgba');
    if (space != 'srgb') badShape('color_space "srgb"', space);
    return Color(
      asDouble(field(m, 'red', 'rgba'), 'red'),
      asDouble(field(m, 'green', 'rgba'), 'green'),
      asDouble(field(m, 'blue', 'rgba'), 'blue'),
      asDouble(field(m, 'alpha', 'rgba'), 'alpha'),
      unknown: unknownOf(m, _keys),
    );
  }

  static const _keys = {'color_space', 'red', 'green', 'blue', 'alpha'};

  final double red, green, blue, alpha;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    'rgba': {
      ...unknown,
      'color_space': 'srgb',
      'red': red,
      'green': green,
      'blue': blue,
      'alpha': alpha,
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
    final m = asMap(value, variant);
    return switch (variant) {
      'indirect' => IndirectResource(
        asString(field(m, 'identifier', variant), 'identifier'),
        unknown: unknownOf(m, const {'identifier'}),
      ),
      'base64' => Base64Resource(
        asString(field(m, 'data', variant), 'data'),
        unknown: unknownOf(m, const {'data'}),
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
    'indirect': {...unknown, 'identifier': identifier},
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
    'base64': {...unknown, 'data': data},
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
/// `image`.
sealed class Fill {
  const Fill();

  factory Fill.fromJson(Object? json) {
    final (variant, value) = oneKeyUnion(json, 'fill');
    switch (variant) {
      case 'color':
        return ColorFill(Color.fromJson(value));
      case 'gradient':
        final m = asMap(value, 'gradient');
        return GradientFill(
          [
            for (final s in asList(field(m, 'stops', 'gradient'), 'stops'))
              _stopFromJson(s),
          ],
          asDouble(field(m, 'angle', 'gradient'), 'angle'),
          unknown: unknownOf(m, const {'stops', 'angle'}),
        );
      case 'image':
        final m = asMap(value, 'image');
        return ImageFill(
          Resource.fromJson(field(m, 'resource', 'image')),
          unknown: unknownOf(m, const {'resource'}),
        );
      default:
        badShape('fill variant color|gradient|image', variant);
    }
  }

  Map<String, Object?> get unknown;

  Map<String, Object?> toJson();
}

(double, Color) _stopFromJson(Object? json) {
  final m = asMap(json, 'gradient stop');
  return (
    asDouble(field(m, 'fraction', 'gradient stop'), 'fraction'),
    Color.fromJson(field(m, 'color', 'gradient stop')),
  );
}

/// JSON: `{"color": <Color>}`. The colour's own `unknown` holds extras.
final class ColorFill extends Fill {
  const ColorFill(this.color);

  final Color color;

  /// Always empty: unknown keys live on [color].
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

/// JSON: `{"gradient": {"stops": [{"fraction", "color"}], "angle"}}`.
/// [angle] is in degrees, counter-clockwise.
final class GradientFill extends Fill {
  GradientFill(
    List<(double, Color)> stops,
    this.angle, {
    Map<String, Object?> unknown = const {},
  }) : stops = List.unmodifiable(stops),
       unknown = Map.unmodifiable(unknown);

  /// `(fraction 0–1, colour)` pairs in order.
  final List<(double, Color)> stops;
  final double angle;
  @override
  final Map<String, Object?> unknown;

  @override
  Map<String, Object?> toJson() => {
    'gradient': {
      ...unknown,
      'stops': [
        for (final (fraction, color) in stops)
          {'fraction': fraction, 'color': color.toJson()},
      ],
      'angle': angle,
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
    'image': {...unknown, 'resource': resource.toJson()},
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
/// JSON: `{"color", "width", "pattern"}` or the string `"empty"`.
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
    final m = asMap(json, 'stroke or "empty"');
    return Stroke(
      color: Color.fromJson(field(m, 'color', 'stroke')),
      width: asDouble(field(m, 'width', 'stroke'), 'width'),
      pattern: enumByName(
        StrokePattern.values,
        (e) => e.name,
        field(m, 'pattern', 'stroke'),
        'stroke pattern',
      ),
      unknown: unknownOf(m, const {'color', 'width', 'pattern'}),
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
          ...unknown,
          'color': color!.toJson(),
          'width': width,
          'pattern': pattern.name,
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
    final m = asMap(value, 'dropShadow');
    return Shadow(
      offset: asDouble(field(m, 'offset', 'dropShadow'), 'offset'),
      blur: asDouble(field(m, 'blur', 'dropShadow'), 'blur'),
      opacity: asDouble(field(m, 'opacity', 'dropShadow'), 'opacity'),
      angle: asDouble(field(m, 'angle', 'dropShadow'), 'angle'),
      color: Color.fromJson(field(m, 'color', 'dropShadow')),
      unknown: unknownOf(m, _keys),
    );
  }

  static const _keys = {'offset', 'blur', 'opacity', 'angle', 'color'};

  final double offset, blur, opacity, angle;

  /// Null only for [Shadow.none].
  final Color? color;
  final bool isNone;
  final Map<String, Object?> unknown;

  Object toJson() => isNone
      ? 'none'
      : {
          'dropShadow': {
            ...unknown,
            'offset': offset,
            'blur': blur,
            'opacity': opacity,
            'angle': angle,
            'color': color!.toJson(),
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
/// In the store these are three separate registers, so [unknown] is kept by
/// JSON round trips only.
final class Geometry {
  Geometry({
    required this.position,
    required this.size,
    this.rotation = 0,
    Map<String, Object?> unknown = const {},
  }) : unknown = Map.unmodifiable(unknown);

  factory Geometry.fromJson(Object? json) {
    final m = asMap(json, 'geometry');
    return Geometry(
      position: vec2FromJson(field(m, 'position', 'geometry')),
      size: size2FromJson(field(m, 'size', 'geometry')),
      rotation: optional(m, 'rotation', (v) => asDouble(v, 'rotation')) ?? 0,
      unknown: unknownOf(m, const {'position', 'size', 'rotation'}),
    );
  }

  final Vec2 position;
  final Size2 size;
  final double rotation;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    ...unknown,
    'position': vec2ToJson(position),
    'size': size2ToJson(size),
    'rotation': rotation,
  };

  @override
  bool operator ==(Object other) =>
      other is Geometry &&
      other.position == position &&
      other.size == size &&
      other.rotation == rotation &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode =>
      Object.hash(position, size, rotation, unknownHash(unknown));

  @override
  String toString() => 'Geometry($position, $size, $rotation)';
}

enum ParagraphAlignment { left, center, right, justified }

/// JSON: `{"alignment", "list_level", "style_name"?}`.
final class ParagraphProperties {
  ParagraphProperties({
    this.alignment = ParagraphAlignment.left,
    this.listLevel = 0,
    this.styleName,
    Map<String, Object?> unknown = const {},
  }) : unknown = Map.unmodifiable(unknown);

  factory ParagraphProperties.fromJson(Object? json) {
    final m = asMap(json, 'paragraph properties');
    return ParagraphProperties(
      alignment:
          optional(
            m,
            'alignment',
            (v) => enumByName(
              ParagraphAlignment.values,
              (e) => e.name,
              v,
              'alignment',
            ),
          ) ??
          ParagraphAlignment.left,
      listLevel: optional(m, 'list_level', (v) => asInt(v, 'list_level')) ?? 0,
      styleName: optional(m, 'style_name', (v) => asString(v, 'style_name')),
      unknown: unknownOf(m, const {'alignment', 'list_level', 'style_name'}),
    );
  }

  final ParagraphAlignment alignment;
  final int listLevel;

  /// Null means no named paragraph style.
  final String? styleName;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    ...unknown,
    'alignment': alignment.name,
    'list_level': listLevel,
    'style_name': ?styleName,
  };

  @override
  bool operator ==(Object other) =>
      other is ParagraphProperties &&
      other.alignment == alignment &&
      other.listLevel == listLevel &&
      other.styleName == styleName &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode =>
      Object.hash(alignment, listLevel, styleName, unknownHash(unknown));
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
    final m = asMap(json, 'character properties');
    return CharacterProperties(
      fontName: optional(m, 'font_name', (v) => asString(v, 'font_name')),
      fontSize: optional(m, 'font_size', (v) => asDouble(v, 'font_size')),
      bold: optional(m, 'bold', (v) => asBool(v, 'bold')),
      italic: optional(m, 'italic', (v) => asBool(v, 'italic')),
      underline: optional(m, 'underline', (v) => asBool(v, 'underline')),
      color: optional(m, 'color', Color.fromJson),
      styleName: optional(m, 'style_name', (v) => asString(v, 'style_name')),
      unknown: unknownOf(m, _keys),
    );
  }

  static const _keys = {
    'font_name',
    'font_size',
    'bold',
    'italic',
    'underline',
    'color',
    'style_name',
  };

  final String? fontName;

  /// In points.
  final double? fontSize;
  final bool? bold, italic, underline;
  final Color? color;
  final String? styleName;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    ...unknown,
    'font_name': ?fontName,
    'font_size': ?fontSize,
    'bold': ?bold,
    'italic': ?italic,
    'underline': ?underline,
    'color': ?color?.toJson(),
    'style_name': ?styleName,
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
    final m = asMap(json, 'text run');
    return TextRun(
      asString(field(m, 'text', 'text run'), 'text'),
      CharacterProperties.fromJson(field(m, 'properties', 'text run')),
      unknown: unknownOf(m, const {'text', 'properties'}),
    );
  }

  final String text;
  final CharacterProperties properties;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    ...unknown,
    'text': text,
    'properties': properties.toJson(),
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
    final m = asMap(json, 'paragraph');
    return Paragraph(
      ParagraphProperties.fromJson(field(m, 'properties', 'paragraph')),
      [
        for (final r in asList(field(m, 'runs', 'paragraph'), 'runs'))
          TextRun.fromJson(r),
      ],
      unknown: unknownOf(m, const {'properties', 'runs'}),
    );
  }

  final ParagraphProperties properties;
  final List<TextRun> runs;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    ...unknown,
    'properties': properties.toJson(),
    'runs': [for (final r in runs) r.toJson()],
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
    final m = asMap(json, 'text');
    return Text([
      for (final p in asList(field(m, 'paragraphs', 'text'), 'paragraphs'))
        Paragraph.fromJson(p),
    ], unknown: unknownOf(m, const {'paragraphs'}));
  }

  final List<Paragraph> paragraphs;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    ...unknown,
    'paragraphs': [for (final p in paragraphs) p.toJson()],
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
