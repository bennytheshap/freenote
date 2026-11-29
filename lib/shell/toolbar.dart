import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

import '../app/app_state.dart';
import 'shell_contract.dart';

/// The macOS document toolbar, rendered from the shared [ToolbarEntry] list
/// built by [buildToolbarEntries]. The title is the document name, with
/// " — Edited" while dirty.
class FreenoteToolBar extends ToolBar {
  FreenoteToolBar({Key? key, required AppState app})
    : this.fromEntries(
        key: key,
        titleText: documentTitleFor(app),
        entries: buildToolbarEntries(app),
      );

  FreenoteToolBar.fromEntries({
    super.key,
    required String titleText,
    required List<ToolbarEntry> entries,
  }) : super(
         title: Text(titleText, maxLines: 1, overflow: TextOverflow.ellipsis),
         titleWidth: 110,
         actions: [for (final e in entries) _toMacosItem(e)],
       );

  static String titleFor(AppState app) => documentTitleFor(app);

  static ToolbarItem _toMacosItem(ToolbarEntry entry) => switch (entry.kind) {
    ToolbarKind.button => ToolBarIconButton(
      label: entry.label,
      icon: MacosIcon(entry.icon!),
      showLabel: true,
      tooltipMessage: entry.tooltip,
      onPressed: entry.enabled ? entry.onPressed : null,
    ),
    ToolbarKind.pulldown => ToolBarPullDownButton(
      label: entry.label,
      icon: entry.icon!,
      tooltipMessage: entry.tooltip,
      // Null items disable the pull-down.
      items: entry.enabled
          ? [
              for (final item in entry.items)
                MacosPulldownMenuItem(
                  label: item.label,
                  title: item.icon == null
                      ? Text(item.label)
                      : Row(
                          children: [
                            MacosIcon(item.icon!, size: 14),
                            const SizedBox(width: 8),
                            Text(item.label),
                          ],
                        ),
                  onTap: item.onTap,
                ),
            ]
          : null,
    ),
    ToolbarKind.spacer => const ToolBarSpacer(spacerUnits: 0.5),
    ToolbarKind.modeToggle => CustomToolbarItem(
      inToolbarBuilder: (_) => _ModeToggle(
        mode: entry.mode!,
        inspectorShown: entry.inspectorShown,
        onPick: entry.onPickMode!,
      ),
      inOverflowedBuilder: (_) => ToolbarOverflowMenuItem(
        label: 'Inspector',
        subMenuItems: [
          for (final m in InspectorMode.values)
            ToolbarOverflowMenuItem(
              label: inspectorModeLabel(m),
              isSelected: entry.inspectorShown && entry.mode == m,
              onPressed: () => entry.onPickMode!(m),
            ),
        ],
      ),
    ),
  };
}

/// macos_ui's segmented control always keeps one tab active and cannot report
/// a click on the active tab, so this is a small segmented group that can:
/// nothing is highlighted while the inspector is hidden. Icon-only (with
/// tooltips) so it fits beside the title with both sidebars open.
class _ModeToggle extends StatelessWidget {
  const _ModeToggle({
    required this.mode,
    required this.inspectorShown,
    required this.onPick,
  });

  final InspectorMode mode;
  final bool inspectorShown;
  final ValueChanged<InspectorMode> onPick;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFE2E3E6),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(1),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final m in InspectorMode.values)
              GestureDetector(
                key: Key('mode_${m.name}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onPick(m),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: inspectorShown && mode == m
                        ? const Color(0xFFFFFFFF)
                        : const Color(0x00000000),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        MacosTooltip(
                          message: inspectorModeLabel(m),
                          child: MacosIcon(inspectorModeIcon(m), size: 15),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
