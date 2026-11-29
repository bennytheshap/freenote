import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;
import 'package:macos_ui/macos_ui.dart';

import '../../app/icons.dart';
import '../../canvas/geometry_math.dart';
import '../../document/document_session.dart';
import '../../document/object_commands.dart';
import '../../document/selection.dart';
import 'fields.dart';

/// The Format > Arrange tab: size, position, rotation, flip, z-order, lock,
/// group/ungroup, align and distribute.
class ArrangePanel extends StatefulWidget {
  const ArrangePanel({super.key, required this.session});

  final DocumentSession session;

  @override
  State<ArrangePanel> createState() => _ArrangePanelState();
}

class _ArrangePanelState extends State<ArrangePanel> {
  static const _eps = 1e-4;

  bool? _constrainOverride;
  Set<core.ObjectId> _lastSelectionIds = const {};

  List<core.ObjectLocation> _selectedLocations() {
    final sel = widget.session.selection;
    if (sel is! ObjectSelection || sel.objects.isEmpty) return const [];
    final p = widget.session.presentation;
    return [
      for (final id in sel.objects)
        if (core.locateObject(p, id) case final loc?
            when loc.slide?.id == sel.slide)
          loc,
    ];
  }

  static bool _isLocked(core.ObjectLocation l) =>
      l.object.object.locked || l.ancestors.any((a) => a.object.locked);

  static bool _isEditable(core.ObjectLocation l) =>
      !_isLocked(l) && l.object.object is! core.UnknownObject;

  static List<core.ObjectLocation> _topLevel(List<core.ObjectLocation> locs) {
    final ids = {for (final l in locs) l.object.id};
    return [
      for (final l in locs)
        if (!l.ancestors.any((a) => ids.contains(a.id))) l,
    ];
  }

  bool _defaultConstrain(List<core.ObjectLocation> locs) =>
      locs.isNotEmpty && locs.every((l) => l.object.object is core.ImageObject);

  bool _constrainFor(List<core.ObjectLocation> locs) {
    final ids = {for (final l in locs) l.object.id};
    if (ids.length != _lastSelectionIds.length ||
        !ids.containsAll(_lastSelectionIds)) {
      _lastSelectionIds = ids;
      _constrainOverride = null;
    }
    return _constrainOverride ?? _defaultConstrain(locs);
  }

  static (double?, bool) _commonValue(Iterable<double> values) {
    double? first;
    for (final v in values) {
      if (first == null) {
        first = v;
      } else if ((v - first).abs() > _eps) {
        return (null, true);
      }
    }
    return (first, false);
  }

  static core.Geometry _copyGeometry(
    core.Geometry g, {
    core.Vec2? position,
    core.Size2? size,
    double? rotation,
    bool? flipHorizontal,
    bool? flipVertical,
  }) => core.Geometry(
    position: position ?? g.position,
    size: size ?? g.size,
    rotation: rotation ?? g.rotation,
    flipHorizontal: flipHorizontal ?? g.flipHorizontal,
    flipVertical: flipVertical ?? g.flipVertical,
    positionUnknown: g.positionUnknown,
    sizeUnknown: g.sizeUnknown,
    unknown: g.unknown,
  );

  void _commitWidth(
    List<core.ObjectLocation> movable,
    double width,
    bool constrain,
  ) {
    if (movable.isEmpty || !width.isFinite || width <= 0) return;
    final w = math.max(width, kMinObjectSize);
    final updates = <core.ObjectId, core.Geometry>{};
    for (final l in movable) {
      final g = repairedSize(l.object.object.geometry);
      if (g == null) continue;
      final h = constrain && g.size.width > 0
          ? math.max(g.size.height * (w / g.size.width), kMinObjectSize)
          : g.size.height;
      updates[l.object.id] = _copyGeometry(g, size: (width: w, height: h));
    }
    if (updates.isEmpty) return;
    widget.session.setGeometry(updates, label: 'Resize');
  }

  void _commitHeight(
    List<core.ObjectLocation> movable,
    double height,
    bool constrain,
  ) {
    if (movable.isEmpty || !height.isFinite || height <= 0) return;
    final h = math.max(height, kMinObjectSize);
    final updates = <core.ObjectId, core.Geometry>{};
    for (final l in movable) {
      final g = repairedSize(l.object.object.geometry);
      if (g == null) continue;
      final w = constrain && g.size.height > 0
          ? math.max(g.size.width * (h / g.size.height), kMinObjectSize)
          : g.size.width;
      updates[l.object.id] = _copyGeometry(g, size: (width: w, height: h));
    }
    if (updates.isEmpty) return;
    widget.session.setGeometry(updates, label: 'Resize');
  }

