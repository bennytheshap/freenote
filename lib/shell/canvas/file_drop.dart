import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/widgets.dart';

import '../../document/file_dialogs.dart' show PickedImage;

/// A file dropped on the canvas: its name, its size when known and its bytes
/// (read on demand, and allowed to fail).
typedef DroppedFile = PickedImage;

/// Where file drops come from. The production source is the `desktop_drop`
/// plugin ([DesktopFileDropSource]); tests inject a [FileDropController]
/// through a [FileDropScope] so they need no plugin.
abstract interface class FileDropSource {
  /// [child] accepting drops. [onDrop] gets the files and the drop position
  /// in [child]'s own coordinates; [onHover] says whether a drag is over it.
  Widget wrap({
    required Widget child,
    required void Function(List<DroppedFile> files, Offset localPosition)
    onDrop,
    ValueChanged<bool>? onHover,
  });
}

/// Makes [source] the [FileDropSource] of every [ImageDropTarget] below.
class FileDropScope extends InheritedWidget {
  const FileDropScope({super.key, required this.source, required super.child});

  final FileDropSource source;

  static FileDropSource of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FileDropScope>()?.source ??
      const DesktopFileDropSource();

  @override
  bool updateShouldNotify(FileDropScope old) => source != old.source;
}

/// [child] that accepts dropped files (see [FileDropSource.wrap]).
class ImageDropTarget extends StatelessWidget {
  const ImageDropTarget({
    super.key,
    required this.child,
    required this.onDrop,
    this.onHover,
  });

  final Widget child;
  final void Function(List<DroppedFile> files, Offset localPosition) onDrop;
  final ValueChanged<bool>? onHover;

  @override
  Widget build(BuildContext context) =>
      FileDropScope.of(context)
          .wrap(child: child, onDrop: onDrop, onHover: onHover);
}

/// A [FileDropSource] driven by hand: [drop] and [hover] act as if the
/// platform had delivered them to every target it wraps.
final class FileDropController implements FileDropSource {
  final List<_Target> _targets = [];

  void drop(List<DroppedFile> files, Offset localPosition) {
    for (final t in List.of(_targets)) {
      t.onHover?.call(false);
      t.onDrop(files, localPosition);
    }
  }

  void hover(bool over) {
    for (final t in List.of(_targets)) {
      t.onHover?.call(over);
    }
  }

  @override
  Widget wrap({
    required Widget child,
    required void Function(List<DroppedFile>, Offset) onDrop,
    ValueChanged<bool>? onHover,
  }) => _ControllerTarget(
    controller: this,
    target: _Target(onDrop, onHover),
    child: child,
  );
}

class _Target {
  _Target(this.onDrop, this.onHover);

  final void Function(List<DroppedFile>, Offset) onDrop;
  final ValueChanged<bool>? onHover;
}

class _ControllerTarget extends StatefulWidget {
  const _ControllerTarget({
    required this.controller,
    required this.target,
    required this.child,
  });

  final FileDropController controller;
  final _Target target;
  final Widget child;

  @override
  State<_ControllerTarget> createState() => _ControllerTargetState();
}

class _ControllerTargetState extends State<_ControllerTarget> {
  late _Target _target = widget.target;

  @override
  void initState() {
    super.initState();
    widget.controller._targets.add(_target);
  }

  @override
  void didUpdateWidget(_ControllerTarget old) {
    super.didUpdateWidget(old);
    old.controller._targets.remove(_target);
    _target = widget.target;
    widget.controller._targets.add(_target);
  }

  @override
  void dispose() {
    widget.controller._targets.remove(_target);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The `desktop_drop` plugin as a [FileDropSource] (macOS, Linux, Windows).
///
/// Files are read through the plugin's items. On macOS a file dropped from
/// outside the sandbox comes with a security-scoped bookmark (made with the
/// existing user-selected and app-scope-bookmark entitlements); access is
/// started around each size check and read, so no entitlement is added.
final class DesktopFileDropSource implements FileDropSource {
  const DesktopFileDropSource();

  @override
  Widget wrap({
    required Widget child,
    required void Function(List<DroppedFile>, Offset) onDrop,
    ValueChanged<bool>? onHover,
  }) => DropTarget(
    onDragEntered: (_) => onHover?.call(true),
    onDragExited: (_) => onHover?.call(false),
    onDragDone: (details) async {
      onHover?.call(false);
      final files = <DroppedFile>[];
      for (final item in details.files) {
        files.add(await _fromItem(item));
      }
      onDrop(files, details.localPosition);
    },
    child: child,
  );

  Future<DroppedFile> _fromItem(DropItem item) async {
    final name = item.name;
    if (item is DropItemDirectory) {
      return PickedImage.lazy(
        name,
        read: () async => throw const FileSystemEntityIsAFolder(),
      );
    }
    int? length;
    try {
      length = await _scoped(item, item.length);
    } on Object {
      length = null;
    }
    return PickedImage.lazy(
      name,
      read: () => _scoped(item, item.readAsBytes),
      length: length,
    );
  }

  static Future<T> _scoped<T>(
    DropItem item,
    Future<T> Function() action,
  ) async {
    final bookmark = item.extraAppleBookmark;
    var started = false;
    if (bookmark != null && bookmark.isNotEmpty) {
      try {
        started = await DesktopDrop.instance
            .startAccessingSecurityScopedResource(bookmark: bookmark);
      } on Object {
        started = false;
      }
    }
    try {
      return await action();
    } finally {
      if (started) {
        try {
          await DesktopDrop.instance.stopAccessingSecurityScopedResource(
            bookmark: bookmark!,
          );
        } on Object {
          // Nothing more to release.
        }
      }
    }
  }
}

/// Thrown when a dropped item is a folder.
final class FileSystemEntityIsAFolder implements Exception {
  const FileSystemEntityIsAFolder();

  @override
  String toString() => 'The item is a folder.';
}
