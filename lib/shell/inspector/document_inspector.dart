import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;
import 'package:macos_ui/macos_ui.dart';

import '../../document/document_session.dart';

/// 16:9, the default slide size.
const core.Size2 kWideSlideSize = (width: 1920, height: 1080);

/// 4:3.
const core.Size2 kStandardSlideSize = (width: 1024, height: 768);

/// The Document tab: presentation-wide settings. Currently the slide size.
class DocumentInspector extends StatelessWidget {
  const DocumentInspector({super.key, required this.session});

  final DocumentSession session;

  void _setSize(core.Size2 size) {
    final p = session.presentation;
    if (size == p.slideSize) return;
    session.edit('Change Slide Size', (tx) {
      tx.set(
        core.kPresentationId,
        core.Prop.slideSize,
        // Keep unknown keys of the stored size object.
        core.size2WithUnknownToJson(size, p.slideSizeUnknown),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final current = session.presentation.slideSize;
    final custom = current != kWideSlideSize && current != kStandardSlideSize;
    final typography = MacosTheme.of(context).typography;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Slide Size', style: typography.body),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: MacosPopupButton<core.Size2>(
            value: current,
            // Choosing "Custom" re-selects the current size: a no-op.
            onChanged: (v) => v == null ? null : _setSize(v),
            items: [
              MacosPopupMenuItem(
                value: kWideSlideSize,
                child: const Text('Wide (16:9)'),
              ),
              MacosPopupMenuItem(
                value: kStandardSlideSize,
                child: const Text('Standard (4:3)'),
              ),
              if (custom)
                MacosPopupMenuItem(value: current, child: const Text('Custom')),
            ],
          ),
        ),
      ],
    );
  }
}
