import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../document/document_session.dart';
import '../document/object_commands.dart';
import '../document/selection.dart';
import 'geometry_math.dart';
import 'selection_frame.dart';
import 'snap_engine.dart';

/// Modifier keys held during a pointer event. [command] is ⌘ on macOS and
/// Ctrl elsewhere.
final class Modifiers {
  const Modifiers({this.shift = false, this.alt = false, this.command = false});

  final bool shift, alt, command;

  /// Shift or command: the modifiers that extend a selection.
  bool get extend => shift || command;

  @override
  bool operator ==(Object other) =>
      other is Modifiers &&
      other.shift == shift &&
      other.alt == alt &&
      other.command == command;

  @override
  int get hashCode => Object.hash(shift, alt, command);

  @override
  String toString() => 'Modifiers(shift: $shift, alt: $alt, command: $command)';
}

/// Screen pixels a press must travel before it becomes a drag.
const kDragThreshold = 3.0;

/// The interaction mode of a [CanvasController].
enum CanvasMode { normal, crop }

// ------------------------------------------------------------ gesture states

/// The state of the single pointer gesture a [CanvasController] tracks.
///
/// Later tasks add states here (resize and rotate handles, crop); each
/// state records the document [revision] it started at, and a gesture whose
/// document changed underneath it is cancelled.
sealed class CanvasGesture {
  const CanvasGesture();
}

/// No pointer is down.
final class IdleGesture extends CanvasGesture {
  const IdleGesture();
}

/// A pointer is down but has not moved past the drag threshold: still a
/// click.
final class PendingGesture extends CanvasGesture {
  const PendingGesture({
    required this.slide,
    required this.start,
    required this.revision,
    this.target,
    this.draggable = false,
    this.collapseTo,
    this.additive = false,
    this.base = const {},
  });

  final core.ObjectId slide;
  final Offset start;
  final int revision;

  /// The object pressed, or null on empty space.
  final core.ObjectId? target;

  /// Whether moving past the threshold drags the selection.
  final bool draggable;

  /// The object the selection collapses to if the press ends as a click.
  final core.ObjectId? collapseTo;

  /// On empty space: whether a marquee adds to [base].
  final bool additive;
  final Set<core.ObjectId> base;
}

/// Dragging the selection's movable objects by [delta].
final class MoveGesture extends CanvasGesture {
  const MoveGesture({
    required this.slide,
    required this.start,
    required this.revision,
    required this.movers,
    required this.duplicate,
    this.delta = Offset.zero,
  });

  final core.ObjectId slide;
  final Offset start;
  final int revision;

  /// The moved objects as they were at the start (top-level within the
  /// selection, movable).
  final List<core.SlideObject> movers;

  /// Alt was held when the drag started: pointer up duplicates instead.
  final bool duplicate;

  /// The drag so far, snapped to guides unless snapping is off.
  final Offset delta;
}

/// Dragging a selection rectangle from [start] to [current].
final class MarqueeGesture extends CanvasGesture {
  const MarqueeGesture({
    required this.slide,
    required this.start,
    required this.current,
    required this.revision,
    required this.additive,
    required this.base,
  });

  final core.ObjectId slide;
  final Offset start, current;
  final int revision;
  final bool additive;
  final Set<core.ObjectId> base;

  Rect get rect => Rect.fromPoints(start, current);
}

/// A drag that does nothing (it started on a locked or deselected object);
/// it swallows the pointer until it is released.
final class InertGesture extends CanvasGesture {
  const InertGesture(this.revision);

  final int revision;
}

/// Dragging a resize [handle] of the selection [frame].
final class ResizeGesture extends CanvasGesture {
  const ResizeGesture({
    required this.slide,
    required this.start,
    required this.revision,
    required this.handle,
    required this.frame,
    required this.current,
    this.moved = false,
  });

  final core.ObjectId slide;
  final Offset start;
  final int revision;
  final Handle handle;

  /// The selection frame (and its targets) as it was at the press.
  final SelectionFrame frame;

  /// The frame box as dragged so far.
  final core.Geometry current;

  /// The pointer has travelled past [kDragThreshold]; until then the press
  /// is a click and pointer up writes nothing.
  final bool moved;
}

/// Dragging the rotate handle of the selection [frame].
final class RotateGesture extends CanvasGesture {
  const RotateGesture({
    required this.slide,
    required this.start,
    required this.revision,
    required this.frame,
    required this.current,
    this.moved = false,
  });

  final core.ObjectId slide;
  final Offset start;
  final int revision;

  /// The selection frame (and its targets) as it was at the press.
  final SelectionFrame frame;

  /// The frame box as rotated so far.
  final core.Geometry current;

  /// The pointer has travelled past [kDragThreshold]; until then the press
  /// is a click and pointer up writes nothing.
  final bool moved;
}

/// Panning the crop rectangle inside the image in [CanvasMode.crop].
final class CropPanGesture extends CanvasGesture {
  const CropPanGesture({
    required this.slide,
    required this.object,
    required this.start,
    required this.revision,
    required this.geometry,
    required this.startCrop,
    required this.currentCrop,
    this.moved = false,
  });

  final core.ObjectId slide;
  final core.ObjectId object;
  final Offset start;
  final int revision;
  final core.Geometry geometry;
  final core.CropRect startCrop;
  final core.CropRect currentCrop;
  final bool moved;
}

