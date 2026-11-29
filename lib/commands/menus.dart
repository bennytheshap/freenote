import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

import '../document/recent_files.dart';
import 'commands.dart';

/// One entry of a menu: a command, or a platform-provided macOS item.
sealed class _Entry {
  const _Entry();
}

final class _Cmd extends _Entry {
  const _Cmd(this.id);
  final CommandId id;
}

final class _Provided extends _Entry {
  const _Provided(this.type);
  final PlatformProvidedMenuItemType type;
}

/// File > Open Recent: the recent documents, a divider, then Clear Menu.
final class _Recents extends _Entry {
  const _Recents();
}

/// A menu is a list of groups; groups are separated by dividers.
typedef _Menu = ({String label, List<List<_Entry>> groups});

List<_Menu> _structure(TargetPlatform platform) {
  final mac = platform == TargetPlatform.macOS;
  bool native(PlatformProvidedMenuItemType t) =>
      mac && PlatformProvidedMenuItem.hasMenu(t);
  return [
    (
      label: 'Freenote',
      groups: [
        [
          // macOS supplies the standard About panel; elsewhere the item
          // stays (disabled) until Freenote has an About window of its own.
          if (native(PlatformProvidedMenuItemType.about))
            const _Provided(PlatformProvidedMenuItemType.about)
          else
            const _Cmd(CommandId.about),
        ],
        [
          if (native(PlatformProvidedMenuItemType.hide))
            const _Provided(PlatformProvidedMenuItemType.hide),
        ],
        [
          if (native(PlatformProvidedMenuItemType.quit))
            const _Provided(PlatformProvidedMenuItemType.quit)
          else
            const _Cmd(CommandId.quit),
        ],
      ],
    ),
    (
      label: 'File',
      groups: [
        [
          const _Cmd(CommandId.newDocument),
          const _Cmd(CommandId.open),
          const _Recents(),
        ],
        [const _Cmd(CommandId.close)],
        [
          const _Cmd(CommandId.save),
          const _Cmd(CommandId.duplicate),
          const _Cmd(CommandId.saveAs),
        ],
      ],
    ),
    (
      label: 'Edit',
      groups: [
        [const _Cmd(CommandId.undo), const _Cmd(CommandId.redo)],
        [
          const _Cmd(CommandId.cut),
          const _Cmd(CommandId.copy),
          const _Cmd(CommandId.paste),
          const _Cmd(CommandId.delete),
          const _Cmd(CommandId.selectAll),
        ],
      ],
    ),
    (
      label: 'Slide',
      groups: [
        [
          const _Cmd(CommandId.newSlide),
          const _Cmd(CommandId.duplicateSlide),
          const _Cmd(CommandId.skipSlide),
        ],
      ],
    ),
    (
      label: 'View',
      groups: [
        [
          const _Cmd(CommandId.toggleNavigator),
          const _Cmd(CommandId.toggleInspector),
          const _Cmd(CommandId.toggleNotes),
          const _Cmd(CommandId.toggleToolbar),
        ],
        [
          const _Cmd(CommandId.zoomIn),
          const _Cmd(CommandId.zoomOut),
          const _Cmd(CommandId.actualSize),
          const _Cmd(CommandId.zoomToFit),
        ],
      ],
    ),
    if (native(PlatformProvidedMenuItemType.minimizeWindow))
      (
        label: 'Window',
        groups: [
          [const _Provided(PlatformProvidedMenuItemType.minimizeWindow)],
        ],
      ),
    // Help is empty in P0, so it is not shown.
  ];
}

/// Wraps [child] with Freenote's menus and keyboard shortcuts.
///
/// On macOS the menus are the native menu bar. Elsewhere an in-window bar
/// sits above [child]; that needs an [Overlay] above this widget (any route
/// provides one). Shortcuts work on both, from the same command table.
///
/// The app installs the shortcuts above the Navigator with
/// [FreenoteShortcuts] and passes `shortcuts: false` here, so they keep
/// working when focus is on the route's scope rather than inside [child].
Widget buildMenus({
  required FreenoteCommands commands,
  required TargetPlatform platform,
  required Widget child,
  bool shortcuts = true,
}) {
  final menus = platform == TargetPlatform.macOS
      ? child
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InWindowMenuBar(commands: commands, platform: platform),
            Expanded(child: child),
          ],
        );
  final body = !shortcuts
      ? menus
      : FreenoteShortcuts(commands: commands, platform: platform, child: menus);
  if (platform != TargetPlatform.macOS) return body;
  return ListenableBuilder(
    listenable: Listenable.merge([
      commands.app,
      ?commands.app.services.recents,
    ]),
    child: body,
    builder: (context, body) =>
        PlatformMenuBar(menus: _platformMenus(commands, platform), child: body),
  );
}

