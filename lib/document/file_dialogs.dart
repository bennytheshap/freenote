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

/// An image file the user chose: its base name and bytes.
final class PickedImage {
  const PickedImage(this.name, this.bytes);

  final String name;
  final Uint8List bytes;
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
    return PickedImage(p.basename(file.path), await file.readAsBytes());
  }
}
