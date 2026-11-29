import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/painting.dart' show Axis;
import 'package:freenote_core/freenote_core.dart' as core;

import '../canvas/geometry_math.dart';
import '../canvas/shape_geometry.dart';
import '../canvas/text_style.dart' show measureTextHeight;
import 'document_session.dart';
import 'image_import.dart' show ImageInfo;
import 'selection.dart';

/// Edges and centres [ObjectCommands.alignSelected] lines objects up on.
enum ObjectAlign { left, centerH, right, top, centerV, bottom }

/// The fill of a newly inserted shape.
final kNewShapeColor = core.Color(0.18, 0.49, 0.96, 1);

/// Object-level editing commands. Each mutating method is one undo step
/// (one [DocumentSession.edit]) and makes no edit when it would change
/// nothing.
///
/// Commands act on the current [ObjectSelection] unless given ids. Ids that
/// are not live objects on the selection's slide are ignored. An object is
/// *effectively locked* when it or an enclosing group is locked; such
/// objects are never moved, resized, deleted, reordered, grouped or
/// restyled ([setLocked] alone still writes them). An [core.UnknownObject]
/// is kept byte-identical: it can be reordered and deleted, nothing else.
extension ObjectCommands on DocumentSession {
  // ---------------------------------------------------------------- getters

  /// The selection is objects, at least one of them live.
  bool get hasObjectSelection => _selected.isNotEmpty;

  /// At least two selected objects, none effectively locked or unknown,
  /// sharing one parent list.
  bool get canGroup => _groupMembers != null;

  /// The selection holds a group that is not effectively locked.
  bool get canUngroup =>
      _selected.any((l) => l.object.object is core.Group && !_locked(l));

  /// At least one movable object (one aligns to the slide).
  bool get canAlign => _movableTopLevel.isNotEmpty;

  bool get canDistribute => _movableTopLevel.length >= 3;

  /// At least one selected object that is not effectively locked.
  bool get canReorder => _selected.any((l) => !_locked(l));

  // ----------------------------------------------------------------- insert

  /// Inserts a 600-point-wide text box holding [text], as tall as the text,
  /// centred on the focused slide at the top of the z-order, and selects it.
  /// Throws [StateError] when no slide is focused.
  core.ObjectId insertTextbox({String text = 'Text'}) {
    final t = core.Text.fromPlainText(text);
    const w = 600.0;
    final h = math.max(measureTextHeight(t, w), kMinObjectSize);
    return _insert(
      'Insert Text',
      core.Textbox(geometry: _centred(w, h), text: t),
    );
  }

  /// Inserts a [preset] shape (a key of [kShapeDefaults]) centred on the
  /// focused slide and selects it: 300x300, blue fill, no stroke; a `line`
  /// is 400 wide and [kMinObjectSize] tall with a black 4-point stroke and
  /// no fill. Throws [ArgumentError] for an unknown preset and [StateError]
  /// when no slide is focused.
  core.ObjectId insertShape(String preset) {
    final params = kShapeDefaults[preset];
    if (params == null) {
      throw ArgumentError.value(preset, 'preset', 'unknown shape preset');
    }
    final path = core.ShapePath(preset, Map.of(params));
    final shape = preset == 'line'
        ? core.ShapeObject(
            geometry: _centred(400, kMinObjectSize),
            path: path,
            stroke: core.Stroke(color: core.Color(0, 0, 0, 1), width: 4),
          )
        : core.ShapeObject(
            geometry: _centred(300, 300),
            path: path,
            fill: core.ColorFill(kNewShapeColor),
            stroke: core.Stroke.empty(),
          );
    return _insert('Insert Shape', shape);
  }

  /// Inserts the image [mediaId] centred on the focused slide, one point
  /// per pixel but scaled down (never up) to fit 70% of the slide, and
  /// selects it. Throws [StateError] when no slide is focused.
  core.ObjectId insertImage(String mediaId, ImageInfo info) =>
      insertImages([(mediaId, info)]).single;

