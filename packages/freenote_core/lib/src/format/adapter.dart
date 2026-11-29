import 'dart:typed_data';

import '../ids.dart';
import 'freenote_package.dart';
import 'native_adapter.dart';

/// How badly a conversion changed something.
enum FidelitySeverity {
  /// Informational only; nothing was lost.
  info,

  /// Kept in a reduced form.
  simplified,

  /// Could not be kept at all.
  dropped,
}

/// One thing a format conversion changed.
final class FidelityIssue {
  const FidelityIssue({
    required this.severity,
    required this.code,
    required this.message,
    this.objectId,
    this.slideIndex,
  });

  final FidelitySeverity severity;

  /// Machine-readable category, e.g. `animation`; see [FidelityReport.nouns].
  final String code;
  final String message;
  final ObjectId? objectId;
  final int? slideIndex;
}

/// What a conversion lost or changed.
final class FidelityReport {
  FidelityReport(List<FidelityIssue> issues)
    : issues = List.unmodifiable(issues);

  /// A report with no issues.
  static final FidelityReport lossless = FidelityReport(const []);

  final List<FidelityIssue> issues;

  /// Singular noun per issue code, used by [summary]. Plurals are the
  /// singular plus `s`; no current noun needs an irregular plural. Unknown
  /// codes are counted as "item"/"items".
  static const Map<String, String> nouns = {
    'animation': 'animation',
    'transition': 'transition',
    'chart': 'chart',
    'table': 'table',
    'shape': 'shape',
    'font': 'font',
    'image': 'image',
    'video': 'video',
    'audio': 'audio clip',
    'effect': 'effect',
    'master': 'master',
    'comment': 'comment',
  };

  /// True when nothing was [FidelitySeverity.simplified] or
  /// [FidelitySeverity.dropped].
  bool get isLossless => !issues.any(
    (i) =>
        i.severity == FidelitySeverity.simplified ||
        i.severity == FidelitySeverity.dropped,
  );

  /// E.g. `3 animations simplified, 1 chart dropped`. Groups by code and
  /// severity (info issues are not listed), in order of first appearance.
  /// Returns `No changes` when nothing was simplified or dropped.
  String summary() {
    final counts = <(String, FidelitySeverity), int>{};
    for (final i in issues) {
      if (i.severity == FidelitySeverity.info) continue;
      counts.update((i.code, i.severity), (n) => n + 1, ifAbsent: () => 1);
    }
    if (counts.isEmpty) return 'No changes';
    return [
      for (final MapEntry(key: (code, severity), value: n) in counts.entries)
        '$n ${_noun(code, n)} ${severity.name}',
    ].join(', ');
  }

  static String _noun(String code, int n) {
    final singular = nouns[code] ?? 'item';
    return n == 1 ? singular : '${singular}s';
  }
}

final class ImportResult {
  const ImportResult({required this.document, required this.report});
  final FreenoteDocument document;
  final FidelityReport report;
}

final class ExportResult {
  const ExportResult({required this.bytes, required this.report});
  final Uint8List bytes;
  final FidelityReport report;
}

/// Converts between [FreenoteDocument] and one file format.
abstract interface class FormatAdapter {
  String get id;
  String get displayName;

  /// Lowercase, without the dot.
  List<String> get extensions;
  bool get canImport;
  bool get canExport;

  Future<ImportResult> import(Uint8List bytes, {required ActorId actor});
  Future<ExportResult> export(FreenoteDocument doc);
}

/// The set of known [FormatAdapter]s.
final class FormatRegistry {
  final List<FormatAdapter> _adapters = [];

  /// Throws [StateError] if an adapter with the same id is registered.
  void register(FormatAdapter a) {
    if (_adapters.any((x) => x.id == a.id)) {
      throw StateError('Format adapter already registered: ${a.id}');
    }
    _adapters.add(a);
  }

  /// The first adapter handling [ext] (case-insensitive, no leading dot).
  FormatAdapter? forExtension(String ext) {
    final e = ext.toLowerCase();
    for (final a in _adapters) {
      if (a.extensions.contains(e)) return a;
    }
    return null;
  }

  List<FormatAdapter> get importers => [
    for (final a in _adapters)
      if (a.canImport) a,
  ];

  List<FormatAdapter> get exporters => [
    for (final a in _adapters)
      if (a.canExport) a,
  ];

  static FormatRegistry withBuiltIns() =>
      FormatRegistry()..register(NativeFreenoteAdapter());
}