/// Dragging one of the 8 resize handles in [CanvasMode.crop].
final class CropResizeGesture extends CanvasGesture {
  const CropResizeGesture({
    required this.slide,
    required this.object,
    required this.start,
    required this.revision,
    required this.handle,
    required this.startGeometry,
    required this.startCrop,
    required this.currentGeometry,
    required this.currentCrop,
    this.moved = false,
  });

  final core.ObjectId slide;
  final core.ObjectId object;
  final Offset start;
  final int revision;
  final Handle handle;
  final core.Geometry startGeometry;
  final core.CropRect startCrop;
  final core.Geometry currentGeometry;
  final core.CropRect currentCrop;
  final bool moved;
}

// --------------------------------------------------------------- controller

/// The canvas's pointer gesture state machine: click and marquee selection,
/// moving and alt-duplicating objects, and resizing or rotating the
/// selection by its handles. Pure Dart; points are in slide space.
///
/// Nothing is written to the document while a gesture runs; [preview],
/// [gestureFrame] and [marquee] show it. A move, duplicate, resize or
/// rotate commits as one edit at [pointerUp]; a marquee writes only the
/// selection. [cancel] (and
/// [dispose]) end any gesture without writing anything.
final class CanvasController extends ChangeNotifier {
  CanvasController({required this.session, required this.scale});

  final DocumentSession session;

  /// The current slide-to-screen scale.
  final double Function() scale;

  CanvasGesture _gesture = const IdleGesture();
  Map<core.ObjectId, core.Geometry> _preview = const {};
  List<Guide> _guides = const [];
  Offset? _pointerAt;
  FrameHandle? _hovered;
  bool _disposed = false;

  /// The current gesture.
  CanvasGesture get gesture => _gesture;

  /// Geometry overrides for painting the objects being dragged (their
  /// descendants included); empty when no move runs.
  ///
  /// An alt-drag previews the originals moving: on release they snap back
  /// and the copies appear at the dragged position.
  Map<core.ObjectId, core.Geometry> get preview => _preview;

  /// The smart guides of the snap the current move or resize shows; empty
  /// when nothing snaps (or command is held), and when no gesture runs.
  List<Guide> get guides => _guides;

  /// What the live measurement tooltip shows: `X: 120  Y: 80` (the
  /// selection's top-left, points) while moving, `W: 300  H: 200` while
  /// resizing, `45°` while rotating; null otherwise (and before a press
  /// has become a drag). Not stored in the document.
  String? get measurementLabel => switch (_gesture) {
    MoveGesture g => _moveLabel(g),
    ResizeGesture(:final current, :final moved) when moved => _pair(
      'W',
      current.size.width,
      'H',
      current.size.height,
    ),
    RotateGesture(:final current, :final moved) when moved =>
      current.rotation.isFinite ? '${current.rotation.round()}°' : null,
    _ => null,
  };

  /// The pointer's slide position for placing the measurement tooltip, or
  /// null when there is no [measurementLabel].
  Offset? get pointerSlidePoint => measurementLabel == null ? null : _pointerAt;

  String? _moveLabel(MoveGesture g) {
    final r = unionBounds([for (final o in g.movers) o.object.geometry]);
    return _pair('X', r.left + g.delta.dx, 'Y', r.top + g.delta.dy);
  }

  static String? _pair(String a, double x, String b, double y) =>
      x.isFinite && y.isFinite ? '$a: ${x.round()}  $b: ${y.round()}' : null;

  /// The marquee rectangle in slide space, or null.
  Rect? get marquee => switch (_gesture) {
    MarqueeGesture g => g.rect,
    _ => null,
  };

  /// A move, marquee, resize, rotate or crop is in progress.
  bool get dragging =>
      _gesture is MoveGesture ||
      _gesture is MarqueeGesture ||
      _gesture is ResizeGesture ||
      _gesture is RotateGesture ||
      _gesture is CropPanGesture ||
      _gesture is CropResizeGesture;

  /// The selection frame box while a resize, rotate or crop-resize runs (for a
  /// multi-selection rotate it carries the rotation, which nothing
  /// stores), or null.
  core.Geometry? get gestureFrame => switch (_gesture) {
    ResizeGesture(:final current) || RotateGesture(:final current) => current,
    CropResizeGesture(:final currentGeometry) => currentGeometry,
    _ => null,
  };

  /// The live crop rectangle while panning or resizing a crop, or null.
  core.CropRect? get cropPreview => switch (_gesture) {
    CropPanGesture(:final currentCrop) ||
    CropResizeGesture(:final currentCrop) => currentCrop,
    _ => null,
  };

  /// The handle under the pointer as of the last [hover], or null.
  FrameHandle? get hoveredHandle => _hovered;

  /// The frame of the selection on the focused slide when it shows
  /// handles, or null.
  SelectionFrame? get handleFrame {
    final slide = session.focusedSlide;
    if (slide == null) return null;
    final f = selectionFrameFor(session, slide);
    return f != null && f.hasHandles ? f : null;
  }

  /// The handle of the selection frame a press at [slidePoint] would grab,
  /// or null. Handles win over objects under them.
  FrameHandle? handleAt(Offset slidePoint) {
    final f = handleFrame;
    if (f == null) return null;
    final h = _handleOf(f, slidePoint);
    if (mode == CanvasMode.crop && h is RotateHandle) return null;
    return h;
  }

