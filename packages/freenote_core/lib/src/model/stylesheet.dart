// The document stylesheet: a colour palette, named paragraph styles and
// per-kind object styles. See the `stylesheet` section of FORMAT.md.
//
// Every optional part is omitted from JSON when default or empty, so an empty
// [Stylesheet] writes `{}` and pre-Plan-4 files round-trip byte-identically.
// Malformed parts of a stylesheet stay raw in `unknown` (see [PropReader]).

import 'json_helpers.dart';
import 'model.dart';
import 'values.dart';

/// The kind of object an [ObjectStyleDef] applies to.
enum ObjectStyleKind {
  text('text'),
  shape('shape'),
  line('line'),
  image('image');

  const ObjectStyleKind(this.jsonName);

  /// The name used in JSON.
  final String jsonName;

  static ObjectStyleKind fromJson(Object? json) =>
      enumByName(ObjectStyleKind.values, (e) => e.jsonName, json, 'style kind');
}

const _noChange = Object();

/// A named paragraph style.
///
/// JSON: `{"name", "character", "paragraph", ...unknown}`.
final class ParagraphStyleDef {
  ParagraphStyleDef({
    required this.name,
    CharacterProperties? character,
    ParagraphProperties? paragraph,
    Map<String, Object?> unknown = const {},
  }) : character = character ?? CharacterProperties(),
       paragraph = paragraph ?? ParagraphProperties(),
       unknown = Map.unmodifiable(unknown);

  factory ParagraphStyleDef.fromJson(Object? json) {
    final r = PropReader(asMap(json, 'paragraph style'), 'paragraph style');
    return ParagraphStyleDef(
      name: r.need('name', parseString),
      character: r.read('character', CharacterProperties.fromJson),
      paragraph: r.read('paragraph', ParagraphProperties.fromJson),
      unknown: r.unknown,
    );
  }

  final String name;
  final CharacterProperties character;
  final ParagraphProperties paragraph;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    'name': name,
    'character': character.toJson(),
    'paragraph': paragraph.toJson(),
    ...unknown,
  };

  ParagraphStyleDef copyWith({
    String? name,
    CharacterProperties? character,
    ParagraphProperties? paragraph,
    Map<String, Object?>? unknown,
  }) => ParagraphStyleDef(
    name: name ?? this.name,
    character: character ?? this.character,
    paragraph: paragraph ?? this.paragraph,
    unknown: unknown ?? this.unknown,
  );

  @override
  bool operator ==(Object other) =>
      other is ParagraphStyleDef &&
      other.name == name &&
      other.character == character &&
      other.paragraph == paragraph &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode =>
      Object.hash(name, character, paragraph, unknownHash(unknown));

  @override
  String toString() => 'ParagraphStyleDef($name)';
}

/// A named set of object appearance properties for one [ObjectStyleKind].
///
/// JSON: `{"id", "name"?, "fill"?, "stroke"?, "shadow"?, "opacity"?,
/// "text_color"?, "mask"?}`. [opacity] must be finite and within 0..1.
final class ObjectStyleDef {
  ObjectStyleDef({
    required this.id,
    this.name = '',
    this.fill,
    this.stroke,
    this.shadow,
    this.opacity = 1.0,
    this.textColor,
    this.mask,
    Map<String, Object?> unknown = const {},
  }) : unknown = Map.unmodifiable(unknown) {
    if (!opacity.isFinite || opacity < 0 || opacity > 1) {
      throw ArgumentError.value(opacity, 'opacity', 'must be within 0..1');
    }
  }

