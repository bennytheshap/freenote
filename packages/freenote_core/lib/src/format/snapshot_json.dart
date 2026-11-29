/// The `main.json` snapshot: the whole presentation as one JSON document,
/// described by `schema/freenote-1.0.schema.json`.
///
/// The snapshot is the model's `toJson()` shape with
/// `"type_identifier": "org.getdown.freenote.content.<name>"` added to every object of
/// a known type (mirroring `.keyx`, under our own prefix). Dictionaries
/// (shape `params`), unknown entries and values of unknown
/// union variants are written exactly as held, without identifiers. The
/// `stylesheet` and its `object_styles` are untagged containers (so an empty
/// stylesheet stays `{}`); the value objects inside them are tagged.
///
/// On read the type of an object is decided by where it is, not by its
/// identifier: `type_identifier` is removed from every object at a known
/// position (whatever its value, and it may be missing) before the model
/// parses it.
library;

import '../model/model.dart';

/// A `main.json` that cannot be read as a presentation: a missing required
/// field (an `id`, or the `layouts`, `slides`, `contents` or `children`
/// list) or a canvas object without exactly one variant key.
///
/// Malformed values of known properties are not errors; the model keeps them
/// raw and writes them back.
final class FreenoteFormatException extends FormatException {
  const FreenoteFormatException(super.message);

  @override
  String toString() => 'FreenoteFormatException: $message';
}

/// The prefix of every `type_identifier` Freenote writes.
const kTypeIdentifierPrefix = 'org.getdown.freenote.content.';

/// The key carrying an object's type.
const kTypeIdentifierKey = 'type_identifier';

/// [p] as a `main.json` snapshot.
Map<String, Object?> presentationToSnapshot(Presentation p) =>
    _walk(p.toJson(), _Types.presentation, tag: true) as Map<String, Object?>;

/// Reads a `main.json` snapshot.
///
/// Throws [FreenoteFormatException] on structural errors.
Presentation presentationFromSnapshot(Map<String, Object?> json) {
  try {
    return Presentation.fromJson(_walk(json, _Types.presentation, tag: false));
  } on FreenoteFormatException {
    rethrow;
  } on FormatException catch (e) {
    throw FreenoteFormatException(e.message);
  }
}

/// The type at a known position: an object or a list of them.
sealed class _Type {}

/// An object type: its identifier name and the types of its known fields.
final class _Obj implements _Type {
  _Obj(this.name, this.fields, {this.tagSelf = true});

  final String name;

  /// False for objects that never carry `type_identifier` themselves (the
  /// stylesheet), so an empty one stays `{}`.
  final bool tagSelf;
  final Map<String, _Type Function()> fields;
}

final class _ListOf implements _Type {
  _ListOf(this.item);

  final _Type Function() item;
}

/// Adds ([tag]) or removes `type_identifier` on [v] and every object below
/// it at a known position. Anything else (a non-map where an object was
/// expected, unknown keys, unknown variants) is passed through unchanged, so
/// both directions make the same decisions and invert each other.
Object? _walk(Object? v, _Type type, {required bool tag}) {
  switch (type) {
    case _ListOf(:final item):
      return v is List<Object?>
          ? [for (final x in v) _walk(x, item(), tag: tag)]
          : v;
    case _Obj(:final name, :final fields, :final tagSelf):
      if (v is! Map<String, Object?>) return v;
      return {
        if (tag && tagSelf) kTypeIdentifierKey: '$kTypeIdentifierPrefix$name',
        for (final MapEntry(:key, :value) in v.entries)
          if (!tagSelf || key != kTypeIdentifierKey)
            key: switch (fields[key]) {
              final fieldType? => _walk(value, fieldType(), tag: tag),
              null => value,
            },
      };
  }
}

/// The snapshot's object types. Fields refer to other types through
/// closures, so the (recursive) tables are only followed when walked.
abstract final class _Types {
  static final _Obj point = _Obj('point', {});
  static final _Obj size = _Obj('size', {});

