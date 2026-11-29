import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

/// The macOS window chrome around the start view's content: `macos_ui`'s
/// window and scaffold, which rely on `macos_window_utils` (native window
/// APIs), so this is built only on macOS.
class MacosStartChrome extends StatelessWidget {
  const MacosStartChrome({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MacosWindow(
    child: MacosScaffold(
      children: [ContentArea(builder: (context, _) => Center(child: child))],
    ),
  );
}
