import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:freenote_core/freenote_core.dart' as core;

import '../document/document_session.dart';
import '../document/selection.dart';
import 'geometry_math.dart';

/// Side of a square resize handle, in screen pixels.
const kHandleSize = 7.0;

/// Diameter of the rotate handle, in screen pixels.
const kRotateHandleSize = 8.0;

/// Distance of the rotate handle above the frame's top centre, in screen
/// pixels, along the frame's own up direction.
const kRotateHandleDistance = 24.0;

/// How close (screen pixels) a press must be to a handle's centre to grab
/// it.
const kHandleHitRadius = 8.0;

/// A grab point on the selection frame: a resize [Handle] or the rotate
/// handle.
sealed class FrameHandle {
  const FrameHandle();
}

final class ResizeHandle extends FrameHandle {
  const ResizeHandle(this.handle);

  final Handle handle;

  @override
  bool operator ==(Object other) =>
      other is ResizeHandle && other.handle == handle;

  @override
  int get hashCode => handle.hashCode;

  @override
  String toString() => 'ResizeHandle(${handle.name})';
}

final class RotateHandle extends FrameHandle {
  const RotateHandle();

  @override
  bool operator ==(Object other) => other is RotateHandle;

  @override
  int get hashCode => (RotateHandle).hashCode;

  @override
  String toString() => 'RotateHandle()';
}

/// Where one handle sits: [center] in slide space, [size] (side or
/// diameter) in slide units, [rotation] that of the frame.
final class HandleSpec {
  const HandleSpec(this.handle, this.center, this.size, this.rotation);

  final FrameHandle handle;
  final Offset center;
  final double size;
  final double rotation;

  @override
  String toString() => 'HandleSpec($handle, $center, $size, $rotation)';
}

/// The frame of an object selection on one slide: the box its handles sit
/// on, and the objects a resize or rotate transforms.
final class SelectionFrame {
  const SelectionFrame({
    required this.slide,
    required this.targets,
    required this.box,
    required this.locked,
    required this.hasUnknown,
  });

  final core.ObjectId slide;

  /// The selected objects not inside another selected object, as stored.
  final List<core.SlideObject> targets;

  /// One target: its own (possibly rotated) geometry, a group's current
  /// stored geometry included. Several: the unrotated union of their
  /// rotated bounds ([boundingGeometry]).
  final core.Geometry box;

  /// A target is effectively locked (it or an enclosing group).
  final bool locked;

  /// A target is an [core.UnknownObject].
  final bool hasUnknown;

  /// Exactly one target: it is resized and rotated as itself.
  bool get single => targets.length == 1;

  /// Whether the frame shows (and responds to) handles.
  bool get hasHandles => !locked && !hasUnknown && isFiniteGeometry(box);
}

/// The frame of [session]'s object selection on [slide], or null when the
/// selection is not an object selection there.
///
/// A rotated group shows its rotation only until a later edit of one of
/// its children refits it (refits reset a group's rotation to 0), after
/// which its frame jumps back to the axis-aligned bounds of its children.
SelectionFrame? selectionFrameFor(
  DocumentSession session,
  core.ObjectId slide,
) {
  final sel = session.selection;
  if (sel is! ObjectSelection || sel.slide != slide) return null;
  final locs = [
    for (final id in sel.objects)
      if (core.locateObject(session.presentation, id) case final l?
          when l.slide?.id == slide)
        l,
  ];
  final ids = {for (final l in locs) l.object.id};
  final top = [
    for (final l in locs)
      if (!l.ancestors.any((a) => ids.contains(a.id))) l,
  ];
  if (top.isEmpty) return null;
  final targets = [for (final l in top) l.object];
  return SelectionFrame(
    slide: slide,
    targets: targets,
    box: targets.length == 1
        ? targets.single.object.geometry
        : boundingGeometry([for (final t in targets) t.object.geometry]),
    locked: top.any(
      (l) => l.object.object.locked || l.ancestors.any((a) => a.object.locked),
    ),
    hasUnknown: targets.any((t) => t.object is core.UnknownObject),
  );
}

/// The geometries to outline for [session]'s object selection on [slide]:
/// every selected visible object (unknown ones included), each taken from
/// [preview] when it has an entry.
List<core.Geometry> selectionOutlines(
  DocumentSession session,
  core.ObjectId slide,
  Map<core.ObjectId, core.Geometry> preview,
) {
  final sel = session.selection;
  if (sel is! ObjectSelection || sel.slide != slide) return const [];
  return [
    for (final id in sel.objects)
      if (core.locateObject(session.presentation, id) case final l?
          when l.slide?.id == slide &&
              l.object.isVisible &&
              l.ancestors.every((a) => a.isVisible))
        preview[id] ?? l.object.object.geometry,
  ];
}

