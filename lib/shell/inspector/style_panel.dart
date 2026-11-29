import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;
import 'package:macos_ui/macos_ui.dart';

import '../../document/document_session.dart';
import '../../document/object_commands.dart';
import '../../document/selection.dart';
import 'fields.dart';

enum _FillKind { none, color, gradient, image }

enum _BorderKind { none, line }

/// The Format > Style tab: fill, border, shadow and opacity.
///
/// Style edits always target the selected objects (even while a text editor is
/// open), silently skip objects that do not support a property, never write
/// [core.UnknownObject], and preserve `unknown` keys on replaced values.
class StylePanel extends StatefulWidget {
  const StylePanel({super.key, required this.session});

  final DocumentSession session;

  @override
  State<StylePanel> createState() => _StylePanelState();
}

class _StylePanelState extends State<StylePanel> {
  static const _eps = 1e-4;
  static final _defaultFillColor = kNewShapeColor;
  static final _defaultGradientStart = core.Color(0.18, 0.49, 0.96, 1);
  static final _defaultGradientEnd = core.Color(0.08, 0.24, 0.62, 1);
  static final _defaultStroke = core.Stroke(
    color: core.Color(0, 0, 0, 1),
    width: 2,
    pattern: core.StrokePattern.solid,
  );
  static final _defaultShadow = core.Shadow(
    offset: 4,
    blur: 8,
    opacity: 0.35,
    angle: 270,
    color: core.Color(0, 0, 0, 1),
  );

  /// Remembers the last non-none shadow per object id so toggling off → on
  /// restores previous values.
  final Map<core.ObjectId, core.Shadow> _rememberedShadows = {};

  /// The opacity (percent) shown by the slider while it is being dragged;
  /// committed once when the pointer is released or cancelled.
  double? _opacityDrag;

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

  static core.Fill? _fillOf(core.CanvasObject o) => switch (o) {
    core.Textbox(:final fill) => fill,
    core.ShapeObject(:final fill) => fill,
    _ => null,
  };

  static bool _supportsFill(core.CanvasObject o) =>
      o is core.Textbox || o is core.ShapeObject;

  static core.Stroke? _strokeOf(core.CanvasObject o) => switch (o) {
    core.Textbox(:final stroke) => stroke,
    core.ShapeObject(:final stroke) => stroke,
    core.ImageObject(:final stroke) => stroke,
    _ => null,
  };

  static bool _supportsStroke(core.CanvasObject o) =>
      o is core.Textbox || o is core.ShapeObject || o is core.ImageObject;

  static core.Shadow? _shadowOf(core.CanvasObject o) => switch (o) {
    core.ShapeObject(:final shadow) => shadow,
    core.ImageObject(:final shadow) => shadow,
    _ => null,
  };

  static bool _supportsShadow(core.CanvasObject o) =>
      o is core.ShapeObject || o is core.ImageObject;

  static _FillKind _kindOfFill(core.Fill? f) => switch (f) {
    null => _FillKind.none,
    core.ColorFill() => _FillKind.color,
    core.GradientFill() => _FillKind.gradient,
    core.ImageFill() => _FillKind.image,
  };

  static (T?, bool) _common<T>(Iterable<T> items) {
    T? first;
    var hasFirst = false;
    for (final v in items) {
      if (!hasFirst) {
        first = v;
        hasFirst = true;
      } else if (v != first) {
        return (null, true);
      }
    }
    return (first, false);
  }

  static (double?, bool) _commonDouble(Iterable<double> items) {
    double? first;
    for (final v in items) {
      if (first == null) {
        first = v;
      } else if ((v - first).abs() > _eps) {
        return (null, true);
      }
    }
    return (first, false);
  }

  static core.Color _withColorUnknown(core.Color c, core.Color? previous) =>
      previous == null || previous.unknown.isEmpty
      ? c
      : core.Color(c.red, c.green, c.blue, c.alpha, unknown: previous.unknown);

