import 'dart:math' as math;
import 'dart:ui';

import 'package:freenote_core/freenote_core.dart' as core;

/// The eight resize handles of a selection box.
enum Handle {
  topLeft,
  top,
  topRight,
  right,
  bottomRight,
  bottom,
  bottomLeft,
  left,
}

/// Smallest width or height, in points, a resize or sanitise will produce.
const kMinObjectSize = 4.0;

const _deg = math.pi / 180;

/// Normalises [degrees] to the range (-180, 180].
double _normalizeDegrees(double degrees) {
  var r = degrees % 360; // Dart's % is never negative.
  if (r > 180) r -= 360;
  return r;
}

/// Rotates a y-down offset by [degrees] counter-clockwise as seen on screen.
Offset _rotate(Offset d, double degrees) {
  if (degrees == 0) return d;
  final c = math.cos(degrees * _deg), s = math.sin(degrees * _deg);
  return Offset(d.dx * c + d.dy * s, -d.dx * s + d.dy * c);
}

/// The slide-space centre of [g] (rotation and flips do not move it).
Offset objectCenter(core.Geometry g) =>
    Offset(g.position.x + g.size.width / 2, g.position.y + g.size.height / 2);

/// Corners (top-left, top-right, bottom-right, bottom-left of the unrotated
/// box) after rotating counter-clockwise about the centre.
List<Offset> objectCorners(core.Geometry g) {
  final c = objectCenter(g);
  final hw = g.size.width / 2, hh = g.size.height / 2;
  return [
    c + _rotate(Offset(-hw, -hh), g.rotation),
    c + _rotate(Offset(hw, -hh), g.rotation),
    c + _rotate(Offset(hw, hh), g.rotation),
    c + _rotate(Offset(-hw, hh), g.rotation),
  ];
}

/// Axis-aligned slide-space bounds of the rotated box.
Rect rotatedBounds(core.Geometry g) {
  final cs = objectCorners(g);
  var l = cs[0].dx, r = l, t = cs[0].dy, b = t;
  for (final p in cs) {
    l = math.min(l, p.dx);
    r = math.max(r, p.dx);
    t = math.min(t, p.dy);
    b = math.max(b, p.dy);
  }
  return Rect.fromLTRB(l, t, r, b);
}

/// Union of the rotated bounds of [gs]; [Rect.zero] when empty.
Rect unionBounds(Iterable<core.Geometry> gs) {
  Rect? out;
  for (final g in gs) {
    final r = rotatedBounds(g);
    out = out == null ? r : out.expandToInclude(r);
  }
  return out ?? Rect.zero;
}

/// Maps a slide point into the object's own unrotated frame (origin at its
/// top-left).
Offset toObjectSpace(core.Geometry g, Offset slidePoint) {
  final local = _rotate(slidePoint - objectCenter(g), -g.rotation);
  return Offset(local.dx + g.size.width / 2, local.dy + g.size.height / 2);
}

/// Whether [slidePoint] lies in the rotated box grown by [tolerance] points.
bool hitObject(core.Geometry g, Offset slidePoint, {double tolerance = 0}) {
  final p = toObjectSpace(g, slidePoint);
  return p.dx >= -tolerance &&
      p.dx <= g.size.width + tolerance &&
      p.dy >= -tolerance &&
      p.dy <= g.size.height + tolerance;
}

/// A copy of [g] with the given fields replaced; keeps flips and unknown keys.
core.Geometry _with(
  core.Geometry g, {
  core.Vec2? position,
  core.Size2? size,
  double? rotation,
}) => core.Geometry(
  position: position ?? g.position,
  size: size ?? g.size,
  rotation: rotation ?? g.rotation,
  flipHorizontal: g.flipHorizontal,
  flipVertical: g.flipVertical,
  positionUnknown: g.positionUnknown,
  sizeUnknown: g.sizeUnknown,
  unknown: g.unknown,
);

