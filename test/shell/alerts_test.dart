import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/document/document_io.dart';
import 'package:freenote/shell/alerts.dart';
import 'package:freenote_core/freenote_core.dart' hide Text;

Future<MacosAlertPresenter> pumpPresenter(WidgetTester t) async {
  final key = GlobalKey<NavigatorState>();
  final presenter = MacosAlertPresenter(key);
  await t.pumpWidget(
    FreenoteApp(
      navigatorKey: key,
      state: AppState.forTest(null, services: AppServices(alerts: presenter)),
      home: const Text('home'),
    ),
  );
  return presenter;
}

void main() {
  testWidgets('error alert shows the message and dismisses with OK', (t) async {
    final p = await pumpPresenter(t);
    final done = p.error(
      const DocumentIoException(fileName: 'a.freenote', reason: 'Bad zip.'),
    );
    await t.pumpAndSettle();
    expect(
      find.text('“a.freenote” couldn\'t be opened. Bad zip.'),
      findsOneWidget,
    );
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    await done;
    expect(find.text('OK'), findsNothing);
  });

  testWidgets('notFound message', (t) async {
    final p = await pumpPresenter(t);
    final done = p.notFound('Deck');
    await t.pumpAndSettle();
    expect(find.text('“Deck” can\'t be found.'), findsOneWidget);
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    await done;
  });

  testWidgets('fidelity sheet shows title, summary and issue messages', (
    t,
  ) async {
    final p = await pumpPresenter(t);
    final report = FidelityReport([
      for (var i = 0; i < 3; i++)
        FidelityIssue(
          severity: FidelitySeverity.simplified,
          code: 'animation',
          message: 'Build $i simplified',
        ),
    ]);
    final done = p.fidelity('Deck.key', report);
    await t.pumpAndSettle();
    expect(
      find.text('Some content in “Deck.key” was changed.'),
      findsOneWidget,
    );
    expect(find.text('3 animations simplified'), findsOneWidget);
    expect(find.text('Build 1 simplified'), findsOneWidget);
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    await done;
  });

  testWidgets('fidelity sheet is skipped for a lossless report', (t) async {
    final p = await pumpPresenter(t);
    await p.fidelity('Deck.key', FidelityReport.lossless);
    await t.pumpAndSettle();
    expect(find.text('OK'), findsNothing);
  });

  testWidgets('keep sheet returns the chosen button', (t) async {
    final p = await pumpPresenter(t);
    final choice = p.keepNewPresentation();
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(await choice, KeepChoice.delete);
  });

  testWidgets('keep sheet offers Delete, Cancel and Save…', (t) async {
    final p = await pumpPresenter(t);
    for (final (label, want) in [
      ('Cancel', KeepChoice.cancel),
      ('Save…', KeepChoice.save),
    ]) {
      final choice = p.keepNewPresentation();
      await t.pumpAndSettle();
      expect(
        find.text('Do you want to keep this new presentation?'),
        findsOneWidget,
      );
      expect(find.text('Delete'), findsOneWidget);
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      expect(await choice, want);
    }
  });
}
