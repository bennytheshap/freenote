import 'dart:typed_data';

import 'package:freenote/document/document_io.dart';
import 'package:freenote/document/file_dialogs.dart';
import 'package:freenote/document/recent_files.dart';
import 'package:freenote/shell/alerts.dart';
import 'package:freenote_core/freenote_core.dart';

/// Scripted file dialogs: each pick returns the next queued answer (null
/// cancels) and records the arguments.
final class FakeFileDialogs implements FileDialogs {
  final List<String?> openAnswers = [];
  final List<String?> saveAnswers = [];
  final List<String> suggestedNames = [];
  final List<PickedImage?> imageAnswers = [];

  /// When set, [pickImage] throws it (a panel that failed).
  Object? pickError;

  @override
  Future<String?> pickOpen({required List<String> extensions}) async =>
      openAnswers.isEmpty ? null : openAnswers.removeAt(0);

  @override
  Future<String?> pickSave({required String suggestedName}) async {
    suggestedNames.add(suggestedName);
    return saveAnswers.isEmpty ? null : saveAnswers.removeAt(0);
  }

  @override
  Future<PickedImage?> pickImage() async {
    final error = pickError;
    if (error != null) throw error;
    return imageAnswers.isEmpty ? null : imageAnswers.removeAt(0);
  }
}

/// Records every alert and answers [keepNewPresentation] from [keepAnswers].
final class RecordingAlerts implements AlertPresenter {
  final List<DocumentIoException> errors = [];
  final List<String> notFounds = [];
  final List<(String, FidelityReport)> fidelities = [];
  final List<KeepChoice> keepAnswers = [];
  final List<(String, String)> messages = [];
  int keepCalls = 0;

  @override
  Future<void> error(DocumentIoException e) async => errors.add(e);

  @override
  Future<void> notFound(String displayName) async => notFounds.add(displayName);

  @override
  Future<void> fidelity(String fileName, FidelityReport r) async =>
      fidelities.add((fileName, r));

  @override
  Future<void> message(String title, String detail) async =>
      messages.add((title, detail));

  @override
  Future<KeepChoice> keepNewPresentation() async {
    keepCalls++;
    return keepAnswers.isEmpty ? KeepChoice.cancel : keepAnswers.removeAt(0);
  }
}

/// Imports any bytes as an empty presentation and reports three simplified
/// animations.
final class FakeLossyAdapter implements FormatAdapter {
  @override
  String get id => 'fake';
  @override
  String get displayName => 'Fake';
  @override
  List<String> get extensions => const ['fake'];
  @override
  bool get canImport => true;
  @override
  bool get canExport => false;

  @override
  Future<ImportResult> import(Uint8List bytes, {required ActorId actor}) async {
    final store = DocStore();
    DocumentEditor(store, LamportClock(actor)).transact('Import', (tx) {
      seedPresentation(tx, Presentation());
      seedSlide(tx, Slide(id: ''));
    });
    return ImportResult(
      document: FreenoteDocument(store: store),
      report: FidelityReport([
        for (var i = 0; i < 3; i++)
          const FidelityIssue(
            severity: FidelitySeverity.simplified,
            code: 'animation',
            message: 'Build simplified',
          ),
      ]),
    );
  }

  @override
  Future<ExportResult> export(FreenoteDocument doc) =>
      throw UnsupportedError('no export');
}

/// A bookmark store that records calls. Bookmarks look like `bm:<path>#<n>`;
/// [staleNext] makes the next resolve report stale; [unresolvable] paths fail.
final class FakeBookmarkStore implements BookmarkStore {
  final List<String> created = [];
  final List<String> resolved = [];
  final List<String> released = [];
  final Set<String> unresolvable = {};
  bool staleNext = false;
  int _n = 0;

  @override
  Future<String?> create(String path) async {
    created.add(path);
    return 'bm:$path#${_n++}';
  }

  @override
  Future<ResolvedBookmark?> resolve(String bookmark) async {
    final path = bookmark.substring(3, bookmark.lastIndexOf('#'));
    if (unresolvable.contains(path)) return null;
    resolved.add(path);
    final stale = staleNext;
    staleNext = false;
    return ResolvedBookmark(path, stale: stale);
  }

  @override
  Future<void> release(String path) async => released.add(path);
}
