import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

import '../app/app_state.dart';
import '../document/object_commands.dart';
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

/// An item that calls [AppState] directly instead of a [CommandId] (shape
/// presets, align, distribute), as Open Recent does. [run] guards itself;
/// [enabled] mirrors that guard for the menu.
final class _Act extends _Entry {
  const _Act(this.label, this.enabled, this.run);
  final String label;
  final bool Function(AppState app) enabled;
  final void Function(AppState app) run;
}

/// A submenu: groups of entries separated by dividers.
final class _Sub extends _Entry {
  const _Sub(this.label, this.groups);
  final String label;
  final List<List<_Entry>> groups;
}

/// A menu is a list of groups; groups are separated by dividers.
typedef _Menu = ({String label, List<List<_Entry>> groups});

/// Insert > Shape: (label, preset key of `kShapeDefaults`).
const _shapes = [
  ('Rectangle', 'rectangle'),
  ('Rounded Rectangle', 'rounded_rectangle'),
  ('Ellipse', 'ellipse'),
  ('Triangle', 'triangle'),
  ('Arrow', 'arrow'),
  ('Star', 'star'),
  ('Line', 'line'),
];

const _aligns = [
  ('Left', ObjectAlign.left),
  ('Center', ObjectAlign.centerH),
  ('Right', ObjectAlign.right),
  ('Top', ObjectAlign.top),
  ('Middle', ObjectAlign.centerV),
  ('Bottom', ObjectAlign.bottom),
];