  // ------------------------------------------------------------------- Fill

  void _setFillKind(Set<core.ObjectId> ids, _FillKind kind) {
    widget.session.setProps('Change Fill', ids, (so) {
      if (!_supportsFill(so.object)) return const {};
      final cur = _fillOf(so.object);
      switch (kind) {
        case _FillKind.none:
          return const {core.Prop.fill: null};
        case _FillKind.color:
          final c = switch (cur) {
            core.ColorFill(:final color) => color,
            core.GradientFill(:final stops) when stops.isNotEmpty =>
              stops.first.color,
            _ => _defaultFillColor,
          };
          return {core.Prop.fill: core.ColorFill(c).toJson()};
        case _FillKind.gradient:
          if (cur is core.GradientFill && cur.stops.length >= 2) {
            return const {};
          }
          final start = switch (cur) {
            core.ColorFill(:final color) => color,
            core.GradientFill(:final stops) when stops.isNotEmpty =>
              stops.first.color,
            _ => _defaultGradientStart,
          };
          final end = _defaultGradientEnd;
          final g = core.GradientFill(
            [core.GradientStop(0, start), core.GradientStop(1, end)],
            90,
            unknown: cur is core.GradientFill ? cur.unknown : const {},
          );
          return {core.Prop.fill: g.toJson()};
        case _FillKind.image:
          return const {};
      }
    });
  }

  void _setFillColor(Set<core.ObjectId> ids, core.Color color) {
    widget.session.setProps('Change Fill', ids, (so) {
      if (!_supportsFill(so.object)) return const {};
      final cur = _fillOf(so.object);
      final prevColor = cur is core.ColorFill ? cur.color : null;
      return {
        core.Prop.fill: core.ColorFill(_withColorUnknown(color, prevColor))
            .toJson(),
      };
    });
  }

  void _updateGradient(
    Set<core.ObjectId> ids, {
    core.Color? startColor,
    core.Color? endColor,
    double? angle,
  }) {
    widget.session.setProps('Change Fill', ids, (so) {
      if (!_supportsFill(so.object)) return const {};
      final cur = _fillOf(so.object);
      final g = cur is core.GradientFill ? cur : null;
      final oldStart = g != null && g.stops.isNotEmpty
          ? g.stops.first
          : core.GradientStop(0, _defaultGradientStart);
      final oldEnd = g != null && g.stops.length >= 2
          ? g.stops.last
          : core.GradientStop(1, _defaultGradientEnd);
      // Keep every stop (an imported gradient may have more than two) and
      // its position; only the first and last colours are edited here.
      final stops = g != null && g.stops.length >= 2
          ? [...g.stops]
          : [oldStart, oldEnd];
      if (startColor != null) {
        stops[0] = core.GradientStop(
          oldStart.fraction,
          _withColorUnknown(startColor, oldStart.color),
          unknown: oldStart.unknown,
        );
      }
      if (endColor != null) {
        stops[stops.length - 1] = core.GradientStop(
          oldEnd.fraction,
          _withColorUnknown(endColor, oldEnd.color),
          unknown: oldEnd.unknown,
        );
      }
      final next = core.GradientFill(
        stops,
        angle ?? g?.angle ?? 90,
        unknown: g?.unknown ?? const {},
      );
      return {core.Prop.fill: next.toJson()};
    });
  }

  // ----------------------------------------------------------------- Border

  void _setBorderKind(Set<core.ObjectId> ids, _BorderKind kind) {
    widget.session.setProps('Change Border', ids, (so) {
      if (!_supportsStroke(so.object)) return const {};
      switch (kind) {
        case _BorderKind.none:
          return {core.Prop.stroke: core.Stroke.empty().toJson()};
        case _BorderKind.line:
          final cur = _strokeOf(so.object);
          if (cur != null && !cur.isEmpty) return const {};
          return {core.Prop.stroke: _defaultStroke.toJson()};
      }
    });
  }

