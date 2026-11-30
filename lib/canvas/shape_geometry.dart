import 'dart:math' as math;
import 'dart:ui';

import 'package:freenote_core/freenote_core.dart' as core;

/// Names of the numeric parameters of [core.ShapePath.params].
abstract final class ShapeParam {
  static const cornerRadius = 'corner_radius';
  static const sides = 'sides';
  static const points = 'points';
  static const innerRatio = 'inner_ratio';
  static const headRatio = 'head_ratio';
  static const tailX = 'tail_x';
  static const tailY = 'tail_y';
  static const x1 = 'x1';
  static const y1 = 'y1';
  static const x2 = 'x2';
  static const y2 = 'y2';
  static const startEnd = 'start_end';
  static const endEnd = 'end_end';
}

/// The mark drawn at an end of a `line` shape; stored as the numbers 0-3.
enum LineEnd { none, arrow, circle, square }

/// Default parameters per preset. Fractions are of the box (corner radius:
/// of the shorter side). The callout tail tip may lie outside the box.
const Map<String, Map<String, double>> kShapeDefaults = {
  'rectangle': {},
  'rounded_rectangle': {ShapeParam.cornerRadius: 0.2},
  'ellipse': {},
  'triangle': {},
  'right_triangle': {},
  'arrow': {ShapeParam.headRatio: 0.4},
  'double_arrow': {ShapeParam.headRatio: 0.3},
  'star': {ShapeParam.points: 5, ShapeParam.innerRatio: 0.45},
  'polygon': {ShapeParam.sides: 5},
  'callout': {
    ShapeParam.cornerRadius: 0.1,
    ShapeParam.tailX: 0.25,
    ShapeParam.tailY: 1.25,
  },
  'line': {
    ShapeParam.x1: 0,
    ShapeParam.y1: 0,
    ShapeParam.x2: 1,
    ShapeParam.y2: 0,
    ShapeParam.startEnd: 0,
    ShapeParam.endEnd: 0,
  },
};

/// The parameter [key] of [p]: the stored value if finite, else the preset's
/// default, else 0.
double _param(core.ShapePath p, String key) {
  final v = p.params[key];
  if (v != null && v.isFinite) return v;
  return kShapeDefaults[p.preset]?[key] ?? 0;
}

double _ratio(core.ShapePath p, String key) =>
    _param(p, key).clamp(0.05, 0.95).toDouble();

/// The [LineEnd] stored under [key] (`start_end` or `end_end`); a missing,
/// non-finite or unknown number is [LineEnd.none].
LineEnd lineEndOf(core.ShapePath p, String key) {
  final v = p.params[key];
  if (v == null || !v.isFinite) return LineEnd.none;
  final i = v.round();
  return i >= 0 && i < LineEnd.values.length ? LineEnd.values[i] : LineEnd.none;
}

/// False only for the open `line` preset.
bool isClosedShape(core.ShapePath p) => p.preset != 'line';

/// The outline of [p] in object space (origin top-left) for a box of [size].
/// A zero or negative size gives an empty path.
Path shapePath(core.ShapePath p, Size size) {
  final w = size.width, h = size.height;
  final isLine = p.preset == 'line';
  if (!w.isFinite || !h.isFinite || w < 0 || h < 0) return Path();
  if (!isLine && (w == 0 || h == 0)) return Path();
  final box = Offset.zero & size;
  switch (p.preset) {
    case 'rounded_rectangle':
      return Path()..addRRect(_rrect(box, _param(p, ShapeParam.cornerRadius)));
    case 'ellipse':
      return Path()..addOval(box);
    case 'triangle':
      return _poly([Offset(w / 2, 0), Offset(w, h), Offset(0, h)]);
    case 'right_triangle':
      return _poly([const Offset(0, 0), Offset(w, h), Offset(0, h)]);
    case 'arrow':
      return _arrow(w, h, _ratio(p, ShapeParam.headRatio), double: false);
    case 'double_arrow':
      return _arrow(w, h, _ratio(p, ShapeParam.headRatio), double: true);
    case 'star':
      final n = _param(p, ShapeParam.points).round().clamp(3, 12);
      return _star(w, h, n, _ratio(p, ShapeParam.innerRatio));
    case 'polygon':
      final n = _param(p, ShapeParam.sides).round().clamp(3, 12);
      return _star(w, h, n, 1);
    case 'callout':
      return _callout(p, w, h);
    case 'line':
      return Path()
        ..moveTo(_param(p, ShapeParam.x1) * w, _param(p, ShapeParam.y1) * h)
        ..lineTo(_param(p, ShapeParam.x2) * w, _param(p, ShapeParam.y2) * h);
    default:
      return Path()..addRect(box);
  }
}