/// Resizes along the object's own axes, holding the opposite edge/corner (or
/// the centre with [fromCenter]) fixed in slide space; never below
/// [kMinObjectSize], never flipping.
core.Geometry resizeByHandle(
  core.Geometry g,
  Handle h,
  Offset slideDelta, {
  bool keepAspect = false,
  bool fromCenter = false,
}) {
  final w = g.size.width, ht = g.size.height;
  final hx = switch (h) {
    Handle.topLeft || Handle.left || Handle.bottomLeft => -1,
    Handle.topRight || Handle.right || Handle.bottomRight => 1,
    _ => 0,
  };
  final hy = switch (h) {
    Handle.topLeft || Handle.top || Handle.topRight => -1,
    Handle.bottomLeft || Handle.bottom || Handle.bottomRight => 1,
    _ => 0,
  };
  final safe = slideDelta.dx.isFinite && slideDelta.dy.isFinite
      ? slideDelta
      : Offset.zero;
  final d = _rotate(safe, -g.rotation);
  final grow = fromCenter ? 2.0 : 1.0;
  var nw = w + hx * d.dx * grow;
  var nh = ht + hy * d.dy * grow;
  if (keepAspect && hx != 0 && hy != 0 && w > 0 && ht > 0) {
    final s = math.max(
      math.max(nw / w, nh / ht),
      math.max(kMinObjectSize / w, kMinObjectSize / ht),
    );
    nw = w * s;
    nh = ht * s;
  }
  nw = math.max(nw, kMinObjectSize);
  nh = math.max(nh, kMinObjectSize);
  // Anchor and new centre, in the old object frame relative to the old centre.
  final ax = fromCenter ? 0.0 : -hx * w / 2;
  final ay = fromCenter ? 0.0 : -hy * ht / 2;
  final local = Offset(
    fromCenter ? 0 : ax + hx * nw / 2,
    fromCenter ? 0 : ay + hy * nh / 2,
  );
  final c = objectCenter(g) + _rotate(local, g.rotation);
  return _with(
    g,
    position: (x: c.dx - nw / 2, y: c.dy - nh / 2),
    size: (width: nw, height: nh),
  );
}

/// Degrees counter-clockwise (0 = straight above the centre), in (-180, 180];
/// [snap] rounds to the nearest 15 degrees.
double rotationFromPointer(
  core.Geometry g,
  Offset slidePoint, {
  bool snap = false,
}) {
  final v = slidePoint - objectCenter(g);
  if (!v.dx.isFinite || !v.dy.isFinite) return 0;
  var a = math.atan2(-v.dx, -v.dy) / _deg;
  if (snap) a = (a / 15).roundToDouble() * 15;
  return _normalizeDegrees(a);
}

/// Maps [child] when its enclosing box goes from [oldBox] to [newBox]: the
/// child's centre offset is un-rotated by the old box rotation, scaled per
/// axis along the box's own axes, then rotated by the new box rotation about
/// the new centre; the child's rotation gains the rotation difference and its
/// size scales per axis (a shear approximation for children rotated relative
/// to the box).
core.Geometry applyTransform(
  core.Geometry child,
  core.Geometry oldBox,
  core.Geometry newBox,
) {
  if (oldBox == newBox) return child;
  final sx = oldBox.size.width > 0
      ? newBox.size.width / oldBox.size.width
      : 1.0;
  final sy = oldBox.size.height > 0
      ? newBox.size.height / oldBox.size.height
      : 1.0;
  final delta = newBox.rotation - oldBox.rotation;
  final offset = objectCenter(child) - objectCenter(oldBox);
  final local = _rotate(offset, -oldBox.rotation);
  final mapped = _rotate(Offset(local.dx * sx, local.dy * sy), newBox.rotation);
  final c = objectCenter(newBox) + mapped;
  final nw = child.size.width * sx, nh = child.size.height * sy;
  return _with(
    child,
    position: (x: c.dx - nw / 2, y: c.dy - nh / 2),
    size: (width: nw, height: nh),
    rotation: delta == 0
        ? child.rotation
        : _normalizeDegrees(child.rotation + delta),
  );
}

/// Unrotated geometry spanning [unionBounds] of [gs].
core.Geometry boundingGeometry(Iterable<core.Geometry> gs) {
  final r = unionBounds(gs);
  return core.Geometry(
    position: (x: r.left, y: r.top),
    size: (width: r.width, height: r.height),
  );
}

/// Whether position, size and rotation are all finite.
bool isFiniteGeometry(core.Geometry g) =>
    g.position.x.isFinite &&
    g.position.y.isFinite &&
    g.size.width.isFinite &&
    g.size.height.isFinite &&
    g.rotation.isFinite;