  /// Inserts several images as ONE undo step ('Insert Image', or 'Insert
  /// Images' for more than one) and selects them all. Each is sized as in
  /// [insertImage]. The first is centred on [at] (slide points; the slide's
  /// centre when null or not finite), each next one [step] points right and
  /// down from the previous, and every box is clamped to lie inside the slide
  /// (an image larger than the slide is centred on it). Returns the new ids
  /// in order. Throws [StateError] when no slide is focused and
  /// [ArgumentError] for an image with no size.
  List<core.ObjectId> insertImages(
    List<(String, ImageInfo)> images, {
    Offset? at,
    double step = 24,
  }) {
    final slide = focusedSlide;
    if (slide == null) throw StateError('no focused slide');
    if (images.isEmpty) return const [];
    final size = presentation.slideSize;
    final centre = at != null && at.dx.isFinite && at.dy.isFinite
        ? at
        : Offset(size.width / 2, size.height / 2);
    double place(double c, double extent, double limit) => extent >= limit
        ? (limit - extent) / 2
        : (c - extent / 2).clamp(0, limit - extent).toDouble();
    final objects = <core.SlideObject>[];
    for (var i = 0; i < images.length; i++) {
      final (mediaId, info) = images[i];
      if (info.width <= 0 || info.height <= 0) {
        throw ArgumentError.value(info, 'info', 'image has no size');
      }
      final fit = math.min(
        1.0,
        math.min(
          size.width * 0.7 / info.width,
          size.height * 0.7 / info.height,
        ),
      );
      final w = math.max(info.width * fit, kMinObjectSize);
      final h = math.max(info.height * fit, kMinObjectSize);
      objects.add(
        core.SlideObject(
          id: '',
          object: core.ImageObject(
            geometry: core.Geometry(
              position: (
                x: place(centre.dx + i * step, w, size.width),
                y: place(centre.dy + i * step, h, size.height),
              ),
              size: (width: w, height: h),
            ),
            resource: core.Resource.indirect(mediaId),
          ),
        ),
      );
    }
    final ids = <core.ObjectId>[];
    edit(images.length == 1 ? 'Insert Image' : 'Insert Images', (tx) {
      for (final o in objects) {
        ids.add(core.seedObject(tx, slide, core.ListName.contents, o));
      }
    });
    select(ObjectSelection(slide, ids.toSet()));
    return ids;
  }

  // --------------------------------------------------------------- geometry

  /// Sets the geometry of the objects in [geometry] as one edit.
  ///
  /// Every value is sanitised first ([sanitizeGeometry]: sizes clamped to
  /// [kMinObjectSize]); a non-finite value or a size <= 0 throws
  /// [ArgumentError] and nothing is written. Missing, unknown and
  /// effectively locked objects are skipped, as is an object whose
  /// enclosing group is also given (the group wins). A group's descendants
  /// are mapped with [applyTransform] from its old box to the new one;
  /// nested groups are refitted to their mapped children. Every enclosing
  /// group of a changed object is refitted ([boundingGeometry]). Each
  /// node's position, size, rotation and flip registers are written only
  /// when they change, keeping the stored position/size unknown keys.
  void setGeometry(
    Map<core.ObjectId, core.Geometry> geometry, {
    String label = 'Move',
  }) {
    final clean = <core.ObjectId, core.Geometry>{};
    for (final MapEntry(:key, :value) in geometry.entries) {
      final g = sanitizeGeometry(value);
      if (g == null) {
        throw ArgumentError.value(
          value,
          'geometry[$key]',
          'must be finite with a positive size',
        );
      }
      clean[key] = g;
    }
    final writes = _geometryWrites(_resolveGeometry(clean));
    if (writes.isEmpty) return;
    edit(label, (tx) {
      for (final (id, key, value) in writes) {
        tx.set(id, key, value);
      }
    });
  }

  /// Moves the selected movable objects by [d]. A non-finite or zero [d]
  /// does nothing. A zero-size object is repaired ([repairedSize]); one
  /// with a non-finite geometry is skipped.
  void nudge(Offset d) {
    if (!d.dx.isFinite || !d.dy.isFinite || d == Offset.zero) return;
    final moved = {
      for (final l in _movableTopLevel)
        l.object.id: ?repairedSize(
          _shift(l.object.object.geometry, d.dx, d.dy),
        ),
    };
    if (moved.isEmpty) return;
    setGeometry(moved, label: 'Nudge');
  }

  /// Lines up the rotated bounds of the selected movable objects with an
  /// edge or centre of their union, or of the slide when only one object is
  /// movable. Objects only translate.
  void alignSelected(ObjectAlign a) {
    final ls = _movableTopLevel;
    if (ls.isEmpty) return;
    final size = presentation.slideSize;
    final ref = ls.length == 1
        ? Rect.fromLTWH(0, 0, size.width, size.height)
        : unionBounds([for (final l in ls) l.object.object.geometry]);
    final moved = <core.ObjectId, core.Geometry>{};
    for (final l in ls) {
      final g = l.object.object.geometry;
      final r = rotatedBounds(g);
      final (dx, dy) = switch (a) {
        ObjectAlign.left => (ref.left - r.left, 0.0),
        ObjectAlign.centerH => (ref.center.dx - r.center.dx, 0.0),
        ObjectAlign.right => (ref.right - r.right, 0.0),
        ObjectAlign.top => (0.0, ref.top - r.top),
        ObjectAlign.centerV => (0.0, ref.center.dy - r.center.dy),
        ObjectAlign.bottom => (0.0, ref.bottom - r.bottom),
      };
      if (dx.abs() < _epsilon && dy.abs() < _epsilon) continue;
      if (repairedSize(_shift(g, dx, dy)) case final next?) {
        moved[l.object.id] = next;
      }
    }
    if (moved.isEmpty) return;
    setGeometry(moved, label: 'Align Objects');
  }