  factory ObjectStyleDef.fromJson(Object? json) {
    final r = PropReader(asMap(json, 'object style'), 'object style');
    final id = r.need('id', parseString);
    final rawOpacity = r.json['opacity'];
    var opacity = 1.0;
    if (rawOpacity != null) {
      opacity = parseDouble(rawOpacity);
      if (!opacity.isFinite || opacity < 0 || opacity > 1) {
        badShape('opacity within 0..1', rawOpacity);
      }
      r.skip('opacity');
    }
    return ObjectStyleDef(
      id: id,
      name: r.read('name', parseString) ?? '',
      fill: r.read('fill', Fill.fromJson),
      stroke: r.read('stroke', Stroke.fromJson),
      shadow: r.read('shadow', Shadow.fromJson),
      opacity: opacity,
      textColor: r.read('text_color', Color.fromJson),
      mask: r.read('mask', ShapePath.fromJson),
      unknown: r.unknown,
    );
  }

  final String id;
  final String name;
  final Fill? fill;
  final Stroke? stroke;
  final Shadow? shadow;
  final double opacity;
  final Color? textColor;
  final ShapePath? mask;
  final Map<String, Object?> unknown;

  Map<String, Object?> toJson() => {
    'id': id,
    if (name.isNotEmpty) 'name': name,
    'fill': ?fill?.toJson(),
    'stroke': ?stroke?.toJson(),
    'shadow': ?shadow?.toJson(),
    if (opacity != 1.0) 'opacity': opacity,
    'text_color': ?textColor?.toJson(),
    'mask': ?mask?.toJson(),
    ...unknown,
  };

  /// A copy with the given fields replaced. Nullable fields can be set to
  /// null by passing null explicitly.
  ObjectStyleDef copyWith({
    String? id,
    String? name,
    Object? fill = _noChange,
    Object? stroke = _noChange,
    Object? shadow = _noChange,
    double? opacity,
    Object? textColor = _noChange,
    Object? mask = _noChange,
    Map<String, Object?>? unknown,
  }) => ObjectStyleDef(
    id: id ?? this.id,
    name: name ?? this.name,
    fill: identical(fill, _noChange) ? this.fill : fill as Fill?,
    stroke: identical(stroke, _noChange) ? this.stroke : stroke as Stroke?,
    shadow: identical(shadow, _noChange) ? this.shadow : shadow as Shadow?,
    opacity: opacity ?? this.opacity,
    textColor: identical(textColor, _noChange)
        ? this.textColor
        : textColor as Color?,
    mask: identical(mask, _noChange) ? this.mask : mask as ShapePath?,
    unknown: unknown ?? this.unknown,
  );

  @override
  bool operator ==(Object other) =>
      other is ObjectStyleDef &&
      other.id == id &&
      other.name == name &&
      other.fill == fill &&
      other.stroke == stroke &&
      other.shadow == shadow &&
      other.opacity == opacity &&
      other.textColor == textColor &&
      other.mask == mask &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(
    id,
    name,
    fill,
    stroke,
    shadow,
    opacity,
    textColor,
    mask,
    unknownHash(unknown),
  );

  @override
  String toString() => 'ObjectStyleDef($id)';
}

/// The document stylesheet.
///
/// JSON: `{"palette"?: [color], "paragraph_styles"?: [ParagraphStyleDef],
/// "object_styles"?: {"text"|"shape"|"line"|"image": [ObjectStyleDef]}}`;
/// empty parts are omitted.
final class Stylesheet {
  Stylesheet({
    List<Color> palette = const [],
    List<ParagraphStyleDef> paragraphStyles = const [],
    Map<ObjectStyleKind, List<ObjectStyleDef>> objectStyles = const {},
    Map<String, Object?> unknown = const {},
  }) : palette = List.unmodifiable(palette),
       paragraphStyles = List.unmodifiable(paragraphStyles),
       objectStyles = Map.unmodifiable({
         for (final kind in ObjectStyleKind.values)
           if (objectStyles[kind] case final list? when list.isNotEmpty)
             kind: List<ObjectStyleDef>.unmodifiable(list),
       }),
       unknown = Map.unmodifiable(unknown);

