import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../app/app_state.dart';
import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../document/document_session.dart';
import '../../document/object_commands.dart';
import '../../document/selection.dart';
import '../../shell/canvas/slide_view.dart';
import '../canvas_controller.dart';
import '../media_images.dart';
import 'click_counter.dart';
import 'guides_overlay.dart';
import '../selection_frame.dart';
import 'selection_overlay.dart';

/// Screen pixels the interactive area reaches past each slide edge, so
/// handles hanging off the slide can be grabbed. Matches the viewport's
/// margin around the slide.
const kCanvasOutset = 40.0;

/// The interactive canvas: [slide] painted at [scale] with pointer
/// selection, dragging, marquee, resize and rotate handles (a
/// [CanvasController]), keyboard nudge and the [CanvasSelectionOverlay].
///
/// It is the slide-sized box plus [kCanvasOutset] screen pixels on every
/// side (pointer input there reaches handles off the slide; a press there
/// that hits no handle is an empty-canvas press); the slide, painted with
/// [decoration], sits at (outset, outset). The gesture is cancelled (nothing
/// written) on Esc, pointer cancel, a modal opening, a session swap and
/// disposal.
class CanvasInteraction extends StatefulWidget {
  const CanvasInteraction({
    super.key,
    required this.session,
    required this.slide,
    required this.slideSize,
    required this.scale,
    this.media,
    this.images,
    this.decoration,
  });

  final DocumentSession session;
  final core.Slide slide;
  final core.Size2 slideSize;
  final double scale;
  final MediaLookup? media;
  final MediaImages? images;

  /// Painted around the slide itself (not the outset), e.g. its shadow.
  final Decoration? decoration;

  @override
  State<CanvasInteraction> createState() => _CanvasInteractionState();
}

class _CanvasInteractionState extends State<CanvasInteraction> {
  late CanvasController _controller = _newController();
  final FocusNode _focus = FocusNode(debugLabel: 'canvas');
  final ClickCounter _clicks = ClickCounter();
  AppState? _app;
  int? _pointer;
  MouseCursor _cursor = SystemMouseCursors.basic;