  /// [handleAtPoint] on [f], with the targets' boxes as the body (inside
  /// it only a handle's drawn square grabs it).
  FrameHandle? _handleOf(SelectionFrame f, Offset p) => handleAtPoint(
    f.box,
    p,
    scale: _safeScale(),
    bodies: [for (final t in f.targets) t.object.geometry],
  );

  /// Records the handle under a hovering (buttonless) pointer at
  /// [slidePoint] in [hoveredHandle].
  void hover(Offset slidePoint) {
    if (_disposed) return;
    final h = handleAt(slidePoint);
    if (h == _hovered) return;
    _hovered = h;
    notifyListeners();
  }

  /// Whether a press at [slidePoint] would hit an object that can be dragged
  /// (selectable, known and not effectively locked). For the cursor.
  bool canDragAt(Offset slidePoint) {
    final slide = _focused;
    if (slide == null) return false;
    final path = _hitPath(slide.contents, slidePoint);
    if (path == null) return false;
    final i = _targetIndex(slide.id, path, 1);
    return !_pathLocked(path, i);
  }

  core.ObjectId? _editing;

  /// The text box or shape whose text is being edited in place, or null.
  /// Set by a double click on one ([pointerDown] with `clickCount: 2`) or
  /// [beginTextEdit]; cleared by [endTextEdit]. Listeners are notified.
  core.ObjectId? get editingObject => _editing;

  /// Whether [id] can be edited in place: a live text box or shape on the
  /// focused slide, not effectively locked.
  bool canEditText(core.ObjectId id) {
    final l = core.locateObject(session.presentation, id);
    if (l == null || l.slide == null || l.slide!.id != session.focusedSlide) {
      return false;
    }
    final o = l.object.object;
    if (o is! core.Textbox && o is! core.ShapeObject) return false;
    // A slide number is numbered automatically: never edited in place.
    if (l.object.placeholderType == core.PlaceholderType.slideNumber) {
      return false;
    }
    return !o.locked && !l.ancestors.any((a) => a.object.locked);
  }

  /// Starts editing [id] (selecting it alone); false when it cannot be
  /// edited. A running gesture is cancelled.
  bool beginTextEdit(core.ObjectId id) {
    if (_disposed || !canEditText(id)) return false;
    final slide = session.focusedSlide!;
    final sel = session.selection;
    if (!(sel is ObjectSelection &&
        sel.slide == slide &&
        sel.objects.length == 1 &&
        sel.objects.contains(id))) {
      session.select(ObjectSelection(slide, {id}));
    }
    if (_editing == id) return true;
    _editing = id;
    notifyListeners();
    return true;
  }

  /// Ends in-place editing (the editor itself commits or discards).
  void endTextEdit() {
    if (_disposed || _editing == null) return;
    _editing = null;
    notifyListeners();
  }

  core.ObjectId? _cropObject;

  /// The current mode: [CanvasMode.crop] while cropping an image, else
  /// [CanvasMode.normal].
  CanvasMode get mode =>
      _cropObject != null ? CanvasMode.crop : CanvasMode.normal;

  /// The image object currently in crop mode, or null.
  core.ObjectId? get cropObject => _cropObject;

  /// Whether [id] can enter crop mode: a live, unlocked [core.ImageObject] on
  /// the focused slide.
  bool canEnterCrop(core.ObjectId id) {
    final l = core.locateObject(session.presentation, id);
    if (l == null || l.slide == null || l.slide!.id != session.focusedSlide) {
      return false;
    }
    final o = l.object.object;
    if (o is! core.ImageObject) return false;
    return !o.locked && !l.ancestors.any((a) => a.object.locked);
  }

  /// Enters crop mode for [id] (selecting it alone if needed); returns false
  /// when [id] cannot be cropped (locked, non-image, missing).
  bool beginCrop(core.ObjectId id) {
    if (_disposed || !canEnterCrop(id)) return false;
    cancel();
    endTextEdit();
    final slide = session.focusedSlide!;
    final sel = session.selection;
    if (!(sel is ObjectSelection &&
        sel.slide == slide &&
        sel.objects.length == 1 &&
        sel.objects.contains(id))) {
      session.select(ObjectSelection(slide, {id}));
    }
    if (_cropObject == id) return true;
    _cropObject = id;
    notifyListeners();
    return true;
  }

  /// Leaves crop mode, cancelling any in-progress crop drag without edits.
  void endCrop() {
    if (_disposed || _cropObject == null) return;
    cancel();
    _cropObject = null;
    notifyListeners();
  }

