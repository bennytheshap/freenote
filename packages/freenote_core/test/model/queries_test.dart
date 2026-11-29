import 'package:freenote_core/freenote_core.dart';
import 'package:test/test.dart';

import '../fixtures/full_presentation.dart';

DocumentEditor _seeded() {
  final e = DocumentEditor(DocStore(), LamportClock('A'));
  e.transact('Import', (tx) => seedPresentation(tx, fullPresentation()));
  return e;
}

void main() {
  final full = fullPresentation();

  test('locateObject finds a top-level object with its index', () {
    final loc = locateObject(full, 'slide-1-shape')!;
    expect(loc.slide!.id, 'slide-1');
    expect(loc.layout, isNull);
    expect(loc.ancestors, isEmpty);
    expect(loc.object.id, 'slide-1-shape');
    expect(loc.index, full.slides[0].contents.indexOf(loc.object));
    expect(loc.index, greaterThan(0));
  });

  test('locateObject finds nested object with ancestors and index', () {
    final loc = locateObject(full, 'group-inner-textbox')!;
    expect(loc.slide!.id, 'slide-1');
    expect(
      [for (final a in loc.ancestors) a.id],
      ['slide-1-group', 'group-inner'],
    );
    expect(loc.index, 0);
    final mid = locateObject(full, 'group-inner')!;
    expect([for (final a in mid.ancestors) a.id], ['slide-1-group']);
    expect(mid.index, 1);
    expect(locateObject(full, 'slide-1-group')!.ancestors, isEmpty);
  });

  test('locateObject searches layouts', () {
    final layoutObject = full.layouts.expand((l) => l.contents).first;
    final loc = locateObject(full, layoutObject.id)!;
    expect(loc.slide, isNull);
    expect(loc.layout, isNotNull);
    expect(loc.layout!.contents, contains(loc.object));
    expect(loc.index, loc.layout!.contents.indexOf(loc.object));
  });

  test('locateObject returns null for deleted or unknown id', () {
    expect(locateObject(full, 'nope'), isNull);
    expect(locateObject(full, 'slide-1'), isNull); // a slide, not an object
    final e = _seeded();
    e.transact('Delete', (tx) => tx.delete('slide-1-shape'));
    e.transact('Delete group', (tx) => tx.delete('group-inner'));
    final p = projectPresentation(e.store);
    expect(locateObject(p, 'slide-1-shape'), isNull);
    expect(locateObject(p, 'group-inner'), isNull);
    expect(locateObject(p, 'group-inner-textbox'), isNull);
    expect(locateObject(p, 'group-shape'), isNotNull);
  });

  test('descendants is depth-first in z-order and excludes the object', () {
    final group = locateObject(full, 'slide-1-group')!.object;
    expect(
      [for (final d in descendants(group)) d.id],
      ['group-shape', 'group-inner', 'group-inner-textbox'],
    );
    final leaf = locateObject(full, 'slide-1-shape')!.object;
    expect(descendants(leaf), isEmpty);
  });

  test('flattenObjects walks depth-first, each group before its children', () {
    final ids = [for (final o in flattenObjects(full.slides[0].contents)) o.id];
    final at = ids.indexOf('slide-1-group');
    expect(ids.sublist(at, at + 4), [
      'slide-1-group',
      'group-shape',
      'group-inner',
      'group-inner-textbox',
    ]);
    final top = [for (final o in full.slides[0].contents) o.id];
    expect(ids.where(top.contains).toList(), top);
    expect(ids, hasLength(top.length + 3));
    expect(flattenObjects(const []), isEmpty);
  });
}
