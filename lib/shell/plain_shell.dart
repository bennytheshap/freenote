import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart'
    show MacosIcon, MacosTheme, MacosTooltip;

import '../app/app_state.dart';
import '../app/theme.dart';
import 'shell_contract.dart';

const double _kNavMinWidth = 120;
const double _kNavDefaultWidth = 180;
const double _kNavMaxWidth = 320;
const double _kInspectorWidth = 260;
const double _kToolbarHeight = 44;

/// Cross-platform window shell used on Windows and Linux.
///
/// Built solely from Flutter `widgets` plus non-native-plugin pieces of
/// `macos_ui` ([MacosIcon], [MacosTooltip], [MacosTheme]) so it never touches
/// native macOS window APIs.
final class PlainShell implements WindowShell {
  const PlainShell();

  @override
  Widget build(BuildContext context, ShellParts parts) =>
      _PlainShellView(parts: parts);
}

class _PlainShellView extends StatefulWidget {
  const _PlainShellView({required this.parts});

  final ShellParts parts;

  @override
  State<_PlainShellView> createState() => _PlainShellViewState();
}

class _PlainShellViewState extends State<_PlainShellView> {
  double _navWidth = _kNavDefaultWidth;

  @override
  Widget build(BuildContext context) {
    final parts = widget.parts;
    final panels = parts.panels;
    final dividerColor = MacosTheme.of(context).dividerColor;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (panels.navigator) ...[
          SizedBox(
            width: _navWidth,
            child: ColoredBox(
              color: FreenoteTheme.navigatorBackground,
              child: parts.navigator,
            ),
          ),
          MouseRegion(
            cursor: SystemMouseCursors.resizeColumn,
            child: GestureDetector(
              key: const Key('plain_navigator_divider'),
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: (d) => setState(() {
                _navWidth = (_navWidth + d.delta.dx)
                    .clamp(_kNavMinWidth, _kNavMaxWidth)
                    .toDouble();
              }),
              child: SizedBox(
                width: 5,
                child: Center(
                  child: ColoredBox(
                    color: dividerColor,
                    child: const SizedBox(width: 1, height: double.infinity),
                  ),
                ),
              ),
            ),
          ),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (panels.toolbar)
                PlainToolbar(title: parts.title, entries: parts.toolbar),
              Expanded(child: parts.canvasColumn),
            ],
          ),
        ),
        if (panels.inspector) ...[
          ColoredBox(
            color: dividerColor,
            child: const SizedBox(width: 1, height: double.infinity),
          ),
          SizedBox(
            width: _kInspectorWidth,
            child: ColoredBox(
              color: FreenoteTheme.inspectorBackground,
              child: parts.inspector,
            ),
          ),
        ],
      ],
    );
  }
}

/// Flat 44 px toolbar row rendered by [PlainShell] from the shared
/// [ToolbarEntry] list.
class PlainToolbar extends StatelessWidget {
  const PlainToolbar({super.key, required this.title, required this.entries});

  final String title;
  final List<ToolbarEntry> entries;

  @override
  Widget build(BuildContext context) {
    final theme = MacosTheme.of(context);
    final leading = <ToolbarEntry>[];
    final trailing = <ToolbarEntry>[];
    var afterSpacer = false;
    for (final e in entries) {
      if (e.kind == ToolbarKind.spacer) {
        afterSpacer = true;
      } else if (afterSpacer) {
        trailing.add(e);
      } else {
        leading.add(e);
      }
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFF3F3F3),
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: SizedBox(
        height: _kToolbarHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.callout.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final entry in leading) _buildEntry(context, entry),
                    ],
                  ),
                ),
              ),
              if (trailing.isNotEmpty) const SizedBox(width: 6),
              for (final entry in trailing) _buildEntry(context, entry),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEntry(BuildContext context, ToolbarEntry entry) =>
      switch (entry.kind) {
        ToolbarKind.spacer => const Spacer(),
        ToolbarKind.button => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: _PlainToolbarButton(entry: entry),
        ),
        ToolbarKind.pulldown => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: _PlainToolbarPulldown(entry: entry),
        ),
        ToolbarKind.modeToggle => _PlainModeToggle(
          mode: entry.mode!,
          inspectorShown: entry.inspectorShown,
          onPick: entry.onPickMode!,
        ),
      };
}

class _PlainToolbarButton extends StatelessWidget {
  const _PlainToolbarButton({required this.entry});

  final ToolbarEntry entry;

  @override
  Widget build(BuildContext context) {
    final enabled = entry.enabled && entry.onPressed != null;
    final color = enabled ? const Color(0xFF1E1E1E) : const Color(0xFF9E9E9E);
    return MacosTooltip(
      message: entry.tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? entry.onPressed : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (entry.icon != null) ...[
                MacosIcon(entry.icon!, size: 15, color: color),
                const SizedBox(width: 4),
              ],
              Text(
                entry.label,
                style: MacosTheme.of(context).typography.caption1
                    .copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlainToolbarPulldown extends StatefulWidget {
  const _PlainToolbarPulldown({required this.entry});

  final ToolbarEntry entry;

  @override
  State<_PlainToolbarPulldown> createState() => _PlainToolbarPulldownState();
}

class _PlainToolbarPulldownState extends State<_PlainToolbarPulldown> {
  final LayerLink _link = LayerLink();
  final OverlayPortalController _portal = OverlayPortalController();

  @override
  void didUpdateWidget(_PlainToolbarPulldown old) {
    super.didUpdateWidget(old);
    if (!widget.entry.enabled && _portal.isShowing) {
      _portal.hide();
    }
  }

  void _toggle() {
    if (!widget.entry.enabled || widget.entry.items.isEmpty) return;
    if (_portal.isShowing) {
      _portal.hide();
    } else {
      _portal.show();
    }
  }

  Widget _buildMenu(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _portal.hide,
          ),
        ),
        CompositedTransformFollower(
          link: _link,
          targetAnchor: Alignment.bottomLeft,
          followerAnchor: Alignment.topLeft,
          offset: const Offset(0, 2),
          showWhenUnlinked: false,
          child: Container(
            constraints: const BoxConstraints(minWidth: 140),
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFFFF),
              border: Border.all(color: const Color(0xFFCCCCCC)),
              borderRadius: BorderRadius.circular(6),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x28000000),
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: IntrinsicWidth(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final item in widget.entry.items)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        _portal.hide();
                        item.onTap();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (item.icon != null) ...[
                              MacosIcon(item.icon!, size: 14),
                              const SizedBox(width: 8),
                            ],
                            Text(
                              item.label,
                              style: MacosTheme.of(context).typography.caption1,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final enabled = entry.enabled && entry.items.isNotEmpty;
    final color = enabled ? const Color(0xFF1E1E1E) : const Color(0xFF9E9E9E);
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: _buildMenu,
        child: MacosTooltip(
          message: entry.tooltip,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled ? _toggle : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (entry.icon != null) ...[
                    MacosIcon(entry.icon!, size: 15, color: color),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    entry.label,
                    style: MacosTheme.of(context).typography.caption1
                        .copyWith(color: color),
                  ),
                  const SizedBox(width: 2),
                  Text(
                    '▾',
                    style: MacosTheme.of(context).typography.caption2
                        .copyWith(color: color),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlainModeToggle extends StatelessWidget {
  const _PlainModeToggle({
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
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: MacosTooltip(
                      message: inspectorModeLabel(m),
                      child: MacosIcon(inspectorModeIcon(m), size: 15),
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
