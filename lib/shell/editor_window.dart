import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:macos_ui/macos_ui.dart';

import '../app/app_state.dart';
import '../app/scope.dart';
import '../app/theme.dart';
import 'canvas/canvas_viewport.dart';
import 'inspector/inspector.dart';
import 'navigator/slide_navigator.dart';
import 'notes/notes_pane.dart';
import 'toolbar.dart';

const double _kNotesDefaultHeight = 140;
const double _kNotesMinHeight = 80;
const double _kNotesDividerHeight = 7;

/// The Keynote-style document window: navigator on the left, canvas in the
/// middle with the notes pane below it, inspector on the right.
class EditorWindow extends StatelessWidget {
  const EditorWindow({super.key});

  @override
  Widget build(BuildContext context) {
    final app = FreenoteScope.of(context);
    final panels = app.panels;
    final isMac = defaultTargetPlatform == TargetPlatform.macOS;
    return MacosWindow(
      sidebar: Sidebar(
        minWidth: 120,
        startWidth: 180,
        maxWidth: 320,
        isResizable: true,
        shownByDefault: panels.navigator,
        // Never auto-hide at a window width: it would desync PanelState.
        windowBreakpoint: 0,
        topOffset: 0,
        decoration: const BoxDecoration(
          color: FreenoteTheme.navigatorBackground,
        ),
        builder: (context, _) => _OpaquePanel(
          color: FreenoteTheme.navigatorBackground,
          // Clear the traffic lights.
          topInset: isMac ? 52 : 0,
          child: const SlideNavigator(),
        ),
      ),
      endSidebar: Sidebar(
        minWidth: 260,
        startWidth: 260,
        maxWidth: 260,
        isResizable: false,
        shownByDefault: panels.inspector,
        windowBreakpoint: 0,
        topOffset: 0,
        decoration: const BoxDecoration(
          color: FreenoteTheme.inspectorBackground,
        ),
        builder: (context, _) => const _OpaquePanel(
          color: FreenoteTheme.inspectorBackground,
          child: Inspector(),
        ),
      ),
      child: _PanelSync(
        child: MacosScaffold(
          toolBar: panels.toolbar ? FreenoteToolBar(app: app) : null,
          children: [
            ContentArea(builder: (context, _) => const _ContentColumn()),
          ],
        ),
      ),
    );
  }
}

/// macos_ui paints the macOS sidebar through a vibrancy cut-out. Painting the
/// content on an opaque fill keeps the Keynote flat look.
class _OpaquePanel extends StatelessWidget {
  const _OpaquePanel({
    required this.color,
    required this.child,
    this.topInset = 0,
  });

  final Color color;
  final double topInset;
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: color,
    child: Padding(
      padding: EdgeInsets.only(top: topInset),
      child: child,
    ),
  );
}

/// Keeps [PanelState] and the [MacosWindow] sidebars in agreement in both
/// directions. macos_ui keeps the shown flags private, so commands drive the
/// sidebars through `MacosWindowScope` toggles, and a sidebar changed from the
/// window itself (dragging the navigator closed) is mirrored into PanelState.
class _PanelSync extends StatefulWidget {
  const _PanelSync({required this.child});

  final Widget child;

  @override
  State<_PanelSync> createState() => _PanelSyncState();
}

class _PanelSyncState extends State<_PanelSync> {
  // What the window showed at the last reconcile (null before the first).
  bool? _navShown;
  bool? _inspShown;

  @override
  Widget build(BuildContext context) {
    // Depend on both so any change reschedules a reconcile.
    MacosWindowScope.of(context);
    FreenoteScope.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reconcile());
    return widget.child;
  }

  void _reconcile() {
    if (!mounted) return;
    final scope = context.getInheritedWidgetOfExactType<MacosWindowScope>();
    if (scope == null) return;
    final app = FreenoteScope.of(context);
    var panels = app.panels;

    final navWin = scope.isSidebarShown;
    if (_navShown != null && navWin != _navShown) {
      // The window changed it (drag); PanelState follows.
      _navShown = navWin;
      if (panels.navigator != navWin) {
        panels = panels.copyWith(navigator: navWin);
      }
    } else if (panels.navigator != navWin) {
      scope.toggleSidebar();
      _navShown = panels.navigator;
    } else {
      _navShown = navWin;
    }

    // The scope does not notify dependents when only the end sidebar
    // changes, but that sidebar is not user-resizable, so only commands change
    // it and the expected state is known.
    final inspWin = scope.isEndSidebarShown;
    if (_inspShown != null && inspWin != _inspShown) {
      _inspShown = inspWin;
      if (panels.inspector != inspWin) {
        panels = panels.copyWith(inspector: inspWin);
      }
    } else if (panels.inspector != inspWin) {
      scope.toggleEndSidebar();
      _inspShown = panels.inspector;
    } else {
      _inspShown = inspWin;
    }

    if (!identical(panels, app.panels)) app.setPanels(panels);
  }
}

/// Canvas on top, notes below behind a draggable divider.
class _ContentColumn extends StatefulWidget {
  const _ContentColumn();

  @override
  State<_ContentColumn> createState() => _ContentColumnState();
}

class _ContentColumnState extends State<_ContentColumn> {
  double _notesHeight = _kNotesDefaultHeight;

  @override
  Widget build(BuildContext context) {
    final showNotes = FreenoteScope.of(context).panels.notes;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxNotes = math.max(_kNotesMinHeight, constraints.maxHeight / 2);
        final notes = _notesHeight.clamp(_kNotesMinHeight, maxNotes).toDouble();
        return Column(
          key: const Key('content_column'),
          children: [
            const Expanded(child: CanvasViewport()),
            if (showNotes) ...[
              MouseRegion(
                cursor: SystemMouseCursors.resizeRow,
                child: GestureDetector(
                  key: const Key('notes_divider'),
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: (d) => setState(() {
                    _notesHeight = (notes - d.delta.dy)
                        .clamp(_kNotesMinHeight, maxNotes)
                        .toDouble();
                  }),
                  child: SizedBox(
                    height: _kNotesDividerHeight,
                    child: Center(
                      child: ColoredBox(
                        color: MacosTheme.of(context).dividerColor,
                        child: const SizedBox(
                          height: 1,
                          width: double.infinity,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: notes, child: const NotesPane()),
            ],
          ],
        );
      },
    );
  }
}
