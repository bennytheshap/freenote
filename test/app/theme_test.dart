import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/app.dart';
import 'package:freenote/app/theme.dart';
import 'package:macos_ui/macos_ui.dart';

void main() {
  testWidgets('app uses Inter, light, flat theme', (t) async {
    await t.pumpWidget(const FreenoteApp(home: Text('x')));
    final theme = MacosTheme.of(t.element(find.text('x')));
    expect(theme.brightness, Brightness.light);
    final ty = theme.typography;
    for (final style in [
      ty.largeTitle,
      ty.title1,
      ty.title2,
      ty.title3,
      ty.headline,
      ty.subheadline,
      ty.body,
      ty.callout,
      ty.footnote,
      ty.caption1,
      ty.caption2,
    ]) {
      expect(style.fontFamily, FreenoteTheme.fontFamily);
    }
    expect(FreenoteTheme.fontFamily, 'Inter');
  });
}