/// [g] with a width or height <= 0 raised to [kMinObjectSize] (stored
/// files may hold zero-size objects, such as a flat line), or null when any
/// number is non-finite. Lets a command that moves an object repair its
/// size instead of having [sanitizeGeometry] reject it.
core.Geometry? repairedSize(core.Geometry g) {
  if (!isFiniteGeometry(g)) return null;
  if (g.size.width > 0 && g.size.height > 0) return g;
  return _with(
    g,
    size: (
      width: g.size.width > 0 ? g.size.width : kMinObjectSize,
      height: g.size.height > 0 ? g.size.height : kMinObjectSize,
    ),
  );
}

/// [g] with sizes clamped to [kMinObjectSize] and rotation normalised, or
/// null when any number is non-finite or a size is not positive.
core.Geometry? sanitizeGeometry(core.Geometry g) {
  if (!isFiniteGeometry(g) || g.size.width <= 0 || g.size.height <= 0) {
    return null;
  }
  return _with(
    g,
    size: (
      width: math.max(g.size.width, kMinObjectSize),
      height: math.max(g.size.height, kMinObjectSize),
    ),
    rotation: _normalizeDegrees(g.rotation),
  );
}

// ---------------------------------------------------------------- crop math

/// Minimum fraction of the source image width/height kept by [resizeCrop].
const kMinCropFraction = 0.05;

/// The handle of the source-space crop rectangle that the visual handle [h]
/// moves on an image mirrored by [flipHorizontal] / [flipVertical] (the
/// image is painted cropped, then mirrored about the frame centre, so the
/// visual left edge shows the source's right edge).
Handle cropHandleFor(
  Handle h, {
  bool flipHorizontal = false,
  bool flipVertical = false,
}) {
  var hx = switch (h) {
    Handle.topLeft || Handle.left || Handle.bottomLeft => -1,
    Handle.topRight || Handle.right || Handle.bottomRight => 1,
    _ => 0,
  };
  var hy = switch (h) {
    Handle.topLeft || Handle.top || Handle.topRight => -1,
    Handle.bottomLeft || Handle.bottom || Handle.bottomRight => 1,
    _ => 0,
  };
  if (flipHorizontal) hx = -hx;
  if (flipVertical) hy = -hy;
  return switch ((hx, hy)) {
    (-1, -1) => Handle.topLeft,
    (0, -1) => Handle.top,
    (1, -1) => Handle.topRight,
    (1, 0) => Handle.right,
    (1, 1) => Handle.bottomRight,
    (0, 1) => Handle.bottom,
    (-1, 1) => Handle.bottomLeft,
    _ => Handle.left,
  };
}

/// [delta] (visual, unrotated object-local) expressed in the unmirrored
/// source direction of an image flipped by [flipHorizontal] / [flipVertical].
Offset _cropDelta(Offset delta, bool flipHorizontal, bool flipVertical) =>
    Offset(
      flipHorizontal ? -delta.dx : delta.dx,
      flipVertical ? -delta.dy : delta.dy,
    );

/// Pans [c] by [delta] (unrotated object-local slide points, as seen on
/// screen) for an image currently displayed in [box], mirrored by
/// [flipHorizontal] / [flipVertical]. The picture follows the pointer:
/// dragging right on an unflipped image reveals more of the left of the
/// source (so `left` decreases). Stays inside the unit square.
core.CropRect panCrop(
  core.CropRect c,
  Offset delta,
  Size box, {
  bool flipHorizontal = false,
  bool flipVertical = false,
}) {
  if (!c.isValid ||
      !delta.dx.isFinite ||
      !delta.dy.isFinite ||
      box.width <= 0 ||
      box.height <= 0) {
    return c;
  }
  final d = _cropDelta(delta, flipHorizontal, flipVertical);
  final fullW = box.width / c.width;
  final fullH = box.height / c.height;
  final maxLeft = math.max(0.0, 1.0 - c.width);
  final maxTop = math.max(0.0, 1.0 - c.height);
  final left = (c.left - d.dx / fullW).clamp(0.0, maxLeft).toDouble();
  final top = (c.top - d.dy / fullH).clamp(0.0, maxTop).toDouble();
  return core.CropRect(
    left: left,
    top: top,
    width: c.width,
    height: c.height,
    unknown: c.unknown,
  );
}

