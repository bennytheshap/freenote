import 'dart:convert';
import 'dart:io';

import 'package:macos_secure_bookmarks/macos_secure_bookmarks.dart';

import 'recent_files.dart';

/// Security-scoped bookmarks through `macos_secure_bookmarks`; needed for
/// recent files to stay readable under the App Sandbox. A thin wrapper: the
/// logic lives in `RecentFiles`, tested against a fake [BookmarkStore].
///
/// Uses the plugin's mint/resolve/release lifecycle (rather than the older
/// bookmark/startAccessing pair) because only `resolve` reports staleness.
final class MacBookmarkStore implements BookmarkStore {
  MacBookmarkStore({SecureBookmarks? plugin})
    : _plugin = plugin ?? SecureBookmarks();

  final SecureBookmarks _plugin;
  // Resolved path -> the scope id it is held under.
  final Map<String, String> _ids = {};
  var _next = 0;

  @override
  Future<String?> create(String path) async {
    try {
      final minted = await _plugin.mint(File(path));
      return base64Encode(minted.bookmark);
    } on Object {
      return null;
    }
  }

  @override
  Future<ResolvedBookmark?> resolve(String bookmark) async {
    final id = 'recent-${_next++}';
    try {
      final r = await _plugin.resolve(
        id: id,
        bookmarkBytes: base64Decode(bookmark),
      );
      if (_ids.containsKey(r.path)) {
        await _plugin.release(id); // already held under another id
      } else {
        _ids[r.path] = id;
      }
      return ResolvedBookmark(r.path, stale: r.stale);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> release(String path) async {
    final id = _ids.remove(path);
    if (id != null) await _plugin.release(id);
  }
}
