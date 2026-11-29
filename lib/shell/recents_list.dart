import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

import '../app/scope.dart';
import '../document/recent_files.dart';

/// The recent documents as a clickable list; nothing when there are none.
class RecentsList extends StatelessWidget {
  const RecentsList({super.key});

  @override
  Widget build(BuildContext context) {
    final recents = FreenoteScope.servicesOf(context).recents;
    if (recents == null) return const SizedBox.shrink();
    final app = FreenoteScope.of(context);
    final theme = MacosTheme.of(context);
    return ListenableBuilder(
      listenable: recents,
      builder: (context, _) {
        final items = recents.items;
        if (items.isEmpty) return const SizedBox.shrink();
        final labels = recentLabels(items);
        return SizedBox(
          width: 280,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Recent',
                style: theme.typography.caption1.copyWith(
                  color: theme.typography.caption1.color?.withValues(
                    alpha: 0.6,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              for (var i = 0; i < items.length; i++)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => app.openRecent(items[i]),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(labels[i], style: theme.typography.body),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
