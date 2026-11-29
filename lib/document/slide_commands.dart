import 'package:flutter/foundation.dart';
import 'package:freenote_core/freenote_core.dart';

import 'document_session.dart';
import 'selection.dart';

/// Slide-level editing commands. Each mutating method is one undo step.
extension SlideCommands on DocumentSession {
  bool get canDeleteSlides => selection is SlideSelection;
  bool get canDuplicateSlides => selection is SlideSelection;

  List<ObjectId> get _selectedSlideIds => switch (selection) {
    SlideSelection(:final slides) => slides,
    _ => const [],
  };

  /// The selected slides in deck order.
  List<Slide> get _selectedSlides => [
    for (final s in presentation.slides)
      if (_selectedSlideIds.contains(s.id)) s,
  ];

  /// Inserts an empty slide after the focused one (appends if none), with
  /// the focused slide's layout, and selects it.
  ObjectId newSlide() {
    final slides = presentation.slides;
    final focus = focusedSlide;
    final at = focus == null ? -1 : slides.indexWhere((s) => s.id == focus);
    late ObjectId id;
    edit('New Slide', (tx) {
      id = seedSlide(
        tx,
        Slide(id: '', layout: at < 0 ? null : slides[at].layout),
        index: at < 0 ? null : at + 1,
      );
    });
    select(SlideSelection([id]));
    return id;
  }

  /// Copies the selected slides right after the last selected one and
  /// selects the copies.
  List<ObjectId> duplicateSlides() {
    final chosen = _selectedSlides;
    if (chosen.isEmpty) return const [];
    final last = presentation.slides.indexWhere((s) => s.id == chosen.last.id);
    final ids = <ObjectId>[];
    edit(chosen.length > 1 ? 'Duplicate Slides' : 'Duplicate Slide', (tx) {
      for (var i = 0; i < chosen.length; i++) {
        ids.add(seedSlide(tx, chosen[i], index: last + 1 + i));
      }
    });
    select(SlideSelection(ids));
    return ids;
  }

  void deleteSlides() {
    final chosen = _selectedSlides;
    if (chosen.isEmpty) return;
    edit(chosen.length > 1 ? 'Delete Slides' : 'Delete Slide', (tx) {
      for (final s in chosen) {
        tx.delete(s.id);
      }
    });
  }

  /// Skips every selected slide if any is not skipped, else unskips all.
  void toggleSkip() {
    final chosen = _selectedSlides;
    if (chosen.isEmpty) return;
    final skip = chosen.any((s) => !s.isSkipped);
    edit(skip ? 'Skip Slide' : "Don't Skip Slide", (tx) {
      for (final s in chosen) {
        tx.set(s.id, Prop.isSkipped, skip);
      }
    });
  }

  /// Moves [ids] (kept in their current relative order) to insertion index
  /// [toIndex] of the current list, counted before removal.
  void moveSlides(List<ObjectId> ids, int toIndex) {
    final all = [for (final s in presentation.slides) s.id];
    final moving = [
      for (final id in all)
        if (ids.contains(id)) id,
    ];
    if (moving.isEmpty) return;
    final clamped = toIndex.clamp(0, all.length);
    final rest = [
      for (final id in all)
        if (!moving.contains(id)) id,
    ];
    final before = all.take(clamped).where(moving.contains).length;
    // The slide the block lands in front of (null: at the end).
    final anchor = clamped - before < rest.length
        ? rest[clamped - before]
        : null;
    final target = [...rest]..insertAll(clamped - before, moving);
    // A drop that leaves the order unchanged is not an edit.
    if (listEquals(target, all)) return;
    edit(moving.length > 1 ? 'Move Slides' : 'Move Slide', (tx) {
      // Mirror the transaction's live order (movers not yet moved are still
      // in place) so each index is right at the time of its move.
      final live = [...all];
      for (var i = 0; i < moving.length; i++) {
        live.remove(moving[i]);
        final at = i > 0
            ? live.indexOf(moving[i - 1]) + 1
            : anchor == null
            ? live.length
            : live.indexOf(anchor);
        live.insert(at, moving[i]);
        tx.move(
          moving[i],
          parent: kPresentationId,
          list: ListName.slides,
          index: at,
        );
      }
    });
  }

  /// Sets the presenter notes; null when [plain] is empty. No-op when the
  /// text is unchanged.
  void setNotes(ObjectId slide, String plain) {
    final current = presentation.slides
        .where((s) => s.id == slide)
        .firstOrNull
        ?.presenterNotes;
    if ((current?.plainText ?? '') == plain) return;
    edit('Change Presenter Notes', (tx) {
      tx.set(
        slide,
        Prop.presenterNotes,
        plain.isEmpty
            ? null
            : Text.fromPlainText(plain, styleFrom: current).toJson(),
      );
    });
  }
}