  CanvasController _newController() =>
      CanvasController(session: widget.session, scale: () => widget.scale);

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = FreenoteScope.of(context);
    if (!identical(app, _app)) {
      _app?.removeListener(_onApp);
      _app = app..addListener(_onApp);
    }
  }

  @override
  void didUpdateWidget(CanvasInteraction old) {
    super.didUpdateWidget(old);
    if (!identical(old.session, widget.session)) {
      _controller.dispose();
      _controller = _newController();
      _pointer = null;
      _clicks.reset();
    }
  }

  @override
  void dispose() {
    _app?.removeListener(_onApp);
    _focus.removeListener(_onFocus);
    final app = _app;
    if (app != null && _focus.hasFocus) {
      // Not now: the tree is locked while this element unmounts.
      scheduleMicrotask(() {
        try {
          app.canvasFocused = false;
        } on Object {
          // The app state went away too.
        }
      });
    }
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocus() {
    _app?.canvasFocused = _focus.hasFocus;
  }

  void _onApp() {
    final app = _app!;
    if (app.modalOpen || !identical(app.session, widget.session)) _cancel();
  }

  // ----------------------------------------------------------------- input

  Offset _slidePoint(Offset local) =>
      (local - const Offset(kCanvasOutset, kCanvasOutset)) / widget.scale;

  static Modifiers _modifiers() {
    final k = HardwareKeyboard.instance;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    return Modifiers(
      shift: k.isShiftPressed,
      alt: k.isAltPressed,
      command: mac ? k.isMetaPressed : k.isControlPressed,
    );
  }

  bool get _blocked {
    final app = _app;
    return app == null ||
        app.modalOpen ||
        !identical(app.session, widget.session);
  }

  void _onDown(PointerDownEvent e) {
    if (_blocked || e.buttons != kPrimaryButton) return;
    _focus.requestFocus();
    if (_pointer != null) _controller.cancel();
    _pointer = e.pointer;
    final count = _clicks.register(e.timeStamp, e.position);
    _controller.pointerDown(
      _slidePoint(e.localPosition),
      _modifiers(),
      clickCount: count,
    );
    _updateCursor(e.localPosition);
  }

  void _onMove(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    if (_blocked) return _cancel();
    _controller.pointerMove(_slidePoint(e.localPosition), _modifiers());
  }

  void _onUp(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (_blocked) return _cancel();
    // A press after a drag starts a new click run.
    if (_controller.dragging) _clicks.reset();
    _controller.pointerUp(_slidePoint(e.localPosition), _modifiers());
    _updateCursor(e.localPosition);
  }

  void _onCancel(PointerCancelEvent e) {
    if (e.pointer == _pointer) _cancel();
  }

  void _cancel() {
    _pointer = null;
    _clicks.reset();
    _controller.cancel();
  }

  void _onHover(PointerEvent e) => _updateCursor(e.localPosition);

  /// Grabbing while rotating; the handle's resize cursor while resizing;
  /// otherwise the hovered handle's cursor, move over a draggable object
  /// or the arrow.
  void _updateCursor(Offset local) {
    final p = _slidePoint(local);
    final c = switch (_controller.gesture) {
      RotateGesture() => SystemMouseCursors.grabbing,
      ResizeGesture(:final handle, :final current) => resizeCursorFor(
        handle,
        current.rotation,
      ),
      _ => _idleCursor(p),
    };
    if (c != _cursor) setState(() => _cursor = c);
  }

  MouseCursor _idleCursor(Offset p) {
    _controller.hover(p);
    return switch (_controller.hoveredHandle) {
      RotateHandle() => SystemMouseCursors.grab,
      ResizeHandle(:final handle) => resizeCursorFor(
        handle,
        _controller.handleFrame?.box.rotation ?? 0,
      ),
      null =>
        _controller.canDragAt(p)
            ? SystemMouseCursors.move
            : SystemMouseCursors.basic,
    };
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (e is! KeyDownEvent) return KeyEventResult.ignored;
      if (_controller.gesture is! IdleGesture) {
        _cancel();
        return KeyEventResult.handled;
      }
      final s = widget.session;
      if (s.selection is ObjectSelection && _app?.textEdit == null) {
        s.select(SlideSelection([widget.slide.id]));
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final dir = switch (key) {
      LogicalKeyboardKey.arrowLeft => const Offset(-1, 0),
      LogicalKeyboardKey.arrowRight => const Offset(1, 0),
      LogicalKeyboardKey.arrowUp => const Offset(0, -1),
      LogicalKeyboardKey.arrowDown => const Offset(0, 1),
      _ => null,
    };
    if (dir == null || _blocked || _app!.textEdit != null) {
      return KeyEventResult.ignored;
    }
    if (_controller.gesture is! IdleGesture) return KeyEventResult.handled;
    final s = widget.session;
    if (s.selection is! ObjectSelection) return KeyEventResult.ignored;
    s.nudge(dir * (HardwareKeyboard.instance.isShiftPressed ? 10 : 1));
    return KeyEventResult.handled;
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final scale = widget.scale;
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: MouseRegion(
        cursor: _cursor,
        onEnter: _onHover,
        onHover: _onHover,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onDown,
          onPointerMove: _onMove,
          onPointerUp: _onUp,
          onPointerCancel: _onCancel,
          child: Padding(
            padding: const EdgeInsets.all(kCanvasOutset),
            child: Stack(
              // Handles and the lock badge may reach past the slide's edge.
              clipBehavior: Clip.none,
              children: [
                DecoratedBox(
                  decoration: widget.decoration ?? const BoxDecoration(),
                  // Only the slide rebuilds as the preview changes.
                  child: ListenableBuilder(
                    listenable: _controller,
                    builder: (context, _) => SlideView(
                      slide: widget.slide,
                      slideSize: widget.slideSize,
                      scale: scale,
                      media: widget.media,
                      images: widget.images,
                      overrides: _controller.preview,
                    ),
                  ),
                ),
                Positioned.fill(
                  child: CanvasSelectionOverlay(
                    controller: _controller,
                    session: widget.session,
                    slide: widget.slide.id,
                    scale: scale,
                  ),
                ),
                Positioned.fill(
                  child: GuidesOverlay(
                    controller: _controller,
                    scale: scale,
                    outset: kCanvasOutset,
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: ListenableBuilder(
                      listenable: _controller,
                      builder: (context, _) => CustomPaint(
                        painter: MarqueePainter(_controller.marquee, scale),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The marquee: a 1-pixel accent outline with a 10% accent fill. [rect] is
/// in slide space.
class MarqueePainter extends CustomPainter {
  const MarqueePainter(this.rect, this.scale);

  final Rect? rect;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final r = rect;
    if (r == null) return;
    final screen = Rect.fromLTRB(
      r.left * scale,
      r.top * scale,
      r.right * scale,
      r.bottom * scale,
    );
    const accent = FreenoteTheme.selectionAccent;
    canvas
      ..drawRect(screen, Paint()..color = accent.withValues(alpha: 0.1))
      ..drawRect(
        screen,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = accent,
      );
  }

  @override
  bool shouldRepaint(MarqueePainter old) =>
      old.rect != rect || old.scale != scale;
}