/// Resizes [c] by dragging the visual handle [h] by [delta] (unrotated
/// object-local slide points, as seen on screen) for an image displayed in
/// [box], mirrored by [flipHorizontal] / [flipVertical]. Keeps the result
/// inside the unit square and never shrinks a side below 5%
/// ([kMinCropFraction]) or below its starting size when that is already
/// smaller (a stored narrow crop is never silently widened). Preserves the
/// displayed pixel scale when paired with [cropFrameGeometry].
core.CropRect resizeCrop(
  core.CropRect c,
  Handle h,
  Offset delta,
  Size box, {
  bool flipHorizontal = false,
  bool flipVertical = false,
}) {
  if (!c.isValid ||
      !delta.dx.isFinite ||
      !delta.dy.isFinite ||
      box.width <= 0 ||
      box.height <= 0) {
    return c;
  }
  final d = _cropDelta(delta, flipHorizontal, flipVertical);
  final handle = cropHandleFor(
    h,
    flipHorizontal: flipHorizontal,
    flipVertical: flipVertical,
  );
  final fullW = box.width / c.width;
  final fullH = box.height / c.height;
  final dx = d.dx / fullW;
  final dy = d.dy / fullH;
  final minW = math.min(kMinCropFraction, c.width);
  final minH = math.min(kMinCropFraction, c.height);

  var left = c.left;
  var top = c.top;
  var right = c.left + c.width;
  var bottom = c.top + c.height;
  // min/max instead of clamp: the bounds can never invert and throw.
  switch (handle) {
    case Handle.topLeft || Handle.left || Handle.bottomLeft:
      left = math.max(0.0, math.min(left + dx, right - minW));
    case Handle.topRight || Handle.right || Handle.bottomRight:
      right = math.max(math.min(right + dx, math.max(1.0, right)), left + minW);
    case Handle.top || Handle.bottom:
      break;
  }
  switch (handle) {
    case Handle.topLeft || Handle.top || Handle.topRight:
      top = math.max(0.0, math.min(top + dy, bottom - minH));
    case Handle.bottomLeft || Handle.bottom || Handle.bottomRight:
      bottom = math.max(
        math.min(bottom + dy, math.max(1.0, bottom)),
        top + minH,
      );
    case Handle.left || Handle.right:
      break;
  }
  if (left == c.left &&
      top == c.top &&
      right == c.left + c.width &&
      bottom == c.top + c.height) {
    return c;
  }
  final next = core.CropRect(
    left: left,
    top: top,
    width: right - left,
    height: bottom - top,
    unknown: c.unknown,
  );
  return next.isValid ? next : c;
}

/// The frame geometry corresponding to [newCrop] when [oldGeom] displayed
/// [oldCrop], keeping the source image's position and scale fixed on the
/// slide. On a mirrored axis the source's right (bottom) edge is the frame's
/// visual left (top) edge.
core.Geometry cropFrameGeometry(
  core.Geometry oldGeom,
  core.CropRect oldCrop,
  core.CropRect newCrop,
) {
  if (!isFiniteGeometry(oldGeom) ||
      !oldCrop.isValid ||
      !newCrop.isValid ||
      oldGeom.size.width <= 0 ||
      oldGeom.size.height <= 0) {
    return oldGeom;
  }
  final fullW = oldGeom.size.width / oldCrop.width;
  final fullH = oldGeom.size.height / oldCrop.height;
  final newW = math.max(newCrop.width * fullW, kMinObjectSize);
  final newH = math.max(newCrop.height * fullH, kMinObjectSize);
  final leftLocal = oldGeom.flipHorizontal
      ? ((oldCrop.left + oldCrop.width) - (newCrop.left + newCrop.width)) *
            fullW
      : (newCrop.left - oldCrop.left) * fullW;
  final topLocal = oldGeom.flipVertical
      ? ((oldCrop.top + oldCrop.height) - (newCrop.top + newCrop.height)) *
            fullH
      : (newCrop.top - oldCrop.top) * fullH;
  final oldCenterLocal = Offset(
    oldGeom.size.width / 2,
    oldGeom.size.height / 2,
  );
  final newCenterLocal = Offset(leftLocal + newW / 2, topLocal + newH / 2);
  final newCenter =
      objectCenter(oldGeom) +
      _rotate(newCenterLocal - oldCenterLocal, oldGeom.rotation);
  return _with(
    oldGeom,
    position: (x: newCenter.dx - newW / 2, y: newCenter.dy - newH / 2),
    size: (width: newW, height: newH),
  );
}

/// The slide-space geometry of the uncropped full source image when
/// [frameGeom] displays [crop].
core.Geometry fullImageGeometry(core.Geometry frameGeom, core.CropRect crop) =>
    cropFrameGeometry(frameGeom, crop, core.CropRect.full);
