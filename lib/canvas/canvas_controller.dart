import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../document/document_session.dart';
import '../document/object_commands.dart';
import '../document/selection.dart';
import 'geometry_math.dart';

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

// --------------------------------------------------------------- controller

/// The canvas's pointer gesture state machine: click and marquee selection,
/// moving and alt-duplicating objects. Pure Dart; points are in slide space.
///
/// Nothing is written to the document while a gesture runs; [preview] and
/// [marquee] show it. A move or duplicate commits as one edit at
/// [pointerUp]; a marquee writes only the selection. [cancel] (and
/// [dispose]) end any gesture without writing anything.
final class CanvasController extends ChangeNotifier {
  CanvasController({required this.session, required this.scale});

  final DocumentSession session;

  /// The current slide-to-screen scale.
  final double Function() scale;

  CanvasGesture _gesture = const IdleGesture();
  Map<core.ObjectId, core.Geometry> _preview = const {};
  bool _disposed = false;

  /// The current gesture.
  CanvasGesture get gesture => _gesture;

  /// Geometry overrides for painting the objects being dragged (their
  /// descendants included); empty when no move runs.
  ///
  /// An alt-drag previews the originals moving: on release they snap back
  /// and the copies appear at the dragged position.
  Map<core.ObjectId, core.Geometry> get preview => _preview;

  /// The marquee rectangle in slide space, or null.
  Rect? get marquee => switch (_gesture) {
    MarqueeGesture g => g.rect,
    _ => null,
  };

  /// A move or marquee is in progress.
  bool get dragging => _gesture is MoveGesture || _gesture is MarqueeGesture;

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

  void pointerDown(Offset slidePoint, Modifiers m, {int clickCount = 1}) {
    if (_disposed) return;
    if (_gesture is! IdleGesture) cancel();
    final slide = _focused;
    if (slide == null) return;
    final revision = session.revision;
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
    switch (_gesture) {
      case IdleGesture() || InertGesture():
        return;
      case PendingGesture g:
        final s = _safeScale();
        if ((slidePoint - g.start).distance < kDragThreshold / s) return;
        _startDrag(g, slidePoint, m);
      case MoveGesture g:
        _moveTo(g, slidePoint);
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
        final d = slidePoint - g.start;
        _reset();
        _commitMove(g, d);
      case MarqueeGesture():
        final rect = Rect.fromPoints(g.start, slidePoint);
        _reset();
        _commitMarquee(g, rect);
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
    _gesture = const IdleGesture();
    _preview = const {};
    _disposed = true;
    super.dispose();
  }

  // ------------------------------------------------------------ transitions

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
    );
  }

  void _moveTo(MoveGesture g, Offset p) {
    final d = p - g.start;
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
    if (notify && had) notifyListeners();
  }

  /// Cancels a gesture whose document changed underneath it.
  bool _stale() {
    final r = switch (_gesture) {
      IdleGesture() => null,
      PendingGesture(:final revision) ||
      MoveGesture(:final revision) ||
      MarqueeGesture(:final revision) ||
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
