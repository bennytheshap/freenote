import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:freenote_core/freenote_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../fixtures/full_presentation.dart';

final _png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0, 255, 1, 2]);

/// A store seeded from [p] by actor `A`, plus one later edit.
DocStore _storeOf(Presentation p) {
  final store = DocStore();
  final editor = DocumentEditor(store, LamportClock('A'));
  editor.transact('seed', (tx) => seedPresentation(tx, p));
  return store;
}

FreenoteDocument _sampleDoc() {
  final store = _storeOf(fullPresentation());
  DocumentEditor(
    store,
    LamportClock('B'),
  ).transact('skip', (tx) => tx.set('slide-3', Prop.isSkipped, true));
  return FreenoteDocument(store: store, media: {'image-1.png': _png});
}

List<Object?> _logJson(DocStore s) => [for (final op in s.log) op.toJson()];

/// A ZIP holding [entries] (strings are written as UTF-8).
Uint8List _zip(Map<String, Object> entries) {
  final a = Archive();
  for (final MapEntry(:key, :value) in entries.entries) {
    a.addFile(
      value is String
          ? ArchiveFile.string(key, value)
          : ArchiveFile.bytes(key, value as List<int>),
    );
  }
  return ZipEncoder().encodeBytes(a);
}

/// A ZIP holding [entries] plus one entry named [name] (which may contain
/// a backslash: the encoder rewrites those, so the name is patched in the
/// encoded bytes afterwards).
Uint8List _zipWithName(Map<String, Uint8List> entries, String name) {
  const marker = '\u0001';
  final placeholder = name.replaceAll('\\', marker);
  final bytes = _zip({...entries, placeholder: _png});
  if (placeholder == name) return bytes;
  final from = utf8.encode(placeholder);
  final to = utf8.encode(name);
  var patched = 0;
  for (var i = 0; i + from.length <= bytes.length; i++) {
    var match = true;
    for (var j = 0; j < from.length && match; j++) {
      match = bytes[i + j] == from[j];
    }
    if (match) {
      bytes.setRange(i, i + to.length, to);
      patched++;
    }
  }
  // Once in the local header, once in the central directory.
  expect(patched, 2, reason: 'patching $name');
  return bytes;
}

/// The first index of [needle] in [haystack], or -1.
int _indexOf(List<int> haystack, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return i;
  }
  return -1;
}

String _manifest(String version) => jsonEncode({
  'format': 'freenote',
  'format_version': version,
  'generator': 'Other tool 3.1',
});

Map<String, Uint8List> _entries(Uint8List bytes) => {
  for (final f in ZipDecoder().decodeBytes(bytes))
    if (f.isFile) f.name: f.content,
};

FreenoteDocument _decode(Uint8List bytes) =>
    decodeFreenote(bytes, importActor: 'IMPORT');

