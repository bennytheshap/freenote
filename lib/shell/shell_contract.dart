import 'package:flutter/widgets.dart';

import '../app/app_state.dart';
import '../app/icons.dart';
import '../commands/commands.dart';

/// Kinds of entries in the shared document toolbar.
enum ToolbarKind { button, pulldown, spacer, modeToggle }

/// One menu item inside a [ToolbarKind.pulldown] toolbar entry.
final class ToolbarMenuItem {
  const ToolbarMenuItem({required this.label, this.icon, required this.onTap});

  final String label;
  final IconData? icon;
  final VoidCallback onTap;
}

/// Plain data description of one item in the document toolbar, rendered by
/// both `FreenoteToolBar` (macOS) and `PlainToolbar` (Windows / Linux).
final class ToolbarEntry {
  const ToolbarEntry.button({
    required this.label,
    required IconData this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onPressed,
  }) : kind = ToolbarKind.button,
       items = const [],
       mode = null,
       inspectorShown = false,
       onPickMode = null;

  const ToolbarEntry.pulldown({
    required this.label,
    required IconData this.icon,
    required this.tooltip,
    required this.enabled,
    required this.items,
  }) : kind = ToolbarKind.pulldown,
       onPressed = null,
       mode = null,
       inspectorShown = false,
       onPickMode = null;

  const ToolbarEntry.spacer()
    : kind = ToolbarKind.spacer,
      label = '',
      icon = null,
      tooltip = '',
      enabled = true,
      onPressed = null,
      items = const [],
      mode = null,
      inspectorShown = false,
      onPickMode = null;

  const ToolbarEntry.modeToggle({
    required InspectorMode this.mode,
    required this.inspectorShown,
    required ValueChanged<InspectorMode> this.onPickMode,
  }) : kind = ToolbarKind.modeToggle,
       label = '',
       icon = null,
       tooltip = '',
       enabled = true,
       onPressed = null,
       items = const [];

  final ToolbarKind kind;
  final String label;
  final IconData? icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback? onPressed;
  final List<ToolbarMenuItem> items;
  final InspectorMode? mode;
  final bool inspectorShown;
  final ValueChanged<InspectorMode>? onPickMode;
}

/// The widgets and state handed to a [WindowShell] to lay out the editor
/// window.
final class ShellParts {
  const ShellParts({
    required this.navigator,
    required this.canvasColumn,
    required this.inspector,
    required this.panels,
    required this.title,
    required this.toolbar,
  });

  final Widget navigator;
  final Widget canvasColumn;
  final Widget inspector;
  final PanelState panels;
  final String title;
  final List<ToolbarEntry> toolbar;
}

/// Seam between the macOS `macos_ui` window shell and the plain cross-platform
/// shell used on Windows and Linux.
abstract interface class WindowShell {
  Widget build(BuildContext context, ShellParts parts);
}

/// The document title shown in the toolbar, with " — Edited" while dirty.
String documentTitleFor(AppState app) {
  final s = app.session;
  if (s == null) return 'Freenote';
  return s.isDirty ? '${s.displayName} — Edited' : s.displayName;
}

/// Shape presets in toolbar menu order: key, label, icon.
const kToolbarShapes = <(String, String, IconData)>[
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

/// Builds the single shared toolbar definition consumed by both
/// `FreenoteToolBar` (macOS) and `PlainToolbar` (Windows / Linux).
List<ToolbarEntry> buildToolbarEntries(AppState app) {
  final cmds = FreenoteCommands(app);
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
    ToolbarEntry.pulldown(
      label: 'View',
      icon: FreenoteIcons.view,
      tooltip: 'View',
      enabled: true,
      items: [
        ToolbarMenuItem(
          label: 'Navigator',
          onTap: () => setPanels(app.panels.copyWith(navigator: true)),
        ),
        ToolbarMenuItem(
          label: 'Slide Only',
          onTap: () => setPanels(app.panels.copyWith(navigator: false)),
        ),
      ],
    ),
    ToolbarEntry.pulldown(
      label: 'Zoom',
      icon: FreenoteIcons.zoom,
      tooltip: 'Zoom',
      enabled: true,
      items: [
        ToolbarMenuItem(
          label: 'Fit',
          onTap: () => cmds.run(CommandId.zoomToFit),
        ),
        for (final z in kZoomLevels)
          ToolbarMenuItem(
            label: percent(z),
            onTap: () => app.zoom = ZoomPercent(z),
          ),
      ],
    ),
    ToolbarEntry.button(
      label: 'Add Slide',
      icon: FreenoteIcons.addSlide,
      tooltip: 'Add Slide',
      enabled: cmds.isEnabled(CommandId.newSlide),
      onPressed: () => cmds.run(CommandId.newSlide),
    ),
    ToolbarEntry.button(
      label: 'Text',
      icon: FreenoteIcons.text,
      tooltip: 'Insert Text Box',
      enabled: cmds.isEnabled(CommandId.insertText),
      onPressed: () => cmds.run(CommandId.insertText),
    ),
    ToolbarEntry.pulldown(
      label: 'Shape',
      icon: FreenoteIcons.shape,
      tooltip: 'Insert Shape',
      enabled: app.canInsertObjects,
      items: [
        for (final (preset, label, icon) in kToolbarShapes)
          ToolbarMenuItem(
            label: label,
            icon: icon,
            onTap: () => app.insertShape(preset),
          ),
      ],
    ),
    ToolbarEntry.button(
      label: 'Image',
      icon: FreenoteIcons.image,
      tooltip: 'Insert Image…',
      enabled: cmds.isEnabled(CommandId.insertImage),
      onPressed: () => cmds.run(CommandId.insertImage),
    ),
    const ToolbarEntry.spacer(),
    ToolbarEntry.modeToggle(
      mode: app.panels.mode,
      inspectorShown: app.panels.inspector,
      onPickMode: pickMode,
    ),
  ];
}

String inspectorModeLabel(InspectorMode m) => switch (m) {
  InspectorMode.format => 'Format',
  InspectorMode.animate => 'Animate',
  InspectorMode.document => 'Document',
};

IconData inspectorModeIcon(InspectorMode m) => switch (m) {
  InspectorMode.format => FreenoteIcons.format,
  InspectorMode.animate => FreenoteIcons.animate,
  InspectorMode.document => FreenoteIcons.document,
};