bool _canInsert(AppState app) => app.canInsertObjects;
bool _canAlign(AppState app) => app.canAlign;
bool _canDistribute(AppState app) => app.canDistribute;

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
      label: 'Insert',
      groups: [
        [const _Cmd(CommandId.insertText), const _Cmd(CommandId.insertImage)],
        [
          _Sub('Shape', [
            [
              for (final (label, preset) in _shapes)
                _Act(label, _canInsert, (app) => app.insertShape(preset)),
            ],
          ]),
        ],
      ],
    ),
    (
      label: 'Arrange',
      groups: [
        [
          const _Cmd(CommandId.bringToFront),
          const _Cmd(CommandId.bringForward),
          const _Cmd(CommandId.sendBackward),
          const _Cmd(CommandId.sendToBack),
        ],
        [const _Cmd(CommandId.group), const _Cmd(CommandId.ungroup)],
        [const _Cmd(CommandId.lock), const _Cmd(CommandId.unlock)],
        [
          _Sub('Align Objects', [
            [
              for (final (label, a) in _aligns)
                _Act(label, _canAlign, (app) => app.align(a)),
            ],
          ]),
          _Sub('Distribute Objects', [
            [
              _Act(
                'Horizontally',
                _canDistribute,
                (app) => app.distribute(Axis.horizontal),
              ),
              _Act(
                'Vertically',
                _canDistribute,
                (app) => app.distribute(Axis.vertical),
              ),
            ],
          ]),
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
  final app = commands.app;
  late final List<PlatformMenuItem> Function(List<List<_Entry>>) groups;
  PlatformMenuItem item(_Entry e) => switch (e) {
    _Cmd(:final id) => PlatformMenuItem(
      label: commands.label(id),
      shortcut: commands.shortcut(id, platform),
      onSelected: commands.isEnabled(id) ? () => commands.run(id) : null,
    ),
    _Provided(:final type) => PlatformProvidedMenuItem(type: type),
    _Recents() => _recentMenu(commands),
    _Act(:final label, :final enabled, :final run) => PlatformMenuItem(
      label: label,
      onSelected: enabled(app) ? () => run(app) : null,
    ),
    _Sub(:final label, groups: final g) => PlatformMenu(
      label: label,
      menus: groups(g),
    ),
  };
  groups = (gs) => [
    for (final g in gs)
      if (g.isNotEmpty)
        PlatformMenuItemGroup(members: [for (final e in g) item(e)]),
  ];
  return [
    for (final m in _structure(platform))
      PlatformMenu(label: m.label, menus: groups(m.groups)),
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
                  ?_entryRow(e, commands, platform, onDone),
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

/// One row of an in-window menu or submenu, or null for an entry that has
/// no in-window form (platform-provided items).
Widget? _entryRow(
  _Entry e,
  FreenoteCommands commands,
  TargetPlatform platform,
  VoidCallback onDone,
) {
  _RowSpec spec(_Entry e) => switch (e) {
    _Cmd(:final id) => (
      label: commands.label(id),
      hint: switch (commands.shortcut(id, platform)) {
        final a? => _hint(a, platform),
        null => null,
      },
      enabled: commands.isEnabled(id),
      onTap: () => commands.run(id),
    ),
    _Act(:final label, :final enabled, :final run) => (
      label: label,
      hint: null,
      enabled: enabled(commands.app),
      onTap: () => run(commands.app),
    ),
    _ => throw ArgumentError.value(e, 'e', 'not a leaf entry'),
  };
  switch (e) {
    case _Provided():
      return null;
    case _Recents():
      return _recentsRow(commands, onDone);
    case _Sub(:final label, :final groups):
      return _SubmenuRow(
        label: label,
        groups: [
          for (final g in groups)
            if (g.isNotEmpty) [for (final x in g) spec(x)],
        ],
        onDone: onDone,
      );
    case _Cmd() || _Act():
      final r = spec(e);
      return _Row(
        label: r.label,
        hint: r.hint,
        enabled: r.enabled,
        onTap: () {
          onDone();
          r.onTap();
        },
      );
  }
}

/// A submenu row's item: what it shows and does.
typedef _RowSpec = ({
  String label,
  String? hint,
  bool enabled,
  VoidCallback onTap,
});

/// The in-window Open Recent row: the recents, a divider, Clear Menu.
Widget _recentsRow(FreenoteCommands commands, VoidCallback onDone) {
  final app = commands.app;
  final recents = app.services.recents;
  final items = recents?.items ?? const <RecentFile>[];
  final labels = recentLabels(items);
  return _SubmenuRow(
    label: 'Open Recent',
    groups: [
      if (items.isNotEmpty)
        [
          for (var i = 0; i < items.length; i++)
            (
              label: labels[i],
              hint: null,
              enabled: commands.isEnabled(CommandId.open),
              onTap: () => app.openRecent(items[i]),
            ),
        ],
      [
        (
          label: 'Clear Menu',
          hint: null,
          enabled: items.isNotEmpty,
          onTap: () => recents?.clear(),
        ),
      ],
    ],
    onDone: onDone,
  );
}

/// An in-window row that opens a submenu to its right on tap, listing
/// [groups] separated by dividers. Choosing an item closes the whole menu
/// ([onDone]) and then runs it.
class _SubmenuRow extends StatefulWidget {
  const _SubmenuRow({
    required this.label,
    required this.groups,
    required this.onDone,
  });

  final String label;
  final List<List<_RowSpec>> groups;
  final VoidCallback onDone;

  @override
  State<_SubmenuRow> createState() => _SubmenuRowState();
}

class _SubmenuRowState extends State<_SubmenuRow> {
  final _controller = MenuController();

  @override
  Widget build(BuildContext context) {
    final theme = MacosTheme.of(context);
    final groups = widget.groups;
    return RawMenuAnchor(
      controller: _controller,
      overlayBuilder: (context, info) => CustomSingleChildLayout(
        delegate: _SubmenuLayout(info.anchorRect),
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
                      for (final r in groups[i])
                        _Row(
                          label: r.label,
                          hint: r.hint,
                          enabled: r.enabled,
                          onTap: () {
                            widget.onDone();
                            r.onTap();
                          },
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      builder: (context, controller, _) => _Row(
        label: widget.label,
        hint: '\u25B8',
        enabled: true,
        onTap: () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}

/// Places a submenu to the right of its row, or to the left when it would
/// run off the right edge, and keeps it inside the window vertically.
class _SubmenuLayout extends SingleChildLayoutDelegate {
  _SubmenuLayout(this.anchor);

  final Rect anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) {
    var x = anchor.right;
    if (x + child.width > size.width) {
      x = (anchor.left - child.width).clamp(0, size.width).toDouble();
    }
    final y = (anchor.top - 4)
        .clamp(0, (size.height - child.height).clamp(0, size.height))
        .toDouble();
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_SubmenuLayout old) => old.anchor != anchor;
}
