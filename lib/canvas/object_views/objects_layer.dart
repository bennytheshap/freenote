import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../app/icons.dart';
import '../media_images.dart';
import '../shape_geometry.dart';
import 'image_view.dart';
import 'shape_view.dart';
import 'textbox_view.dart';

/// Shared by every view that is not given its own, so thumbnails and the
/// canvas decode an image once.
final MediaImages sharedMediaImages = MediaImages();

/// Paints [objects] back to front in unscaled slide coordinates. Wrap it in
/// a scale to zoom. Each child is keyed by its object id.
///
/// [overrides] replace an object's geometry for painting only (drag
/// previews); [hiddenText] suppresses the text of one textbox or shape (a
/// text editor draws over it). Without [media], images are grey boxes.
class ObjectsLayer extends StatelessWidget {
  const ObjectsLayer({
    super.key,
    required this.objects,
    required this.media,
    this.images,
    this.overrides = const {},
    this.hiddenText,
    this.stylesheet,
    this.slideNumber,
    this.showPlaceholderHints = true,
    this.dropHighlightId,
  });

  final List<core.SlideObject> objects;
  final MediaLookup? media;
  final MediaImages? images;
  final Map<core.ObjectId, core.Geometry> overrides;
  final core.ObjectId? hiddenText;

  /// Styles empty-placeholder prompts.
  final core.Stylesheet? stylesheet;

  /// The number a slide number placeholder shows (1 when null).
  final int? slideNumber;

  /// Whether empty placeholders draw a prompt or media frame.
  final bool showPlaceholderHints;

  /// A media placeholder to ring as a drop target.
  final core.ObjectId? dropHighlightId;

  @override
  Widget build(BuildContext context) {
    final images = this.images ?? sharedMediaImages;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final o in objects)
          if (o.isVisible)
            _ObjectView(
              key: ValueKey(o.id),
              object: o,
              media: media,
              images: images,
              overrides: overrides,
              hiddenText: hiddenText,
              stylesheet: stylesheet,
              slideNumber: slideNumber,
              showPlaceholderHints: showPlaceholderHints,
              dropHighlightId: dropHighlightId,
            ),
      ],
    );
  }
}

class _ObjectView extends StatelessWidget {
  const _ObjectView({
    super.key,
    required this.object,
    required this.media,
    required this.images,
    required this.overrides,
    required this.hiddenText,
    required this.stylesheet,
    required this.slideNumber,
    required this.showPlaceholderHints,
    required this.dropHighlightId,
  });

  final core.SlideObject object;
  final MediaLookup? media;
  final MediaImages images;
  final Map<core.ObjectId, core.Geometry> overrides;
  final core.ObjectId? hiddenText;
  final core.Stylesheet? stylesheet;
  final int? slideNumber;
  final bool showPlaceholderHints;
  final core.ObjectId? dropHighlightId;

