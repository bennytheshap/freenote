import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

import '../app/scope.dart';

/// Shown when no document is open: New and Open… buttons, and an optional
/// recents section.
///
/// Seam for Task 13: pass [recentsBuilder] (or build the recents list from
/// `FreenoteScope.servicesOf` inside it). It is placed below the buttons;
/// when null nothing is shown.
class StartView extends StatelessWidget {
  const StartView({super.key, this.recentsBuilder});

  final WidgetBuilder? recentsBuilder;

  @override
  Widget build(BuildContext context) {
    final app = FreenoteScope.of(context);
    final recents = recentsBuilder;
    return MacosWindow(
      child: MacosScaffold(
        children: [
          ContentArea(
            builder: (context, _) => Center(
              child: Column(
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
                  if (recents != null) ...[
                    const SizedBox(height: 24),
                    recents(context),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
