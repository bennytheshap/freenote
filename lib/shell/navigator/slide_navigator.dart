import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../../app/scope.dart';
import '../../document/document_session.dart';
import '../../document/selection.dart';
import '../../document/slide_commands.dart';
import '../canvas/slide_view.dart' show resolveSlideLayout;
import 'slide_thumbnail.dart';

/// The slide list: click, ⌘/Ctrl-click and ⇧-click selection, arrow keys,
/// Delete, Return, and drag reordering of the whole selection.
class SlideNavigator extends StatelessWidget {
  const SlideNavigator({super.key = const Key('navigator')});

  @override
  Widget build(BuildContext context) => const _Navigator();
}

class _MoveFocusIntent extends Intent {
  const _MoveFocusIntent({required this.down, required this.extend});
  final bool down;
  final bool extend;
}

class _DeleteIntent extends Intent {
  const _DeleteIntent();
}

class _NewSlideIntent extends Intent {
  const _NewSlideIntent();
}

class _Navigator extends StatefulWidget {
  const _Navigator();

  @override
  State<_Navigator> createState() => _NavigatorState();
}

class _NavigatorState extends State<_Navigator> {
  final _focus = FocusNode(debugLabel: 'navigator');
  final _scroll = ScrollController();
  core.ObjectId? _lastFocus;
  DocumentSession? _session;

  static final _shortcuts = <ShortcutActivator, Intent>{
    const SingleActivator(LogicalKeyboardKey.arrowUp): const _MoveFocusIntent(
      down: false,
      extend: false,
    ),
    const SingleActivator(LogicalKeyboardKey.arrowDown): const _MoveFocusIntent(
      down: true,
      extend: false,
    ),
    const SingleActivator(LogicalKeyboardKey.arrowUp, shift: true):
        const _MoveFocusIntent(down: false, extend: true),
    const SingleActivator(LogicalKeyboardKey.arrowDown, shift: true):
        const _MoveFocusIntent(down: true, extend: true),
    const SingleActivator(LogicalKeyboardKey.backspace): const _DeleteIntent(),
    const SingleActivator(LogicalKeyboardKey.delete): const _DeleteIntent(),
    const SingleActivator(LogicalKeyboardKey.enter): const _NewSlideIntent(),
    const SingleActivator(LogicalKeyboardKey.numpadEnter):
        const _NewSlideIntent(),
  };

