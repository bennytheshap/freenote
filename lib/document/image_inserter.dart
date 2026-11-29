import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'package:path/path.dart' as p;

import '../shell/alerts.dart';
import 'document_session.dart';
import 'file_dialogs.dart' show PickedImage;
import 'image_import.dart';
import 'object_commands.dart';

/// What an [ImageInserter.insertFiles] call did.
final class InsertResult {
  const InsertResult({required this.inserted, required this.failures});

  /// How many images were inserted.
  final int inserted;

  /// Each file that could not be inserted: its name and the reason shown.
  final List<(String name, String reason)> failures;
}

/// The one path by which image files (from the picker or a drop) reach the
/// document.
///
/// Per file: the size limit is checked from [PickedImage.length] before
/// anything is read, then the bytes are read and [inspectImage]d. Every
/// exception from a file (not only [ImageImportException]) becomes a failure
/// for that file; the others carry on. Nothing is written to the document
/// until every file has been read: then, if the session that asked is still
/// current and insertion is still allowed, the valid ones are added as media
/// and inserted as ONE undo step ([ObjectCommands.insertImages]) and
/// selected. So a failure leaves no orphan media, and a session swapped or a
/// modal opened while reading gets nothing. Alerts are shown last (a
/// presented alert is itself a modal). [insertFiles] never throws.
final class ImageInserter {
  ImageInserter({
    required this.session,
    required this.canInsert,
    required this.alerts,
  });

  final DocumentSession? Function() session;

  /// Whether objects can be inserted now (a slide focused, no modal, not busy).
  final bool Function() canInsert;
  final AlertPresenter Function() alerts;

  static const _extensions = {'.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp'};

  /// Inserts [files] on the focused slide, the first centred on [at] (slide
  /// points) as [ObjectCommands.insertImages] describes. With
  /// [requireImageExtension] a file whose extension is not an image type
  /// (any case) fails with 'Unsupported file type' without being read.
  Future<InsertResult> insertFiles(
    List<PickedImage> files, {
    Offset? at,
    bool requireImageExtension = false,
  }) async {
    final failures = <(String, String)>[];
    var inserted = 0;
    try {
      final s = session();
      final targetSlide = s?.focusedSlide;
      if (s != null && targetSlide != null && canInsert()) {
        final ready = <(String, Uint8List, ImageInfo)>[];
        for (final file in files) {
          try {
            final bytes = await _load(file, requireImageExtension);
            final info = await inspectImage(bytes);
            ready.add((file.name, bytes, info));
          } on ImageImportException catch (e) {
            failures.add((file.name, e.reason));
          } on Object catch (e) {
            failures.add((file.name, _describe(e)));
          }
        }
        if (ready.isNotEmpty &&
            identical(session(), s) &&
            s.focusedSlide == targetSlide &&
            canInsert()) {
          try {
            final items = [
              for (final (name, bytes, info) in ready)
                (s.addMedia(name, bytes), info),
            ];
            s.insertImages(items, at: at);
            inserted = items.length;
          } on Object catch (e) {
            for (final (name, _, _) in ready) {
              failures.add((name, _describe(e)));
            }
          }
        }
      }
    } on Object catch (e) {
      failures.add(('', _describe(e)));
    }
    for (final (name, reason) in failures) {
      try {
        await alerts().message(
          "Can't insert image",
          name.isEmpty ? reason : '$name: $reason',
        );
      } on Object {
        // Nothing more can be done for an alert that cannot be shown.
      }
    }
    return InsertResult(inserted: inserted, failures: failures);
  }

  Future<Uint8List> _load(PickedImage file, bool requireImageExtension) async {
    if (requireImageExtension &&
        !_extensions.contains(p.extension(file.name).toLowerCase())) {
      throw const ImageImportException('Unsupported file type');
    }
    final length = file.length;
    if (length != null && length > kMaxImageBytes) {
      throw const ImageImportException('The image is too large (limit 50 MB).');
    }
    return file.read();
  }

  static String _describe(Object e) => switch (e) {
    ImageImportException(:final reason) => reason,
    _ => 'The file could not be read.',
  };
}
