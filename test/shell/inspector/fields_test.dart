import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/theme.dart';
import 'package:freenote/canvas/fill_paint.dart';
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
}