  void _commitPosition(
    List<core.ObjectLocation> movable, {
    double? x,
    double? y,
    required Rect? multiBounds,
  }) {
    if (movable.isEmpty) return;
    final updates = <core.ObjectId, core.Geometry>{};
    if (movable.length == 1 && multiBounds == null) {
      final l = movable.single;
      final g = repairedSize(l.object.object.geometry);
      if (g == null) return;
      updates[l.object.id] = _copyGeometry(
        g,
        position: (x: x ?? g.position.x, y: y ?? g.position.y),
      );
    } else {
      final ref =
          multiBounds ??
          unionBounds([for (final l in movable) l.object.object.geometry]);
      final dx = x == null ? 0.0 : x - ref.left;
      final dy = y == null ? 0.0 : y - ref.top;
      if (dx.abs() < _eps && dy.abs() < _eps) return;
      for (final l in movable) {
        final g = repairedSize(l.object.object.geometry);
        if (g == null) continue;
        updates[l.object.id] = _copyGeometry(
          g,
          position: (x: g.position.x + dx, y: g.position.y + dy),
        );
      }
    }
    if (updates.isEmpty) return;
    widget.session.setGeometry(updates, label: 'Move');
  }

  /// [degrees] in (-180, 180] (400 -> 40), the convention used elsewhere.
  static double _normalized(double degrees) {
    var r = degrees % 360;
    if (r > 180) r -= 360;
    return r == 0 ? 0.0 : r;
  }

  void _commitRotation(List<core.ObjectLocation> movable, double degrees) {
    if (movable.isEmpty || !degrees.isFinite) return;
    final updates = <core.ObjectId, core.Geometry>{};
    for (final l in movable) {
      final g = repairedSize(l.object.object.geometry);
      if (g == null) continue;
      updates[l.object.id] = _copyGeometry(g, rotation: _normalized(degrees));
    }
    if (updates.isEmpty) return;
    widget.session.setGeometry(updates, label: 'Rotate');
  }

  void _nudgeRotation(List<core.ObjectLocation> movable, double delta) {
    if (movable.isEmpty) return;
    final updates = <core.ObjectId, core.Geometry>{};
    for (final l in movable) {
      final g = repairedSize(l.object.object.geometry);
      if (g == null) continue;
      updates[l.object.id] = _copyGeometry(g, rotation: g.rotation + delta);
    }
    if (updates.isEmpty) return;
    widget.session.setGeometry(updates, label: 'Rotate');
  }