  /// Spaces three or more selected movable objects so the gaps between
  /// their rotated bounds along [axis] are equal; the first and last (by
  /// leading edge) stay put. Objects only translate.
  void distributeSelected(Axis axis) {
    final ls = _movableTopLevel;
    if (ls.length < 3) return;
    final h = axis == Axis.horizontal;
    double start(Rect r) => h ? r.left : r.top;
    double length(Rect r) => h ? r.width : r.height;
    final items = [
      for (final (i, l) in ls.indexed)
        (i, l, rotatedBounds(l.object.object.geometry)),
    ];
    items.sort((x, y) {
      final c = start(x.$3).compareTo(start(y.$3));
      return c != 0 ? c : x.$1.compareTo(y.$1);
    });
    final first = items.first.$3, last = items.last.$3;
    final span = start(last) + length(last) - start(first);
    final total = items.fold(0.0, (s, x) => s + length(x.$3));
    final gap = (span - total) / (items.length - 1);
    final moved = <core.ObjectId, core.Geometry>{};
    var cursor = start(first) + length(first) + gap;
    for (final (_, l, r) in items.sublist(1, items.length - 1)) {
      final delta = cursor - start(r);
      if (delta.abs() >= _epsilon) {
        final g = l.object.object.geometry;
        if (repairedSize(h ? _shift(g, delta, 0) : _shift(g, 0, delta))
            case final next?) {
          moved[l.object.id] = next;
        }
      }
      cursor += length(r) + gap;
    }
    if (moved.isEmpty) return;
    setGeometry(moved, label: 'Distribute Objects');
  }

  // ------------------------------------------------------ delete, duplicate

  /// Deletes the selected objects that are not effectively locked. A group
  /// left empty is deleted too; other enclosing groups are refitted. The
  /// selection becomes the slide. The undo step is labelled [label], or
  /// "Delete" or "Delete Objects" by count.
  void deleteObjects({String? label}) {
    final slide = _selectionSlide;
    if (slide == null) return;
    final targets = _topLevel(_selected.where((l) => !_locked(l)).toList());
    if (targets.isEmpty) return;
    final removed = {for (final l in targets) l.object.id};
    final finals = <core.ObjectId, (core.SlideObject, core.Geometry)>{};
    for (final a in _ancestorsDeepestFirst(targets)) {
      final rest = (a.object as core.Group).children.where(
        (c) => !removed.contains(c.id),
      );
      if (rest.isEmpty) {
        removed.add(a.id);
      } else {
        _refit(a, finals, removed: removed);
      }
    }
    finals.removeWhere((id, _) => removed.contains(id));
    final writes = _geometryWrites(finals);
    edit(label ?? (targets.length > 1 ? 'Delete Objects' : 'Delete'), (tx) {
      for (final id in removed) {
        tx.delete(id);
      }
      for (final (id, key, value) in writes) {
        tx.set(id, key, value);
      }
    });
    select(SlideSelection([slide]));
  }

