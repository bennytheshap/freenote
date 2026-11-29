import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/icons.dart';

void main() {
  test('insert, arrange and shape icons are distinct Lucide glyphs', () {
    final icons = [
      FreenoteIcons.text,
      FreenoteIcons.shape,
      FreenoteIcons.image,
      FreenoteIcons.group,
      FreenoteIcons.ungroup,
      FreenoteIcons.bringToFront,
      FreenoteIcons.sendToBack,
      FreenoteIcons.lock,
      FreenoteIcons.shapeEllipse,
      FreenoteIcons.shapeTriangle,
      FreenoteIcons.shapeStar,
      FreenoteIcons.shapeArrow,
      FreenoteIcons.shapeLine,
    ];
    expect({for (final i in icons) i.codePoint}, hasLength(icons.length));
    expect(icons.map((i) => i.fontFamily).toSet(), {
      FreenoteIcons.addSlide.fontFamily,
    });
  });
}
