import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../app/app_state.dart';
import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../canvas/interaction/canvas_interaction.dart';
import 'file_drop.dart';

/// The scale at which [slide] fits [viewport] with [margin] on each side,
/// never below 0.05.
double fitScale(core.Size2 slide, Size viewport, {double margin = 40}) {
  final s = math.min(
    (viewport.width - 2 * margin) / slide.width,
    (viewport.height - 2 * margin) / slide.height,
  );
  return math.max(s, 0.05);
}

const _kPadding = 40.0;

/// One key per window (app state), so the interactive canvas keeps its
/// state (focus, gesture) when a zoom-mode change reparents it.
final _canvasKeys = Expando<GlobalKey<CanvasInteractionState>>(
  'canvas interaction',
);

/// The grey work area showing the focused slide, fitted or at a fixed zoom.
class CanvasViewport extends StatelessWidget {
  const CanvasViewport({super.key = const Key('canvas')});

  @override
  Widget build(BuildContext context) {
    final app = FreenoteScope.of(context);
    final session = app.session;
    final presentation = session?.presentation;
    final focus = session?.focusedSlide;
    core.Slide? slide;
    if (presentation != null && focus != null) {
      for (final s in presentation.slides) {
        if (s.id == focus) slide = s;
      }
    }
    return ColoredBox(
      color: FreenoteTheme.canvasBackground,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewport = constraints.biggest;
          if (presentation != null) {
            _reportFit(
              app,
              fitScale(presentation.slideSize, viewport),
              context,
            );
          }
          if (slide == null) {
            return const Center(
              child: Text(
                'Click + to add a slide.',
                style: TextStyle(
                  fontFamily: FreenoteTheme.fontFamily,
                  fontSize: 13,
                  color: Color(0xFF6E6E6E),
                ),
                textDirection: TextDirection.ltr,
              ),
            );
          }
          final size = presentation!.slideSize;
          final zoom = app.zoom;
          final scale = switch (zoom) {
            ZoomFit() => fitScale(size, viewport),
            ZoomPercent(:final scale) => scale,
          };
          // The canvas reaches kCanvasOutset past the slide on every side
          // (grabbable handles); the visible layout is unchanged.
          final interactionKey = _canvasKeys[app] ??= GlobalKey();
          final interaction = CanvasInteraction(
            key: interactionKey,
            session: session!,
            slide: slide,
            slideSize: size,
            scale: scale,
            media: (id) => session.media[id],
            images: app.images,
            decoration: const BoxDecoration(
              boxShadow: [BoxShadow(color: Color(0x33000000), spreadRadius: 1)],
            ),
          );
          final view = _DroppableCanvas(
            app: app,
            interactionKey: interactionKey,
            slideSize: size,
            scale: scale,
            child: interaction,
          );
          if (zoom is ZoomFit) return Center(child: view);
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: viewport.width,
                  minHeight: viewport.height,
                ),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(_kPadding - kCanvasOutset),
                    child: view,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Reports after the frame, and only on change, so layout never notifies.
  static void _reportFit(AppState app, double value, BuildContext context) {
    if ((app.fitScale - value).abs() <= 1e-6) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      if ((app.fitScale - value).abs() > 1e-6) app.fitScale = value;
    });
  }
}

/// The interactive canvas as a drop target for image files: dropped files are
/// inserted where they land, and a 2 px accent outline frames the slide while
/// a file is dragged over.
class _DroppableCanvas extends StatefulWidget {
  const _DroppableCanvas({
    required this.app,
    required this.interactionKey,
    required this.slideSize,
    required this.scale,
    required this.child,
  });

  final AppState app;
  final GlobalKey<CanvasInteractionState> interactionKey;
  final core.Size2 slideSize;
  final double scale;
  final Widget child;

  @override
  State<_DroppableCanvas> createState() => _DroppableCanvasState();
}

class _DroppableCanvasState extends State<_DroppableCanvas> {
  final GlobalKey _targetKey = GlobalKey();
  bool _hovering = false;

  void _setHover(bool value) {
    if (_hovering != value && mounted) setState(() => _hovering = value);
  }

  void _onDrop(List<DroppedFile> files, Offset local) {
    final target = _targetKey.currentContext?.findRenderObject();
    final canvas = widget.interactionKey.currentState;
    if (target is! RenderBox || !target.attached || canvas == null) return;
    final at = canvas.slidePointFromGlobal(target.localToGlobal(local));
    // Never throws: the inserter reports every failure itself.
    widget.app.insertDroppedImages(files, at);
  }

  @override
  Widget build(BuildContext context) {
    return ImageDropTarget(
      onDrop: _onDrop,
      onHover: _setHover,
      child: KeyedSubtree(
        key: _targetKey,
        child: Stack(
          children: [
            widget.child,
            if (_hovering)
              Positioned(
                left: kCanvasOutset,
                top: kCanvasOutset,
                width: widget.slideSize.width * widget.scale,
                height: widget.slideSize.height * widget.scale,
                child: const IgnorePointer(
                  child: DecoratedBox(
                    key: Key('drop_outline'),
                    decoration: BoxDecoration(
                      border: Border.fromBorderSide(
                        BorderSide(
                          color: FreenoteTheme.selectionAccent,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