  /// Copies the selected objects (a selected group's selected descendants
  /// are copied with it, not again; unknown objects and objects inside a
  /// locked group are skipped; a locked object or group is copied, still
  /// locked), each placed right above its original and moved by [offset]
  /// (ignored when non-finite), refits the enclosing groups, and selects
  /// the copies. Returns their ids in z-order.
  List<core.ObjectId> duplicateObjects({Offset offset = const Offset(20, 20)}) {
    final slide = _selectionSlide;
    if (slide == null) return const [];
    final d = offset.dx.isFinite && offset.dy.isFinite ? offset : Offset.zero;
    // A copy goes into its original's parent list, so nothing inside a
    // locked group is copied (a locked object or group itself may be).
    final chosen = [
      for (final l in _topLevel(_selected))
        if (_known(l) && !l.ancestors.any((a) => a.object.locked)) l,
    ];
    if (chosen.isEmpty) return const [];
    // Highest index first, so the indexes of lower originals stay valid.
    final plan = [...chosen]..sort((a, b) => b.index.compareTo(a.index));
    final shifted = {
      for (final l in chosen)
        l.object.id: translatedObject(l.object, d.dx, d.dy),
    };
    // Enclosing groups grow to include the copies.
    final added = <core.ObjectId, List<core.Geometry>>{};
    for (final l in chosen) {
      if (l.ancestors.isEmpty) continue;
      added
          .putIfAbsent(l.ancestors.last.id, () => [])
          .add(shifted[l.object.id]!.object.geometry);
    }
    final finals = <core.ObjectId, (core.SlideObject, core.Geometry)>{};
    for (final a in _ancestorsDeepestFirst(chosen)) {
      _refit(a, finals, extra: added);
    }
    final writes = _geometryWrites(finals);
    final copies = <core.ObjectId, core.ObjectId>{};
    edit('Duplicate', (tx) {
      for (final l in plan) {
        final (parent, list) = _parentOf(l);
        copies[l.object.id] = core.seedObject(
          tx,
          parent,
          list,
          shifted[l.object.id]!,
          index: l.index + 1,
        );
      }
      for (final (id, key, value) in writes) {
        tx.set(id, key, value);
      }
    });
    final ids = [for (final l in chosen) copies[l.object.id]!];
    select(ObjectSelection(slide, ids.toSet()));
    return ids;
  }

  // ---------------------------------------------------------------- z-order

  void bringToFront() => _reorder(
    'Bring to Front',
    (all, m) => [...all.where((id) => !m(id)), ...all.where(m)],
  );

  void sendToBack() => _reorder(
    'Send to Back',
    (all, m) => [...all.where(m), ...all.where((id) => !m(id))],
  );

  /// Moves each run of selected objects one step above the nearest
  /// unselected object over it.
  void bringForward() => _reorder('Bring Forward', (all, m) {
    final o = [...all];
    for (var i = o.length - 2; i >= 0; i--) {
      if (m(o[i]) && !m(o[i + 1])) _swap(o, i, i + 1);
    }
    return o;
  });

  /// Moves each run of selected objects one step below the nearest
  /// unselected object under it.
  void sendBackward() => _reorder('Send Backward', (all, m) {
    final o = [...all];
    for (var i = 1; i < o.length; i++) {
      if (m(o[i]) && !m(o[i - 1])) _swap(o, i, i - 1);
    }
    return o;
  });

  // ----------------------------------------------------- lock, group, props

  /// Locks or unlocks the selected objects (not unknown ones).
  void setLocked(bool locked) {
    final ls = [
      for (final l in _selected)
        if (_known(l) && l.object.object.locked != locked) l,
    ];
    if (ls.isEmpty) return;
    edit(locked ? 'Lock' : 'Unlock', (tx) {
      for (final l in ls) {
        tx.set(l.object.id, core.Prop.locked, locked);
      }
    });
  }

  /// Groups the selection (see [canGroup]): the group takes the topmost
  /// member's place in z-order, members keep their order and their
  /// (absolute) geometry, and the group's geometry is their bounding box.
  /// Selects and returns the group, or null when the selection cannot be
  /// grouped.
  core.ObjectId? groupSelected() {
    final slide = _selectionSlide;
    final members = _groupMembers;
    if (slide == null || members == null) return null;
    final (parent, list) = _parentOf(members.first);
    final top = members.map((l) => l.index).reduce(math.max);
    late core.ObjectId id;
    edit('Group', (tx) {
      id = core.seedObject(
        tx,
        parent,
        list,
        core.SlideObject(
          id: '',
          object: core.Group(
            geometry: boundingGeometry([
              for (final l in members) l.object.object.geometry,
            ]),
          ),
        ),
        index: top + 1,
      );
      for (final (i, l) in members.indexed) {
        tx.move(
          l.object.id,
          parent: id,
          list: core.ListName.children,
          index: i,
        );
      }
    });
    select(ObjectSelection(slide, {id}));
    return id;
  }