  void _flip(List<core.ObjectLocation> flippable, {required bool horizontal}) {
    if (flippable.isEmpty) return;
    final updates = <core.ObjectId, core.Geometry>{};
    for (final l in flippable) {
      final g = repairedSize(l.object.object.geometry);
      if (g == null) continue;
      updates[l.object.id] = _copyGeometry(
        g,
        flipHorizontal: horizontal ? !g.flipHorizontal : g.flipHorizontal,
        flipVertical: horizontal ? g.flipVertical : !g.flipVertical,
      );
    }
    if (updates.isEmpty) return;
    widget.session.setGeometry(updates, label: 'Flip');
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final all = _selectedLocations();
    final top = _topLevel(all);
    final movable = [
      for (final l in top)
        if (_isEditable(l)) l,
    ];
    final canEditGeom = movable.isNotEmpty;
    // Flip has no visual effect on groups (groups paint only children).
    final flippable = [
      for (final l in movable)
        if (l.object.object is! core.Group) l,
    ];
    final canFlip = flippable.isNotEmpty && flippable.length == movable.length;

    final geometries = [for (final l in top) l.object.object.geometry];
    final (widthVal, widthMixed) = _commonValue(
      geometries.map((g) => g.size.width),
    );
    final (heightVal, heightMixed) = _commonValue(
      geometries.map((g) => g.size.height),
    );
    final (rotVal, rotMixed) = _commonValue(geometries.map((g) => g.rotation));

    // X/Y show and move the box of what can move: locked objects stay
    // put, so they must not shift the reference box.
    final placed = [
      for (final l in movable.isNotEmpty ? movable : top)
        l.object.object.geometry,
    ];
    final isMulti = placed.length > 1;
    final multiBounds = isMulti ? unionBounds(placed) : null;
    final posX = isMulti
        ? multiBounds!.left
        : (placed.isEmpty ? null : placed.single.position.x);
    final posY = isMulti
        ? multiBounds!.top
        : (placed.isEmpty ? null : placed.single.position.y);

    final constrain = _constrainFor(top);

    final lockable = [
      for (final l in all)
        if (l.object.object is! core.UnknownObject) l,
    ];
    final bool? lockState;
    if (lockable.isEmpty || lockable.every((l) => !l.object.object.locked)) {
      lockState = false;
    } else if (lockable.every((l) => l.object.object.locked)) {
      lockState = true;
    } else {
      lockState = null;
    }

    final canAlign = movable.length >= 2;
    final canDistribute = movable.length >= 3;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InspectorSection(
            title: 'Size',
            divider: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: InspectorCaptionedField(
                        label: 'Width',
                        field: NumberField(
                          key: const Key('arrange_width'),
                          value: widthVal,
                          mixed: widthMixed,
                          min: kMinObjectSize,
                          max: 100000,
                          decimals: 1,
                          suffix: 'pt',
                          enabled: canEditGeom,
                          rejectNonPositive: true,
                          onCommit: (v) => _commitWidth(movable, v, constrain),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InspectorCaptionedField(
                        label: 'Height',
                        field: NumberField(
                          key: const Key('arrange_height'),
                          value: heightVal,
                          mixed: heightMixed,
                          min: kMinObjectSize,
                          max: 100000,
                          decimals: 1,
                          suffix: 'pt',
                          enabled: canEditGeom,
                          rejectNonPositive: true,
                          onCommit: (v) => _commitHeight(movable, v, constrain),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    MacosCheckbox(
                      key: const Key('arrange_constrain'),
                      value: constrain,
                      onChanged: canEditGeom
                          ? (v) => setState(() => _constrainOverride = v)
                          : null,
                      semanticLabel: 'Constrain proportions',
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: canEditGeom
                          ? () =>
                                setState(() => _constrainOverride = !constrain)
                          : null,
                      child: Text(
                        'Constrain proportions',
                        style: MacosTheme.of(context).typography.caption1,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          InspectorSection(
            title: 'Position',
            child: Row(
              children: [
                Expanded(
                  child: InspectorCaptionedField(
                    label: 'X',
                    field: NumberField(
                      key: const Key('arrange_x'),
                      value: posX,
                      min: -100000,
                      max: 100000,
                      decimals: 1,
                      suffix: 'pt',
                      enabled: canEditGeom,
                      onCommit: (v) => _commitPosition(
                        movable,
                        x: v,
                        multiBounds: multiBounds,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: InspectorCaptionedField(
                    label: 'Y',
                    field: NumberField(
                      key: const Key('arrange_y'),
                      value: posY,
                      min: -100000,
                      max: 100000,
                      decimals: 1,
                      suffix: 'pt',
                      enabled: canEditGeom,
                      onCommit: (v) => _commitPosition(
                        movable,
                        y: v,
                        multiBounds: multiBounds,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          InspectorSection(
            title: 'Rotate',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: NumberField(
                        key: const Key('arrange_rotation'),
                        value: rotVal,
                        mixed: rotMixed,
                        min: -100000,
                        max: 100000,
                        decimals: 1,
                        suffix: '°',
                        enabled: canEditGeom,
                        onCommit: (v) => _commitRotation(movable, v),
                      ),
                    ),
                    const SizedBox(width: 6),
                    PanelButton(
                      key: const Key('arrange_rotate_minus'),
                      tooltip: 'Rotate −1°',
                      padding: const EdgeInsets.all(5),
                      onPressed: canEditGeom
                          ? () => _nudgeRotation(movable, -1)
                          : null,
                      child: const Icon(FreenoteIcons.minus),
                    ),
                    const SizedBox(width: 4),
                    PanelButton(
                      key: const Key('arrange_rotate_plus'),
                      tooltip: 'Rotate +1°',
                      padding: const EdgeInsets.all(5),
                      onPressed: canEditGeom
                          ? () => _nudgeRotation(movable, 1)
                          : null,
                      child: const Icon(FreenoteIcons.plus),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: PanelButton(
                        key: const Key('arrange_flip_h'),
                        tooltip: 'Flip Horizontally',
                        onPressed: canFlip
                            ? () => _flip(flippable, horizontal: true)
                            : null,
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(FreenoteIcons.flipHorizontal),
                            SizedBox(width: 4),
                            Text('Flip H'),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: PanelButton(
                        key: const Key('arrange_flip_v'),
                        tooltip: 'Flip Vertically',
                        onPressed: canFlip
                            ? () => _flip(flippable, horizontal: false)
                            : null,
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(FreenoteIcons.flipVertical),
                            SizedBox(width: 4),
                            Text('Flip V'),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          InspectorSection(
            title: 'Order',
            child: Row(
              children: [
                Expanded(
                  child: PanelButton(
                    key: const Key('arrange_back'),
                    tooltip: 'Send to Back',
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    onPressed: s.canReorder ? s.sendToBack : null,
                    child: const Text('Back'),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: PanelButton(
                    key: const Key('arrange_backward'),
                    tooltip: 'Send Backward',
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    onPressed: s.canReorder ? s.sendBackward : null,
                    child: const Icon(FreenoteIcons.sendBackward),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: PanelButton(
                    key: const Key('arrange_forward'),
                    tooltip: 'Bring Forward',
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    onPressed: s.canReorder ? s.bringForward : null,
                    child: const Icon(FreenoteIcons.bringForward),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: PanelButton(
                    key: const Key('arrange_front'),
                    tooltip: 'Bring to Front',
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    onPressed: s.canReorder ? s.bringToFront : null,
                    child: const Text('Front'),
                  ),
                ),
              ],
            ),
          ),
          InspectorSection(
            title: 'Align & Distribute',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    for (final (key, icon, tip, align) in const [
                      (
                        'arrange_align_left',
                        FreenoteIcons.alignLeft,
                        'Align Left',
                        ObjectAlign.left,
                      ),
                      (
                        'arrange_align_center_h',
                        FreenoteIcons.alignCenterH,
                        'Align Center',
                        ObjectAlign.centerH,
                      ),
                      (
                        'arrange_align_right',
                        FreenoteIcons.alignRight,
                        'Align Right',
                        ObjectAlign.right,
                      ),
                      (
                        'arrange_align_top',
                        FreenoteIcons.alignTop,
                        'Align Top',
                        ObjectAlign.top,
                      ),
                      (
                        'arrange_align_center_v',
                        FreenoteIcons.alignCenterV,
                        'Align Middle',
                        ObjectAlign.centerV,
                      ),
                      (
                        'arrange_align_bottom',
                        FreenoteIcons.alignBottom,
                        'Align Bottom',
                        ObjectAlign.bottom,
                      ),
                    ]) ...[
                      if (align != ObjectAlign.left) const SizedBox(width: 3),
                      Expanded(
                        child: PanelButton(
                          key: Key(key),
                          tooltip: tip,
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          onPressed: canAlign
                              ? () => s.alignSelected(align)
                              : null,
                          child: Icon(icon),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: PanelButton(
                        key: const Key('arrange_distribute_h'),
                        tooltip: 'Distribute Horizontally',
                        onPressed: canDistribute
                            ? () => s.distributeSelected(Axis.horizontal)
                            : null,
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(FreenoteIcons.distributeH),
                            SizedBox(width: 4),
                            Text('Horiz'),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: PanelButton(
                        key: const Key('arrange_distribute_v'),
                        tooltip: 'Distribute Vertically',
                        onPressed: canDistribute
                            ? () => s.distributeSelected(Axis.vertical)
                            : null,
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(FreenoteIcons.distributeV),
                            SizedBox(width: 4),
                            Text('Vert'),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          InspectorSection(
            title: 'Group & Lock',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: PanelButton(
                        key: const Key('arrange_group'),
                        onPressed: s.canGroup ? s.groupSelected : null,
                        child: const Text('Group'),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: PanelButton(
                        key: const Key('arrange_ungroup'),
                        onPressed: s.canUngroup ? s.ungroupSelected : null,
                        child: const Text('Ungroup'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    MacosCheckbox(
                      key: const Key('arrange_lock'),
                      value: lockState,
                      onChanged: lockable.isEmpty
                          ? null
                          : (_) => s.setLocked(lockState != true),
                      semanticLabel: 'Lock',
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: lockable.isEmpty
                          ? null
                          : () => s.setLocked(lockState != true),
                      child: Text(
                        'Lock',
                        style: MacosTheme.of(context).typography.caption1,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
