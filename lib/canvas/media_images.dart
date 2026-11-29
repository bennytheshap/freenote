import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:freenote_core/freenote_core.dart' as core;

/// Finds the bytes of a media identifier, or null if there are none.
typedef MediaLookup = Uint8List? Function(String identifier);

/// Decodes and caches the images that resources point at.
///
/// Indirect resources are keyed by identifier and byte length, so replacing
/// the bytes under one name invalidates; base64 resources by the decoded
/// length and an FNV-1a hash of the bytes. A failed decode is null, never an
/// exception. Concurrent loads of one key share a future.
///
/// Evicted images are dropped, not disposed: a painter may still hold one.
final class MediaImages {
  final Map<String, Future<ui.Image?>> _cache = {};

  Future<ui.Image?> load(core.Resource r, MediaLookup media) {
    final Uint8List? bytes;
    final String key;
    switch (r) {
      case core.IndirectResource(:final identifier):
        bytes = media(identifier);
        key = '$_indirect$identifier\u0000${bytes?.length}';
      case core.Base64Resource(:final data):
        try {
          bytes = base64Decode(data);
        } on FormatException {
          return Future.value();
        }
        key = 'b\u0000${bytes.length}\u0000${_fnv1a(bytes)}';
    }
    if (bytes == null) return Future.value();
    return _cache.putIfAbsent(key, () => _decode(bytes!));
  }

  /// Forgets every cached image for [identifier].
  void evict(String identifier) {
    final prefix = '$_indirect$identifier\u0000';
    _cache.removeWhere((k, _) => k.startsWith(prefix));
  }

  /// Drops every cached image.
  void clear() => _cache.clear();

  static const _indirect = 'i\u0000';

  static Future<ui.Image?> _decode(Uint8List bytes) async {
    ui.Codec? codec;
    try {
      codec = await ui.instantiateImageCodec(bytes);
      return (await codec.getNextFrame()).image;
    } catch (_) {
      return null;
    } finally {
      codec?.dispose();
    }
  }
}

int _fnv1a(Uint8List bytes) {
  var h = 0x811c9dc5;
  for (final b in bytes) {
    h = ((h ^ b) * 0x01000193) & 0xffffffff;
  }
  return h;
}
