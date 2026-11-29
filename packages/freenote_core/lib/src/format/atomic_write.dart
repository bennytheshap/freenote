import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:meta/meta.dart';

final Random _random = Random.secure();

/// Writes [bytes] to [path] so that readers see either the old file or the
/// complete new one, never a partial write.
///
/// The bytes go to `<path>.tmp-<random>` in the same directory, are flushed,
/// and the temp file is then renamed over [path]. On any error the temp file
/// is deleted and the error rethrown; the original file is left untouched.
Future<void> writeFileAtomically(String path, Uint8List bytes) =>
    writeFileVia(path, bytes);

/// [writeFileAtomically] with a hook run after the temp file is written and
/// flushed, just before the rename. Tests use it to inject failures.
@visibleForTesting
Future<void> writeFileVia(
  String path,
  Uint8List bytes, {
  Future<void> Function(File tmp)? beforeRename,
}) async {
  final suffix = _random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0');
  final tmp = File('$path.tmp-$suffix');
  var created = false;
  try {
    final raf = await tmp.open(mode: FileMode.writeOnly);
    created = true;
    try {
      await raf.writeFrom(bytes);
      await raf.flush();
    } finally {
      await raf.close();
    }
    await beforeRename?.call(tmp);
    await tmp.rename(path);
  } catch (_) {
    if (created) {
      try {
        await tmp.delete();
      } on FileSystemException {
        // Already gone, or the directory turned read-only; nothing more to do.
      }
    }
    rethrow;
  }
}