  /// Replaces each selected group that is not effectively locked by its
  /// children (one level), in the group's place in z-order and with their
  /// geometry unchanged, and selects the children.
  void ungroupSelected() {
    final slide = _selectionSlide;
    if (slide == null) return;
    final groups = _topLevel([
      for (final l in _selected)
        if (l.object.object is core.Group && !_locked(l)) l,
    ])..sort((a, b) => b.index.compareTo(a.index));
    if (groups.isEmpty) return;
    // Enclosing groups now hold the children in place of the group.
    final removed = {for (final g in groups) g.object.id};
    final added = <core.ObjectId, List<core.Geometry>>{};
    for (final g in groups) {
      if (g.ancestors.isEmpty) continue;
      added.putIfAbsent(g.ancestors.last.id, () => []).addAll([
        for (final c in (g.object.object as core.Group).children)
          if (c.object is! core.UnknownObject) c.object.geometry,
      ]);
    }
    final finals = <core.ObjectId, (core.SlideObject, core.Geometry)>{};
    for (final a in _ancestorsDeepestFirst(groups)) {
      _refit(a, finals, removed: removed, extra: added);
    }
    final writes = _geometryWrites(finals);
    final children = <core.ObjectId>[];
    edit('Ungroup', (tx) {
      for (final g in groups) {
        final (parent, list) = _parentOf(g);
        final kids = (g.object.object as core.Group).children;
        // The group is still live here, so index g.index + 1 + k lands the
        // children right above it; deleting it closes the gap.
        for (final (k, c) in kids.indexed) {
          tx.move(c.id, parent: parent, list: list, index: g.index + 1 + k);
          children.add(c.id);
        }
        tx.delete(g.object.id);
      }
      for (final (id, key, value) in writes) {
        tx.set(id, key, value);
      }
    });
    select(
      children.isEmpty
          ? SlideSelection([slide])
          : ObjectSelection(slide, children.toSet()),
    );
  }

  /// Writes the store props [props] returns for each of [ids] that is a
  /// live, known object that is not effectively locked, as one edit
  /// labelled [label]. An empty map skips that object; values equal to the
  /// stored ones are not written. Any non-finite number (at any depth)
  /// throws [ArgumentError] and nothing is written.
  void setProps(
    String label,
    Set<core.ObjectId> ids,
    Map<String, Object?> Function(core.SlideObject) props,
  ) {
    final store = editor.store;
    final writes = <(core.ObjectId, String, Object?)>[];
    for (final id in ids) {
      final l = core.locateObject(presentation, id);
      if (l == null || !_movable(l)) continue;
      for (final MapEntry(:key, :value) in props(l.object).entries) {
        if (!_allFinite(value)) {
          throw ArgumentError.value(value, key, 'must be finite');
        }
        if (!_jsonEquals(store.valueOf(id, key), value)) {
          writes.add((id, key, value));
        }
      }
    }
    if (writes.isEmpty) return;
    edit(label, (tx) {
      for (final (id, key, value) in writes) {
        tx.set(id, key, value);
      }
    });
  }

  /// [setProps] for text-bearing objects: in the same ONE edit, every
  /// auto-growing [core.Textbox] whose text or auto-grow the write changes
  /// gets its height re-measured for the new text (top-left and width
  /// fixed, as the canvas text editor does) and its enclosing groups
  /// refitted. Shapes and fixed-height text boxes keep their geometry.
  void setTextProps(
    String label,
    Set<core.ObjectId> ids,
    Map<String, Object?> Function(core.SlideObject) props,
  ) {
    final store = editor.store;
    final writes = <(core.ObjectId, String, Object?)>[];
    final grown = <core.ObjectId, core.Geometry>{};
    for (final id in ids) {
      final l = core.locateObject(presentation, id);
      if (l == null || !_movable(l)) continue;
      final changed = <String, Object?>{};
      for (final MapEntry(:key, :value) in props(l.object).entries) {
        if (!_allFinite(value)) {
          throw ArgumentError.value(value, key, 'must be finite');
        }
        if (!_jsonEquals(store.valueOf(id, key), value)) {
          writes.add((id, key, value));
          changed[key] = value;
        }
      }
      final o = l.object.object;
      if (o is! core.Textbox || changed.isEmpty) continue;
      final autoGrow = changed.containsKey(core.Prop.autoGrow)
          ? changed[core.Prop.autoGrow] != false
          : o.autoGrow;
      if (!autoGrow) continue;
      final text = changed.containsKey(core.Prop.text)
          ? (changed[core.Prop.text] == null
                ? core.Text(const [])
                : core.Text.fromJson(changed[core.Prop.text]))
          : o.text;
      final g = repairedSize(o.geometry);
      if (g == null) continue;
      final h = math.max(measureTextHeight(text, g.size.width), kMinObjectSize);
      if (!h.isFinite || (h - g.size.height).abs() <= 1e-9) continue;
      grown[id] = core.Geometry(
        position: g.position,
        size: (width: g.size.width, height: h),
        rotation: g.rotation,
        flipHorizontal: g.flipHorizontal,
        flipVertical: g.flipVertical,
        positionUnknown: g.positionUnknown,
        sizeUnknown: g.sizeUnknown,
        unknown: g.unknown,
      );
    }
    if (grown.isNotEmpty) {
      final sane = {
        for (final MapEntry(:key, :value) in grown.entries)
          key: ?sanitizeGeometry(value),
      };
      writes.addAll(_geometryWrites(_resolveGeometry(sane)));
    }
    if (writes.isEmpty) return;
    edit(label, (tx) {
      for (final (id, key, value) in writes) {
        tx.set(id, key, value);
      }
    });
  }

