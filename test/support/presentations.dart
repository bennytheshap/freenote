import 'package:freenote/canvas/geometry_math.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote_core/freenote_core.dart' as core;

/// A geometry with the given box; every value defaults to a 100x100 box at
/// the origin.
core.Geometry geo({
  double x = 0,
  double y = 0,
  double w = 100,
  double h = 100,
  double rotation = 0,
  bool flipH = false,
  bool flipV = false,
}) => core.Geometry(
  position: (x: x, y: y),
  size: (width: w, height: h),
  rotation: rotation,
  flipHorizontal: flipH,
  flipVertical: flipV,
);

core.Color rgb(double r, double g, double b, [double a = 1]) =>
    core.Color(r, g, b, a);

/// A plain text paragraph run.
core.Text plainText(String s) => core.Text.fromPlainText(s);

core.SlideObject slideObject(String id, core.CanvasObject o) =>
    core.SlideObject(id: id, object: o);

/// One slide `s1` (slide size 1920x1080) with, back to front: textbox `tb`
/// ('Hello' with a bold run, at 100,100 400x100), ellipse `sh` (fill and
/// stroke, at 600,100 200x200), image `im` (`a.png`, at 100,400 300x200),
/// group `gr` of shapes `g1` and `g2` (slide coordinates), a rotated textbox
/// `rot` (90 degrees, at 1000,400 300x100) and a hidden shape `hid`.
core.Presentation samplePresentation() => core.Presentation(
  slides: [
    core.Slide(
      id: 's1',
      contents: [
        slideObject(
          'tb',
          core.Textbox(
            geometry: geo(x: 100, y: 100, w: 400, h: 100),
            text: core.Text([
              core.Paragraph(core.ParagraphProperties(), [
                core.TextRun('Hel', core.CharacterProperties()),
                core.TextRun('lo', core.CharacterProperties(bold: true)),
              ]),
            ]),
          ),
        ),
        slideObject(
          'sh',
          core.ShapeObject(
            geometry: geo(x: 600, y: 100, w: 200, h: 200),
            path: core.ShapePath('ellipse', const {}),
            fill: core.ColorFill(rgb(1, 0, 0)),
            stroke: core.Stroke(color: rgb(0, 0, 1), width: 4),
          ),
        ),
        slideObject(
          'im',
          core.ImageObject(
            geometry: geo(x: 100, y: 400, w: 300, h: 200),
            resource: core.Resource.indirect('a.png'),
          ),
        ),
        slideObject(
          'gr',
          core.Group(
            geometry: geo(x: 500, y: 500, w: 300, h: 100),
            children: [
              slideObject(
                'g1',
                core.ShapeObject(
                  geometry: geo(x: 500, y: 500, w: 100, h: 100),
                  path: core.ShapePath('rectangle', const {}),
                  fill: core.ColorFill(rgb(0, 1, 0)),
                ),
              ),
              slideObject(
                'g2',
                core.ShapeObject(
                  geometry: geo(x: 700, y: 500, w: 100, h: 100),
                  path: core.ShapePath('rectangle', const {}),
                  fill: core.ColorFill(rgb(0, 1, 0)),
                ),
              ),
            ],
          ),
        ),
        slideObject(
          'rot',
          core.Textbox(
            geometry: geo(x: 1000, y: 400, w: 300, h: 100, rotation: 90),
            text: plainText('Turned'),
          ),
        ),
        core.SlideObject(
          id: 'hid',
          isVisible: false,
          object: core.ShapeObject(
            geometry: geo(x: 0, y: 900, w: 50, h: 50),
            path: core.ShapePath('rectangle', const {}),
            fill: core.ColorFill(rgb(0, 0, 0)),
          ),
        ),
      ],
    ),
  ],
);

/// An untitled session whose slides are those of [p] (ids kept), with the
/// first of them focused.
DocumentSession sessionWith(core.Presentation p) {
  final s = DocumentSession.untitled();
  final blank = s.presentation.slides.single.id;
  s.edit('Seed', (tx) {
    for (final slide in p.slides) {
      core.seedSlide(tx, slide, freshIds: false);
    }
    tx.delete(blank);
  });
  if (p.slides.isNotEmpty) s.select(SlideSelection([p.slides.first.id]));
  return s;
}

/// A plain rectangle shape (red fill) with geometry [g].
core.SlideObject rect(String id, core.Geometry g, {bool locked = false}) =>
    slideObject(
      id,
      core.ShapeObject(
        geometry: g,
        locked: locked,
        path: core.ShapePath('rectangle', const {}),
        fill: core.ColorFill(rgb(1, 0, 0)),
      ),
    );

/// A group of [children] (slide coordinates) whose geometry is their
/// bounding box, per the group convention.
core.SlideObject groupOf(
  String id,
  List<core.SlideObject> children, {
  bool locked = false,
}) => slideObject(
  id,
  core.Group(
    geometry: boundingGeometry([for (final c in children) c.object.geometry]),
    locked: locked,
    children: children,
  ),
);

/// An object of a variant this version does not know (`chart`), at [g].
core.SlideObject unknownObject(String id, core.Geometry g) => slideObject(
  id,
  core.UnknownObject(
    variant: 'chart',
    raw: {
      'geometry': g.toJson(),
      'series': [1, 2, 3],
    },
  ),
);

/// One slide `s1` (1920x1080) holding [contents].
core.Presentation oneSlide(List<core.SlideObject> contents) =>
    core.Presentation(
      slides: [core.Slide(id: 's1', contents: contents)],
    );