  static final _Obj presentation = _Obj('presentation', {
    'slide_size': () => size,
    'theme': () => theme,
    'stylesheet': () => stylesheet,
    'layouts': () => _ListOf(() => layout),
    'slides': () => _ListOf(() => slide),
  });
  static final _Obj theme = _Obj('theme', {});
  static final _Obj stylesheet = _Obj('stylesheet', {
    'palette': () => _ListOf(() => color),
    'paragraph_styles': () => _ListOf(() => paragraphStyle),
    'object_styles': () => objectStyles,
  }, tagSelf: false);
  static final _Obj paragraphStyle = _Obj('paragraph-style', {
    'character': () => characterProperties,
    'paragraph': () => paragraphProperties,
  });
  static final _Obj objectStyles = _Obj('object-styles', {
    'text': () => _ListOf(() => objectStyle),
    'shape': () => _ListOf(() => objectStyle),
    'line': () => _ListOf(() => objectStyle),
    'image': () => _ListOf(() => objectStyle),
  }, tagSelf: false);
  static final _Obj objectStyle = _Obj('object-style', {
    'fill': () => fill,
    'stroke': () => stroke,
    'shadow': () => shadow,
    'mask': () => path,
    'text_color': () => color,
  });
  static final _Obj layout = _Obj('slide-layout', {
    'background': () => fill,
    'contents': () => slideObjects,
  });
  static final _Obj slide = _Obj('slide', {
    'background': () => fill,
    'presenter_notes': () => text,
    'contents': () => slideObjects,
  });
  static final _ListOf slideObjects = _ListOf(() => slideObject);
  static final _Obj slideObject = _Obj('slide-object', {
    'placeholder_info': () => placeholderInfo,
    'object': () => canvasObject,
  });
  static final _Obj placeholderInfo = _Obj('placeholder-info', {});
  static final _Obj canvasObject = _Obj('canvas-object', {
    'textbox': () => textbox,
    'shape': () => shape,
    'image': () => image,
    'group': () => group,
  });
  static final _Obj textbox = _Obj('textbox', {
    'geometry': () => geometry,
    'text': () => text,
    'fill': () => fill,
    'stroke': () => stroke,
  });
  static final _Obj shape = _Obj('shape', {
    'geometry': () => geometry,
    'path': () => path,
    'fill': () => fill,
    'stroke': () => stroke,
    'shadow': () => shadow,
    'text': () => text,
  });
  static final _Obj image = _Obj('image', {
    'geometry': () => geometry,
    'resource': () => resource,
    'mask': () => path,
    'stroke': () => stroke,
    'shadow': () => shadow,
  });
  static final _Obj group = _Obj('group', {
    'geometry': () => geometry,
    'children': () => slideObjects,
  });
  static final _Obj geometry = _Obj('geometry', {
    'position': () => point,
    'size': () => size,
  });
  static final _Obj path = _Obj('path', {});

  static final _Obj fill = _Obj('fill', {
    'color': () => color,
    'gradient': () => gradient,
    'image': () => imageFill,
  });
  static final _Obj gradient = _Obj('fill.gradient', {
    'stops': () => _ListOf(() => gradientStop),
  });
  static final _Obj gradientStop = _Obj('gradient-stop', {
    'color': () => color,
  });
  static final _Obj imageFill = _Obj('fill.image', {
    'resource': () => resource,
  });
  static final _Obj color = _Obj('color', {'rgba': () => rgba});
  static final _Obj rgba = _Obj('color.rgba', {});
  static final _Obj resource = _Obj('resource', {
    'indirect': () => indirect,
    'base64': () => base64,
  });
  static final _Obj indirect = _Obj('resource.indirect', {});
  static final base64 = _Obj('resource.base64', {});
  static final _Obj stroke = _Obj('stroke', {'color': () => color});
  static final _Obj shadow = _Obj('shadow', {'dropShadow': () => dropShadow});
  static final _Obj dropShadow = _Obj('shadow.drop-shadow', {
    'color': () => color,
  });

  static final _Obj text = _Obj('text', {
    'paragraphs': () => _ListOf(() => paragraph),
  });
  static final _Obj paragraph = _Obj('paragraph', {
    'properties': () => paragraphProperties,
    'runs': () => _ListOf(() => run),
  });
  static final _Obj paragraphProperties = _Obj('paragraph-properties', {});
  static final _Obj run = _Obj('text-run', {
    'properties': () => characterProperties,
  });
  static final _Obj characterProperties = _Obj('character-properties', {
    'color': () => color,
  });
}