  void pointerDown(Offset slidePoint, Modifiers m, {int clickCount = 1}) {
    if (_disposed) return;
    if (_gesture is! IdleGesture) cancel();
    final slide = _focused;
    if (slide == null) return;
    final revision = session.revision;
    if (_cropObject != null) {
      if (_handleCropPointerDown(slide.id, slidePoint, revision)) return;
      // Clicking outside the cropped image leaves crop mode and falls through.
      endCrop();
    }
    if (_startHandleGesture(slide.id, slidePoint, revision)) return;
    final current = _selectedIds(slide.id);
    final path = _hitPath(slide.contents, slidePoint);
    if (path == null) {
      if (!m.extend) session.select(SlideSelection([slide.id]));
      _gesture = PendingGesture(
        slide: slide.id,
        start: slidePoint,
        revision: revision,
        additive: m.extend,
        base: m.extend ? current : const {},
      );
      return;
    }
    final i = _targetIndex(slide.id, path, clickCount);
    final target = path[i].id;
    final movable = !_pathLocked(path, i);
    // A double click on a text box or shape edits its text; the rest of
    // the press does nothing.
    if (clickCount == 2 &&
        !m.extend &&
        path[i].object is! core.Group &&
        beginTextEdit(target)) {
      _gesture = InertGesture(session.revision);
      return;
    }
    core.ObjectId? collapseTo;
    var selected = true;
    if (m.extend) {
      final next = {...current};
      if (!next.remove(target)) next.add(target);
      selected = next.contains(target);
      _selectIds(slide.id, next);
    } else if (current.contains(target)) {
      if (current.length > 1) collapseTo = target;
    } else {
      _selectIds(slide.id, {target});
    }
    _gesture = PendingGesture(
      slide: slide.id,
      start: slidePoint,
      revision: session.revision,
      target: target,
      draggable: movable && selected,
      collapseTo: collapseTo,
    );
  }

  void pointerMove(Offset slidePoint, Modifiers m) {
    if (_disposed || _stale()) return;
    if (slidePoint.dx.isFinite && slidePoint.dy.isFinite) {
      _pointerAt = slidePoint;
    }
    switch (_gesture) {
      case IdleGesture() || InertGesture():
        return;
      case PendingGesture g:
        final s = _safeScale();
        if ((slidePoint - g.start).distance < kDragThreshold / s) return;
        _startDrag(g, slidePoint, m);
      case MoveGesture g:
        _moveTo(g, slidePoint, m);
      case ResizeGesture g:
        _resizeTo(g, slidePoint, m);
      case RotateGesture g:
        _rotateTo(g, slidePoint, m);
      case CropPanGesture g:
        _cropPanTo(g, slidePoint);
      case CropResizeGesture g:
        _cropResizeTo(g, slidePoint);
      case MarqueeGesture g:
        _gesture = MarqueeGesture(
          slide: g.slide,
          start: g.start,
          current: slidePoint,
          revision: g.revision,
          additive: g.additive,
          base: g.base,
        );
        notifyListeners();
    }
  }

  void pointerUp(Offset slidePoint, Modifiers m) {
    if (_disposed || _stale()) return;
    final g = _gesture;
    switch (g) {
      case IdleGesture():
        return;
      case InertGesture():
        _reset(notify: false);
      case PendingGesture(:final slide, :final collapseTo):
        _reset(notify: false);
        if (collapseTo != null) _selectIds(slide, {collapseTo});
      case MoveGesture():
        final d = _snapMove(g, slidePoint - g.start, m).$1;
        _reset();
        _commitMove(g, d);
      case MarqueeGesture():
        final rect = Rect.fromPoints(g.start, slidePoint);
        _reset();
        _commitMarquee(g, rect);
      case ResizeGesture():
        final box = _resizeSnapped(g, slidePoint, m)?.$1 ?? g.current;
        _reset();
        if (g.moved) _commitTransform(g.frame, box, 'Resize');
      case RotateGesture():
        final box = _rotatedBox(g.frame, slidePoint, m) ?? g.current;
        _reset();
        if (g.moved) _commitTransform(g.frame, box, 'Rotate');
      case CropPanGesture():
        final crop = _pannedCrop(g, slidePoint);
        _reset();
        if (g.moved && crop != g.startCrop) {
          _commitCrop(g.object, crop, null);
        }
      case CropResizeGesture():
        final (crop, geom) = _resizedCrop(g, slidePoint);
        _reset();
        if (g.moved &&
            (crop != g.startCrop || !_sameGeometry(geom, g.startGeometry))) {
          _commitCrop(g.object, crop, geom);
        }
    }
  }

  /// Ends the gesture without writing anything. The selection made by the
  /// press itself stays. Safe in any state, repeatedly, and after
  /// [dispose].
  void cancel() {
    if (_gesture is IdleGesture) return;
    _reset(notify: !_disposed);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _editing = null;
    _cropObject = null;
    _gesture = const IdleGesture();
    _preview = const {};
    _guides = const [];
    _pointerAt = null;
    _hovered = null;
    _disposed = true;
    super.dispose();
  }

  // ------------------------------------------------------------ transitions

