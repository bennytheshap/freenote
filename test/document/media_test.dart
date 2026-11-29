import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote_core/freenote_core.dart';

Uint8List _b(List<int> v) => Uint8List.fromList(v);

void main() {
  test('addMedia returns an id, marks dirty once, and shows in media', () {
    final s = DocumentSession.untitled();
    var notified = 0;
    s.addListener(() => notified++);
    final rev = s.revision;
    expect(s.isDirty, isFalse);
    final id = s.addMedia('a.png', _b([1, 2, 3]));
    expect(id, 'a.png');
    expect(s.isDirty, isTrue);
    expect(s.revision, rev + 1);
    expect(notified, 1);
    expect(s.media[id], [1, 2, 3]);
    expect(s.toDocument().media[id], [1, 2, 3]);
  });

  test('media is a read-only view and toDocument copies it', () {
    final s = DocumentSession.untitled();
    final id = s.addMedia('a.png', _b([1]));
    expect(() => s.media['x'] = _b([2]), throwsUnsupportedError);
    final doc = s.toDocument();
    s.addMedia('b.png', _b([2]));
    expect(doc.media.keys, [id]);
  });

  test('same bytes reuse one entry without bumping revision', () {
    final s = DocumentSession.untitled();
    final first = s.addMedia('a.png', _b([1, 2, 3]));
    final rev = s.revision;
    var notified = 0;
    s.addListener(() => notified++);
    final second = s.addMedia('other.png', _b([1, 2, 3]));
    expect(second, first);
    expect(s.media, hasLength(1));
    expect(s.revision, rev);
    expect(notified, 0);
  });

  test('same length different bytes are distinct', () {
    final s = DocumentSession.untitled();
    final a = s.addMedia('a.png', _b([1, 2, 3]));
    final b = s.addMedia('b.png', _b([1, 2, 4]));
    expect(a, isNot(b));
  });

  test('same name with different bytes gets a unique id', () {
    final s = DocumentSession.untitled();
    expect(s.addMedia('a.png', _b([1])), 'a.png');
    expect(s.addMedia('a.png', _b([2])), 'a-2.png');
    expect(s.addMedia('a.png', _b([3])), 'a-3.png');
    expect(s.addMedia('noext', _b([4])), 'noext');
    expect(s.addMedia('noext', _b([5])), 'noext-2');
  });

  test('unicode file name round-trips encode/decode', () {
    final s = DocumentSession.untitled();
    final id = s.addMedia('фото 👋.png', _b([9, 9]));
    expect(id, 'фото 👋.png');
    final back = decodeFreenote(
      encodeFreenote(s.toDocument()),
      importActor: newActorId(),
    );
    expect(back.media[id], [9, 9]);
  });

  test('hostile names are sanitised and accepted by FreenoteDocument', () {
    final s = DocumentSession.untitled();
    var n = 0;
    final ids = <String>[];
    for (final name in [
      '../x.png',
      'a/b.png',
      r'a\b.png',
      '',
      '   ',
      '.hidden',
      '..',
      '/abs/x.png',
      'C:x.png',
      'a\u0000b.png',
      'tab\there.png',
      'trailing. ',
      '...',
    ]) {
      ids.add(s.addMedia(name, _b([n++])));
    }
    expect(ids, everyElement(isNotEmpty));
    for (final id in ids) {
      expect(id.contains('/'), isFalse, reason: id);
      expect(id.contains(r'\'), isFalse, reason: id);
      expect(id.startsWith('.'), isFalse, reason: id);
      expect(id.endsWith('.') || id.endsWith(' '), isFalse, reason: id);
    }
    expect(ids[0], '-x.png');
    expect(ids[1], 'a-b.png');
    expect(ids[3], 'image');
    expect(ids[5], 'hidden');
    expect(ids.toSet(), hasLength(ids.length));
    expect(() => s.toDocument(), returnsNormally);
    decodeFreenote(encodeFreenote(s.toDocument()), importActor: newActorId());
  });

  test('media change during save keeps the document dirty', () {
    final s = DocumentSession.untitled();
    s.addMedia('a.png', _b([1]));
    final saved = s.revision;
    s.addMedia('b.png', _b([2]));
    s.markSaved(path: '/tmp/x.freenote', revision: saved);
    expect(s.isDirty, isTrue);
    s.markSaved(path: '/tmp/x.freenote', revision: s.revision);
    expect(s.isDirty, isFalse);
  });
}
