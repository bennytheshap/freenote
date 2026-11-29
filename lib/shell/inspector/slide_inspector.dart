import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

import '../../document/document_session.dart';
import '../../document/selection.dart';
import '../../document/slide_commands.dart';

/// The Format > Slide tab. Currently only "Skip slide".
class SlideInspector extends StatelessWidget {
  const SlideInspector({super.key, required this.session});

  final DocumentSession session;

  /// Checked when every selected slide is skipped, mixed (null) when only
  /// some are.
  bool? get _skipState {
    final sel = session.selection;
    if (sel is! SlideSelection) return false;
    final skipped = [
      for (final s in session.presentation.slides)
        if (sel.slides.contains(s.id)) s.isSkipped,
    ];
    if (skipped.isEmpty || skipped.every((x) => !x)) return false;
    return skipped.every((x) => x) ? true : null;
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        MacosCheckbox(
          key: const Key('skip_slide'),
          value: _skipState,
          onChanged: (_) => session.toggleSkip(),
          semanticLabel: 'Skip slide',
        ),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: session.toggleSkip,
          child: Text(
            'Skip slide',
            style: MacosTheme.of(context).typography.body,
          ),
        ),
      ],
    );
  }
}