List<PlatformMenuItem> _platformMenus(
  FreenoteCommands commands,
  TargetPlatform platform,
) {
  PlatformMenuItem item(_Entry e) => switch (e) {
    _Cmd(:final id) => PlatformMenuItem(
      label: commands.label(id),
      shortcut: commands.shortcut(id, platform),
      onSelected: commands.isEnabled(id) ? () => commands.run(id) : null,
    ),
    _Provided(:final type) => PlatformProvidedMenuItem(type: type),
    _Recents() => _recentMenu(commands),
  };
  return [
    for (final m in _structure(platform))
      PlatformMenu(
        label: m.label,
        menus: [
          for (final g in m.groups)
            if (g.isNotEmpty)
              PlatformMenuItemGroup(members: [for (final e in g) item(e)]),
        ],
      ),
  ];
}

PlatformMenu _recentMenu(FreenoteCommands commands) {
  final recents = commands.app.services.recents;
  final items = recents?.items ?? const <RecentFile>[];
  final labels = recentLabels(items);
  return PlatformMenu(
    label: 'Open Recent',
    menus: [
      if (items.isNotEmpty)
        PlatformMenuItemGroup(
          members: [
            for (var i = 0; i < items.length; i++)
              PlatformMenuItem(
                label: labels[i],
                // Opening a recent is an Open: off behind a dialog or flow.
                onSelected: commands.isEnabled(CommandId.open)
                    ? () => commands.app.openRecent(items[i])
                    : null,
              ),
          ],
        ),
      PlatformMenuItemGroup(
        members: [
          PlatformMenuItem(
            label: 'Clear Menu',
            onSelected: items.isEmpty ? null : recents!.clear,
          ),
        ],
      ),
    ],
  );
}

class CommandIntent extends Intent {
  const CommandIntent(this.id);
  final CommandId id;
}

class _CommandAction extends Action<CommandIntent> {
  _CommandAction(this.commands);
  final FreenoteCommands commands;

  @override
  bool isEnabled(CommandIntent intent) => commands.isEnabled(intent.id);

  @override
  Object? invoke(CommandIntent intent) {
    commands.run(intent.id);
    return null;
  }
}

/// Keyboard shortcuts for every command, from the command table. Key events
/// bubble up the focus tree, so with this above the Navigator it receives
/// them whatever holds focus; deeper shortcuts (text fields, the slide
/// navigator) still win when their widget has focus.
class FreenoteShortcuts extends StatelessWidget {
  const FreenoteShortcuts({
    super.key,
    required this.commands,
    required this.platform,
    required this.child,
    this.autofocus = true,
  });

  /// Whether to claim focus at first build (needed when this sits inside the
  /// route, where nothing else would hold focus).
  final bool autofocus;

  final FreenoteCommands commands;
  final TargetPlatform platform;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final map = <ShortcutActivator, Intent>{
      for (final id in CommandId.values)
        // The native macOS menu owns Quit; Minimize is native-only.
        if (id != CommandId.minimize &&
            !(id == CommandId.quit && platform == TargetPlatform.macOS))
          ?commands.shortcut(id, platform): CommandIntent(id),
    };
    return Shortcuts(
      shortcuts: map,
      child: Actions(
        actions: {CommandIntent: _CommandAction(commands)},
        // Something must hold focus for shortcuts to fire when no field does.
        child: autofocus ? Focus(autofocus: true, child: child) : child,
      ),
    );
  }
}

String _hint(SingleActivator a, TargetPlatform platform) {
  final key = a.trigger == LogicalKeyboardKey.backspace
      ? 'Backspace'
      : a.trigger.keyLabel;
  return [
    if (a.control) 'Ctrl',
    if (a.alt) 'Alt',
    if (a.shift) 'Shift',
    if (a.meta) 'Cmd',
    key,
  ].join('+');
}

/// The non-macOS menu bar, built from the widgets library's raw menu
/// anchors (the Material `MenuBar` is off limits).
class InWindowMenuBar extends StatefulWidget {
  const InWindowMenuBar({
    super.key,
    required this.commands,
    required this.platform,
  });

  final FreenoteCommands commands;
  final TargetPlatform platform;

  @override
  State<InWindowMenuBar> createState() => _InWindowMenuBarState();
}