/// [box] with corners of [fraction] (clamped to 0-0.5) of its shorter side.
RRect _rrect(Rect box, double fraction) => RRect.fromRectAndRadius(
  box,
  Radius.circular(fraction.clamp(0.0, 0.5) * math.min(box.width, box.height)),
);

Path _poly(List<Offset> pts) {
  final path = Path()..moveTo(pts.first.dx, pts.first.dy);
  for (final q in pts.skip(1)) {
    path.lineTo(q.dx, q.dy);
  }
  return path..close();
}

/// A block arrow pointing right (or both ways): shaft of half the height,
/// head(s) of [head] of the length each.
Path _arrow(double w, double h, double head, {required bool double}) {
  final hl = w * head;
  final top = h / 4, bottom = h * 3 / 4, mid = h / 2;
  if (double) {
    return _poly([
      Offset(0, mid),
      Offset(hl, 0),
      Offset(hl, top),
      Offset(w - hl, top),
      Offset(w - hl, 0),
      Offset(w, mid),
      Offset(w - hl, h),
      Offset(w - hl, bottom),
      Offset(hl, bottom),
      Offset(hl, h),
    ]);
  }
  return _poly([
    Offset(0, top),
    Offset(w - hl, top),
    Offset(w - hl, 0),
    Offset(w, mid),
    Offset(w - hl, h),
    Offset(w - hl, bottom),
    Offset(0, bottom),
  ]);
}

/// A star with [n] outer vertices on the box's inscribed ellipse and inner
/// vertices at [inner] of that radius; [inner] of 1 is the regular polygon.
/// The first vertex is straight up.
Path _star(double w, double h, int n, double inner) {
  final cx = w / 2, cy = h / 2;
  final isPolygon = inner == 1;
  final count = isPolygon ? n : 2 * n;
  final pts = <Offset>[];
  for (var i = 0; i < count; i++) {
    final a = -math.pi / 2 + 2 * math.pi * i / count;
    final f = isPolygon || i.isEven ? 1.0 : inner;
    pts.add(Offset(cx + math.cos(a) * cx * f, cy + math.sin(a) * cy * f));
  }
  return _poly(pts);
}

/// A rounded-rectangle body occupying the box plus a triangular tail from the
/// edge nearest the tip toward (tail_x, tail_y), as one closed outline.
Path _callout(core.ShapePath p, double w, double h) {
  final fraction = _param(
    p,
    ShapeParam.cornerRadius,
  ).clamp(0.0, 0.5).toDouble();
  final radius = fraction * math.min(w, h);
  final body = Path()..addRRect(_rrect(Offset.zero & Size(w, h), fraction));
  final tx = _param(p, ShapeParam.tailX) * w;
  final ty = _param(p, ShapeParam.tailY) * h;
  final tip = Offset(tx, ty);
  // Signed distance to each edge (negative: beyond it); nearest wins, ties
  // prefer the bottom.
  final db = h - ty, dt = ty, dl = tx, dr = w - tx;
  final m = [db, dt, dl, dr].reduce(math.min);
  final horizontal = m == db || m == dt; // tail leaves a horizontal edge
  final edgeLen = horizontal ? w : h;
  final base = edgeLen * 0.25;
  final lo = math.min(radius + base / 2, edgeLen / 2);
  final hi = math.max(edgeLen - radius - base / 2, edgeLen / 2);
  final c = (horizontal ? tx : ty).clamp(lo, hi).toDouble();
  final List<Offset> tri;
  if (m == db) {
    tri = [Offset(c - base / 2, h), tip, Offset(c + base / 2, h)];
  } else if (m == dt) {
    tri = [Offset(c - base / 2, 0), tip, Offset(c + base / 2, 0)];
  } else if (m == dl) {
    tri = [Offset(0, c - base / 2), tip, Offset(0, c + base / 2)];
  } else {
    tri = [Offset(w, c - base / 2), tip, Offset(w, c + base / 2)];
  }
  return Path.combine(PathOperation.union, body, _poly(tri));
}

