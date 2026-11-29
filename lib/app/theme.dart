import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

/// Freenote's flat, opaque Keynote-style theme. Light only for P0.
abstract final class FreenoteTheme {
  static const fontFamily = 'Inter';

  static const canvasBackground = Color(0xFFD9D9D9);
  static const navigatorBackground = Color(0xFFF2F2F2);
  static const inspectorBackground = Color(0xFFF7F7F7);
  static const selectionAccent = Color(0xFF2F7CF6);

  /// Smart guides and equal-spacing marks while dragging.
  static const guideColor = Color(0xFFFFB800);

  static MacosThemeData light() {
    const inter = TextStyle(fontFamily: fontFamily);
    final typography = MacosTypography.darkOpaque().merge(
      const MacosTypography.raw(
        largeTitle: inter,
        title1: inter,
        title2: inter,
        title3: inter,
        headline: inter,
        subheadline: inter,
        body: inter,
        callout: inter,
        footnote: inter,
        caption1: inter,
        caption2: inter,
      ),
    );
    return MacosThemeData.light().copyWith(typography: typography);
  }
}