/// Rotates a y-down offset by [degrees] counter-clockwise as seen on screen.
Offset _rotate(Offset d, double degrees) {
  if (degrees == 0) return d;
  final r = degrees * math.pi / 180;
  final c = math.cos(r), s = math.sin(r);
  return Offset(d.dx * c + d.dy * s, -d.dx * s + d.dy * c);
}

/// The nine handles of [frame] at [scale]: the eight resize handles on the
/// corners and edge midpoints (rotated with the frame), then the rotate
/// handle [kRotateHandleDistance] screen pixels beyond the top centre along
/// the frame's up direction. Sizes are constant in screen pixels. Flips
/// are ignored: "up" is always the frame's unflipped top.
List<HandleSpec> handleSpecsFor(core.Geometry frame, double scale) {
  final s = scale.isFinite && scale > 0 ? scale : 1.0;
  final cs = objectCorners(frame);
  Offset mid(int i, int j) => (cs[i] + cs[j]) / 2;
  final at = <Handle, Offset>{
    Handle.topLeft: cs[0],
    Handle.top: mid(0, 1),
    Handle.topRight: cs[1],
    Handle.right: mid(1, 2),
    Handle.bottomRight: cs[2],
    Handle.bottom: mid(2, 3),
    Handle.bottomLeft: cs[3],
    Handle.left: mid(3, 0),
  };
  final up = _rotate(const Offset(0, -1), frame.rotation);
  final rotateAt = mid(0, 1) + up * (kRotateHandleDistance / s);
  return [
    for (final h in Handle.values)
      HandleSpec(ResizeHandle(h), at[h]!, kHandleSize / s, frame.rotation),
    HandleSpec(
      const RotateHandle(),
      rotateAt,
      kRotateHandleSize / s,
      frame.rotation,
    ),
  ];
}

/// The handle of [frame] within [kHandleHitRadius] screen pixels of
/// [slidePoint] at [scale] (the nearest when several are), or null.
///
/// Inside one of [bodies] (the selected objects' boxes) a press grabs a
/// handle only within its drawn square (or circle), so small objects and
/// thin lines can still be pressed to move them; there the edge handles of
/// an axis shorter than two handles on screen are skipped too (they sit
/// on the body's middle).
FrameHandle? handleAtPoint(
  core.Geometry frame,
  Offset slidePoint, {
  required double scale,
  List<core.Geometry> bodies = const [],
}) {
  if (!slidePoint.dx.isFinite || !slidePoint.dy.isFinite) return null;
  final s = scale.isFinite && scale > 0 ? scale : 1.0;
  final inBody = bodies.any(
    (b) => isFiniteGeometry(b) && hitObject(b, slidePoint),
  );
  final short = 2 * kHandleSize / s;
  final radius = kHandleHitRadius / s;
  FrameHandle? best;
  var bestD = double.infinity;
  for (final h in handleSpecsFor(frame, s)) {
    final v = slidePoint - h.center;
    final d = v.distance;
    if (d > radius || d >= bestD) continue;
    if (inBody) {
      switch (h.handle) {
        case RotateHandle():
          if (d > h.size / 2) continue;
        case ResizeHandle(handle: final which):
          final skip = switch (which) {
            Handle.top || Handle.bottom => frame.size.height < short,
            Handle.left || Handle.right => frame.size.width < short,
            _ => false,
          };
          final local = _rotate(v, -h.rotation);
          if (skip ||
              local.dx.abs() > h.size / 2 ||
              local.dy.abs() > h.size / 2) {
            continue;
          }
      }
    }
    best = h.handle;
    bestD = d;
  }
  return best;
}

/// The axis a resize handle drags along, as degrees counter-clockwise from
/// the slide's x axis, accounting for the frame's [rotation], rounded to
/// the nearest of 0, 45, 90 and 135.
int resizeAxis(Handle h, double rotation) {
  final base = switch (h) {
    Handle.right || Handle.left => 0,
    Handle.topRight || Handle.bottomLeft => 45,
    Handle.top || Handle.bottom => 90,
    Handle.topLeft || Handle.bottomRight => 135,
  };
  final r = rotation.isFinite ? rotation : 0.0;
  final a = ((base + r) / 45).round() * 45;
  return a % 180;
}