class _InWindowMenuBarState extends State<InWindowMenuBar> {
  final _group = MenuController();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.commands.app,
        ?widget.commands.app.services.recents,
      ]),
      builder: (context, _) {
        final theme = MacosTheme.of(context);
        return Container(
          height: 26,
          decoration: BoxDecoration(
            color: theme.canvasColor,
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: RawMenuAnchorGroup(
            controller: _group,
            child: Row(
              children: [
                for (final m in _structure(widget.platform))
                  _TopMenu(
                    menu: m,
                    commands: widget.commands,
                    platform: widget.platform,
                    group: _group,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

TextStyle _text(BuildContext context, {Color? color}) =>
    MacosTheme.of(context).typography.body
        .copyWith(fontSize: 13, fontWeight: FontWeight.w400, color: color);

class _TopMenu extends StatefulWidget {
  const _TopMenu({
    required this.menu,
    required this.commands,
    required this.platform,
    required this.group,
  });

  final _Menu menu;
  final FreenoteCommands commands;
  final TargetPlatform platform;
  final MenuController group;

  @override
  State<_TopMenu> createState() => _TopMenuState();
}

class _TopMenuState extends State<_TopMenu> {
  final _controller = MenuController();

  @override
  Widget build(BuildContext context) {
    final theme = MacosTheme.of(context);
    return RawMenuAnchor(
      controller: _controller,
      overlayBuilder: (context, info) => Positioned(
        left: info.anchorRect.left,
        top: info.anchorRect.bottom,
        child: TapRegion(
          groupId: info.tapRegionGroupId,
          child: _Panel(
            menu: widget.menu,
            commands: widget.commands,
            platform: widget.platform,
            onDone: widget.group.close,
          ),
        ),
      ),
      builder: (context, controller, _) => MouseRegion(
        onEnter: (_) {
          if (widget.group.isOpen && !controller.isOpen) controller.open();
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () =>
              controller.isOpen ? controller.close() : controller.open(),
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            color: controller.isOpen ? theme.primaryColor : null,
            child: Text(
              widget.menu.label,
              style: _text(
                context,
                color: controller.isOpen ? const Color(0xFFFFFFFF) : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.menu,
    required this.commands,
    required this.platform,
    required this.onDone,
  });

  final _Menu menu;
  final FreenoteCommands commands;
  final TargetPlatform platform;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final theme = MacosTheme.of(context);
    final groups = [
      for (final g in menu.groups)
        if (g.isNotEmpty) g,
    ];
    return DefaultTextStyle(
      style: _text(context),
      child: Container(
        constraints: const BoxConstraints(minWidth: 220),
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: theme.canvasColor,
          border: Border.all(color: theme.dividerColor),
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(6)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 8,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: IntrinsicWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < groups.length; i++) ...[
                if (i > 0)
                  Container(
                    height: 1,
                    margin: const EdgeInsets.symmetric(
                      vertical: 4,
                      horizontal: 8,
                    ),
                    color: theme.dividerColor,
                  ),
                for (final e in groups[i])
                  if (e case _Recents())
                    _RecentsRow(commands: commands, onDone: onDone)
                  else if (e case _Cmd(:final id))
                    _Row(
                      label: commands.label(id),
                      hint: switch (commands.shortcut(id, platform)) {
                        final a? => _hint(a, platform),
                        null => null,
                      },
                      enabled: commands.isEnabled(id),
                      onTap: () {
                        onDone();
                        commands.run(id);
                      },
                    ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends StatefulWidget {
  const _Row({
    required this.label,
    required this.hint,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final String? hint;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = MacosTheme.of(context);
    final lit = _hover && widget.enabled;
    final base = _text(context).color ?? const Color(0xFF000000);
    final color = lit
        ? const Color(0xFFFFFFFF)
        : widget.enabled
        ? base
        : base.withValues(alpha: 0.35);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? widget.onTap : null,
        child: Container(
          height: 22,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: lit ? theme.primaryColor : null,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(widget.label, style: _text(context, color: color)),
              ),
              if (widget.hint != null) ...[
                const SizedBox(width: 24),
                Text(widget.hint!, style: _text(context, color: color)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The in-window Open Recent row: opens a submenu to its right on hover or
/// tap, listing the recents and Clear Menu.
class _RecentsRow extends StatefulWidget {
  const _RecentsRow({required this.commands, required this.onDone});

  final FreenoteCommands commands;
  final VoidCallback onDone;

  @override
  State<_RecentsRow> createState() => _RecentsRowState();
}

class _RecentsRowState extends State<_RecentsRow> {
  final _controller = MenuController();

  @override
  Widget build(BuildContext context) {
    final app = widget.commands.app;
    final recents = app.services.recents;
    final items = recents?.items ?? const <RecentFile>[];
    final labels = recentLabels(items);
    final theme = MacosTheme.of(context);
    return RawMenuAnchor(
      controller: _controller,
      overlayBuilder: (context, info) => Positioned(
        left: info.anchorRect.right,
        top: info.anchorRect.top - 4,
        child: TapRegion(
          groupId: info.tapRegionGroupId,
          child: DefaultTextStyle(
            style: _text(context),
            child: Container(
              constraints: const BoxConstraints(minWidth: 200),
              padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(
                color: theme.canvasColor,
                border: Border.all(color: theme.dividerColor),
                borderRadius: BorderRadius.circular(6),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 8,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: IntrinsicWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < items.length; i++)
                      _Row(
                        label: labels[i],
                        hint: null,
                        enabled: widget.commands.isEnabled(CommandId.open),
                        onTap: () {
                          widget.onDone();
                          app.openRecent(items[i]);
                        },
                      ),
                    if (items.isNotEmpty)
                      Container(
                        height: 1,
                        margin: const EdgeInsets.symmetric(
                          vertical: 4,
                          horizontal: 8,
                        ),
                        color: theme.dividerColor,
                      ),
                    _Row(
                      label: 'Clear Menu',
                      hint: null,
                      enabled: items.isNotEmpty,
                      onTap: () {
                        widget.onDone();
                        recents?.clear();
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      builder: (context, controller, _) => _Row(
        label: 'Open Recent',
        hint: '\u25B8',
        enabled: true,
        onTap: () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}