  @override
  void dispose() {
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<core.ObjectId> get _all => [
    for (final s in _session!.presentation.slides) s.id,
  ];

  /// Selects [chosen] (stored in deck order) with [focus].
  void _selectSet(Set<core.ObjectId> chosen, core.ObjectId focus) {
    final ordered = [
      for (final id in _all)
        if (chosen.contains(id)) id,
    ];
    if (ordered.isEmpty) return;
    _session!.select(SlideSelection(ordered, focus: focus));
  }

  Set<core.ObjectId> get _selected => switch (_session!.selection) {
    SlideSelection(:final slides) => slides.toSet(),
    _ => <core.ObjectId>{},
  };

  void _onTap(core.ObjectId id) {
    _focus.requestFocus();
    final kb = HardwareKeyboard.instance;
    final cmd = defaultTargetPlatform == TargetPlatform.macOS
        ? kb.isMetaPressed
        : kb.isControlPressed;
    final from = _session!.focusedSlide;
    if (cmd) {
      final chosen = _selected;
      if (chosen.contains(id)) {
        if (chosen.length == 1) return; // Never leave the list unselected.
        chosen.remove(id);
        final focus = _session!.focusedSlide == id
            ? _all.lastWhere(chosen.contains)
            : _session!.focusedSlide!;
        _selectSet(chosen, focus);
      } else {
        _selectSet(chosen..add(id), id);
      }
    } else if (kb.isShiftPressed && from != null) {
      final all = _all;
      final a = all.indexOf(from);
      final b = all.indexOf(id);
      final range = all.sublist(math.min(a, b), math.max(a, b) + 1);
      _selectSet({..._selected, ...range}, id);
    } else {
      _session!.select(SlideSelection([id]));
    }
  }

  void _moveFocus(_MoveFocusIntent intent) {
    final all = _all;
    final focus = _session!.focusedSlide;
    if (all.isEmpty) return;
    final at = focus == null ? -1 : all.indexOf(focus);
    final next = (at + (intent.down ? 1 : -1)).clamp(0, all.length - 1);
    final id = all[next];
    if (intent.extend && focus != null) {
      _selectSet({..._selected, id}, id);
    } else {
      _session!.select(SlideSelection([id]));
    }
  }

  void _onReorderStart(int index) {
    final id = _all[index];
    if (!_selected.contains(id)) _session!.select(SlideSelection([id]));
  }

  void _onReorder(int oldIndex, int newIndex) {
    // onReorderItem reports the index after removal; moveSlides counts the
    // insertion index before removal. moveSlides ignores no-op drops.
    final insertion = oldIndex < newIndex ? newIndex + 1 : newIndex;
    final all = _all;
    final dragged = all[oldIndex];
    final moving = _selected.contains(dragged)
        ? _selected.toList()
        : <core.ObjectId>[dragged];
    _session!.moveSlides(moving, insertion);
  }

  /// Scrolls just enough to show the focus slide's row.
  void _reveal(double width, double viewport) {
    if (!_scroll.hasClients) return;
    final session = _session!;
    final slides = session.presentation.slides;
    final focus = session.focusedSlide;
    var top = 0.0;
    for (final s in slides) {
      final h = ThumbnailMetrics.itemHeight(
        width,
        session.presentation.slideSize,
        s.isSkipped,
      );
      if (s.id == focus) {
        final pos = _scroll.position;
        var target = pos.pixels;
        if (top < pos.pixels) {
          target = top;
        } else if (top + h > pos.pixels + viewport) {
          target = top + h - viewport;
        }
        target = target.clamp(pos.minScrollExtent, pos.maxScrollExtent);
        if (target != pos.pixels) _scroll.jumpTo(target);
        return;
      }
      top += h;
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = FreenoteScope.of(context).session;
    _session = session;
    if (session == null) return const SizedBox.expand();
    final presentation = session.presentation;
    final slides = presentation.slides;
    final selection = session.selection;
    final chosen = switch (selection) {
      SlideSelection(:final slides) => slides.toSet(),
      _ => const <core.ObjectId>{},
    };
    final focusId = session.focusedSlide;
    return Shortcuts(
      shortcuts: _shortcuts,
      child: Actions(
        actions: {
          _MoveFocusIntent: CallbackAction<_MoveFocusIntent>(
            onInvoke: (i) {
              _moveFocus(i);
              return null;
            },
          ),
          _DeleteIntent: CallbackAction<_DeleteIntent>(
            onInvoke: (_) {
              if (session.canDeleteSlides) session.deleteSlides();
              return null;
            },
          ),
          _NewSlideIntent: CallbackAction<_NewSlideIntent>(
            onInvoke: (_) {
              session.newSlide();
              return null;
            },
          ),
          SelectAllTextIntent: CallbackAction<SelectAllTextIntent>(
            onInvoke: (_) {
              if (slides.isNotEmpty) {
                _selectSet({
                  for (final s in slides) s.id,
                }, focusId ?? slides[0].id);
              }
              return null;
            },
          ),
        },
        child: Focus(
          focusNode: _focus,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              if (focusId != null && focusId != _lastFocus) {
                _lastFocus = focusId;
                final viewport = constraints.maxHeight;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _reveal(width, viewport);
                });
              }
              return ReorderableList(
                controller: _scroll,
                itemCount: slides.length,
                onReorderStart: _onReorderStart,
                onReorderItem: _onReorder,
                itemBuilder: (context, i) {
                  final s = slides[i];
                  return ReorderableDragStartListener(
                    key: ValueKey('row_${s.id}'),
                    index: i,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _onTap(s.id),
                      child: SlideThumbnail(
                        key: ValueKey('thumb_${s.id}'),
                        slide: s,
                        number: i + 1,
                        slideSize: presentation.slideSize,
                        width: width,
                        selected: chosen.contains(s.id),
                        focused: s.id == focusId,
                        media: (id) => session.media[id],
                        images: FreenoteScope.of(context).images,
                        layout: resolveSlideLayout(presentation, s),
                        stylesheet: presentation.stylesheet,
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