  /// Handles a pointer press while in [CanvasMode.crop]: dragging a resize
  /// handle resizes the crop frame, dragging inside pans the crop, and
  /// clicking outside returns false so the caller leaves crop mode.
  bool _handleCropPointerDown(core.ObjectId slide, Offset p, int revision) {
    final id = _cropObject;
    if (id == null || !canEnterCrop(id)) return false;
    final sel = session.selection;
    if (sel is! ObjectSelection ||
        sel.slide != slide ||
        sel.objects.length != 1 ||
        sel.objects.single != id) {
      return false;
    }
    final loc = core.locateObject(session.presentation, id);
    if (loc == null || loc.object.object is! core.ImageObject) return false;
    final img = loc.object.object as core.ImageObject;
    final g = img.geometry;
    final f = handleFrame;
    if (f != null && f.slide == slide) {
      final h = _handleOf(f, p);
      if (h is RotateHandle && !hitObject(g, p)) {
        // The rotate handle is hidden in crop mode: a press where it sits
        // is consumed (no rotate, crop mode stays).
        _gesture = InertGesture(revision);
        return true;
      }
      if (h is ResizeHandle) {
        _gesture = CropResizeGesture(
          slide: slide,
          object: id,
          start: p,
          revision: revision,
          handle: h.handle,
          startGeometry: g,
          startCrop: img.crop,
          currentGeometry: g,
          currentCrop: img.crop,
        );
        notifyListeners();
        return true;
      }
    }
    if (hitObject(g, p)) {
      _gesture = CropPanGesture(
        slide: slide,
        object: id,
        start: p,
        revision: revision,
        geometry: g,
        startCrop: img.crop,
        currentCrop: img.crop,
      );
      notifyListeners();
      return true;
    }
    return false;
  }

  Offset _localDelta(core.Geometry g, Offset start, Offset p) {
    if (!p.dx.isFinite || !p.dy.isFinite) return Offset.zero;
    return toObjectSpace(g, p) - toObjectSpace(g, start);
  }

  core.CropRect _pannedCrop(CropPanGesture g, Offset p) {
    final d = _localDelta(g.geometry, g.start, p);
    return panCrop(
      g.startCrop,
      d,
      Size(g.geometry.size.width, g.geometry.size.height),
      flipHorizontal: g.geometry.flipHorizontal,
      flipVertical: g.geometry.flipVertical,
    );
  }

  (core.CropRect, core.Geometry) _resizedCrop(CropResizeGesture g, Offset p) {
    final d = _localDelta(g.startGeometry, g.start, p);
    final box = Size(g.startGeometry.size.width, g.startGeometry.size.height);
    final crop = resizeCrop(
      g.startCrop,
      g.handle,
      d,
      box,
      flipHorizontal: g.startGeometry.flipHorizontal,
      flipVertical: g.startGeometry.flipVertical,
    );
    final geom = cropFrameGeometry(g.startGeometry, g.startCrop, crop);
    return (crop, geom);
  }

  void _cropPanTo(CropPanGesture g, Offset p) {
    if (!_pastThreshold(g.moved, g.start, p)) return;
    final next = _pannedCrop(g, p);
    _gesture = CropPanGesture(
      slide: g.slide,
      object: g.object,
      start: g.start,
      revision: g.revision,
      geometry: g.geometry,
      startCrop: g.startCrop,
      currentCrop: next,
      moved: true,
    );
    notifyListeners();
  }

  void _cropResizeTo(CropResizeGesture g, Offset p) {
    if (!_pastThreshold(g.moved, g.start, p)) return;
    final (crop, geom) = _resizedCrop(g, p);
    if (!isFiniteGeometry(geom)) return;
    _gesture = CropResizeGesture(
      slide: g.slide,
      object: g.object,
      start: g.start,
      revision: g.revision,
      handle: g.handle,
      startGeometry: g.startGeometry,
      startCrop: g.startCrop,
      currentGeometry: geom,
      currentCrop: crop,
      moved: true,
    );
    _preview = {g.object: geom};
    notifyListeners();
  }

  void _commitCrop(
    core.ObjectId id,
    core.CropRect crop,
    core.Geometry? geometry,
  ) {
    final propValue = crop == core.CropRect.full ? null : crop.toJson();
    session.setPropsAndGeometry('Crop Image', id, {
      core.Prop.crop: propValue,
    }, geometry: geometry);
  }

  /// Starts a resize or rotate when [p] is on a handle of the selection
  /// frame. The press leaves the selection as it is.
  bool _startHandleGesture(core.ObjectId slide, Offset p, int revision) {
    final f = handleFrame;
    if (f == null || f.slide != slide) return false;
    final h = _handleOf(f, p);
    switch (h) {
      case null:
        return false;
      case ResizeHandle(:final handle):
        _gesture = ResizeGesture(
          slide: slide,
          start: p,
          revision: revision,
          handle: handle,
          frame: f,
          current: f.box,
        );
      case RotateHandle():
        _gesture = RotateGesture(
          slide: slide,
          start: p,
          revision: revision,
          frame: f,
          current: f.box,
        );
    }
    notifyListeners();
    return true;
  }

  /// The frame box after dragging [g]'s handle to [p], or null for a
  /// non-finite pointer or result. Modifiers are read on every move. No
  /// movement gives the start box itself (no minimum-size clamp).
  core.Geometry? _resizedBox(ResizeGesture g, Offset p, Modifiers m) {
    if (!p.dx.isFinite || !p.dy.isFinite) return null;
    if (p == g.start) return g.frame.box;
    final box = resizeByHandle(
      g.frame.box,
      g.handle,
      p - g.start,
      keepAspect: m.shift,
      fromCenter: m.alt,
    );
    return isFiniteGeometry(box) ? box : null;
  }

