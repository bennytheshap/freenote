import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// Result of resolving a stored bookmark. Resolving also starts access to
/// [path]'s security scope (where the platform has one). [stale] means the
/// stored bookmark should be recreated.
final class ResolvedBookmark {
  const ResolvedBookmark(this.path, {this.stale = false});

  final String path;
  final bool stale;
}

/// Persistent, sandbox-safe references to files the user has chosen.
abstract interface class BookmarkStore {
  /// A bookmark for [path], or null when one can't be made.
  Future<String?> create(String path);

  /// Starts access to the bookmarked file; null when it can't be resolved.
  Future<ResolvedBookmark?> resolve(String bookmark);

  /// Ends the access started by [resolve] for [path]. Harmless when none.
  Future<void> release(String path);
}

/// For platforms without sandbox scopes, and tests: the bookmark is the path.
final class PlainPathBookmarkStore implements BookmarkStore {
  const PlainPathBookmarkStore();

  @override
  Future<String?> create(String path) async => path;

  @override
  Future<ResolvedBookmark?> resolve(String bookmark) async =>
      await File(bookmark).exists() ? ResolvedBookmark(bookmark) : null;

  @override
  Future<void> release(String path) async {}
}

final class RecentFile {
  const RecentFile({required this.path, required this.bookmark});

  final String path;
  final String bookmark;

  /// The file name without its extension.
  String get displayName => p.basenameWithoutExtension(path);

  @override
  bool operator ==(Object other) =>
      other is RecentFile && other.path == path && other.bookmark == bookmark;

  @override
  int get hashCode => Object.hash(path, bookmark);
}

/// Menu labels for [items]: the display name, plus the parent folder in
/// parentheses when another entry has the same display name.
List<String> recentLabels(List<RecentFile> items) {
  final counts = <String, int>{};
  for (final f in items) {
    counts.update(f.displayName, (n) => n + 1, ifAbsent: () => 1);
  }
  return [
    for (final f in items)
      counts[f.displayName]! > 1
          ? '${f.displayName} (${p.basename(p.dirname(f.path))})'
          : f.displayName,
  ];
}

/// The most recently used documents, newest first, persisted in preferences.
final class RecentFiles extends ChangeNotifier {
  RecentFiles({
    required SharedPreferencesAsync prefs,
    required BookmarkStore bookmarks,
    int limit = 10,
  }) : _prefs = prefs, // ignore: prefer_initializing_formals
       _bookmarks = bookmarks, // ignore: prefer_initializing_formals
       _limit = limit; // ignore: prefer_initializing_formals

  static const prefsKey = 'recent_files';

  final SharedPreferencesAsync _prefs;
  final BookmarkStore _bookmarks;
  final int _limit;
  List<RecentFile> _items = const [];

  List<RecentFile> get items => _items;

  /// Reads the saved list. Unreadable data counts as empty.
  Future<void> load() async {
    _items = await _read();
    notifyListeners();
  }

  Future<List<RecentFile>> _read() async {
    try {
      final raw = await _prefs.getString(prefsKey);
      if (raw == null) return const [];
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [
        for (final e in list)
          if (e case {'path': final String path, 'bookmark': final String bm})
            RecentFile(path: path, bookmark: bm),
      ].take(_limit).toList(growable: false);
    } on Object {
      return const [];
    }
  }

  Future<void> _write() => _prefs.setString(
    prefsKey,
    jsonEncode([
      for (final f in _items) {'path': f.path, 'bookmark': f.bookmark},
    ]),
  );

  String _key(String path) => p.normalize(p.absolute(path));

  /// Moves [path] to the front. A file that can't be bookmarked is not added.
  Future<void> add(String path) async {
    final String? bookmark;
    try {
      bookmark = await _bookmarks.create(path);
    } on Object {
      return;
    }
    if (bookmark == null) return;
    final key = _key(path);
    _items = [
      RecentFile(path: path, bookmark: bookmark),
      for (final f in _items)
        if (_key(f.path) != key) f,
    ].take(_limit).toList(growable: false);
    notifyListeners();
    await _write();
  }

  /// Starts access to [f] and returns its current path. Returns null, and
  /// drops the entry, when it can't be resolved or the file is gone.
  Future<String?> resolve(RecentFile f) async {
    ResolvedBookmark? r;
    try {
      r = await _bookmarks.resolve(f.bookmark);
    } on Object {
      r = null;
    }
    if (r == null) {
      await _remove(f);
      return null;
    }
    if (!await File(r.path).exists()) {
      await _bookmarks.release(r.path);
      await _remove(f);
      return null;
    }
    if (r.stale || r.path != f.path) {
      String? fresh;
      try {
        fresh = await _bookmarks.create(r.path);
      } on Object {
        fresh = null;
      }
      if (fresh != null) {
        _items = [
          for (final e in _items)
            if (e == f) RecentFile(path: r.path, bookmark: fresh) else e,
        ];
        notifyListeners();
        await _write();
      }
    }
    return r.path;
  }

  /// Ends the security-scoped access held for [path].
  Future<void> release(String path) => _bookmarks.release(path);

  Future<void> _remove(RecentFile f) async {
    if (!_items.contains(f)) return;
    _items = [
      for (final e in _items)
        if (e != f) e,
    ];
    notifyListeners();
    await _write();
  }

  Future<void> clear() async {
    _items = const [];
    notifyListeners();
    await _write();
  }
}
