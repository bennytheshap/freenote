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
      _textButton(cmds),
      _shapeButton(app),
      _imageButton(cmds),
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

  // One small method per insert button (label, icon, enabled, action), so
  // the toolbar entries can later be shared with the menus mechanically.

  static ToolbarItem _textButton(FreenoteCommands cmds) => ToolBarIconButton(
    label: 'Text',
    icon: const MacosIcon(FreenoteIcons.text),
    showLabel: true,
    tooltipMessage: 'Insert Text Box',
    onPressed: cmds.isEnabled(CommandId.insertText)
        ? () => cmds.run(CommandId.insertText)
        : null,
  );

  /// The shape presets in menu order: key, label, icon.
  static const _shapes = <(String, String, IconData)>[
    ('rectangle', 'Rectangle', FreenoteIcons.shapeRectangle),
    (
      'rounded_rectangle',
      'Rounded Rectangle',
      FreenoteIcons.shapeRoundedRectangle,
    ),
    ('ellipse', 'Ellipse', FreenoteIcons.shapeEllipse),
    ('triangle', 'Triangle', FreenoteIcons.shapeTriangle),
    ('arrow', 'Arrow', FreenoteIcons.shapeArrow),
    ('star', 'Star', FreenoteIcons.shapeStar),
    ('line', 'Line', FreenoteIcons.shapeLine),
  ];

  static ToolbarItem _shapeButton(AppState app) => ToolBarPullDownButton(
    label: 'Shape',
    icon: FreenoteIcons.shape,
    tooltipMessage: 'Insert Shape',
    // Null items disable the pull-down.
    items: app.canInsertObjects
        ? [
            for (final (preset, label, icon) in _shapes)
              MacosPulldownMenuItem(
                label: label,
                title: Row(
                  children: [
                    MacosIcon(icon, size: 14),
                    const SizedBox(width: 8),
                    Text(label),
                  ],
                ),
                onTap: () => app.insertShape(preset),
              ),
          ]
        : null,
  );

  static ToolbarItem _imageButton(FreenoteCommands cmds) => ToolBarIconButton(
    label: 'Image',
    icon: const MacosIcon(FreenoteIcons.image),
    showLabel: true,
    tooltipMessage: 'Insert Image…',
    onPressed: cmds.isEnabled(CommandId.insertImage)
        ? () => cmds.run(CommandId.insertImage)
        : null,
  );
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
