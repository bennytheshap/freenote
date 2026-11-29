import 'dart:io';

import 'package:flutter/services.dart';
import 'package:freenote_core/freenote_core.dart' show writeFileAtomically;

import 'document_io.dart';

/// A [FileWriter] for the sandboxed macOS app.
///
/// [writeFileAtomically] writes a sibling temp file next to the target and
/// renames it. Under the App Sandbox a file chosen in an Open/Save panel (or
/// resolved from a security-scoped bookmark) grants access to that file
/// only, not to its folder, so the sibling cannot be created. The Runner
/// therefore registers a native writer on [channelName] that writes the
/// bytes into `NSFileManager`'s item replacement directory and swaps them in
/// with `replaceItemAt` (or moves them into place for a new file).
///
/// When the channel is not there (tests, other platforms) the bytes go to
/// [fallback] instead. A native failure is thrown as a
/// [FileSystemException] carrying the system's message, which [DocumentIo]
/// turns into a [DocumentIoException].
final class MacAtomicWriter {
  MacAtomicWriter({
    this.channel = const MethodChannel(channelName),
    this.fallback = writeFileAtomically,
  });

  static const channelName = 'org.getdown.freenote/file_writer';

  final MethodChannel channel;
  final FileWriter fallback;

  Future<void> write(String path, Uint8List bytes) async {
    try {
      await channel.invokeMethod<void>('writeAtomically', {
        'path': path,
        'bytes': bytes,
      });
    } on MissingPluginException {
      await fallback(path, bytes);
    } on PlatformException catch (e) {
      throw FileSystemException(
        e.message ?? 'The file could not be written.',
        path,
      );
    }
  }
}