void main() {
  test('encode → decode preserves projection, log, and media', () {
    final doc = _sampleDoc();
    final bytes = encodeFreenote(doc);
    final back = _decode(bytes);

    expect(projectPresentation(back.store), projectPresentation(doc.store));
    expect(_logJson(back.store), _logJson(doc.store));
    expect(back.media.keys, ['image-1.png']);
    expect(back.media['image-1.png'], _png);
    expect(back.version, FormatVersion.current);
    expect(back.extraEntries, isEmpty);

    // The documented layout.
    final entries = _entries(bytes);
    expect(entries.keys.toSet(), {
      'manifest.json',
      'main.json',
      'history/ops.jsonl',
      'Data/image-1.png',
    });
    final manifest = jsonDecode(utf8.decode(entries['manifest.json']!));
    expect(manifest, {
      'format': 'freenote',
      'format_version': '1.0',
      'generator': 'Freenote $kFreenoteCoreVersion',
    });
    expect(
      jsonDecode(utf8.decode(entries['main.json']!)),
      jsonDecode(
        jsonEncode(presentationToSnapshot(projectPresentation(doc.store))),
      ),
    );
    final lines = const LineSplitter().convert(
      utf8.decode(entries['history/ops.jsonl']!),
    );
    expect(lines.map(jsonDecode).toList(), _logJson(doc.store));
    // Media is stored as it is; everything else is deflated.
    for (final f in ZipDecoder().decodeBytes(bytes)) {
      expect(
        f.compression,
        f.name.startsWith('Data/')
            ? CompressionType.none
            : CompressionType.deflate,
        reason: f.name,
      );
    }
  });

  test('symlink entries are size-checked before anything is inflated', () {
    // package:archive reads a symlink entry's data while decoding the
    // directory, so its declared size must be checked before that.
    final archive = ZipDecoder().decodeBytes(
      encodeFreenote(FreenoteDocument(store: _storeOf(fullPresentation()))),
    );
    final target = 'x' * 100000;
    archive.add(ArchiveFile.symlink('link', target));
    final bytes = Uint8List.fromList(ZipEncoder().encodeBytes(archive));
    // Corrupt the link data: inflating it first would fail its CRC check
    // with a different error than the size check.
    final at = _indexOf(bytes, utf8.encode(target));
    expect(at, isNonNegative);
    bytes[at] = 'y'.codeUnitAt(0);

    expect(
      () => decodeFreenote(bytes, importActor: 'I', maxEntrySize: 50000),
      throwsA(
        isA<FreenoteFormatException>().having(
          (e) => e.message,
          'message',
          allOf(contains('"link"'), contains('declares 100000 bytes')),
        ),
      ),
    );
  });

  test('declared entry sizes over the limits are refused', () {
    final media = Uint8List(1000000);
    final doc = FreenoteDocument(
      store: _storeOf(fullPresentation()),
      media: {'big.bin': media, 'other.bin': Uint8List(10)},
    );
    final bytes = encodeFreenote(doc);
    expect(kMaxFreenoteEntrySize, 2 * 1024 * 1024 * 1024);
    expect(kMaxFreenoteTotalSize, 4 * 1024 * 1024 * 1024);
    final total = [for (final f in ZipDecoder().decodeBytes(bytes)) f.size]
        .reduce((a, b) => a + b);

    // Within the limits (exactly at them) it opens.
    final ok = decodeFreenote(
      bytes,
      importActor: 'I',
      maxEntrySize: total,
      maxTotalSize: total,
    );
    expect(ok.media['big.bin'], media);

    expect(
      () => decodeFreenote(bytes, importActor: 'I', maxEntrySize: 999999),
      throwsA(
        isA<FreenoteFormatException>().having(
          (e) => e.message,
          'message',
          contains('Data/big.bin'),
        ),
      ),
    );
    expect(
      () => decodeFreenote(bytes, importActor: 'I', maxTotalSize: total - 1),
      throwsA(
        isA<FreenoteFormatException>().having(
          (e) => e.message,
          'message',
          contains('total'),
        ),
      ),
    );
  });

  test('file without history is seeded from main.json', () {
    final p = fullPresentation();
    final bytes = _zip({
      'manifest.json': _manifest('1.0'),
      'main.json': jsonEncode(presentationToSnapshot(p)),
      'Data/image-1.png': _png,
    });
    final doc = _decode(bytes);
    expect(projectPresentation(doc.store), p);
    expect(doc.media['image-1.png'], _png);
    expect(doc.store.log, isNotEmpty);
    expect(doc.store.log.map((op) => op.stamp.actor).toSet(), {'IMPORT'});

    // Once saved, the file carries the seeded history.
    final again = _entries(encodeFreenote(doc));
    expect(again.keys, contains('history/ops.jsonl'));
  });

  test('history wins over main.json', () {
    final doc = _sampleDoc();
    final entries = _entries(encodeFreenote(doc));
    entries['main.json'] = utf8.encode(
      jsonEncode(presentationToSnapshot(Presentation(themeName: 'Other'))),
    );
    final back = _decode(_zip(entries));
    expect(projectPresentation(back.store), projectPresentation(doc.store));
    expect(_logJson(back.store), _logJson(doc.store));
  });

  test('corrupt zip throws FreenoteFormatException', () {
    final random = Random(42);
    final noise = Uint8List.fromList([
      for (var i = 0; i < 4096; i++) random.nextInt(256),
    ]);
    expect(() => _decode(noise), throwsA(isA<FreenoteFormatException>()));
    expect(
      () => _decode(Uint8List(0)),
      throwsA(isA<FreenoteFormatException>()),
    );

    final valid = encodeFreenote(_sampleDoc());
    for (final cut in [valid.length - 1, valid.length ~/ 2, 30, 4]) {
      expect(
        () => _decode(Uint8List.sublistView(valid, 0, cut)),
        throwsA(isA<FreenoteFormatException>()),
        reason: 'truncated to $cut bytes',
      );
    }

    // Damaged compressed data inside an otherwise well-formed ZIP.
    final damaged = Uint8List.fromList(valid);
    for (var i = 60; i < 200; i++) {
      damaged[i] ^= 0x5A;
    }
    expect(() => _decode(damaged), throwsA(isA<FreenoteFormatException>()));
  });

  test('decoding a corrupt file leaves the file on disk untouched', () {
    final dir = Directory.systemTemp.createTempSync('freenote_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'broken.freenote'));
    final valid = encodeFreenote(_sampleDoc());
    final broken = Uint8List.sublistView(valid, 0, valid.length ~/ 2);
    file.writeAsBytesSync(broken);
    final before = file.statSync().modified;

    expect(
      () => _decode(file.readAsBytesSync()),
      throwsA(isA<FreenoteFormatException>()),
    );
    expect(file.readAsBytesSync(), broken);
    expect(file.statSync().modified, before);
    expect(dir.listSync().map((e) => e.path), [file.path]);
  });

  test('missing main.json, bad JSON or bad manifest throw', () {
    final good = _entries(encodeFreenote(_sampleDoc()));
    Matcher fails = throwsA(isA<FreenoteFormatException>());

    expect(() => _decode(_zip({...good}..remove('main.json'))), fails);
    expect(() => _decode(_zip({...good, 'main.json': '{not json'})), fails);
    expect(() => _decode(_zip({...good, 'main.json': '[1, 2]'})), fails);
    expect(
      () => _decode(
        _zip(
          {...good}
            ..remove('history/ops.jsonl')
            ..['main.json'] = utf8.encode('{"slides": [{}]}'),
        ),
      ),
      fails,
    );
    expect(() => _decode(_zip({...good}..remove('manifest.json'))), fails);
    expect(
      () => _decode(_zip({...good, 'manifest.json': '{"format": "keynote"}'})),
      fails,
    );
    for (final v in ['1', 'one.zero', '', '1.0.0', '-1.0', 7]) {
      final m = jsonEncode({'format': 'freenote', 'format_version': v});
      expect(
        () => _decode(_zip({...good, 'manifest.json': m})),
        fails,
        reason: 'format_version $v',
      );
    }
  });

  test('malformed ops.jsonl line throws FreenoteFormatException', () {
    final good = _entries(encodeFreenote(_sampleDoc()));
    final lines = utf8.decode(good['history/ops.jsonl']!);
    for (final bad in [
      '{not json',
      '[1, 2]',
      '{"op": "set", "id": "x", "key": "k", "value": 1, "stamp": "nope"}',
      '{"op": "set", "id": "x", "key": "k", "value": 1, "stamp": [1]}',
      '{"op": "create", "id": 5, "type": "slide", "stamp": [1, "A"]}',
      '{"op": "set", "id": "x", "key": "k", "value": {"a": 1}}',
      '{"op": "teleport", "id": "x", "stamp": [1, "A"]}',
    ]) {
      final entries = {
        ...good,
        'history/ops.jsonl': utf8.encode('$lines$bad\n'),
      };
      expect(
        () => _decode(_zip(entries)),
        throwsA(isA<FreenoteFormatException>()),
        reason: bad,
      );
    }
  });

  test('newer major version refused', () {
    final good = _entries(encodeFreenote(_sampleDoc()));
    for (final v in ['2.0', '10.3']) {
      expect(
        () => _decode(_zip({...good, 'manifest.json': _manifest(v)})),
        throwsA(
          isA<UnsupportedFormatVersion>().having(
            (e) => e.found,
            'found',
            FormatVersion(
              int.parse(v.split('.')[0]),
              int.parse(v.split('.')[1]),
            ),
          ),
        ),
      );
    }
  });

  test('newer minor version opens', () {
    // Without history: unknown keys in main.json survive.
    final snapshot = presentationToSnapshot(fullPresentation())
      ..['future_feature'] = {'enabled': true};
    final slides = [...snapshot['slides']! as List];
    slides[0] = {...slides[0] as Map, 'future_slide_key': 'x'};
    snapshot['slides'] = slides;
    final seeded = _decode(
      _zip({
        'manifest.json': _manifest('1.9'),
        'main.json': jsonEncode(snapshot),
      }),
    );
    expect(seeded.version, const FormatVersion(1, 9));
    final reMain = jsonDecode(
      utf8.decode(_entries(encodeFreenote(seeded))['main.json']!),
    ) as Map<String, Object?>;
    expect(reMain['future_feature'], {'enabled': true});
    expect(((reMain['slides']! as List)[0] as Map)['future_slide_key'], 'x');
    // And again through the history written on that save.
    final twice = _decode(encodeFreenote(seeded));
    expect(projectPresentation(twice.store), projectPresentation(seeded.store));

    // With history: ops setting props this version does not know survive.
    final doc = _sampleDoc();
    final good = _entries(encodeFreenote(doc));
    final futureOps = [
      SetProp(OpStamp(900, 'Z'), kPresentationId, 'future_prop', {
        'nested': [1, 'two'],
      }),
      SetProp(OpStamp(901, 'Z'), 'slide-3', 'future_slide_prop', 3.5),
    ];
    final ops =
        '${utf8.decode(good['history/ops.jsonl']!)}'
        '${futureOps.map((op) => jsonEncode(op.toJson())).join('\n')}\n';
    final opened = _decode(
      _zip({
        ...good,
        'manifest.json': _manifest('1.9'),
        'history/ops.jsonl': ops,
      }),
    );
    expect(opened.version, const FormatVersion(1, 9));
    final reopened = _decode(encodeFreenote(opened));
    expect(reopened.store.valueOf(kPresentationId, 'future_prop'), {
      'nested': [1, 'two'],
    });
    expect(reopened.store.valueOf('slide-3', 'future_slide_prop'), 3.5);
    expect(_logJson(reopened.store), [
      ..._logJson(doc.store),
      for (final op in futureOps) op.toJson(),
    ]);
    // The saved file says what this writer understands.
    final manifest = jsonDecode(
      utf8.decode(_entries(encodeFreenote(opened))['manifest.json']!),
    );
    expect((manifest as Map)['format_version'], '1.0');
  });

  test('unrecognised entries are kept and written back', () {
    final good = _entries(encodeFreenote(_sampleDoc()));
    final font = Uint8List.fromList([0, 1, 0, 0, 9, 9]);
    final orphan = Uint8List.fromList([7, 7, 7]);
    final extra = Uint8List.fromList(utf8.encode('{"x":1}'));
    final doc = _decode(
      _zip({
        ...good,
        'Fonts/Inter.ttf': font,
        'Data/unused.bin': orphan,
        'preview.jpg': extra,
      }),
    );
    expect(doc.media.keys.toSet(), {'image-1.png', 'unused.bin'});
    expect(doc.media['unused.bin'], orphan);
    expect(doc.extraEntries.keys.toSet(), {'Fonts/Inter.ttf', 'preview.jpg'});

    final again = _entries(encodeFreenote(doc));
    expect(again['Fonts/Inter.ttf'], font);
    expect(again['Data/unused.bin'], orphan);
    expect(again['preview.jpg'], extra);
  });

  test('extra entries may not shadow the package layout', () {
    for (final name in [
      'manifest.json',
      'main.json',
      'history/ops.jsonl',
      'Data/x.png',
    ]) {
      expect(
        () => FreenoteDocument(store: DocStore(), extraEntries: {name: _png}),
        throwsArgumentError,
        reason: name,
      );
    }
    expect(
      () => FreenoteDocument(store: DocStore(), media: {'': _png}),
      throwsArgumentError,
    );
  });

  group('unsafe entry names', () {
    // Each name is unsafe as a media id and as an extra entry name.
    const unsafe = [
      '..',
      '../evil',
      'a/../../evil',
      'a/..',
      r'a\b',
      r'..\evil',
      '/abs',
      'C:evil',
      r'c:\evil',
      'Z:/evil',
    ];

    test('are refused by the FreenoteDocument constructor', () {
      for (final name in unsafe) {
        expect(
          () => FreenoteDocument(store: DocStore(), media: {name: _png}),
          throwsArgumentError,
          reason: 'media $name',
        );
        expect(
          () => FreenoteDocument(store: DocStore(), extraEntries: {name: _png}),
          throwsArgumentError,
          reason: 'extra $name',
        );
      }
      // Dots inside a segment are fine.
      FreenoteDocument(
        store: DocStore(),
        media: {'a..b.png': _png, '.hidden': _png},
        extraEntries: {'Fonts/x..y.ttf': _png},
      );
    });

    test('make decode throw FreenoteFormatException', () {
      final good = _entries(encodeFreenote(_sampleDoc()));
      for (final name in unsafe) {
        for (final entry in ['Data/$name', name]) {
          expect(
            () => _decode(_zipWithName(good, entry)),
            throwsA(isA<FreenoteFormatException>()),
            reason: entry,
          );
        }
      }
    });
  });

  test(
    'entries named Data/ and other directories are kept as extra entries',
    () {
      final good = _entries(encodeFreenote(_sampleDoc()));
      final a = Archive();
      for (final MapEntry(:key, :value) in good.entries) {
        a.addFile(ArchiveFile.bytes(key, value));
      }
      // package:archive reads any name ending in `/` as a directory (and a
      // "file" of that name as an empty directory), so these are the forms
      // such an entry can take.
      a.addFile(ArchiveFile.directory('Data/'));
      a.addFile(ArchiveFile.directory('Data/sub/'));
      a.addFile(ArchiveFile.directory('Fonts/'));
      final doc = _decode(ZipEncoder().encodeBytes(a));
      const dirs = {'Data/', 'Data/sub/', 'Fonts/'};
      expect(doc.media.keys, ['image-1.png']);
      expect(doc.extraEntries.keys.toSet(), dirs);
      expect(doc.extraEntries.values, everyElement(isEmpty));

      final again = _decode(encodeFreenote(doc));
      expect(again.extraEntries.keys.toSet(), dirs);
      expect(again.media.keys, ['image-1.png']);

      expect(
        () =>
            FreenoteDocument(store: DocStore(), extraEntries: {'Data/': _png}),
        throwsArgumentError,
      );
      expect(
        () => FreenoteDocument(store: DocStore(), media: {'sub/': _png}),
        throwsArgumentError,
      );
    },
  );

  test('an empty history counts as no history', () {
    final p = fullPresentation();
    for (final ops in ['', '\n', '  \n\n \n']) {
      final doc = _decode(
        _zip({
          'manifest.json': _manifest('1.0'),
          'main.json': jsonEncode(presentationToSnapshot(p)),
          'history/ops.jsonl': ops,
        }),
      );
      expect(projectPresentation(doc.store), p, reason: jsonEncode(ops));
      expect(doc.store.log.map((op) => op.stamp.actor).toSet(), {'IMPORT'});
    }
  });

  test('unicode text and media names round-trip', () {
    const text = '👋 مرحبا 你好 é';
    const mediaName = 'фото-1.png';
    final p = Presentation(
      slides: [
        Slide(
          id: 'slide-u',
          contents: [
            SlideObject(
              id: 'tb-u',
              object: Textbox(
                geometry: Geometry(
                  position: (x: 10, y: 20),
                  size: (width: 300, height: 80),
                ),
                text: Text([
                  Paragraph(ParagraphProperties(), [
                    TextRun(text, CharacterProperties()),
                  ]),
                ]),
              ),
            ),
            SlideObject(
              id: 'img-u',
              object: ImageObject(
                geometry: Geometry(
                  position: (x: 0, y: 0),
                  size: (width: 64, height: 64),
                ),
                resource: Resource.indirect(mediaName),
              ),
            ),
          ],
        ),
      ],
    );
    final doc = FreenoteDocument(store: _storeOf(p), media: {mediaName: _png});
    final bytes = encodeFreenote(doc);
    expect(_entries(bytes).keys, contains('Data/$mediaName'));

    final back = _decode(bytes);
    final projected = projectPresentation(back.store);
    expect(projected, p);
    final tb = projected.slides.single.contents.first.object as Textbox;
    final run = tb.text.paragraphs.single.runs.single.text;
    expect(utf8.encode(run), utf8.encode(text));
    expect(back.media.keys.single, mediaName);
    expect(utf8.encode(back.media.keys.single), utf8.encode(mediaName));
    expect(back.media[mediaName], _png);
  });

  test('200 slides × 30 objects encodes and decodes in under 2 s', () {
    final p = Presentation(
      slides: [
        for (var s = 0; s < 200; s++)
          Slide(
            id: 'slide-$s',
            contents: [
              for (var o = 0; o < 30; o++)
                SlideObject(
                  id: 'obj-$s-$o',
                  object: Textbox(
                    geometry: Geometry(
                      position: (x: o * 10.0, y: s * 1.0),
                      size: (width: 200, height: 50),
                    ),
                    text: Text([
                      Paragraph(ParagraphProperties(), [
                        TextRun('Slide $s object $o', CharacterProperties()),
                      ]),
                    ]),
                  ),
                ),
            ],
          ),
      ],
    );
    final doc = FreenoteDocument(store: _storeOf(p));

    final watch = Stopwatch()..start();
    final bytes = encodeFreenote(doc);
    final encodeMs = watch.elapsedMilliseconds;
    final back = _decode(bytes);
    watch.stop();
    printOnFailure(
      'perf: ${doc.store.log.length} ops, ${bytes.length} bytes, '
      'encode ${encodeMs}ms, total ${watch.elapsedMilliseconds}ms',
    );
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    expect(back.store.log.length, doc.store.log.length);
    expect(projectPresentation(back.store).slides.length, 200);
  }, tags: ['perf']);
}