  /// The frame box turned to the pointer at [p] (the absolute angle, so a
  /// pointer on the rotate handle gives the current rotation), or null for
  /// a non-finite pointer.
  core.Geometry? _rotatedBox(SelectionFrame f, Offset p, Modifiers m) {
    if (!p.dx.isFinite || !p.dy.isFinite) return null;
    var angle = rotationFromPointer(f.box, p, snap: m.shift);
    if (!angle.isFinite) return null;
    final diff = (angle - f.box.rotation) % 360;
    if (diff < 1e-9 || 360 - diff < 1e-9) angle = f.box.rotation;
    return _withRotation(f.box, angle);
  }

  /// Whether [p] is past the drag threshold from [start] (once [moved],
  /// always).
  bool _pastThreshold(bool moved, Offset start, Offset p) =>
      moved || (p - start).distance >= kDragThreshold / _safeScale();

  void _resizeTo(ResizeGesture g, Offset p, Modifiers m) {
    if (!_pastThreshold(g.moved, g.start, p)) return;
    final r = _resizeSnapped(g, p, m);
    if (r == null) return;
    final box = r.$1;
    _transformTo(
      ResizeGesture(
        slide: g.slide,
        start: g.start,
        revision: g.revision,
        handle: g.handle,
        frame: g.frame,
        current: box,
        moved: true,
      ),
      guides: r.$2,
    );
  }

  void _rotateTo(RotateGesture g, Offset p, Modifiers m) {
    if (!_pastThreshold(g.moved, g.start, p)) return;
    final box = _rotatedBox(g.frame, p, m);
    if (box == null) return;
    _transformTo(
      RotateGesture(
        slide: g.slide,
        start: g.start,
        revision: g.revision,
        frame: g.frame,
        current: box,
        moved: true,
      ),
    );
  }

  /// Shows [g] (a resize or rotate) in [preview]: every target and its
  /// descendants mapped to the gesture's current box.
  void _transformTo(CanvasGesture g, {List<Guide> guides = const []}) {
    final (f, box) = switch (g) {
      ResizeGesture(:final frame, :final current) ||
      RotateGesture(:final frame, :final current) => (frame, current),
      _ => throw StateError('not a transform gesture'),
    };
    final preview = <core.ObjectId, core.Geometry>{};
    for (final MapEntry(key: t, value: next) in _targetsFor(f, box).entries) {
      preview[t.id] = next;
      _previewChildren(t, t.object.geometry, next, preview);
    }
    if (!preview.values.every(isFiniteGeometry)) return;
    _gesture = g;
    _preview = preview;
    _guides = guides;
    notifyListeners();
  }

  /// Each target of [f] mapped to the new frame [box]: a single target
  /// takes the box itself; several are each mapped by [applyTransform]
  /// from the old frame to the new one.
  static Map<core.SlideObject, core.Geometry> _targetsFor(
    SelectionFrame f,
    core.Geometry box,
  ) => {
    for (final t in f.targets)
      t: f.single ? box : applyTransform(t.object.geometry, f.box, box),
  };

  /// The descendants of a group [o] mapped from [oldBox] to [newBox], as
  /// [ObjectCommands.setGeometry] maps them (nested groups by the same
  /// boxes).
  static void _previewChildren(
    core.SlideObject o,
    core.Geometry oldBox,
    core.Geometry newBox,
    Map<core.ObjectId, core.Geometry> out,
  ) {
    final c = o.object;
    if (c is! core.Group) return;
    for (final child in c.children) {
      final co = child.object;
      if (co is core.UnknownObject) continue;
      out[child.id] = applyTransform(co.geometry, oldBox, newBox);
      _previewChildren(child, oldBox, newBox, out);
    }
  }

  /// Commits a resize or rotate of [f] to [box] as one edit labelled
  /// [label]; nothing when no target changes. Descendants of groups are
  /// mapped by [ObjectCommands.setGeometry].
  void _commitTransform(SelectionFrame f, core.Geometry box, String label) {
    // An unchanged frame writes nothing, not even a size repair.
    if (_sameGeometry(box, f.box)) return;
    final finals = <core.ObjectId, core.Geometry>{};
    var changed = false;
    for (final MapEntry(key: t, value: next) in _targetsFor(f, box).entries) {
      final g = repairedSize(next);
      if (g == null) continue;
      finals[t.id] = g;
      if (!_sameGeometry(g, t.object.geometry)) changed = true;
    }
    if (!changed || finals.isEmpty) return;
    try {
      session.setGeometry(finals, label: label);
    } on ArgumentError {
      // Nothing was written; the gesture is already reset.
    }
  }

  void _startDrag(PendingGesture g, Offset p, Modifiers m) {
    if (g.target == null) {
      _gesture = MarqueeGesture(
        slide: g.slide,
        start: g.start,
        current: p,
        revision: g.revision,
        additive: g.additive,
        base: g.base,
      );
      notifyListeners();
      return;
    }
    final movers = g.draggable ? _movers(g.slide) : const <core.SlideObject>[];
    if (movers.isEmpty) {
      _gesture = InertGesture(g.revision);
      return;
    }
    _moveTo(
      MoveGesture(
        slide: g.slide,
        start: g.start,
        revision: g.revision,
        movers: movers,
        duplicate: m.alt,
      ),
      p,
      m,
    );
  }

