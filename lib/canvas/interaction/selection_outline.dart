import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../app/theme.dart';
import '../../document/document_session.dart';
import '../../document/selection.dart';
import '../geometry_math.dart';

/// The slide-space boxes to outline for [session]'s object selection on
/// [slide], each taken from [preview] when it has an entry (a drag).
List<core.Geometry> selectedGeometries(
  DocumentSession session,
  core.ObjectId slide,
  Map<core.ObjectId, core.Geometry> preview,
) {
  final sel = session.selection;
  if (sel is! ObjectSelection || sel.slide != slide) return const [];
  return [
    for (final id in sel.objects)
      if (core.locateObject(session.presentation, id) case final l?
          when l.slide?.id == slide && l.object.object is! core.UnknownObject)
        preview[id] ?? l.object.object.geometry,
  ];
}

/// A minimal 1-pixel outline around each selected object (its rotated box).
/// A stand-in until the selection overlay with handles replaces it.
class SelectionOutline extends StatelessWidget {
  const SelectionOutline({
    super.key,
    required this.geometries,
    required this.scale,
  });

  final List<core.Geometry> geometries;
  final double scale;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(
      painter: SelectionOutlinePainter(geometries, scale),
      size: Size.infinite,
    ),
  );
}

class SelectionOutlinePainter extends CustomPainter {
  const SelectionOutlinePainter(this.geometries, this.scale);

  final List<core.Geometry> geometries;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = FreenoteTheme.selectionAccent;
    for (final g in geometries) {
      if (!isFiniteGeometry(g)) continue;
      final cs = [for (final c in objectCorners(g)) c * scale];
      canvas.drawPath(Path()..addPolygon(cs, true), paint);
    }
  }

  @override
  bool shouldRepaint(SelectionOutlinePainter old) =>
      old.scale != scale || !_sameList(old.geometries, geometries);
}

bool _sameList(List<core.Geometry> a, List<core.Geometry> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
