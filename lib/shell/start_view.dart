import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart'
    show ControlSize, MacosTheme, PushButton;

import '../app/scope.dart';
import 'macos_start_view.dart';

/// Shown when no document is open: New and Open… buttons, and an optional
/// recents section: [recentsBuilder]'s widget is placed below the buttons;
/// when null nothing is shown.
///
/// On macOS the content sits in the native-styled window chrome
/// ([MacosStartChrome]); on Windows, Linux and any other platform it sits on
/// a plain canvas-coloured background, so the first screen there never
/// calls native macOS window APIs. The platform comes from
/// [defaultTargetPlatform], so tests can override it.
class StartView extends StatelessWidget {
  const StartView({super.key, this.recentsBuilder});

  final WidgetBuilder? recentsBuilder;

  @override
  Widget build(BuildContext context) {
    final content = _StartContent(recentsBuilder: recentsBuilder);
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      return MacosStartChrome(child: content);
    }
    return ColoredBox(
      key: const Key('plain_start_view'),
      color: MacosTheme.of(context).canvasColor,
      child: Center(child: content),
    );
  }
}

class _StartContent extends StatelessWidget {
  const _StartContent({this.recentsBuilder});

  final WidgetBuilder? recentsBuilder;

  @override
  Widget build(BuildContext context) {
    final app = FreenoteScope.of(context);
    final recents = recentsBuilder;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PushButton(
              controlSize: ControlSize.large,
              onPressed: app.newDocument,
              child: const Text('New'),
            ),
            const SizedBox(width: 12),
            PushButton(
              controlSize: ControlSize.large,
              onPressed: app.open,
              child: const Text('Open…'),
            ),
          ],
        ),
        if (recents != null) ...[const SizedBox(height: 24), recents(context)],
      ],
    );
  }
}