  void _moveTo(MoveGesture g, Offset p, Modifiers m) {
    if (!p.dx.isFinite || !p.dy.isFinite) return;
    final (d, guides) = _snapMove(g, p - g.start, m);
    _guides = guides;
    _gesture = MoveGesture(
      slide: g.slide,
      start: g.start,
      revision: g.revision,
      movers: g.movers,
      duplicate: g.duplicate,
      delta: d,
    );
    _preview = {
      for (final o in g.movers)
        for (final x in core.flattenObjects([translatedObject(o, d.dx, d.dy)]))
          if (x.object is! core.UnknownObject) x.id: x.object.geometry,
    };
    notifyListeners();
  }

  /// The snap radius in slide points: 6 screen pixels.
  double get _threshold => 6 / _safeScale();

  Size get _slideSize {
    final z = session.presentation.slideSize;
    return Size(z.width, z.height);
  }

  /// Rotated bounds of the visible, known, top-level objects of [slide]
  /// other than those holding (or being) one of [excluded].
  List<Rect> _otherBoxes(core.ObjectId slide, Set<core.ObjectId> excluded) {
    final s = _slide(slide);
    if (s == null) return const [];
    return [
      for (final o in s.contents)
        if (o.isVisible &&
            o.object is! core.UnknownObject &&
            !core.flattenObjects([o]).any((x) => excluded.contains(x.id)))
          rotatedBounds(o.object.geometry),
    ];
  }

  /// [d] (the raw drag of [g]) snapped so the selection's union box aligns
  /// with the slide and other objects; with its guides. Command held or a
  /// non-finite input gives [d] unchanged.
  (Offset, List<Guide>) _snapMove(MoveGesture g, Offset d, Modifiers m) {
    if (m.command || !d.dx.isFinite || !d.dy.isFinite) return (d, const []);
    final box = unionBounds([for (final o in g.movers) o.object.geometry])
        .shift(d);
    final r = snapMove(
      box,
      others: _otherBoxes(g.slide, {for (final o in g.movers) o.id}),
      slide: _slideSize,
      threshold: _threshold,
    );
    final snapped = d + r.delta;
    if (!snapped.dx.isFinite || !snapped.dy.isFinite) return (d, const []);
    return (snapped, r.guides);
  }

  /// [_resizedBox] with its dragged edges snapped. Skipped (the plain box
  /// and no guides) while command, shift or alt is held, for a rotated
  /// frame, and for an axis where snapping would shrink below
  /// [kMinObjectSize].
  (core.Geometry, List<Guide>)? _resizeSnapped(
    ResizeGesture g,
    Offset p,
    Modifiers m,
  ) {
    final box = _resizedBox(g, p, m);
    if (box == null) return null;
    if (m.command ||
        m.shift ||
        m.alt ||
        box.rotation % 360 != 0 ||
        p == g.start) {
      return (box, const []);
    }
    final rect = Rect.fromLTWH(
      box.position.x,
      box.position.y,
      box.size.width,
      box.size.height,
    );
    final r = snapResize(
      rect,
      g.handle,
      others: _otherBoxes(g.slide, {for (final t in g.frame.targets) t.id}),
      slide: _slideSize,
      threshold: _threshold,
    );
    final (hx, hy) = handleSigns(g.handle);
    var dx = r.delta.dx, dy = r.delta.dy;
    if (box.size.width + hx * dx < kMinObjectSize) dx = 0;
    if (box.size.height + hy * dy < kMinObjectSize) dy = 0;
    if (dx == 0 && dy == 0) return (box, const []);
    final out = core.Geometry(
      position: (
        x: box.position.x + (hx < 0 ? dx : 0),
        y: box.position.y + (hy < 0 ? dy : 0),
      ),
      size: (
        width: box.size.width + hx * dx,
        height: box.size.height + hy * dy,
      ),
      rotation: box.rotation,
      flipHorizontal: box.flipHorizontal,
      flipVertical: box.flipVertical,
      positionUnknown: box.positionUnknown,
      sizeUnknown: box.sizeUnknown,
      unknown: box.unknown,
    );
    if (!isFiniteGeometry(out)) return (box, const []);
    return (
      out,
      [
        for (final guide in r.guides)
          if (guide.axis == GuideAxis.vertical ? dx != 0 : dy != 0) guide,
      ],
    );
  }

  /// Commits a move as one edit. A zero-size mover is repaired
  /// ([repairedSize]) and a non-finite one skipped. A pointer handler must
  /// never throw: a rejected edit writes nothing.
  void _commitMove(MoveGesture g, Offset d) {
    if (!d.dx.isFinite || !d.dy.isFinite || d == Offset.zero) return;
    try {
      if (g.duplicate) {
        session.select(
          ObjectSelection(g.slide, {for (final o in g.movers) o.id}),
        );
        session.duplicateObjects(offset: d);
        return;
      }
      final moved = {
        for (final o in g.movers)
          o.id: ?repairedSize(translatedObject(o, d.dx, d.dy).object.geometry),
      };
      if (moved.isNotEmpty) session.setGeometry(moved, label: 'Move');
    } on ArgumentError {
      // Nothing was written; the gesture is already reset.
    }
  }

  void _commitMarquee(MarqueeGesture g, Rect rect) {
    final slide = _slide(g.slide);
    if (slide == null) return;
    final hits = {
      for (final o in slide.contents)
        if (o.isVisible &&
            o.object is! core.UnknownObject &&
            rotatedBounds(o.object.geometry).overlaps(rect))
          o.id,
    };
    _selectIds(g.slide, g.additive ? {...g.base, ...hits} : hits);
  }