/// The outline of [p] with the dashes of [s] applied: 6 on / 4 off times the
/// width for dashes, 1 on / 2 off for dots. A non-positive width uses 1 for
/// the pattern lengths. Solid strokes return the outline unchanged.
Path strokePathFor(core.ShapePath p, Size size, core.Stroke s) {
  final outline = shapePath(p, size);
  final (double, double) pattern;
  final width = s.width > 0 && s.width.isFinite ? s.width : 1.0;
  switch (s.pattern) {
    case core.StrokePattern.dash:
      pattern = (6 * width, 4 * width);
    case core.StrokePattern.dot:
      pattern = (width, 2 * width);
    case core.StrokePattern.solid:
      return outline;
  }
  final (on, off) = pattern;
  final out = Path();
  for (final metric in outline.computeMetrics()) {
    var d = 0.0;
    while (d < metric.length) {
      out.addPath(
        metric.extractPath(d, math.min(d + on, metric.length)),
        Offset.zero,
      );
      d += on + off;
    }
  }
  return out;
}

/// The marks at both ends of a `line` shape (empty for other presets, for
/// `none` ends and for a zero-length line). The arrow is a filled triangle
/// (length 4x the stroke width, min 8; half-width 2.5x), the circle has
/// radius 2x (min 4), the square side 4x (min 8) and turns with the line.
List<Path> lineEndPaths(core.ShapePath p, Size size, double strokeWidth) {
  if (p.preset != 'line' || !size.width.isFinite || !size.height.isFinite) {
    return const [];
  }
  final a = Offset(
    _param(p, ShapeParam.x1) * size.width,
    _param(p, ShapeParam.y1) * size.height,
  );
  final b = Offset(
    _param(p, ShapeParam.x2) * size.width,
    _param(p, ShapeParam.y2) * size.height,
  );
  final len = (b - a).distance;
  if (!len.isFinite || len == 0) return const [];
  final w = strokeWidth.isFinite && strokeWidth > 0 ? strokeWidth : 0.0;
  final dir = (b - a) / len;
  return [
    for (final (at, d, kind) in [
      (a, -dir, lineEndOf(p, ShapeParam.startEnd)),
      (b, dir, lineEndOf(p, ShapeParam.endEnd)),
    ])
      if (kind != LineEnd.none) _mark(kind, at, d, w),
  ];
}

/// One mark of [kind] at [at]; [d] is the unit direction pointing away from
/// the line.
Path _mark(LineEnd kind, Offset at, Offset d, double w) {
  final n = Offset(-d.dy, d.dx);
  switch (kind) {
    case LineEnd.arrow:
      final length = math.max(4 * w, 8.0), half = 2.5 * w;
      final base = at - d * length;
      return _poly([at, base + n * half, base - n * half]);
    case LineEnd.circle:
      return Path()
        ..addOval(Rect.fromCircle(center: at, radius: math.max(2 * w, 4.0)));
    case LineEnd.square:
      final half = math.max(4 * w, 8.0) / 2;
      return _poly([
        at + d * half + n * half,
        at + d * half - n * half,
        at - d * half - n * half,
        at - d * half + n * half,
      ]);
    case LineEnd.none:
      return Path();
  }
}

/// A short human description of a shape for assistive technology, such as
/// `Square` or `Rounded rectangle`, from its preset and proportions.
String defaultShapeDescription(core.ShapePath path, core.Size2 size) {
  final square = (size.width - size.height).abs() <= 0.5;
  return switch (path.preset) {
    'rectangle' => square ? 'Square' : 'Rectangle',
    'rounded_rectangle' => square ? 'Rounded square' : 'Rounded rectangle',
    'ellipse' => square ? 'Circle' : 'Ellipse',
    'triangle' => 'Triangle',
    'right_triangle' => 'Right triangle',
    'arrow' => 'Arrow',
    'double_arrow' => 'Double arrow',
    'star' => 'Star',
    'polygon' => 'Polygon',
    'callout' => 'Callout',
    'line' =>
      (path.params[ShapeParam.startEnd] ?? 0) == LineEnd.arrow.index ||
              (path.params[ShapeParam.endEnd] ?? 0) == LineEnd.arrow.index
          ? 'Arrow line'
          : 'Line',
    _ => 'Shape',
  };
}
