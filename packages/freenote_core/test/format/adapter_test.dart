import 'dart:typed_data';

import 'package:freenote_core/freenote_core.dart';
import 'package:test/test.dart';

import '../fixtures/full_presentation.dart';

FidelityIssue _issue(String code, FidelitySeverity severity) =>
    FidelityIssue(severity: severity, code: code, message: '$code issue');

void main() {
  test('native adapter round-trips losslessly', () async {
    final store = DocStore();
    DocumentEditor(
      store,
      LamportClock('A'),
    ).transact('seed', (tx) => seedPresentation(tx, fullPresentation()));
    final doc = FreenoteDocument(
      store: store,
      media: {
        'a.png': Uint8List.fromList([1, 2, 3]),
      },
    );
    final adapter = NativeFreenoteAdapter();
    final exported = await adapter.export(doc);
    expect(exported.report.isLossless, isTrue);
    expect(exported.report.issues, isEmpty);
    final imported = await adapter.import(exported.bytes, actor: 'importer');
    expect(imported.report.isLossless, isTrue);
    expect(imported.document.media['a.png'], [1, 2, 3]);
    expect(imported.document.version, doc.version);
    expect(
      [for (final o in imported.document.store.log) o.toJson()],
      [for (final o in store.log) o.toJson()],
    );
  });

  test('native adapter propagates decode errors', () {
    expect(
      NativeFreenoteAdapter().import(
        Uint8List.fromList([1, 2, 3]),
        actor: 'importer',
      ),
      throwsA(isA<FreenoteFormatException>()),
    );
  });

  test('registry finds by extension case-insensitively', () {
    final registry = FormatRegistry.withBuiltIns();
    expect(registry.forExtension('FREENOTE'), isA<NativeFreenoteAdapter>());
    expect(registry.forExtension('freenote'), isNotNull);
    expect(registry.forExtension('pptx'), isNull);
    expect(registry.importers, hasLength(1));
    expect(registry.exporters, hasLength(1));
  });

  test('duplicate adapter id throws', () {
    final registry = FormatRegistry.withBuiltIns();
    expect(() => registry.register(NativeFreenoteAdapter()), throwsStateError);
  });

  test('summary groups and pluralises', () {
    final report = FidelityReport([
      for (var i = 0; i < 3; i++)
        _issue('animation', FidelitySeverity.simplified),
      _issue('chart', FidelitySeverity.dropped),
    ]);
    expect(report.summary(), '3 animations simplified, 1 chart dropped');
  });

  test('summary handles unknown codes and empty reports', () {
    expect(
      FidelityReport([
        _issue('mystery', FidelitySeverity.dropped),
        _issue('mystery', FidelitySeverity.dropped),
      ]).summary(),
      '2 items dropped',
    );
    expect(
      FidelityReport([_issue('mystery', FidelitySeverity.simplified)])
          .summary(),
      '1 item simplified',
    );
    expect(FidelityReport(const []).summary(), 'No changes');
  });

  test('isLossless false when anything simplified or dropped', () {
    expect(FidelityReport(const []).isLossless, isTrue);
    expect(
      FidelityReport([_issue('x', FidelitySeverity.info)]).isLossless,
      isTrue,
    );
    expect(
      FidelityReport([_issue('x', FidelitySeverity.simplified)]).isLossless,
      isFalse,
    );
    expect(
      FidelityReport([_issue('x', FidelitySeverity.dropped)]).isLossless,
      isFalse,
    );
  });
}