  void _reset({bool notify = true}) {
    final had = _gesture is! IdleGesture;
    _gesture = const IdleGesture();
    _preview = const {};
    _guides = const [];
    _pointerAt = null;
    if (notify && had) notifyListeners();
  }

  /// Cancels a gesture whose document changed underneath it.
  bool _stale() {
    final r = switch (_gesture) {
      IdleGesture() => null,
      PendingGesture(:final revision) ||
      MoveGesture(:final revision) ||
      MarqueeGesture(:final revision) ||
      ResizeGesture(:final revision) ||
      RotateGesture(:final revision) ||
      CropPanGesture(:final revision) ||
      CropResizeGesture(:final revision) ||
      InertGesture(:final revision) => revision,
    };
    if (r == null || r == session.revision) return false;
    cancel();
    return true;
  }

  // ---------------------------------------------------------------- queries

  double _safeScale() {
    final s = scale();
    return s.isFinite && s > 0 ? s : 1;
  }

  core.Slide? get _focused {
    final id = session.focusedSlide;
    return id == null ? null : _slide(id);
  }

  core.Slide? _slide(core.ObjectId id) {
    for (final s in session.presentation.slides) {
      if (s.id == id) return s;
    }
    return null;
  }

  Set<core.ObjectId> _selectedIds(core.ObjectId slide) =>
      switch (session.selection) {
        ObjectSelection(slide: final s, :final objects) when s == slide => {
          ...objects,
        },
        _ => {},
      };

  void _selectIds(core.ObjectId slide, Set<core.ObjectId> ids) {
    session.select(
      ids.isEmpty ? SlideSelection([slide]) : ObjectSelection(slide, ids),
    );
  }

  /// The path from a top-level object down to the topmost visible, known
  /// leaf under [p], or null. Hidden objects hide their subtree; a group is
  /// hit only through a child.
  static List<core.SlideObject>? _hitPath(
    List<core.SlideObject> objects,
    Offset p,
  ) {
    for (final o in objects.reversed) {
      if (!o.isVisible) continue;
      final c = o.object;
      if (c is core.UnknownObject) continue;
      if (c is core.Group) {
        final sub = _hitPath(c.children, p);
        if (sub != null) return [o, ...sub];
      } else if (hitObject(c.geometry, p)) {
        return [o];
      }
    }
    return null;
  }

  /// Which object on [path] a press selects. Normally the top-level object;
  /// while the selection sits inside a group on the path, that group's
  /// child; a double click goes one level further into a group.
  int _targetIndex(
    core.ObjectId slide,
    List<core.SlideObject> path,
    int clickCount,
  ) {
    var i = 0;
    final scope = _scopeGroup(slide);
    if (scope != null) {
      final k = path.indexWhere((o) => o.id == scope);
      if (k >= 0 && k + 1 < path.length) i = k + 1;
    }
    if (clickCount >= 2 &&
        path[i].object is core.Group &&
        i + 1 < path.length) {
      i++;
    }
    return i;
  }

  /// The group whose children are all that is selected, or null.
  core.ObjectId? _scopeGroup(core.ObjectId slide) {
    final ids = _selectedIds(slide);
    if (ids.isEmpty) return null;
    core.ObjectId? parent;
    for (final id in ids) {
      final l = core.locateObject(session.presentation, id);
      if (l == null || l.ancestors.isEmpty) return null;
      final p = l.ancestors.last.id;
      if (parent != null && parent != p) return null;
      parent = p;
    }
    return parent;
  }

  /// Whether path[i] or an enclosing group is locked.
  static bool _pathLocked(List<core.SlideObject> path, int i) =>
      path.take(i + 1).any((o) => o.object.locked);

  /// The selected objects on [slide] a drag moves: top-level within the
  /// selection (a selected group wins over its selected descendants),
  /// known and not effectively locked.
  List<core.SlideObject> _movers(core.ObjectId slide) {
    final ids = _selectedIds(slide);
    final out = <core.SlideObject>[];
    for (final id in ids) {
      final l = core.locateObject(session.presentation, id);
      if (l == null || l.slide?.id != slide) continue;
      if (l.ancestors.any((a) => ids.contains(a.id))) continue;
      if (l.object.object is core.UnknownObject) continue;
      if (l.object.object.locked || l.ancestors.any((a) => a.object.locked)) {
        continue;
      }
      out.add(l.object);
    }
    return out;
  }
}

/// [g] turned to [rotation] degrees; everything else kept.
core.Geometry _withRotation(core.Geometry g, double rotation) => core.Geometry(
  position: g.position,
  size: g.size,
  rotation: rotation,
  flipHorizontal: g.flipHorizontal,
  flipVertical: g.flipVertical,
  positionUnknown: g.positionUnknown,
  sizeUnknown: g.sizeUnknown,
  unknown: g.unknown,
);

/// Whether [a] and [b] have the same box within floating-point noise.
bool _sameGeometry(core.Geometry a, core.Geometry b) {
  bool near(double x, double y) => (x - y).abs() <= 1e-9;
  return near(a.position.x, b.position.x) &&
      near(a.position.y, b.position.y) &&
      near(a.size.width, b.size.width) &&
      near(a.size.height, b.size.height) &&
      near(a.rotation, b.rotation);
}
