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
import '../geometry_math.dart';
import '../media_images.dart';
import '../object_views/image_view.dart';
import '../object_views/resource_image.dart';
import '../text_edit/text_edit_session.dart';
import '../text_edit/text_editor_overlay.dart';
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
  State<CanvasInteraction> createState() => CanvasInteractionState();
}

/// The state of a [CanvasInteraction]: public for [slidePointFromGlobal].
class CanvasInteractionState extends State<CanvasInteraction> {
  late CanvasController _controller = _newController();
  final FocusNode _focus = FocusNode(debugLabel: 'canvas');
  final ClickCounter _clicks = ClickCounter();
  AppState? _app;
  int? _pointer;
  MouseCursor _cursor = SystemMouseCursors.basic;

  /// The open in-place text editor, or null.
  TextEditSession? _edit;
  EditorStart _editStart = const StartAtEnd();

  /// Set just before asking the controller to edit: how the editor opens.
  EditorStart? _nextStart;

  CanvasController _newController() =>
      CanvasController(session: widget.session, scale: () => widget.scale)
        ..addListener(_onController);

  void _onController() {
    _syncEdit();
    _syncCropFromController();
  }

  void _syncCropFromController() {
    final app = _app;
    if (app == null) return;
    final current = _controller.cropObject;
    if (app.cropObject != current) {
      app.setCropObject(current);
    }
  }

