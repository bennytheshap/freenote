import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/object_clipboard.dart';
import 'package:freenote/document/selection.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../support/images.dart';
import '../support/presentations.dart';

/// Slides `s1` (objects `a` at 0,0 and `b` at 200,0, both 100x100) and an
/// empty `s2`.
DocumentSession twoSlides({bool lockB = false}) => sessionWith(
  core.Presentation(
    slides: [
      core.Slide(
        id: 's1',
        contents: [
          rect('a', geo(x: 0)),
          rect('b', geo(x: 200), locked: lockB),
        ],
      ),
      core.Slide(id: 's2'),
    ],
  ),
);

List<core.SlideObject> on(DocumentSession s, String slide) =>
    s.presentation.slides.firstWhere((sl) => sl.id == slide).contents;

double xOf(core.SlideObject o) => o.object.geometry.position.x;
double yOf(core.SlideObject o) => o.object.geometry.position.y;

void focus(DocumentSession s, String slide) =>
    s.select(SlideSelection([slide]));

core.Resource? resourceOf(core.SlideObject o) => switch (o.object) {
  core.ImageObject(:final resource) => resource,
  core.ShapeObject(fill: core.ImageFill(:final resource)) => resource,
  _ => null,
};

String idOf(core.Resource? r) => (r! as core.IndirectResource).identifier;

