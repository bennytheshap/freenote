import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;

/// The open and save panels, behind an interface so flows are testable.
abstract interface class FileDialogs {
  /// The chosen path, or null if the user cancelled.
  Future<String?> pickOpen({required List<String> extensions});

  /// The chosen path (with `.freenote` appended when missing), or null if the
  /// user cancelled.
  Future<String?> pickSave({required String suggestedName});

  /// The chosen image file, or null if the user cancelled.
  Future<PickedImage?> pickImage();
}

/// An image file to insert (chosen in the panel or dropped): its base name
/// and its bytes, read lazily so a failing or oversize file can be reported
/// instead of crashing the flow that asked for it.
final class PickedImage {
  /// A file whose [bytes] are already in memory.
  PickedImage(this.name, Uint8List bytes)
    : read = (() async => bytes),
      length = bytes.length;

  /// A file read on demand by [read], which may throw. [length], when known,
  /// lets the size limit be checked before anything is read.
  const PickedImage.lazy(this.name, {required this.read, this.length});

  final String name;
  final Future<Uint8List> Function() read;
  final int? length;
}

/// [path] with a `.freenote` extension, appended only when it is missing.
String ensureFreenoteExtension(String path) =>
    p.extension(path).toLowerCase() == '.freenote' ? path : '$path.freenote';

const _freenoteType = XTypeGroup(
  label: 'Freenote Presentation',
  extensions: ['freenote'],
  uniformTypeIdentifiers: ['org.getdown.freenote.document'],
);

const _imageType = XTypeGroup(
  label: 'Images',
  extensions: ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'],
  uniformTypeIdentifiers: ['public.image'],
);

/// [FileDialogs] backed by the platform panels from `file_selector`.
final class FileSelectorDialogs implements FileDialogs {
  const FileSelectorDialogs();

  @override
  Future<String?> pickOpen({required List<String> extensions}) async {
    final groups = extensions.length == 1 && extensions.single == 'freenote'
        ? const [_freenoteType]
        : [
            _freenoteType,
            XTypeGroup(label: 'Presentations', extensions: extensions),
          ];
    final file = await openFile(acceptedTypeGroups: groups);
    return file?.path;
  }

  @override
  Future<String?> pickSave({required String suggestedName}) async {
    final location = await getSaveLocation(
      acceptedTypeGroups: const [_freenoteType],
      suggestedName: ensureFreenoteExtension(suggestedName),
    );
    final path = location?.path;
    return path == null ? null : ensureFreenoteExtension(path);
  }

  @override
  Future<PickedImage?> pickImage() async {
    final file = await openFile(acceptedTypeGroups: const [_imageType]);
    if (file == null) return null;
    // Only the size is asked for here (best effort); the bytes are read by
    // the inserter, after its size check, with every failure reported.
    int? length;
    try {
      length = await file.length();
    } on Object {
      length = null;
    }
    return PickedImage.lazy(
      p.basename(file.path),
      read: file.readAsBytes,
      length: length,
    );
  }
}
