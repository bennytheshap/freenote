import 'package:freenote_core/freenote_core.dart';

/// A [Presentation] that uses every model class and every union variant.
///
/// Every id is fixed, so seeding and projecting it gives back an equal value.
/// Shared by the projection, seed and snapshot tests.
Presentation fullPresentation() {
  final red = Color(1, 0, 0, 1);
  final blue = Color(0, 0, 1, 0.5, unknown: const {'future_hint': 'p3'});
  final pngResource = Resource.indirect('image-1.png');
  final inlineResource = Resource.base64(
    'iVBORw0KGgo=',
    unknown: const {'mime': 'image/png'},
  );

  final richText = Text(
    [
      Paragraph(
        ParagraphProperties(
          alignment: ParagraphAlignment.center,
          listLevel: 0,
          styleName: 'Title',
        ),
        [
          TextRun(
            'Hello ',
            CharacterProperties(
              fontName: 'Helvetica Neue',
              fontSize: 64,
              bold: true,
              italic: false,
              underline: true,
              color: red,
              styleName: 'Emphasis',
            ),
          ),
          TextRun('world', CharacterProperties()),
        ],
      ),
      Paragraph(
        ParagraphProperties(
          alignment: ParagraphAlignment.left,
          listLevel: 1,
          listStyle: ListStyle.bullet,
        ),
        [TextRun('bullet', CharacterProperties(italic: true))],
        unknown: const {'spacing_after': 6},
      ),
      Paragraph(
        ParagraphProperties(
          alignment: ParagraphAlignment.right,
          listLevel: 2,
          listStyle: ListStyle.number,
        ),
        [TextRun('right', CharacterProperties(fontSize: 12.5))],
      ),
      Paragraph(
        ParagraphProperties(
          alignment: ParagraphAlignment.justified,
          listLevel: 0,
          lineSpacing: 1.5,
          unknown: const {'hyphenation': 'auto'},
        ),
        [
          TextRun(
            'justified',
            CharacterProperties(unknown: const {'kerning': 0.5}),
            unknown: const {'link': 'https://example.com'},
          ),
        ],
      ),
    ],
    unknown: const {'columns': 1},
  );

  final solidStroke = Stroke(
    color: blue,
    width: 2,
    pattern: StrokePattern.solid,
  );
  final dashStroke = Stroke(color: red, width: 1, pattern: StrokePattern.dash);
  final dotStroke = Stroke(
    color: red,
    width: 0.5,
    pattern: StrokePattern.dot,
    unknown: const {'cap': 'round'},
  );
  final shadow = Shadow(
    offset: 5,
    blur: 10,
    opacity: 0.75,
    angle: 315,
    color: Color(0, 0, 0, 1),
    unknown: const {'spread': 2},
  );

  final colorFill = ColorFill(red);
  final gradientFill = GradientFill(
    [
      GradientStop(0, red),
      GradientStop(0.5, Color(0, 1, 0, 1)),
      GradientStop(1, blue, unknown: const {'midpoint': 0.4}),
    ],
    45,
    unknown: const {'kind': 'linear'},
  );
  final imageFill = ImageFill(pngResource);

  Geometry geo(double x, double y, [double rotation = 0]) => Geometry(
    position: (x: x, y: y),
    size: (width: 200, height: 100),
    rotation: rotation,
  );

  // One shape per preset, so every preset survives the round trip.
  final presetShapes = [
    for (final (i, preset) in kShapePresets.indexed)
      SlideObject(
        id: 'shape-preset-$i',
        object: ShapeObject(
          geometry: geo(10.0 * i, 20),
          path: ShapePath(preset, {
            if (preset == 'rounded_rectangle') 'corner_radius': 12,
            if (preset == 'star') ...{'points': 5, 'inner_radius': 0.4},
            if (preset == 'polygon') 'sides': 6,
          }),
        ),
      ),
  ];

  final layouts = [
    SlideLayout(
      id: 'layout-title',
      name: 'Title',
      background: colorFill,
      contents: [
        SlideObject(
          id: 'layout-title-placeholder',
          sourceKind: SourceKind.placeholder,
          placeholderType: PlaceholderType.title,
          object: Textbox(geometry: geo(100, 100), text: richText),
        ),
        SlideObject(
          id: 'layout-number-placeholder',
          sourceKind: SourceKind.placeholder,
          placeholderType: PlaceholderType.slideNumber,
          object: Textbox(geometry: geo(1800, 1000), text: Text(const [])),
        ),
      ],
    ),
    SlideLayout(
      id: 'layout-blank',
      name: 'Blank',
      contents: const [],
      unknown: const {'master_flag': true},
    ),
  ];

  final slides = [
    Slide(
      id: 'slide-1',
      layout: 'Title',
      background: gradientFill,
      presenterNotes: Text([
        Paragraph(ParagraphProperties(), [
          TextRun('Say hi', CharacterProperties()),
        ]),
      ]),
      contents: [
        SlideObject(
          id: 'slide-1-title',
          sourceKind: SourceKind.placeholder,
          placeholderType: PlaceholderType.title,
          object: Textbox(
            geometry: geo(100, 100, 15),
            opacity: 0.9,
            text: richText,
            fill: colorFill,
            stroke: solidStroke,
            presetIdentifier: 'title_1',
            shrinkToFit: true,
            unknown: const {
              'future_glow': {'radius': 3},
            },
          ),
        ),
        SlideObject(
          id: 'slide-1-body',
          sourceKind: SourceKind.placeholder,
          placeholderType: PlaceholderType.body,
          isVisible: false,
          object: Textbox(
            geometry: geo(100, 300),
            text: richText,
            stroke: Stroke.empty(),
            autoGrow: false,
          ),
        ),
        SlideObject(
          id: 'slide-1-shape',
          unknown: const {
            'build_in': {'effect': 'fade'},
          },
          object: ShapeObject(
            geometry: Geometry(
              position: (x: 400, y: 400),
              size: (width: 200, height: 100),
              rotation: -30,
              flipHorizontal: true,
              unknown: const {'skew': 0.25},
            ),
            opacity: 0.5,
            locked: true,
            path: ShapePath('rounded_rectangle', const {'corner_radius': 8}),
            fill: gradientFill,
            stroke: dashStroke,
            shadow: shadow,
            text: richText,
            presetIdentifier: 'basic-shape-3',
            description: 'A rounded box',
          ),
        ),
        SlideObject(
          id: 'slide-1-image',
          sourceKind: SourceKind.placeholder,
          placeholderType: PlaceholderType.object,
          object: ImageObject(
            geometry: geo(600, 600),
            resource: pngResource,
            mask: ShapePath('ellipse', const {}),
            stroke: dotStroke,
            shadow: Shadow.none(),
            description: 'A red square',
            crop: const CropRect(left: 0.1, top: 0.2, width: 0.5, height: 0.6),
            presetIdentifier: 'media_1',
          ),
        ),
        SlideObject(
          id: 'slide-1-layout-object',
          sourceKind: SourceKind.layout,
          object: ImageObject(geometry: geo(0, 0), resource: inlineResource),
        ),
        SlideObject(
          id: 'slide-1-group',
          object: Group(
            geometry: geo(50, 50, 90),
            children: [
              SlideObject(
                id: 'group-shape',
                object: ShapeObject(
                  geometry: geo(0, 0),
                  path: ShapePath('ellipse', const {}),
                  fill: imageFill,
                  stroke: Stroke.empty(),
                  shadow: Shadow.none(),
                ),
              ),
              SlideObject(
                id: 'group-inner',
                object: Group(
                  geometry: geo(10, 10),
                  locked: true,
                  children: [
                    SlideObject(
                      id: 'group-inner-textbox',
                      object: Textbox(geometry: geo(1, 2), text: richText),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
      unknown: const {'transition': 'dissolve'},
    ),
    Slide(id: 'slide-2', isSkipped: true, contents: presetShapes),
    Slide(id: 'slide-3', layout: 'Blank', contents: const []),
  ];

  // The id is always kPresentationId (Presentation.id).
  return Presentation(
    slideSize: (width: 1024, height: 768),
    themeName: 'Gradient',
    stylesheet: Stylesheet(
      palette: [Color(0.1, 0.2, 0.8, 1)],
      paragraphStyles: [
        ParagraphStyleDef(
          name: 'Title',
          character: CharacterProperties(fontSize: 64, bold: true),
          paragraph: ParagraphProperties(alignment: ParagraphAlignment.center),
        ),
      ],
      objectStyles: {
        ObjectStyleKind.shape: [
          ObjectStyleDef(
            id: 'shape_1',
            name: 'Blue filled shape',
            fill: ColorFill(Color(0.1, 0.2, 0.8, 1)),
            stroke: Stroke(color: Color(0, 0, 0, 1), width: 2),
            opacity: 0.8,
            textColor: Color(1, 1, 1, 1),
          ),
        ],
      },
      unknown: const {'x_future': 1},
    ),
    layouts: layouts,
    slides: slides,
    unknown: const {
      'extensions': {
        'org.getdown.freenote': {'version': 1},
      },
    },
  );
}
