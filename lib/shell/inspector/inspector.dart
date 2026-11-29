import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;
import 'package:macos_ui/macos_ui.dart';

import '../../app/app_state.dart';
import '../../app/scope.dart';
import '../../document/selection.dart';
import 'arrange_panel.dart';
import 'document_inspector.dart';
import 'image_panel.dart';
import 'slide_inspector.dart';
import 'style_panel.dart';
import 'text_panel.dart';

/// What the Format inspector is formatting.
enum InspectorContext { none, slide, text, shape, image, multiple }

/// The inspector context for selection [s] in [p].
///
/// One object maps by its type (a group, and an object of a newer version
/// this build cannot format, as `shape` and `none` respectively); several
/// objects are `multiple`. A selection that no longer resolves in [p] is
/// `none`.
InspectorContext inspectorContextFor(Selection s, core.Presentation p) {
  switch (s) {
    case NoSelection():
      return InspectorContext.none;
    case SlideSelection():
      return InspectorContext.slide;
    case ObjectSelection(:final slide, :final objects):
      if (objects.isEmpty) return InspectorContext.none;
      if (objects.length > 1) return InspectorContext.multiple;
      final slides = p.slides.where((x) => x.id == slide);
      if (slides.isEmpty) return InspectorContext.none;
      final found = _find(slides.first.contents, objects.single);
      return switch (found?.object) {
        core.Textbox() => InspectorContext.text,
        core.ShapeObject() || core.Group() => InspectorContext.shape,
        core.ImageObject() => InspectorContext.image,
        core.UnknownObject() || null => InspectorContext.none,
      };
  }
}

core.SlideObject? _find(List<core.SlideObject> objects, core.ObjectId id) {
  for (final o in objects) {
    if (o.id == id) return o;
    final inner = o.object;
    if (inner is core.Group) {
      final hit = _find(inner.children, id);
      if (hit != null) return hit;
    }
  }
  return null;
}

/// Keynote's Format tab names for [c].
List<String> formatTabsFor(InspectorContext c) => switch (c) {
  InspectorContext.slide => const ['Slide'],
  InspectorContext.text => const ['Style', 'Text', 'Arrange'],
  InspectorContext.shape => const ['Style', 'Text', 'Arrange'],
  InspectorContext.image => const ['Style', 'Image', 'Arrange'],
  InspectorContext.multiple => const ['Style', 'Arrange'],
  InspectorContext.none => const [],
};

const _kAnimateHint =
    'Select an object to add an animation, or select a slide to add a '
    'transition.';

/// The right-hand inspector: a segmented tab bar for the current mode
/// (Format, Animate or Document) over the active tab's body.
class Inspector extends StatelessWidget {
  const Inspector({super.key = const Key('inspector')});

  @override
  Widget build(BuildContext context) {
    final app = FreenoteScope.of(context);
    final session = app.session;
    switch (app.panels.mode) {
      case InspectorMode.format:
        final c = session == null
            ? InspectorContext.none
            : inspectorContextFor(session.selection, session.presentation);
        final tabs = formatTabsFor(c);
        if (tabs.isEmpty) return const _Hint('Nothing selected.');
        return _TabbedPanel(
          tabs: tabs,
          bodyFor: (tab) => switch (tab) {
            'Slide' when session != null => SlideInspector(session: session),
            'Style' when session != null => StylePanel(session: session),
            'Text' when session != null => TextPanel(
              session: session,
              app: app,
            ),
            'Image' when session != null => ImagePanel(session: session),
            'Arrange' when session != null => ArrangePanel(session: session),
            _ => _Hint(tab),
          },
        );
      case InspectorMode.animate:
        return _TabbedPanel(
          tabs: const ['Animate'],
          bodyFor: (_) => const _Hint(_kAnimateHint),
        );
      case InspectorMode.document:
        return _TabbedPanel(
          tabs: const ['Document'],
          bodyFor: (_) => session == null
              ? const _Hint('No document.')
              : DocumentInspector(session: session),
        );
    }
  }
}

/// A segmented tab bar over the selected tab's body. The selected tab is
/// kept by name, so it survives tab lists that still contain it and falls
/// back to the first tab when they do not.
class _TabbedPanel extends StatefulWidget {
  const _TabbedPanel({required this.tabs, required this.bodyFor});

  final List<String> tabs;
  final Widget Function(String tab) bodyFor;

  @override
  State<_TabbedPanel> createState() => _TabbedPanelState();
}

class _TabbedPanelState extends State<_TabbedPanel> {
  late MacosTabController _controller;
  late String _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.tabs.first;
    _controller = _makeController();
  }

  MacosTabController _makeController() {
    final i = widget.tabs.indexOf(_selected);
    return MacosTabController(
      initialIndex: i < 0 ? 0 : i,
      length: widget.tabs.length,
    )..addListener(_onTab);
  }

  void _onTab() => setState(() => _selected = widget.tabs[_controller.index]);

  @override
  void didUpdateWidget(_TabbedPanel old) {
    super.didUpdateWidget(old);
    if (listEquals(old.tabs, widget.tabs)) return;
    if (!widget.tabs.contains(_selected)) _selected = widget.tabs.first;
    _controller.dispose();
    _controller = _makeController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          // Scales down rather than overflow if the labels are wide.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: MacosSegmentedControl(
              tabs: [for (final t in widget.tabs) MacosTab(label: t)],
              controller: _controller,
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: widget.bodyFor(_selected),
          ),
        ),
      ],
    );
  }
}

/// A line of secondary text standing in for a panel.
class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Text(
        text,
        style: MacosTheme.of(context).typography.callout
            .copyWith(color: MacosColors.secondaryLabelColor),
      ),
    );
  }
}
