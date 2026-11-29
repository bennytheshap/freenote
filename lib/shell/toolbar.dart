import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

import '../app/app_state.dart';
import '../app/icons.dart';
import '../commands/commands.dart';

/// The document toolbar, in Keynote order: View, Zoom, Add Slide, flexible
/// space, then the Format / Animate / Document toggle. The title is the
/// document name, with " — Edited" while dirty.
class FreenoteToolBar extends ToolBar {
  FreenoteToolBar({super.key, required AppState app})
    : super(
        title: Text(
          titleFor(app),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        titleWidth: 150,
        actions: _actions(app, FreenoteCommands(app)),
      );

  static String titleFor(AppState app) {
    final s = app.session;
    if (s == null) return 'Freenote';
    return s.isDirty ? '${s.displayName} — Edited' : s.displayName;
  }

  static List<ToolbarItem> _actions(AppState app, FreenoteCommands cmds) {
    String percent(double z) => '${(z * 100).round()}%';
    void setPanels(PanelState p) => app.setPanels(p);
    void pickMode(InspectorMode m) {
      final p = app.panels;
      // Keynote: clicking the active mode hides the inspector.
      if (p.inspector && p.mode == m) {
        setPanels(p.copyWith(inspector: false));
      } else {
        setPanels(p.copyWith(inspector: true, mode: m));
      }
    }

    return [
      ToolBarPullDownButton(
        label: 'View',
        icon: FreenoteIcons.view,
        tooltipMessage: 'View',
        items: [
          MacosPulldownMenuItem(
            label: 'Navigator',
            title: const Text('Navigator'),
            onTap: () => setPanels(app.panels.copyWith(navigator: true)),
          ),
          MacosPulldownMenuItem(
            label: 'Slide Only',
            title: const Text('Slide Only'),
            onTap: () => setPanels(app.panels.copyWith(navigator: false)),
          ),
        ],
      ),
      ToolBarPullDownButton(
        label: 'Zoom',
        icon: FreenoteIcons.zoom,
        tooltipMessage: 'Zoom',
        items: [
          MacosPulldownMenuItem(
            label: 'Fit',
            title: const Text('Fit'),
            onTap: () => cmds.run(CommandId.zoomToFit),
          ),
          for (final z in kZoomLevels)
            MacosPulldownMenuItem(
              label: percent(z),
              title: Text(percent(z)),
              onTap: () => app.zoom = ZoomPercent(z),
            ),
        ],
      ),
      ToolBarIconButton(
        label: 'Add Slide',
        icon: const MacosIcon(FreenoteIcons.addSlide),
        showLabel: true,
        tooltipMessage: 'Add Slide',
        onPressed: cmds.isEnabled(CommandId.newSlide)
            ? () => cmds.run(CommandId.newSlide)
            : null,
      ),
      const ToolBarSpacer(spacerUnits: 1),
      CustomToolbarItem(
        inToolbarBuilder: (_) => _ModeToggle(
          mode: app.panels.mode,
          inspectorShown: app.panels.inspector,
          onPick: pickMode,
        ),
        inOverflowedBuilder: (_) => ToolbarOverflowMenuItem(
          label: 'Inspector',
          subMenuItems: [
            for (final m in InspectorMode.values)
              ToolbarOverflowMenuItem(
                label: _modeLabel(m),
                isSelected: app.panels.inspector && app.panels.mode == m,
                onPressed: () => pickMode(m),
              ),
          ],
        ),
      ),
    ];
  }
}

String _modeLabel(InspectorMode m) => switch (m) {
  InspectorMode.format => 'Format',
  InspectorMode.animate => 'Animate',
  InspectorMode.document => 'Document',
};

IconData _modeIcon(InspectorMode m) => switch (m) {
  InspectorMode.format => FreenoteIcons.format,
  InspectorMode.animate => FreenoteIcons.animate,
  InspectorMode.document => FreenoteIcons.document,
};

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
                          message: _modeLabel(m),
                          child: MacosIcon(_modeIcon(m), size: 15),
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