  /// Writes the store [props] of [id] and, when given, its new [geometry]
  /// with every enclosing group refitted, as ONE edit labelled [label]
  /// (an auto-growing text box's text and height). A gone, unknown or
  /// effectively locked object, or nothing changed, writes nothing. A
  /// non-finite value or geometry throws [ArgumentError] and nothing is
  /// written.
  void setPropsAndGeometry(
    String label,
    core.ObjectId id,
    Map<String, Object?> props, {
    core.Geometry? geometry,
  }) {
    final l = core.locateObject(presentation, id);
    if (l == null || !_movable(l)) return;
    final store = editor.store;
    final writes = <(core.ObjectId, String, Object?)>[];
    for (final MapEntry(:key, :value) in props.entries) {
      if (!_allFinite(value)) {
        throw ArgumentError.value(value, key, 'must be finite');
      }
      if (!_jsonEquals(store.valueOf(id, key), value)) {
        writes.add((id, key, value));
      }
    }
    if (geometry != null) {
      final g = sanitizeGeometry(geometry);
      if (g == null) {
        throw ArgumentError.value(
          geometry,
          'geometry',
          'must be finite with a positive size',
        );
      }
      writes.addAll(_geometryWrites(_resolveGeometry({id: g})));
    }
    if (writes.isEmpty) return;
    edit(label, (tx) {
      for (final (id, key, value) in writes) {
        tx.set(id, key, value);
      }
    });
  }

  // ---------------------------------------------------------------- helpers

  core.ObjectId? get _selectionSlide => switch (selection) {
    ObjectSelection(:final slide) => slide,
    _ => null,
  };

  /// The live selected objects on the selection's slide, depth-first in
  /// z-order (back to front).
  List<core.ObjectLocation> get _selected {
    final sel = selection;
    if (sel is! ObjectSelection) return const [];
    final slide = presentation.slides
        .where((s) => s.id == sel.slide)
        .firstOrNull;
    if (slide == null) return const [];
    return [
      for (final o in core.flattenObjects(slide.contents))
        if (sel.objects.contains(o.id)) core.locateObject(presentation, o.id)!,
    ];
  }

  List<core.ObjectLocation> get _movableTopLevel =>
      _topLevel(_selected).where(_movable).toList();

  List<core.ObjectLocation>? get _groupMembers {
    final ls = _selected;
    if (ls.length < 2 || !ls.every(_movable)) return null;
    final parent = _parentOf(ls.first);
    if (ls.any((l) => _parentOf(l) != parent)) return null;
    return ls; // Same parent, depth-first order: ascending index.
  }

  core.ObjectId _insert(String label, core.CanvasObject object) {
    final slide = focusedSlide;
    if (slide == null) throw StateError('no focused slide');
    late core.ObjectId id;
    edit(label, (tx) {
      id = core.seedObject(
        tx,
        slide,
        core.ListName.contents,
        core.SlideObject(id: '', object: object),
      );
    });
    select(ObjectSelection(slide, {id}));
    return id;
  }

  core.Geometry _centred(double w, double h) {
    final s = presentation.slideSize;
    return core.Geometry(
      position: (x: (s.width - w) / 2, y: (s.height - h) / 2),
      size: (width: w, height: h),
    );
  }

  /// Final geometry per object for [targets] (already sanitised): the
  /// targets, their transformed descendants and refitted ancestors.
  Map<core.ObjectId, (core.SlideObject, core.Geometry)> _resolveGeometry(
    Map<core.ObjectId, core.Geometry> targets,
  ) {
    final locs = [
      for (final id in targets.keys)
        if (core.locateObject(presentation, id) case final l? when _movable(l))
          l,
    ];
    final ids = {for (final l in locs) l.object.id};
    final chosen = [
      for (final l in locs)
        if (!l.ancestors.any((a) => ids.contains(a.id))) l,
    ];
    final out = <core.ObjectId, (core.SlideObject, core.Geometry)>{};
    for (final l in chosen) {
      final o = l.object;
      final next = targets[o.id]!;
      out[o.id] = (o, next);
      if (o.object is core.Group) {
        _transformChildren(o, o.object.geometry, next, out);
      }
    }
    for (final a in _ancestorsDeepestFirst(chosen)) {
      _refit(a, out);
    }
    return out;
  }