  void _updateBorder(
    Set<core.ObjectId> ids, {
    core.Color? color,
    double? width,
    core.StrokePattern? pattern,
  }) {
    widget.session.setProps('Change Border', ids, (so) {
      if (!_supportsStroke(so.object)) return const {};
      final cur = _strokeOf(so.object);
      final base = cur != null && !cur.isEmpty ? cur : _defaultStroke;
      final next = core.Stroke(
        color: color == null
            ? base.color!
            : _withColorUnknown(color, base.color),
        width: (width ?? base.width).clamp(0.25, 100.0),
        pattern: pattern ?? base.pattern,
        unknown: base.unknown,
      );
      return {core.Prop.stroke: next.toJson()};
    });
  }

  // ----------------------------------------------------------------- Shadow

  void _toggleShadow(List<core.ObjectLocation> shadowTargets, bool enable) {
    final ids = {for (final l in shadowTargets) l.object.id};
    if (!enable) {
      for (final l in shadowTargets) {
        final sh = _shadowOf(l.object.object);
        if (sh != null && !sh.isNone) {
          _rememberedShadows[l.object.id] = sh;
        }
      }
    }
    widget.session.setProps('Change Shadow', ids, (so) {
      if (!_supportsShadow(so.object)) return const {};
      if (!enable) {
        return {core.Prop.shadow: core.Shadow.none().toJson()};
      }
      final cur = _shadowOf(so.object);
      if (cur != null && !cur.isNone) return const {};
      final restored = _rememberedShadows[so.id] ?? _defaultShadow;
      return {core.Prop.shadow: restored.toJson()};
    });
  }

  void _updateShadow(
    Set<core.ObjectId> ids, {
    core.Color? color,
    double? blur,
    double? offset,
    double? angle,
    double? opacity,
  }) {
    widget.session.setProps('Change Shadow', ids, (so) {
      if (!_supportsShadow(so.object)) return const {};
      final cur = _shadowOf(so.object);
      final base = cur != null && !cur.isNone
          ? cur
          : (_rememberedShadows[so.id] ?? _defaultShadow);
      final next = core.Shadow(
        offset: (offset ?? base.offset).clamp(0.0, 100.0),
        blur: (blur ?? base.blur).clamp(0.0, 100.0),
        opacity: (opacity ?? base.opacity).clamp(0.0, 1.0),
        angle: angle ?? base.angle,
        color: color == null
            ? base.color!
            : _withColorUnknown(color, base.color),
        unknown: base.unknown,
      );
      _rememberedShadows[so.id] = next;
      return {core.Prop.shadow: next.toJson()};
    });
  }

  // ---------------------------------------------------------------- Opacity

  void _setOpacity(Set<core.ObjectId> ids, double percent) {
    final clamped = (percent / 100.0).clamp(0.0, 1.0);
    widget.session.setProps('Change Opacity', ids, (so) {
      if (so.object is core.UnknownObject) return const {};
      return {core.Prop.opacity: clamped};
    });
  }