  void _syncCropFromApp() {
    final want = _app?.cropObject;
    if (want == _controller.cropObject) return;
    if (want == null) {
      _controller.endCrop();
    } else if (_controller.beginCrop(want)) {
      _focus.requestFocus();
    }
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
    widget.session.addListener(_onSession);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = FreenoteScope.of(context);
    if (!identical(app, _app)) {
      _app?.removeListener(_onApp);
      _app = app..addListener(_onApp);
      if (app.pendingTextEdit != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _takeEditRequest();
        });
      }
    }
  }

  @override
  void didUpdateWidget(CanvasInteraction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.session, widget.session)) {
      // The oldWidget session was flushed before the swap; nothing to write.
      _closeEditLater(commit: false);
      oldWidget.session.removeListener(_onSession);
      widget.session.addListener(_onSession);
      _controller.dispose();
      _controller = _newController();
      _pointer = null;
      _clicks.reset();
    } else if (_edit != null && _edit!.slide != widget.slide.id) {
      _closeEditLater(commit: true);
    }
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSession);
    _closeEditLater(commit: true);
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
    if (!identical(app.session, widget.session)) {
      _cancel();
      // Swapped out: the session was flushed first; discard.
      _closeEdit(commit: false);
      return;
    }
    if (app.modalOpen) _cancel();
    if (app.pendingTextEdit != null) _takeEditRequest();
    _syncCropFromApp();
  }

  // ----------------------------------------------------------- text editing

  /// Opens the editor a command asked for (Insert Text Box) when its object
  /// is on this canvas's slide.
  void _takeEditRequest() {
    final app = _app;
    final id = app?.pendingTextEdit;
    if (app == null || id == null || _blocked) return;
    final l = core.locateObject(widget.session.presentation, id);
    if (l == null || l.slide?.id != widget.slide.id) return;
    final r = app.takeTextEditRequest()!;
    _beginEdit(
      r.object,
      r.selectAll ? const StartSelectAll() : const StartAtEnd(),
    );
  }

  bool _beginEdit(core.ObjectId id, EditorStart start) {
    _nextStart = start;
    try {
      return _controller.beginTextEdit(id);
    } finally {
      _nextStart = null;
    }
  }

  /// Opens or closes the editor to match the controller's editingObject.
  void _syncEdit() {
    final want = _controller.editingObject;
    if (_edit?.object == want) return;
    if (_edit != null) _closeEdit(commit: true);
    if (want == null || _app == null) return;
    final l = core.locateObject(widget.session.presentation, want);
    if (l == null || l.slide?.id != widget.slide.id) {
      // Not on this canvas's slide (yet): nothing to edit here.
      _controller.endTextEdit();
      return;
    }
    final e = _edit = TextEditSession(
      session: widget.session,
      object: want,
      slide: widget.slide.id,
    );
    // Without an explicit start it was a double click: the word under it.
    final down = _lastDown;
    _editStart =
        _nextStart ?? (down == null ? const StartAtEnd() : StartAtPoint(down));
    applyEditorStart(e.controller, _editStart);
    e.focusNode.addListener(_onEditFocus);
    _app!
      ..editors.register(kCanvasTextEditorKey, _flushEdit)
      ..textEdit = e;
    setState(() {});
  }

  void _flushEdit() => _edit?.commit();

  /// Blur commits (once: an unchanged text writes nothing); the editor
  /// stays open.
  void _onEditFocus() {
    final e = _edit;
    if (e != null && !e.focusNode.hasFocus) e.commit();
  }

  /// Ends editing: commits (or discards) and removes the editor.
  void _closeEdit({required bool commit, bool refocus = false}) {
    final e = _edit;
    if (e == null) return;
    _edit = null;
    e.focusNode.removeListener(_onEditFocus);
    final app = _app;
    app?.editors.unregister(kCanvasTextEditorKey, ifCurrent: _flushEdit);
    final hadFocus = e.focusNode.hasFocus;
    if (commit) {
      e.commit(ending: true);
    } else {
      e.discard();
    }
    if (app != null && identical(app.textEdit, e)) app.textEdit = null;
    if (_controller.editingObject == e.object) _controller.endTextEdit();
    if (refocus || hadFocus) _focus.requestFocus();
    if (mounted) setState(() {});
    // The editor widget still holds the controller until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => e.dispose());
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// [_closeEdit] for when the tree is locked (build, unmount): the commit
  /// and the app-state change wait for a microtask, with the session and
  /// object captured; a replaced session or vanished object writes nothing.
  void _closeEditLater({required bool commit}) {
    final e = _edit;
    if (e == null) return;
    _edit = null;
    e.focusNode.removeListener(_onEditFocus);
    final app = _app;
    app?.editors.unregister(kCanvasTextEditorKey, ifCurrent: _flushEdit);
    if (!commit) e.discard();
    e.commitLater(() => app == null || identical(app.session, e.session));
    scheduleMicrotask(() {
      try {
        if (app != null && identical(app.textEdit, e)) app.textEdit = null;
      } on Object {
        // The app state went away too.
      }
    });
    if (_controller.editingObject == e.object) {
      scheduleMicrotask(_controller.endTextEdit);
    }
  }

  /// Follows the document while editing: the object gone (undo of its
  /// insertion, a remote delete) discards the editor; another selection
  /// (a click elsewhere, a slide switch) commits and ends it; otherwise a
  /// store change to the text reaches the editor unless the user has typed.
  void _onSession() {
    final e = _edit;
    if (e == null) return;
    if (!e.alive) {
      _closeEdit(commit: false);
      return;
    }
    final sel = widget.session.selection;
    final same =
        sel is ObjectSelection &&
        sel.slide == e.slide &&
        sel.objects.length == 1 &&
        sel.objects.contains(e.object);
    if (!same) {
      _closeEdit(commit: true);
      return;
    }
    e.syncFromStore();
  }

  // ----------------------------------------------------------------- input

  Offset _slidePoint(Offset local) =>
      (local - const Offset(kCanvasOutset, kCanvasOutset)) / widget.scale;

  /// The slide point (points, origin top-left of the slide) under the
  /// [global] position, through the same mapping as pointer input (outset,
  /// scale, and any scrolling the box sits in).
  Offset slidePointFromGlobal(Offset global) {
    final box = context.findRenderObject()! as RenderBox;
    return _slidePoint(box.globalToLocal(global));
  }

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

  Offset? _lastDown;

  void _onDown(PointerDownEvent e) {
    if (_blocked || e.buttons != kPrimaryButton) return;
    final edit = _edit;
    if (edit != null) {
      final g = edit.liveGeometry;
      if (g != null && hitObject(g, _slidePoint(e.localPosition))) {
        // The editor places the caret itself.
        _clicks.reset();
        return;
      }
      // A click outside commits and ends editing, then acts as usual.
      _closeEdit(commit: true);
    }
    _lastDown = e.position;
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
      if (_edit != null) {
        // Esc ends editing (committing); the object stays selected.
        _closeEdit(commit: true, refocus: true);
        return KeyEventResult.handled;
      }
      if (_controller.mode == CanvasMode.crop) {
        _controller.endCrop();
        _app?.setCropObject(null);
        return KeyEventResult.handled;
      }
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
    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        e is KeyDownEvent &&
        _edit == null &&
        identical(primaryFocus, _focus) &&
        !_blocked &&
        _controller.gesture is IdleGesture) {
      final sel = widget.session.selection;
      if (sel is ObjectSelection &&
          sel.objects.length == 1 &&
          _beginEdit(sel.objects.single, const StartAtEnd())) {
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

  /// The gesture preview, plus the live (auto-grown) box of the edited text
  /// box so its fill and stroke follow the editor.
  /// The 1-based position of the slide, for a slide number placeholder.
  int? _slideNumber() {
    final i = widget.session.presentation.slides.indexWhere(
      (s) => s.id == widget.slide.id,
    );
    return i < 0 ? null : i + 1;
  }

  Map<core.ObjectId, core.Geometry> _overrides() {
    final e = _edit;
    final g = e?.liveGeometry;
    if (e == null || g == null) return _controller.preview;
    return {..._controller.preview, e.object: g};
  }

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
                    listenable: Listenable.merge([
                      _controller,
                      _edit?.controller,
                    ]),
                    builder: (context, _) => SlideView(
                      slide: widget.slide,
                      slideSize: widget.slideSize,
                      scale: scale,
                      media: widget.media,
                      images: widget.images,
                      overrides: _overrides(),
                      hiddenText: _edit?.object,
                      layout: resolveSlideLayout(
                        widget.session.presentation,
                        widget.slide,
                      ),
                      stylesheet: widget.session.presentation.stylesheet,
                      slideNumber: _slideNumber(),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: _CropOverlay(
                    controller: _controller,
                    session: widget.session,
                    slide: widget.slide.id,
                    scale: scale,
                    media: widget.media,
                    images: widget.images ?? _app?.images,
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
                if (_edit case final edit?)
                  Positioned.fill(
                    child: TextEditorOverlay(
                      key: ObjectKey(edit),
                      edit: edit,
                      scale: scale,
                      slideSize: widget.slideSize,
                      start: _editStart,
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

/// While [CanvasMode.crop] is active, draws the full source image faintly
/// beyond the crop frame and the live cropped image inside the frame so both
/// panning and frame-resizing preview smoothly without writing to the store.
class _CropOverlay extends StatelessWidget {
  const _CropOverlay({
    required this.controller,
    required this.session,
    required this.slide,
    required this.scale,
    required this.media,
    required this.images,
  });

  final CanvasController controller;
  final DocumentSession session;
  final core.ObjectId slide;
  final double scale;
  final MediaLookup? media;
  final MediaImages? images;

  @override
  Widget build(BuildContext context) {
    final imgs = images;
    if (imgs == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([controller, session]),
      builder: (context, _) {
        final id = controller.cropObject;
        if (id == null) return const SizedBox.shrink();
        final loc = core.locateObject(session.presentation, id);
        if (loc == null ||
            loc.slide?.id != slide ||
            loc.object.object is! core.ImageObject) {
          return const SizedBox.shrink();
        }
        final imgObj = loc.object.object as core.ImageObject;
        final frameGeom = controller.preview[id] ?? imgObj.geometry;
        final liveCrop = controller.cropPreview ?? imgObj.crop;
        final fullGeom = fullImageGeometry(frameGeom, liveCrop);
        return IgnorePointer(
          child: ResourceImage(
            resource: imgObj.resource,
            media: media,
            images: imgs,
            builder: (_, decoded) => Stack(
              clipBehavior: Clip.none,
              children: [
                _positionedImage(
                  geometry: fullGeom,
                  scale: scale,
                  child: Opacity(
                    opacity: 0.35,
                    child: CustomPaint(
                      painter: ImagePainter(
                        image: decoded,
                        crop: core.CropRect.full,
                      ),
                      size: Size.infinite,
                    ),
                  ),
                ),
                _positionedImage(
                  geometry: frameGeom,
                  scale: scale,
                  child: CustomPaint(
                    painter: ImagePainter(
                      image: decoded,
                      crop: liveCrop,
                      mask: imgObj.mask,
                      stroke: imgObj.stroke,
                    ),
                    size: Size.infinite,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static Widget _positionedImage({
    required core.Geometry geometry,
    required double scale,
    required Widget child,
  }) {
    Widget body = child;
    if (geometry.flipHorizontal || geometry.flipVertical) {
      body = Transform.scale(
        scaleX: geometry.flipHorizontal ? -1 : 1,
        scaleY: geometry.flipVertical ? -1 : 1,
        child: body,
      );
    }
    if (geometry.rotation != 0) {
      body = Transform.rotate(
        angle: -geometry.rotation * 3.141592653589793 / 180,
        child: body,
      );
    }
    return Positioned(
      left: geometry.position.x * scale,
      top: geometry.position.y * scale,
      width: geometry.size.width * scale,
      height: geometry.size.height * scale,
      child: body,
    );
  }
}