  void _transformChildren(
    core.SlideObject group,
    core.Geometry oldBox,
    core.Geometry newBox,
    Map<core.ObjectId, (core.SlideObject, core.Geometry)> out,
  ) {
    for (final c in (group.object as core.Group).children) {
      final co = c.object;
      if (co is core.UnknownObject) continue;
      if (co is core.Group) {
        _transformChildren(c, oldBox, newBox, out);
        _refit(c, out);
      } else {
        final t = applyTransform(co.geometry, oldBox, newBox);
        out[c.id] = (c, sanitizeGeometry(t) ?? t);
      }
    }
  }

  /// Sets [group]'s entry in [out] to the bounding box of its known
  /// children not in [removed] (using their entries in [out] when present)
  /// plus the geometries [added] to it in [extra] (children the edit
  /// creates or moves in), keeping the group's flips. No children:
  /// unchanged.
  void _refit(
    core.SlideObject group,
    Map<core.ObjectId, (core.SlideObject, core.Geometry)> out, {
    Set<core.ObjectId> removed = const {},
    Map<core.ObjectId, List<core.Geometry>> extra = const {},
  }) {
    final gs = [
      for (final c in (group.object as core.Group).children)
        if (c.object is! core.UnknownObject && !removed.contains(c.id))
          out[c.id]?.$2 ?? c.object.geometry,
      ...?extra[group.id],
    ];
    if (gs.isEmpty) return;
    final box = boundingGeometry(gs);
    final old = group.object.geometry;
    out[group.id] = (
      group,
      core.Geometry(
        position: box.position,
        size: box.size,
        flipHorizontal: old.flipHorizontal,
        flipVertical: old.flipVertical,
      ),
    );
  }

  /// The groups enclosing any of [ls], innermost first.
  List<core.SlideObject> _ancestorsDeepestFirst(
    Iterable<core.ObjectLocation> ls,
  ) {
    final byId = <core.ObjectId, (core.SlideObject, int)>{};
    for (final l in ls) {
      for (final (depth, a) in l.ancestors.indexed) {
        byId[a.id] = (a, depth);
      }
    }
    final list = byId.values.toList()..sort((x, y) => y.$2.compareTo(x.$2));
    return [for (final (a, _) in list) a];
  }

  /// Store writes turning each object's current geometry into its final
  /// one: only changed registers, keeping stored position/size unknowns.
  List<(core.ObjectId, String, Object?)> _geometryWrites(
    Map<core.ObjectId, (core.SlideObject, core.Geometry)> finals,
  ) => [
    for (final MapEntry(key: id, value: (o, n)) in finals.entries) ...[
      if (n.position != o.object.geometry.position)
        (
          id,
          core.Prop.position,
          core.vec2WithUnknownToJson(
            n.position,
            o.object.geometry.positionUnknown,
          ),
        ),
      if (n.size != o.object.geometry.size)
        (
          id,
          core.Prop.size,
          core.size2WithUnknownToJson(n.size, o.object.geometry.sizeUnknown),
        ),
      if (n.rotation != o.object.geometry.rotation)
        (id, core.Prop.rotation, n.rotation),
      if (n.flipHorizontal != o.object.geometry.flipHorizontal ||
          n.flipVertical != o.object.geometry.flipVertical)
        (
          id,
          core.Prop.flip,
          n.flipHorizontal || n.flipVertical
              ? {'horizontal': n.flipHorizontal, 'vertical': n.flipVertical}
              : null,
        ),
    ],
  ];

  /// Reorders each parent list holding selected, not effectively locked
  /// objects to [target] of (all ids, is-mover), moving only the movers.
  void _reorder(
    String label,
    List<core.ObjectId> Function(
      List<core.ObjectId> all,
      bool Function(core.ObjectId) isMover,
    )
    target,
  ) {
    final movers = [
      for (final l in _selected)
        if (!_locked(l)) l,
    ];
    final byParent = <(core.ObjectId, String), (List<core.ObjectId>, Set)>{};
    for (final l in movers) {
      final key = _parentOf(l);
      final siblings = l.ancestors.isEmpty
          ? l.slide!.contents
          : (l.ancestors.last.object as core.Group).children;
      byParent
          .putIfAbsent(key, () => ([for (final s in siblings) s.id], {}))
          .$2
          .add(l.object.id);
    }
    final plans = [
      for (final MapEntry(key: (parent, list), value: (all, set))
          in byParent.entries)
        if (target(all, set.contains) case final to when !listEquals(to, all))
          (parent, list, all, to, set),
    ];
    if (plans.isEmpty) return;
    edit(label, (tx) {
      for (final (parent, list, all, to, set) in plans) {
        // Mirror the transaction's live order: non-movers never move and
        // keep their relative order, so placing each mover right after its
        // predecessor in [to] (in [to] order) yields [to].
        final live = [...all];
        for (var t = 0; t < to.length; t++) {
          final m = to[t];
          if (!set.contains(m)) continue;
          live.remove(m);
          final at = t == 0 ? 0 : live.indexOf(to[t - 1]) + 1;
          live.insert(at, m);
          tx.move(m, parent: parent, list: list, index: at);
        }
      }
    });
  }
}

