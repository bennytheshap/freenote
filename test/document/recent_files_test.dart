import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/document/recent_files.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/fakes.dart';

void main() {
  late FakeBookmarkStore store;
  late Directory dir;
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    store = FakeBookmarkStore();
    dir = Directory.systemTemp.createTempSync('freenote_recent');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  RecentFiles make({int limit = 10}) => RecentFiles(
    prefs: SharedPreferencesAsync(),
    bookmarks: store,
    limit: limit,
  );

  String touch(String rel) {
    final f = File(p.join(dir.path, rel))..createSync(recursive: true);
    return f.path;
  }

  List<String> names(RecentFiles r) => [for (final f in r.items) f.displayName];

  test('add de-duplicates, orders newest first, trims to 10', () async {
    final r = make();
    for (var i = 0; i < 12; i++) {
      await r.add(p.join(dir.path, 'f$i.freenote'));
    }
    expect(r.items, hasLength(10));
    expect(r.items.first.displayName, 'f11');
    expect(r.items.last.displayName, 'f2');
    await r.add(p.join(dir.path, 'f5.freenote'));
    expect(r.items, hasLength(10));
    expect(r.items.first.displayName, 'f5');
    expect(names(r).where((n) => n == 'f5'), hasLength(1));
  });

  test('persists across instances', () async {
    final a = make();
    await a.add('/x/one.freenote');
    await a.add('/x/two.freenote');
    final b = make();
    expect(b.items, isEmpty);
    await b.load();
    expect(names(b), ['two', 'one']);
    expect(b.items.first.bookmark, startsWith('bm:/x/two.freenote'));
  });

  test('stored as JSON list under recent_files', () async {
    await make().add('/x/one.freenote');
    final raw = await SharedPreferencesAsync().getString('recent_files');
    expect(raw, startsWith('[{"path":"/x/one.freenote","bookmark":"bm:'));
  });

  test('corrupt prefs load as empty without throwing', () async {
    final prefs = SharedPreferencesAsync();
    for (final bad in ['not json{', '{"a":1}', '[1,"x",{"path":3}]']) {
      await prefs.setString('recent_files', bad);
      final r = make();
      await r.load();
      expect(r.items, isEmpty, reason: bad);
    }
    await prefs.setString(
      'recent_files',
      '[1,{"path":"/a/b.freenote","bookmark":"k"}]',
    );
    final r = make();
    await r.load();
    expect(names(r), ['b']); // good entries survive junk neighbours
  });

  test('stale bookmark is refreshed', () async {
    final path = touch('a.freenote');
    final r = make();
    await r.add(path);
    final old = r.items.single;
    store.created.clear();
    store.staleNext = true;
    expect(await r.resolve(old), path);
    expect(store.created, [path]);
    expect(r.items.single.bookmark, isNot(old.bookmark));
    final again = make();
    await again.load();
    expect(again.items.single.bookmark, r.items.single.bookmark);
  });

  test('fresh bookmark is not recreated', () async {
    final path = touch('a.freenote');
    final r = make();
    await r.add(path);
    store.created.clear();
    expect(await r.resolve(r.items.single), path);
    expect(store.created, isEmpty);
  });

  test('resolve of a deleted file returns null and removes it', () async {
    final path = touch('a.freenote');
    final r = make();
    await r.add(path);
    final f = r.items.single;
    File(path).deleteSync();
    expect(await r.resolve(f), isNull);
    expect(r.items, isEmpty);
    expect(store.released, [path]);
  });

  test('resolve of an unresolvable bookmark removes it', () async {
    final path = touch('a.freenote');
    final r = make();
    await r.add(path);
    store.unresolvable.add(path);
    expect(await r.resolve(r.items.single), isNull);
    expect(r.items, isEmpty);
  });

  test('clear empties the list and the saved copy', () async {
    final r = make();
    await r.add('/x/one.freenote');
    var notified = 0;
    r.addListener(() => notified++);
    await r.clear();
    expect(r.items, isEmpty);
    expect(notified, 1);
    final b = make();
    await b.load();
    expect(b.items, isEmpty);
  });

  test('a file that cannot be bookmarked is not added', () async {
    final r = RecentFiles(
      prefs: SharedPreferencesAsync(),
      bookmarks: _NoBookmarks(),
    );
    await r.add('/x/one.freenote');
    expect(r.items, isEmpty);
  });

  test('PlainPathBookmarkStore resolves only existing files', () async {
    const s = PlainPathBookmarkStore();
    final path = touch('a.freenote');
    expect(await s.create(path), path);
    expect((await s.resolve(path))!.path, path);
    File(path).deleteSync();
    expect(await s.resolve(path), isNull);
  });

  test('same display names get their parent folder in the label', () {
    const a = RecentFile(path: '/w/work/Talk.freenote', bookmark: 'a');
    const b = RecentFile(path: '/w/home/Talk.freenote', bookmark: 'b');
    const c = RecentFile(path: '/w/home/Other.freenote', bookmark: 'c');
    expect(recentLabels([a, b, c]), ['Talk (work)', 'Talk (home)', 'Other']);
    expect(recentLabels([a, c]), ['Talk', 'Other']);
  });
}

final class _NoBookmarks implements BookmarkStore {
  @override
  Future<String?> create(String path) async => null;
  @override
  Future<ResolvedBookmark?> resolve(String bookmark) async => null;
  @override
  Future<void> release(String path) async {}
}
