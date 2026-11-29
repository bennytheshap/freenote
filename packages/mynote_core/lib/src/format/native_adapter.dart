import 'dart:typed_data';

import '../ids.dart';
import 'adapter.dart';
import 'mynote_package.dart';

/// The native `.mynote` package format; always lossless.
final class NativeMynoteAdapter implements FormatAdapter {
  @override
  String get id => 'mynote';

  @override
  String get displayName => 'Mynote';

  @override
  List<String> get extensions => const ['mynote'];

  @override
  bool get canImport => true;

  @override
  bool get canExport => true;

  /// Decode errors ([MynoteFormatException], [UnsupportedFormatVersion])
  /// propagate unchanged.
  @override
  Future<ImportResult> import(
    Uint8List bytes, {
    required ActorId actor,
  }) async => ImportResult(
    document: decodeMynote(bytes, importActor: actor),
    report: FidelityReport.lossless,
  );

  @override
  Future<ExportResult> export(MynoteDocument doc) async =>
      ExportResult(bytes: encodeMynote(doc), report: FidelityReport.lossless);
}
