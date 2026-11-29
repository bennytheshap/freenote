import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:freenote_core/freenote_core.dart';
import 'package:path/path.dart' as p;

/// A document read that produced [document]; [report] says what the import
/// changed (lossless for native files).
final class OpenResult {
  const OpenResult({required this.document, required this.report});

  final FreenoteDocument document;
  final FidelityReport report;
}

/// A file could not be opened or saved. [reason] is the underlying message.
final class DocumentIoException implements Exception {
  const DocumentIoException({
    required this.fileName,
    required this.reason,
    this.saving = false,
  });

  final String fileName;
  final String reason;
  final bool saving;

  @override
  String toString() =>
      '“$fileName” couldn\'t be ${saving ? 'saved' : 'opened'}. $reason';
}

typedef FileWriter = Future<void> Function(String path, Uint8List bytes);

/// Reads and writes presentation files, mapping every failure to
/// [DocumentIoException].
final class DocumentIo {
  DocumentIo({FormatRegistry? registry, this.write = writeFileAtomically})
    : registry = registry ?? FormatRegistry.withBuiltIns();

  final FormatRegistry registry;
  final FileWriter write;

  /// Reads [path] with the adapter for its extension.
  Future<OpenResult> open(String path, {required ActorId actor}) async {
    final fileName = p.basename(path);
    try {
      final ext = p.extension(path).replaceFirst('.', '');
      final adapter = registry.forExtension(ext);
      if (adapter == null || !adapter.canImport) {
        throw DocumentIoException(
          fileName: fileName,
          reason: 'Freenote can\'t open this type of file.',
        );
      }
      final bytes = await File(path).readAsBytes();
      final r = await adapter.import(bytes, actor: actor);
      return OpenResult(document: r.document, report: r.report);
    } on DocumentIoException {
      rethrow;
    } catch (e) {
      throw DocumentIoException(fileName: fileName, reason: _reason(e));
    }
  }

  /// Encodes [doc] in a background isolate and writes it to [path].
  ///
  /// The document is copied synchronously, before the first await, so edits
  /// made while the save runs are not part of it.
  Future<void> save(FreenoteDocument doc, String path) async {
    final fileName = p.basename(path);
    try {
      final ops = [for (final op in doc.store.log) op.toJson()];
      final media = Map<String, Uint8List>.of(doc.media);
      final extra = Map<String, Uint8List>.of(doc.extraEntries);
      final bytes = await Isolate.run(() => _encode(ops, media, extra));
      await write(path, bytes);
    } on DocumentIoException {
      rethrow;
    } catch (e) {
      throw DocumentIoException(
        fileName: fileName,
        reason: _reason(e),
        saving: true,
      );
    }
  }
}

/// Runs in the isolate: rebuilds the store from the logged ops, in order, and
/// encodes it. `encodeFreenote` always writes the current format version.
Uint8List _encode(
  List<Map<String, Object?>> ops,
  Map<String, Uint8List> media,
  Map<String, Uint8List> extra,
) {
  final store = DocStore()..applyAll([for (final j in ops) Op.fromJson(j)]);
  return encodeFreenote(
    FreenoteDocument(store: store, media: media, extraEntries: extra),
  );
}

String _reason(Object e) => switch (e) {
  UnsupportedFormatVersion(:final found) =>
    'This file was made with a newer version of Freenote (format $found).',
  FormatException(:final message) => message,
  FileSystemException(:final message, :final osError) =>
    osError?.message ?? message,
  _ => e.toString(),
};