void main() {
  test('copy then paste on another slide places copies in place; each '
      'repeated paste there offsets 20 more', () {
    final s = twoSlides();
    final clip = ObjectClipboard();
    expect(clip.hasContent, isFalse);
    s.select(ObjectSelection('s1', {'a', 'b'}));
    clip.copy(s);
    expect(clip.hasContent, isTrue);
    expect(on(s, 's1'), hasLength(2), reason: 'copy changes nothing');

    focus(s, 's2');
    final first = clip.paste(s);
    expect(first, hasLength(2));
    expect([for (final o in on(s, 's2')) xOf(o)], [0, 200]);
    expect(s.selection, ObjectSelection('s2', first.toSet()));
    expect(s.undo.undoLabel, 'Paste');

    clip.paste(s);
    clip.paste(s);
    expect([for (final o in on(s, 's2')) xOf(o)], [0, 200, 20, 220, 40, 240]);
    expect([for (final o in on(s, 's2')) yOf(o)], [0, 0, 20, 20, 40, 40]);
    // Fresh ids every time.
    expect({for (final o in on(s, 's2')) o.id}, hasLength(6));
  });

  test('paste onto the source slide offsets from the originals; a new copy '
      'or another slide resets the count', () {
    final s = twoSlides();
    final clip = ObjectClipboard();
    s.select(ObjectSelection('s1', {'a'}));
    clip.copy(s);
    clip.paste(s); // selection is now s1 objects
    expect(xOf(on(s, 's1').last), 20);
    clip.paste(s);
    expect(xOf(on(s, 's1').last), 40);
    focus(s, 's2');
    clip.paste(s);
    expect(xOf(on(s, 's2').last), 0, reason: 'another slide resets');
    focus(s, 's1');
    clip.paste(s);
    expect(xOf(on(s, 's1').last), 20, reason: 'back on the source slide');
    s.select(ObjectSelection('s1', {'b'}));
    clip.copy(s);
    focus(s, 's2');
    clip.paste(s);
    expect(xOf(on(s, 's2').last), 200, reason: 'new content resets');
  });

  test('cut removes and can be pasted; one undo step each', () {
    final s = twoSlides();
    final clip = ObjectClipboard();
    final before = s.presentation;
    s.select(ObjectSelection('s1', {'a'}));
    clip.cut(s);
    expect(on(s, 's1').map((o) => o.id), ['b']);
    expect(s.undo.undoLabel, 'Cut');
    final afterCut = s.presentation;
    clip.paste(s); // same slide, originals gone: pasted in place
    expect(on(s, 's1'), hasLength(2));
    expect(xOf(on(s, 's1').last), 0);
    expect(s.undo.undoLabel, 'Paste');
    s.undoLast();
    expect(s.presentation, afterCut);
    s.undoLast();
    expect(s.presentation, before);
  });

  test('locked flags are kept, unknown objects skipped, group copied whole '
      'once', () {
    final s = sessionWith(
      oneSlide([
        rect('l', geo(x: 0), locked: true),
        unknownObject('u', geo(x: 300)),
        groupOf('g', [rect('g1', geo(x: 500)), rect('g2', geo(x: 700))]),
      ]),
    );
    final clip = ObjectClipboard();
    s.select(ObjectSelection('s1', {'l', 'u', 'g', 'g1'}));
    clip.copy(s);
    s.select(SlideSelection(['s1']));
    final ids = clip.paste(s);
    expect(ids, hasLength(2));
    final pasted = on(s, 's1').skip(3).toList();
    expect(pasted.first.object.locked, isTrue);
    expect(pasted.last.object, isA<core.Group>());
    expect((pasted.last.object as core.Group).children, hasLength(2));
  });

  test('copy with nothing copyable keeps the clipboard; paste needs a '
      'focused slide', () {
    final s = sessionWith(oneSlide([unknownObject('u', geo())]));
    final clip = ObjectClipboard();
    s.select(ObjectSelection('s1', {'u'}));
    clip.copy(s);
    expect(clip.hasContent, isFalse);
    expect(clip.paste(s), isEmpty);
    final t = twoSlides();
    t.select(ObjectSelection('s1', {'a'}));
    clip.copy(t);
    t.select(const NoSelection());
    expect(clip.paste(t), isEmpty);
  });

  test('paste into another document copies the image media and dedupes by '
      'bytes', () {
    final other = Uint8List.fromList([...kTinyPng, 0]);
    final src = sessionWith(
      oneSlide([
        slideObject(
          'im',
          core.ImageObject(
            geometry: geo(),
            resource: core.Resource.indirect('a.png'),
          ),
        ),
        groupOf('g', [
          slideObject(
            'fillShape',
            core.ShapeObject(
              geometry: geo(x: 300),
              path: core.ShapePath('rectangle', const {}),
              fill: core.ImageFill(core.Resource.indirect('b.png')),
            ),
          ),
          rect('r', geo(x: 500)),
        ]),
      ]),
    );
    expect(src.addMedia('a.png', kTinyPng), 'a.png');
    expect(src.addMedia('b.png', other), 'b.png');
    final clip = ObjectClipboard();
    src.select(ObjectSelection('s1', {'im', 'g'}));
    clip.copy(src);

    // The target already holds a.png's bytes under another name, and an
    // unrelated file named b.png.
    final dst = DocumentSession.untitled();
    expect(dst.addMedia('existing.png', kTinyPng), 'existing.png');
    expect(dst.addMedia('b.png', Uint8List.fromList([1, 2, 3])), 'b.png');
    final ids = clip.paste(dst);
    expect(ids, hasLength(2));
    final pasted = dst.presentation.slides.single.contents;
    expect(idOf(resourceOf(pasted.first)), 'existing.png');
    final shape = (pasted.last.object as core.Group).children.first;
    final newB = idOf(resourceOf(shape));
    expect(newB, isNot('b.png'));
    expect(dst.media[newB], other);
    expect(dst.media, hasLength(3));

    // Pasting again adds no media.
    clip.paste(dst);
    expect(dst.media, hasLength(3));
    // The source is untouched.
    expect(
      idOf(resourceOf(src.presentation.slides.single.contents.first)),
      'a.png',
    );
  });

  test('the clipboard keeps its content after the source session is '
      'disposed', () {
    final src = twoSlides();
    final clip = ObjectClipboard();
    src.select(ObjectSelection('s1', {'a'}));
    clip.copy(src);
    src.dispose();
    final dst = DocumentSession.untitled();
    expect(clip.paste(dst), hasLength(1));
  });
}