const _epsilon = 1e-9;

void _swap<T>(List<T> l, int i, int j) {
  final t = l[i];
  l[i] = l[j];
  l[j] = t;
}

/// Whether [l]'s object or an enclosing group is locked. Only the object's
/// own lock and its ancestors' count: a locked child of an unlocked group
/// still moves, resizes and is deleted together with that group.
bool _locked(core.ObjectLocation l) =>
    l.object.object.locked || l.ancestors.any((a) => a.object.locked);

bool _known(core.ObjectLocation l) => l.object.object is! core.UnknownObject;

bool _movable(core.ObjectLocation l) => _known(l) && !_locked(l);

/// [ls] without objects that have an ancestor in [ls].
List<core.ObjectLocation> _topLevel(List<core.ObjectLocation> ls) {
  final ids = {for (final l in ls) l.object.id};
  return [
    for (final l in ls)
      if (!l.ancestors.any((a) => ids.contains(a.id))) l,
  ];
}

/// The node and list holding [l]'s object.
(core.ObjectId, String) _parentOf(core.ObjectLocation l) => l.ancestors.isEmpty
    ? (l.slide?.id ?? l.layout!.id, core.ListName.contents)
    : (l.ancestors.last.id, core.ListName.children);

core.Geometry _shift(core.Geometry g, double dx, double dy) => core.Geometry(
  position: (x: g.position.x + dx, y: g.position.y + dy),
  size: g.size,
  rotation: g.rotation,
  flipHorizontal: g.flipHorizontal,
  flipVertical: g.flipVertical,
  positionUnknown: g.positionUnknown,
  sizeUnknown: g.sizeUnknown,
  unknown: g.unknown,
);

/// [o] moved by (dx, dy), descendants included; unknown objects unchanged.
/// Every other field (lock, visibility, unknown keys) is kept.
core.SlideObject translatedObject(core.SlideObject o, double dx, double dy) {
  final c = o.object;
  if (c is core.UnknownObject) return o;
  final g = _shift(c.geometry, dx, dy);
  final core.CanvasObject moved = switch (c) {
    core.Textbox() => core.Textbox(
      geometry: g,
      opacity: c.opacity,
      locked: c.locked,
      text: c.text,
      fill: c.fill,
      stroke: c.stroke,
      autoGrow: c.autoGrow,
      unknown: c.unknown,
    ),
    core.ShapeObject() => core.ShapeObject(
      geometry: g,
      opacity: c.opacity,
      locked: c.locked,
      path: c.path,
      fill: c.fill,
      stroke: c.stroke,
      shadow: c.shadow,
      text: c.text,
      presetIdentifier: c.presetIdentifier,
      unknown: c.unknown,
    ),
    core.ImageObject() => core.ImageObject(
      geometry: g,
      opacity: c.opacity,
      locked: c.locked,
      resource: c.resource,
      mask: c.mask,
      stroke: c.stroke,
      shadow: c.shadow,
      description: c.description,
      crop: c.crop,
      unknown: c.unknown,
    ),
    core.Group() => core.Group(
      geometry: g,
      opacity: c.opacity,
      locked: c.locked,
      children: [
        for (final child in c.children) translatedObject(child, dx, dy),
      ],
      unknown: c.unknown,
    ),
    core.UnknownObject() => c,
  };
  return core.SlideObject(
    id: o.id,
    sourceKind: o.sourceKind,
    placeholderType: o.placeholderType,
    isVisible: o.isVisible,
    object: moved,
    placeholderUnknown: o.placeholderUnknown,
    unknown: o.unknown,
  );
}

bool _allFinite(Object? v) => switch (v) {
  final double d => d.isFinite,
  final Map<Object?, Object?> m => m.values.every(_allFinite),
  final Iterable<Object?> l => l.every(_allFinite),
  _ => true,
};

bool _jsonEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && _jsonEquals(a[k], b[k]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
