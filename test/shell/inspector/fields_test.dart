import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app_state.dart';
import 'package:freenote/app/scope.dart';
import 'package:freenote/app/theme.dart';
import 'package:freenote/canvas/fill_paint.dart';
import 'package:freenote/document/document_io.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/slide_commands.dart';
import 'package:freenote/shell/alerts.dart';
import 'package:freenote/shell/canvas/slide_view.dart';
import 'package:freenote/shell/inspector/fields.dart';
import 'package:freenote_core/freenote_core.dart' as core;
import 'package:macos_ui/macos_ui.dart';

Future<void> _pumpField(WidgetTester t, Widget child) async {
  await t.pumpWidget(
    MacosApp(
      theme: FreenoteTheme.light(),
      home: Center(child: SizedBox(width: 200, child: child)),
    ),
  );
  await t.pump();
}

String _fieldText(WidgetTester t, Finder finder) {
  final tf = t.widget<MacosTextField>(
    find.descendant(of: finder, matching: find.byType(MacosTextField)),
  );
  return tf.controller!.text;
}

void main() {
  test('coreColor and SlideView.fromUiColor round-trip sRGB channels', () {
    final c = core.Color(0.2, 0.4, 0.6, 0.8);
    final ui = uiColor(c);
    final back = coreColor(ui);
    expect(back.red, closeTo(c.red, 1e-6));
    expect(back.green, closeTo(c.green, 1e-6));
    expect(back.blue, closeTo(c.blue, 1e-6));
    expect(back.alpha, closeTo(c.alpha, 1e-6));
    expect(
      SlideBackgroundPainter.fromUiColor(SlideBackgroundPainter.toUiColor(c)),
      back,
    );
  });

  testWidgets('garbled field reverts without calling onCommit', (t) async {
    final committed = <double>[];
    final key = const Key('num');
    await _pumpField(
      t,
      NumberField(key: key, value: 42, onCommit: committed.add),
    );
    final f = find.byKey(key);
    expect(_fieldText(t, f), '42');

    for (final bad in ['abc', '', '1e999', 'NaN', 'Infinity', '-Infinity']) {
      await t.enterText(f, bad);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      expect(committed, isEmpty, reason: 'bad input: $bad');
      expect(_fieldText(t, f), '42', reason: 'bad input: $bad');
    }
  });

  testWidgets('comma decimal and clamping', (t) async {
    final committed = <double>[];
    final key = const Key('num');
    await _pumpField(
      t,
      NumberField(
        key: key,
        value: 5,
        min: 1,
        max: 10,
        decimals: 1,
        onCommit: committed.add,
      ),
    );
    final f = find.byKey(key);

    await t.enterText(f, '1,5');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(committed, [1.5]);

    // Below min clamps.
    await t.enterText(f, '-5');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(committed.last, 1.0);

    // Above max clamps.
    await t.enterText(f, '99');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(committed.last, 10.0);
  });

  testWidgets('arrow keys step by 1, shift by 10', (t) async {
    var current = 20.0;
    final committed = <double>[];
    final key = const Key('num');
    await _pumpField(
      t,
      StatefulBuilder(
        builder: (context, setState) => NumberField(
          key: key,
          value: current,
          min: 0,
          max: 100,
          onCommit: (v) {
            committed.add(v);
            setState(() => current = v);
          },
        ),
      ),
    );

    await t.tap(find.byKey(key));
    await t.pump();

    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    expect(committed.last, 21.0);

    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(committed.last, 20.0);

    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    expect(committed.last, 30.0);

    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    expect(committed.last, 20.0);
  });

  testWidgets('mixed state shows blank with em-dash placeholder', (t) async {
    final committed = <double>[];
    final key = const Key('num');
    await _pumpField(
      t,
      NumberField(key: key, value: null, mixed: true, onCommit: committed.add),
    );
    final tf = t.widget<MacosTextField>(
      find.descendant(
        of: find.byKey(key),
        matching: find.byType(MacosTextField),
      ),
    );
    expect(tf.controller!.text, '');
    expect(tf.placeholder, '—');

    await t.enterText(find.byKey(key), '75');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(committed, [75.0]);
  });

  testWidgets('commits on blur when edited', (t) async {
    final committed = <double>[];
    final key = const Key('num');
    final other = FocusNode();
    addTearDown(other.dispose);
    await _pumpField(
      t,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          NumberField(key: key, value: 10, onCommit: committed.add),
          Focus(focusNode: other, child: const SizedBox(width: 20, height: 20)),
        ],
      ),
    );
    await t.enterText(find.byKey(key), '33');
    other.requestFocus();
    await t.pump();
    expect(committed, [33.0]);
  });

  testWidgets('ColorField opens popover and reports chosen core.Color', (
    t,
  ) async {
    core.Color? picked;
    await _pumpField(
      t,
      ColorField(
        key: const Key('cf'),
        color: core.Color(0, 0, 0, 1),
        onChanged: (c) => picked = c,
      ),
    );
    await t.tap(find.byKey(const Key('cf')));
    await t.pumpAndSettle();

    // Pick a swatch from the popover.
    final swatch = find.byKey(const Key('color_swatch_FF0000'));
    expect(swatch, findsOneWidget);
    await t.tap(swatch);
    await t.pumpAndSettle();

    expect(picked, isNotNull);
    expect(picked!.red, closeTo(1.0, 1e-3));
    expect(picked!.green, closeTo(0.0, 1e-3));
    expect(picked!.blue, closeTo(0.0, 1e-3));
    expect(picked!.alpha, closeTo(1.0, 1e-3));
  });

  testWidgets('arrow keys do nothing on a mixed or blank field', (t) async {
    for (final (value, mixed) in [(null, true), (null, false), (5.0, true)]) {
      final committed = <double>[];
      final key = UniqueKey();
      await _pumpField(
        t,
        NumberField(
          key: key,
          value: value,
          mixed: mixed,
          min: 4,
          max: 100,
          onCommit: committed.add,
        ),
      );
      await t.tap(find.byKey(key));
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump();
      expect(committed, isEmpty, reason: 'value $value mixed $mixed');
      expect(_fieldText(t, find.byKey(key)), '');
      // A number typed into the mixed field steps from what was typed.
      await t.enterText(find.byKey(key), '50');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.pump();
      expect(committed, [51.0]);
    }
  });

  testWidgets('commits the displayed (rounded) value', (t) async {
    final committed = <double>[];
    final key = const Key('num');
    await _pumpField(
      t,
      StatefulBuilder(
        builder: (context, setState) => NumberField(
          key: key,
          value: committed.isEmpty ? 10 : committed.last,
          max: 100,
          suffix: '%',
          onCommit: (v) => setState(() => committed.add(v)),
        ),
      ),
    );
    await t.enterText(find.byKey(key), '50.4%');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(committed, [50.0]);
    expect(_fieldText(t, find.byKey(key)), '50');
  });

  testWidgets('a refused commit shows the stored value again', (t) async {
    var calls = 0;
    final key = const Key('num');
    await _pumpField(
      t,
      NumberField(
        key: key,
        value: 42,
        max: 100,
        onCommit: (_) => calls++, // The store refuses: value stays 42.
      ),
    );
    await t.enterText(find.byKey(key), '250');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(calls, 1);
    expect(_fieldText(t, find.byKey(key)), '42');
  });

  testWidgets('typed value commits once when the field unmounts', (t) async {
    final committed = <double>[];
    final key = const Key('num');
    await _pumpField(
      t,
      NumberField(key: key, value: 10, onCommit: committed.add),
    );
    await t.enterText(find.byKey(key), '250');
    expect(committed, isEmpty);
    await t.pumpWidget(const SizedBox());
    await t.pump();
    expect(committed, [250.0]);
    // Garbled text on unmount commits nothing.
    final key2 = const Key('num2');
    await _pumpField(
      t,
      NumberField(key: key2, value: 10, onCommit: committed.add),
    );
    await t.enterText(find.byKey(key2), 'abc');
    await t.pumpWidget(const SizedBox());
    await t.pump();
    expect(committed, [250.0]);
  });

  testWidgets(
    'unmount commit is skipped when session swaps before/as it unmounts',
    (t) async {
      final keep = Completer<KeepChoice>();
      final alerts = _CompleterAlerts(keep);
      final s1 = DocumentSession.untitled()..newSlide();
      final app = AppState.forTest(s1, services: AppServices(alerts: alerts));
      addTearDown(app.dispose);

      final committed = <double>[];
      const key = Key('num_swap');

      await t.pumpWidget(
        MacosApp(
          theme: FreenoteTheme.light(),
          home: FreenoteScope(
            state: app,
            child: Center(
              child: SizedBox(
                width: 200,
                child: Builder(
                  builder: (context) {
                    final scoped = FreenoteScope.of(context);
                    final s = scoped.session;
                    if (!identical(s, s1)) return const SizedBox();
                    return NumberField(
                      key: key,
                      value: 10,
                      onCommit: (v) {
                        committed.add(v);
                        // Mirrors inspector panels capturing the old session or
                        // writing via app.session: either would fail/bleed if run.
                        s1.newSlide();
                        scoped.session?.newSlide();
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await t.pump();

      // Start newDocument, pausing at the Keep sheet so editors.flushAll() has
      // already run before the user edits the field.
      final swapping = app.newDocument();
      await t.pump();

      await t.enterText(find.byKey(key), '250');
      expect(committed, isEmpty);

      // Completing with delete swaps app.session to s2, disposes s1, and
      // triggers FreenoteScope rebuild to unmount NumberField.
      keep.complete(KeepChoice.delete);
      await swapping;
      final s2 = app.session!;
      expect(s2, isNot(same(s1)));
      final s2Slides = s2.presentation.slides.length;

      await t.pump();
      expect(find.byKey(key), findsNothing);
      expect(committed, isEmpty);
      expect(s2.presentation.slides.length, s2Slides);
      expect(t.takeException(), isNull);
    },
  );
}

final class _CompleterAlerts implements AlertPresenter {
  _CompleterAlerts(this.keep);
  final Completer<KeepChoice> keep;

  @override
  Future<void> error(DocumentIoException e) async {}
  @override
  Future<void> notFound(String displayName) async {}
  @override
  Future<void> fidelity(String fileName, core.FidelityReport r) async {}
  @override
  Future<void> message(String title, String detail) async {}
  @override
  Future<KeepChoice> keepNewPresentation() => keep.future;
}
