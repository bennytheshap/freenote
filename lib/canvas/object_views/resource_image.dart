import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../media_images.dart';

/// Decodes [resource] through [images] and rebuilds with the image when it
/// is ready. [builder] gets null until then, and for good if there is no
/// [media], no bytes or the bytes do not decode. Never calls setState after
/// dispose.
class ResourceImage extends StatefulWidget {
  const ResourceImage({
    super.key,
    required this.resource,
    required this.media,
    required this.images,
    required this.builder,
  });

  final core.Resource resource;
  final MediaLookup? media;
  final MediaImages images;
  final Widget Function(BuildContext context, ui.Image? image) builder;

  @override
  State<ResourceImage> createState() => _ResourceImageState();
}

class _ResourceImageState extends State<ResourceImage> {
  ui.Image? _image;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ResourceImage old) {
    super.didUpdateWidget(old);
    if (old.resource != widget.resource ||
        old.images != widget.images ||
        (old.media == null) != (widget.media == null)) {
      _image = null;
      _load();
    }
  }

  void _load() {
    final token = ++_token;
    final media = widget.media;
    if (media == null) return;
    widget.images.load(widget.resource, media).then((image) {
      if (!mounted || token != _token || image == null) return;
      setState(() => _image = image);
    });
  }

  @override
  void dispose() {
    _token++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _image);
}
