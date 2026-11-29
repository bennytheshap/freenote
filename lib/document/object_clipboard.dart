import 'dart:typed_data';

import 'package:freenote_core/freenote_core.dart' as core;

import 'document_session.dart';
import 'object_commands.dart';
import 'selection.dart';

/// How far each repeated paste moves the copies, in points.
const double kPasteOffset = 20;

/// The app's in-memory clipboard for canvas objects.
///
/// It holds the copied objects (immutable model values, so holding them is
/// a deep copy; their ids are ignored on paste) and the bytes of every media
/// file they reference, so a paste works in another document and after the
/// source session is gone. The app owns one, and it survives session swaps.
///
/// **Paste offset.** A paste lands at the copied positions moved by
/// `20 * n` points on both axes, where `n` is the number of earlier
/// consecutive pastes of this content onto the same slide of the same
/// session, plus one when that slide is the one the objects were copied
/// from (the originals are still in the way; not after a cut, which removed
/// them). Pasting onto another slide, or copying/cutting again, starts the
/// count over. So copy + paste on another slide lands in place, then +20,
/// +40…; copy + paste on the same slide lands at +20, +40…
final class ObjectClipboard {
  List<core.SlideObject> _objects = const [];
  Map<String, Uint8List> _media = const {};

  /// Where the content came from: (session id, slide id), and whether it
  /// was cut (originals gone).
  (String, core.ObjectId)? _source;
  bool _wasCut = false;

  /// The slide the last paste went to, and how many consecutive pastes of
  /// the current content went there.
  (String, core.ObjectId)? _lastTarget;
  int _pastes = 0;

  bool get hasContent => _objects.isNotEmpty;

  /// Copies the selected objects of [s] (top-level within the selection,
  /// back to front; a group comes with all its children; unknown objects
  /// are skipped) and the media they reference. With nothing copyable the
  /// clipboard is left as it was. Never edits [s].
  void copy(DocumentSession s) => _take(s, cut: false);

  /// [copy], then deletes the selection as one undo step labelled `Cut`
  /// (effectively locked objects are copied but not deleted, as
  /// [ObjectCommands.deleteObjects] never deletes them).
  void cut(DocumentSession s) {
    if (_take(s, cut: true)) s.deleteObjects(label: 'Cut');
  }

  bool _take(DocumentSession s, {required bool cut}) {
    final sel = s.selection;
    if (sel is! ObjectSelection) return false;
    final slide = s.presentation.slides
        .where((sl) => sl.id == sel.slide)
        .firstOrNull;
    if (slide == null) return false;
    final chosen = <core.SlideObject>[];
    void walk(List<core.SlideObject> list) {
      for (final o in list) {
        if (sel.objects.contains(o.id)) {
          // Top-level in the selection: its descendants come with it.
          if (o.object is! core.UnknownObject) chosen.add(o);
        } else if (o.object case core.Group(:final children)) {
          walk(children);
        }
      }
    }

    walk(slide.contents);
    if (chosen.isEmpty) return false;
    final media = <String, Uint8List>{};
    for (final o in chosen) {
      for (final id in _resourceIds(o.toJson())) {
        final bytes = s.media[id];
        if (bytes != null) media[id] = Uint8List.fromList(bytes);
      }
    }
    _objects = List.unmodifiable(chosen);
    _media = Map.unmodifiable(media);
    _source = (s.sessionId, slide.id);
    _wasCut = cut;
    _lastTarget = null;
    _pastes = 0;
    return true;
  }

  /// Pastes the content on top of [target]'s focused slide as one undo step
  /// labelled `Paste`, with fresh ids, offset per the rule above, and
  /// selects the copies. Media is added first with
  /// [DocumentSession.addMedia] (bytes already in [target] are reused) and
  /// the copies refer to the identifiers it returns. Locked flags are kept.
  /// Returns the new ids back to front; empty (and nothing changes) without
  /// content or a focused slide.
  List<core.ObjectId> paste(DocumentSession target) {
    if (!hasContent) return const [];
    final slide = target.focusedSlide;
    if (slide == null ||
        !target.presentation.slides.any((sl) => sl.id == slide)) {
      return const [];
    }
    final here = (target.sessionId, slide);
    if (here != _lastTarget) {
      _lastTarget = here;
      _pastes = 0;
    }
    final n = _pastes + (here == _source && !_wasCut ? 1 : 0);
    final d = kPasteOffset * n;

    final rename = <String, String>{};
    for (final MapEntry(:key, :value) in _media.entries) {
      final id = target.addMedia(key, value);
      if (id != key) rename[key] = id;
    }
    final copies = [
      for (final o in _objects) translatedObject(_remapped(o, rename), d, d),
    ];
    final ids = <core.ObjectId>[];
    target.edit('Paste', (tx) {
      for (final o in copies) {
        ids.add(core.seedObject(tx, slide, core.ListName.contents, o));
      }
    });
    _pastes++;
    target.select(ObjectSelection(slide, ids.toSet()));
    return ids;
  }
}

/// [o] with every indirect resource identifier in [rename] replaced.
core.SlideObject _remapped(core.SlideObject o, Map<String, String> rename) {
  if (rename.isEmpty) return o;
  final json = o.toJson();
  if (!_resourceIds(json).any(rename.containsKey)) return o;
  return core.SlideObject.fromJson(_rewrite(json, rename));
}

/// Whether [m] is a resource's JSON: `{"indirect": {"identifier": …}}`.
String? _indirectId(Map<Object?, Object?> m) {
  if (m.length != 1) return null;
  final inner = m['indirect'];
  if (inner is! Map) return null;
  final id = inner['identifier'];
  return id is String ? id : null;
}

/// Every indirect resource identifier anywhere in [json] (image objects,
/// image fills, group children, and unknown keys shaped like a resource).
Iterable<String> _resourceIds(Object? json) sync* {
  switch (json) {
    case final Map<Object?, Object?> m:
      final id = _indirectId(m);
      if (id != null) {
        yield id;
      } else {
        for (final v in m.values) {
          yield* _resourceIds(v);
        }
      }
    case final List<Object?> l:
      for (final v in l) {
        yield* _resourceIds(v);
      }
  }
}

Object? _rewrite(Object? json, Map<String, String> rename) {
  switch (json) {
    case final Map<String, Object?> m:
      final id = _indirectId(m);
      if (id != null) {
        return <String, Object?>{
          'indirect': <String, Object?>{
            ...(m['indirect']! as Map<String, Object?>),
            'identifier': rename[id] ?? id,
          },
        };
      }
      return <String, Object?>{
        for (final MapEntry(:key, :value) in m.entries)
          key: _rewrite(value, rename),
      };
    case final List<Object?> l:
      return <Object?>[for (final v in l) _rewrite(v, rename)];
    default:
      return json;
  }
}