  /// Commits the dragged opacity as ONE edit. Deferred to a microtask: the
  /// slider's tap recognizer reports a click's value only after this
  /// listener has seen the pointer go up.
  void _endOpacityDrag(Set<core.ObjectId> ids) {
    scheduleMicrotask(() {
      final v = _opacityDrag;
      if (!mounted || v == null) return;
      setState(() => _opacityDrag = null);
      _setOpacity(ids, v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final all = _selectedLocations();
    final known = [
      for (final l in all)
        if (l.object.object is! core.UnknownObject) l,
    ];
    final editableIds = {
      for (final l in all)
        if (_isEditable(l)) l.object.id,
    };
    final canEdit = editableIds.isNotEmpty;

    final fillTargets = [
      for (final l in known)
        if (_supportsFill(l.object.object)) l,
    ];
    final borderTargets = [
      for (final l in known)
        if (_supportsStroke(l.object.object)) l,
    ];
    final shadowTargets = [
      for (final l in known)
        if (_supportsShadow(l.object.object)) l,
    ];

    final (opacityVal, opacityMixed) = _commonDouble(
      known.map((l) => l.object.object.opacity * 100.0),
    );

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (fillTargets.isNotEmpty)
            _buildFillSection(context, fillTargets, editableIds, canEdit),
          if (borderTargets.isNotEmpty)
            _buildBorderSection(
              context,
              borderTargets,
              editableIds,
              canEdit,
              divider: fillTargets.isNotEmpty,
            ),
          if (shadowTargets.isNotEmpty)
            _buildShadowSection(
              context,
              shadowTargets,
              editableIds,
              canEdit,
              divider: fillTargets.isNotEmpty || borderTargets.isNotEmpty,
            ),
          if (known.isNotEmpty)
            InspectorSection(
              title: 'Opacity',
              divider:
                  fillTargets.isNotEmpty ||
                  borderTargets.isNotEmpty ||
                  shadowTargets.isNotEmpty,
              child: Row(
                children: [
                  Expanded(
                    child: IgnorePointer(
                      ignoring: !canEdit,
                      child: Opacity(
                        opacity: canEdit ? 1.0 : 0.45,
                        child: Listener(
                          onPointerUp: (_) => _endOpacityDrag(editableIds),
                          onPointerCancel: (_) => _endOpacityDrag(editableIds),
                          child: MacosSlider(
                            key: const Key('style_opacity_slider'),
                            value: (_opacityDrag ?? opacityVal ?? 100.0).clamp(
                              0.0,
                              100.0,
                            ),
                            min: 0,
                            max: 100,
                            onChanged: (v) => setState(() => _opacityDrag = v),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 62,
                    child: NumberField(
                      key: const Key('style_opacity_field'),
                      value: opacityVal,
                      mixed: opacityMixed,
                      min: 0,
                      max: 100,
                      decimals: 0,
                      suffix: '%',
                      enabled: canEdit,
                      onCommit: (v) => _setOpacity(editableIds, v),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFillSection(
    BuildContext context,
    List<core.ObjectLocation> targets,
    Set<core.ObjectId> editableIds,
    bool canEdit,
  ) {
    final fills = [for (final l in targets) _fillOf(l.object.object)];
    final (kind, _) = _common(fills.map(_kindOfFill));
    final hasImage = fills.any((f) => f is core.ImageFill);

    Widget? details;
    if (kind == _FillKind.color) {
      final (colorVal, colorMixed) = _common(
        fills.map((f) => (f as core.ColorFill).color),
      );
      details = Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Color',
                style: MacosTheme.of(context).typography.caption1,
              ),
            ),
            ColorField(
              key: const Key('style_fill_color'),
              color: colorVal,
              mixed: colorMixed,
              enabled: canEdit,
              onChanged: (c) => _setFillColor(editableIds, c),
            ),
          ],
        ),
      );
    } else if (kind == _FillKind.gradient) {
      final grads = [for (final f in fills) f as core.GradientFill];
      final (startVal, startMixed) = _common(
        grads.map(
          (g) =>
              g.stops.isNotEmpty ? g.stops.first.color : _defaultGradientStart,
        ),
      );
      final (endVal, endMixed) = _common(
        grads.map(
          (g) => g.stops.length >= 2 ? g.stops.last.color : _defaultGradientEnd,
        ),
      );
      final (angleVal, angleMixed) = _commonDouble(grads.map((g) => g.angle));
      details = Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Colors',
                    style: MacosTheme.of(context).typography.caption1,
                  ),
                ),
                ColorField(
                  key: const Key('style_gradient_start'),
                  color: startVal,
                  mixed: startMixed,
                  enabled: canEdit,
                  onChanged: (c) => _updateGradient(editableIds, startColor: c),
                ),
                const SizedBox(width: 6),
                ColorField(
                  key: const Key('style_gradient_end'),
                  color: endVal,
                  mixed: endMixed,
                  enabled: canEdit,
                  onChanged: (c) => _updateGradient(editableIds, endColor: c),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Angle',
                    style: MacosTheme.of(context).typography.caption1,
                  ),
                ),
                SizedBox(
                  width: 84,
                  child: NumberField(
                    key: const Key('style_gradient_angle'),
                    value: angleVal,
                    mixed: angleMixed,
                    min: -360,
                    max: 360,
                    decimals: 0,
                    suffix: '°',
                    enabled: canEdit,
                    onCommit: (v) => _updateGradient(editableIds, angle: v),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return InspectorSection(
      title: 'Fill',
      divider: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: MacosPopupButton<_FillKind>(
              key: const Key('style_fill_type'),
              value: kind,
              hint: const Text('Mixed'),
              onChanged: canEdit
                  ? (v) => v == null ? null : _setFillKind(editableIds, v)
                  : null,
              items: [
                const MacosPopupMenuItem(
                  value: _FillKind.none,
                  child: Text('None'),
                ),
                const MacosPopupMenuItem(
                  value: _FillKind.color,
                  child: Text('Color'),
                ),
                const MacosPopupMenuItem(
                  value: _FillKind.gradient,
                  child: Text('Gradient'),
                ),
                if (hasImage)
                  const MacosPopupMenuItem(
                    value: _FillKind.image,
                    child: Text('Image'),
                  ),
              ],
            ),
          ),
          ?details,
        ],
      ),
    );
  }

  Widget _buildBorderSection(
    BuildContext context,
    List<core.ObjectLocation> targets,
    Set<core.ObjectId> editableIds,
    bool canEdit, {
    required bool divider,
  }) {
    final strokes = [for (final l in targets) _strokeOf(l.object.object)];
    final (kind, _) = _common(
      strokes.map(
        (s) => s == null || s.isEmpty ? _BorderKind.none : _BorderKind.line,
      ),
    );
    final active = [
      for (final s in strokes)
        if (s != null && !s.isEmpty) s,
    ];
    final (colorVal, colorMixed) = _common(active.map((s) => s.color!));
    final (widthVal, widthMixed) = _commonDouble(active.map((s) => s.width));
    final (patternVal, _) = _common(active.map((s) => s.pattern));

    return InspectorSection(
      title: 'Border',
      divider: divider,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: MacosPopupButton<_BorderKind>(
              key: const Key('style_border_type'),
              value: kind,
              hint: const Text('Mixed'),
              onChanged: canEdit
                  ? (v) => v == null ? null : _setBorderKind(editableIds, v)
                  : null,
              items: const [
                MacosPopupMenuItem(
                  value: _BorderKind.none,
                  child: Text('None'),
                ),
                MacosPopupMenuItem(
                  value: _BorderKind.line,
                  child: Text('Line'),
                ),
              ],
            ),
          ),
          if (kind == _BorderKind.line) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                ColorField(
                  key: const Key('style_border_color'),
                  color: colorVal,
                  mixed: colorMixed,
                  enabled: canEdit,
                  onChanged: (c) => _updateBorder(editableIds, color: c),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: NumberField(
                    key: const Key('style_border_width'),
                    value: widthVal,
                    mixed: widthMixed,
                    min: 0.25,
                    max: 100,
                    decimals: 2,
                    suffix: 'pt',
                    enabled: canEdit,
                    onCommit: (v) => _updateBorder(editableIds, width: v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: MacosPopupButton<core.StrokePattern>(
                key: const Key('style_border_pattern'),
                value: patternVal,
                hint: const Text('Mixed'),
                onChanged: canEdit
                    ? (v) => v == null
                          ? null
                          : _updateBorder(editableIds, pattern: v)
                    : null,
                items: const [
                  MacosPopupMenuItem(
                    value: core.StrokePattern.solid,
                    child: Text('Solid'),
                  ),
                  MacosPopupMenuItem(
                    value: core.StrokePattern.dash,
                    child: Text('Dashed'),
                  ),
                  MacosPopupMenuItem(
                    value: core.StrokePattern.dot,
                    child: Text('Dotted'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildShadowSection(
    BuildContext context,
    List<core.ObjectLocation> targets,
    Set<core.ObjectId> editableIds,
    bool canEdit, {
    required bool divider,
  }) {
    final shadows = [for (final l in targets) _shadowOf(l.object.object)];
    final onStates = [for (final sh in shadows) sh != null && !sh.isNone];
    final bool? checkState;
    if (onStates.every((v) => !v)) {
      checkState = false;
    } else if (onStates.every((v) => v)) {
      checkState = true;
    } else {
      checkState = null;
    }

    final active = [
      for (final sh in shadows)
        if (sh != null && !sh.isNone) sh,
    ];
    final (colorVal, colorMixed) = _common(active.map((s) => s.color!));
    final (blurVal, blurMixed) = _commonDouble(active.map((s) => s.blur));
    final (offsetVal, offsetMixed) = _commonDouble(active.map((s) => s.offset));
    final (angleVal, angleMixed) = _commonDouble(active.map((s) => s.angle));
    final (opVal, opMixed) = _commonDouble(
      active.map((s) => s.opacity * 100.0),
    );

    return InspectorSection(
      title: 'Shadow',
      divider: divider,
      trailing: MacosCheckbox(
        key: const Key('style_shadow_toggle'),
        value: checkState,
        onChanged: canEdit
            ? (_) => _toggleShadow(targets, checkState != true)
            : null,
        semanticLabel: 'Shadow',
      ),
      child: checkState == true
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Color',
                        style: MacosTheme.of(context).typography.caption1,
                      ),
                    ),
                    ColorField(
                      key: const Key('style_shadow_color'),
                      color: colorVal,
                      mixed: colorMixed,
                      enabled: canEdit,
                      onChanged: (c) => _updateShadow(editableIds, color: c),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: InspectorCaptionedField(
                        label: 'Blur',
                        field: NumberField(
                          key: const Key('style_shadow_blur'),
                          value: blurVal,
                          mixed: blurMixed,
                          min: 0,
                          max: 100,
                          decimals: 1,
                          suffix: 'pt',
                          enabled: canEdit,
                          onCommit: (v) => _updateShadow(editableIds, blur: v),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InspectorCaptionedField(
                        label: 'Offset',
                        field: NumberField(
                          key: const Key('style_shadow_offset'),
                          value: offsetVal,
                          mixed: offsetMixed,
                          min: 0,
                          max: 100,
                          decimals: 1,
                          suffix: 'pt',
                          enabled: canEdit,
                          onCommit: (v) =>
                              _updateShadow(editableIds, offset: v),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: InspectorCaptionedField(
                        label: 'Angle',
                        field: NumberField(
                          key: const Key('style_shadow_angle'),
                          value: angleVal,
                          mixed: angleMixed,
                          min: 0,
                          max: 360,
                          decimals: 0,
                          suffix: '°',
                          enabled: canEdit,
                          onCommit: (v) => _updateShadow(editableIds, angle: v),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InspectorCaptionedField(
                        label: 'Opacity',
                        field: NumberField(
                          key: const Key('style_shadow_opacity'),
                          value: opVal,
                          mixed: opMixed,
                          min: 0,
                          max: 100,
                          decimals: 0,
                          suffix: '%',
                          enabled: canEdit,
                          onCommit: (v) =>
                              _updateShadow(editableIds, opacity: v / 100.0),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            )
          : const SizedBox.shrink(),
    );
  }
}
