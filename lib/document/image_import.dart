import 'dart:typed_data';
import 'dart:ui' as ui;

/// The largest image file Freenote imports.
const kMaxImageBytes = 50 << 20;

/// Why an image could not be imported. [reason] is meant for the user.
final class ImageImportException implements Exception {
  const ImageImportException(this.reason);

  final String reason;

  @override
  String toString() => 'ImageImportException: $reason';
}

/// What [inspectImage] learned about a decodable image.
final class ImageInfo {
  const ImageInfo({required this.width, required this.height});

  final int width, height;
}

/// Checks that [bytes] is an image the app can show and returns its size.
///
/// Throws [ImageImportException], and nothing else, for empty input, input
/// over [maxBytes] (checked before any decoding), data that does not decode
/// (SVG included), and zero or over-[maxPixels] dimensions.
Future<ImageInfo> inspectImage(
  Uint8List bytes, {
  int maxBytes = kMaxImageBytes,
  int maxPixels = 100000000,
}) async {
  if (bytes.isEmpty) throw const ImageImportException('The file is empty.');
  if (bytes.length > maxBytes) {
    throw ImageImportException(
      'The image is too large (limit ${maxBytes >> 20} MB).',
    );
  }
  ui.Codec? codec;
  ui.Image? image;
  try {
    codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    image = frame.image;
    final w = image.width, h = image.height;
    if (w <= 0 || h <= 0) {
      throw const ImageImportException('The image has no pixels.');
    }
    if (w * h > maxPixels) {
      throw const ImageImportException(
        'The image has too many pixels to import.',
      );
    }
    return ImageInfo(width: w, height: h);
  } on ImageImportException {
    rethrow;
  } catch (_) {
    throw const ImageImportException(
      'The file is not an image Freenote can open.',
    );
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}
