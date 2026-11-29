import 'dart:typed_data';

import '../ids.dart';
import 'adapter.dart';
import 'freenote_package.dart';

/// The native `.freenote` package format; always lossless.
final class NativeFreenoteAdapter implements FormatAdapter {
  @override
  String get id => 'freenote';

  @override
  String get displayName => 'Freenote';

  @override
  List<String> get extensions => const ['freenote'];

  @override
  bool get canImport => true;

  @override
  bool get canExport => true;

  /// Decode errors ([FreenoteFormatException], [UnsupportedFormatVersion])
  /// propagate unchanged.
  @override
  Future<ImportResult> import(
    Uint8List bytes, {
    required ActorId actor,
  }) async => ImportResult(
    document: decodeFreenote(bytes, importActor: actor),
    report: FidelityReport.lossless,
  );

  @override
  Future<ExportResult> export(FreenoteDocument doc) async =>
      ExportResult(bytes: encodeFreenote(doc), report: FidelityReport.lossless);
}