  @override
  Widget build(BuildContext context) {
    final o = object.object;
    if (o is core.Group) {
      return Positioned.fill(
        child: Opacity(
          opacity: o.opacity.clamp(0.0, 1.0),
          child: ObjectsLayer(
            objects: o.children,
            media: media,
            images: images,
            overrides: overrides,
            hiddenText: hiddenText,
            stylesheet: stylesheet,
            slideNumber: slideNumber,
            showPlaceholderHints: showPlaceholderHints,
            dropHighlightId: dropHighlightId,
          ),
        ),
      );
    }
    final g = overrides[object.id] ?? o.geometry;
    final w = g.size.width, h = g.size.height;
    if (!(w.isFinite && h.isFinite && g.position.x.isFinite) ||
        !g.position.y.isFinite) {
      return const SizedBox.shrink();
    }
    final Widget content;
    switch (o) {
      case core.Textbox():
        content = _textbox(o);
      case core.ShapeObject():
        content = Semantics(
          container: true,
          label:
              o.description ?? defaultShapeDescription(o.path, o.geometry.size),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: ShapeView(
                  path: o.path,
                  fill: o.fill,
                  stroke: o.stroke,
                  shadow: o.shadow,
                  media: media,
                  images: images,
                ),
              ),
              if (o.text != null && hiddenText != object.id)
                TextOverlay(id: object.id, text: o.text!, centered: true),
            ],
          ),
        );
      case core.ImageObject():
        content = _image(o);
      case core.UnknownObject():
        if (w <= 0 || h <= 0) return const SizedBox.shrink();
        content = CustomPaint(
          key: ValueKey('unknown_${object.id}'),
          painter: _PlaceholderPainter(),
          size: Size.infinite,
        );
      case core.Group():
        return const SizedBox.shrink();
    }
    return Positioned(
      left: g.position.x,
      top: g.position.y,
      width: math.max(0, w),
      height: math.max(0, h),
      child: Opacity(
        opacity: o.opacity.clamp(0.0, 1.0),
        child: Transform(
          alignment: Alignment.center,
          transform: objectMatrix(g),
          child: content,
        ),
      ),
    );
  }

  bool get _isPlaceholder => object.placeholderType != null;

  String get _prompt {
    final p = object.placeholderUnknown['prompt'];
    if (p is String && p.isNotEmpty) return p;
    return switch (object.placeholderType) {
      core.PlaceholderType.title => 'Title',
      core.PlaceholderType.body => 'Text',
      core.PlaceholderType.object => 'Image',
      core.PlaceholderType.slideNumber => 'Slide Number',
      null => '',
    };
  }

  Widget _textbox(core.Textbox o) {
    final type = object.placeholderType;
    final hide = hiddenText == object.id;
    if (type == core.PlaceholderType.slideNumber) {
      final n = slideNumber ?? 1;
      return Semantics(
        container: true,
        excludeSemantics: true,
        label: 'Slide number $n',
        child: TextboxView(
          id: object.id,
          object: o,
          hideText: hide,
          text: _withSlideNumber(o.text, n),
        ),
      );
    }
    if (_isPlaceholder && o.text.plainText.isEmpty && !hide) {
      if (!showPlaceholderHints) {
        return TextboxView(id: object.id, object: o, hideText: true);
      }
      return Semantics(
        container: true,
        excludeSemantics: true,
        header: type == core.PlaceholderType.title,
        label: _prompt,
        child: TextboxView(id: object.id, object: o, text: _promptText(o.text)),
      );
    }
    final view = TextboxView(id: object.id, object: o, hideText: hide);
    return type == core.PlaceholderType.title
        ? Semantics(container: true, header: true, child: view)
        : view;
  }

  /// [text] with each `#` sentinel run replaced by [n].
  core.Text _withSlideNumber(core.Text text, int n) => core.Text([
    for (final p in text.paragraphs)
      core.Paragraph(p.properties, [
        for (final r in p.runs)
          r.text == '#' ? core.TextRun('$n', r.properties) : r,
      ]),
  ]);

  /// The prompt, styled like the first paragraph's named style, dimmed.
  core.Text _promptText(core.Text text) {
    final props = text.paragraphs.isEmpty
        ? core.ParagraphProperties()
        : text.paragraphs.first.properties;
    final style = stylesheet?.paragraphStyle(props.styleName ?? '');
    final c = style?.character ?? core.CharacterProperties();
    final base = c.color ?? core.Color(0.5, 0.5, 0.5, 1);
    return core.Text([
      core.Paragraph(props, [
        core.TextRun(
          _prompt,
          core.CharacterProperties(
            fontName: c.fontName,
            fontSize: c.fontSize,
            bold: c.bold,
            italic: c.italic,
            color: core.Color(base.red, base.green, base.blue, 0.5),
          ),
        ),
      ]),
    ]);
  }

  bool _isEmptyMedia(core.ImageObject o) =>
      object.placeholderType == core.PlaceholderType.object &&
      switch (o.resource) {
        core.IndirectResource(:final identifier) => identifier.isEmpty,
        _ => false,
      };

  Widget _image(core.ImageObject o) {
    final description = o.description?.trim() ?? '';
    if (_isEmptyMedia(o)) {
      if (!showPlaceholderHints) return const SizedBox.shrink();
      return Semantics(
        container: true,
        excludeSemantics: true,
        image: true,
        label: description.isEmpty ? 'Image placeholder' : description,
        child: _MediaPlaceholder(
          id: object.id,
          highlighted: dropHighlightId == object.id,
        ),
      );
    }
    return Semantics(
      container: true,
      image: true,
      label: description.isEmpty ? 'Image' : description,
      child: ImageView(object: o, media: media, images: images),
    );
  }
}

/// The empty media placeholder: a dashed-looking frame with an image icon,
/// a replace badge, and an optional drop-target ring.
class _MediaPlaceholder extends StatelessWidget {
  const _MediaPlaceholder({required this.id, required this.highlighted});

  final core.ObjectId id;
  final bool highlighted;

  static const _ink = Color(0xFF8A8F98);

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      const Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Color(0x14808890),
            border: Border.fromBorderSide(
              BorderSide(color: Color(0x668A8F98), width: 2),
            ),
          ),
        ),
      ),
      Center(child: Icon(FreenoteIcons.image, size: 64, color: _ink)),
      Positioned(
        right: 12,
        bottom: 12,
        child: DecoratedBox(
          key: ValueKey('media_badge_$id'),
          decoration: const BoxDecoration(
            color: Color(0xFF8A8F98),
            borderRadius: BorderRadius.all(Radius.circular(14)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(
              FreenoteIcons.plus,
              size: 20,
              color: const Color(0xFFFFFFFF),
            ),
          ),
        ),
      ),
      if (highlighted)
        Positioned.fill(
          child: DecoratedBox(
            key: ValueKey('media_ring_$id'),
            decoration: const BoxDecoration(
              border: Border.fromBorderSide(
                BorderSide(color: Color(0xFF2F6FDE), width: 8),
              ),
            ),
          ),
        ),
    ],
  );
}

/// The matrix applied about the box centre: mirror (flips), then rotate
/// counter-clockwise (Flutter's rotationZ is clockwise on a y-down screen).
Matrix4 objectMatrix(core.Geometry g) =>
    Matrix4.rotationZ(-g.rotation * math.pi / 180)..multiply(
      Matrix4.diagonal3Values(
        g.flipHorizontal ? -1 : 1,
        g.flipVertical ? -1 : 1,
        1,
      ),
    );

/// A dashed grey outline standing in for an object of an unknown kind.
class _PlaceholderPainter extends CustomPainter {
  static final _rect = core.ShapePath('rectangle', const {});
  static final _stroke = core.Stroke(
    color: core.Color(0.6, 0.6, 0.6, 1),
    width: 2,
    pattern: core.StrokePattern.dash,
  );

  @override
  void paint(Canvas canvas, Size size) {
    paintStroke(canvas, strokePathFor(_rect, size, _stroke), _stroke);
  }

  @override
  bool shouldRepaint(_PlaceholderPainter old) => false;
}