  factory Stylesheet.fromJson(Object? json) {
    final r = PropReader(asMap(json, 'stylesheet'), 'stylesheet');
    return Stylesheet(
      palette:
          r.read(
            'palette',
            (v) => [for (final c in asList(v, 'palette')) Color.fromJson(c)],
          ) ??
          const [],
      paragraphStyles:
          r.read(
            'paragraph_styles',
            (v) => [
              for (final s in asList(v, 'paragraph_styles'))
                ParagraphStyleDef.fromJson(s),
            ],
          ) ??
          const [],
      objectStyles: r.read('object_styles', _objectStylesFromJson) ?? const {},
      unknown: r.unknown,
    );
  }

  static final empty = Stylesheet();

  final List<Color> palette;
  final List<ParagraphStyleDef> paragraphStyles;
  final Map<ObjectStyleKind, List<ObjectStyleDef>> objectStyles;
  final Map<String, Object?> unknown;

  bool get isEmpty =>
      palette.isEmpty &&
      paragraphStyles.isEmpty &&
      objectStyles.isEmpty &&
      unknown.isEmpty;

  ParagraphStyleDef? paragraphStyle(String name) {
    for (final s in paragraphStyles) {
      if (s.name == name) return s;
    }
    return null;
  }

  List<ObjectStyleDef> objectStylesFor(ObjectStyleKind kind) =>
      objectStyles[kind] ?? const [];

  ObjectStyleDef? objectStyle(ObjectStyleKind kind, String id) {
    for (final s in objectStylesFor(kind)) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Replaces the style named [def]`.name` in place, or appends it.
  Stylesheet withParagraphStyle(ParagraphStyleDef def) {
    final list = [...paragraphStyles];
    final i = list.indexWhere((s) => s.name == def.name);
    if (i < 0) {
      list.add(def);
    } else {
      list[i] = def;
    }
    return _copy(paragraphStyles: list);
  }

  /// Replaces the style of [kind] with [def]`.id` in place, or appends it.
  Stylesheet withObjectStyle(ObjectStyleKind kind, ObjectStyleDef def) {
    final list = [...objectStylesFor(kind)];
    final i = list.indexWhere((s) => s.id == def.id);
    if (i < 0) {
      list.add(def);
    } else {
      list[i] = def;
    }
    return _copy(objectStyles: {...objectStyles, kind: list});
  }

  Stylesheet _copy({
    List<ParagraphStyleDef>? paragraphStyles,
    Map<ObjectStyleKind, List<ObjectStyleDef>>? objectStyles,
  }) => Stylesheet(
    palette: palette,
    paragraphStyles: paragraphStyles ?? this.paragraphStyles,
    objectStyles: objectStyles ?? this.objectStyles,
    unknown: unknown,
  );

  Map<String, Object?> toJson() => {
    if (palette.isNotEmpty) 'palette': [for (final c in palette) c.toJson()],
    if (paragraphStyles.isNotEmpty)
      'paragraph_styles': [for (final s in paragraphStyles) s.toJson()],
    if (objectStyles.isNotEmpty)
      'object_styles': {
        for (final MapEntry(:key, :value) in objectStyles.entries)
          key.jsonName: [for (final s in value) s.toJson()],
      },
    ...unknown,
  };

  @override
  bool operator ==(Object other) =>
      other is Stylesheet &&
      deepEquality.equals(other.palette, palette) &&
      deepEquality.equals(other.paragraphStyles, paragraphStyles) &&
      deepEquality.equals(other.objectStyles, objectStyles) &&
      sameUnknown(other.unknown, unknown);

  @override
  int get hashCode => Object.hash(
    deepEquality.hash(palette),
    deepEquality.hash(paragraphStyles),
    deepEquality.hash(objectStyles),
    unknownHash(unknown),
  );

  @override
  String toString() => 'Stylesheet(${toJson()})';
}

/// Throws [FormatException] on an unrecognised kind key, so the owner keeps
/// the whole `object_styles` value raw.
Map<ObjectStyleKind, List<ObjectStyleDef>> _objectStylesFromJson(Object? v) => {
  for (final MapEntry(:key, :value) in asMap(v, 'object_styles').entries)
    ObjectStyleKind.fromJson(key): [
      for (final s in asList(value, 'object styles'))
        ObjectStyleDef.fromJson(s),
    ],
};
