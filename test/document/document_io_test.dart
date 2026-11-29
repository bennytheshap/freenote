import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/document/document_io.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/file_dialogs.dart';
import 'package:freenote_core/freenote_core.dart';
import 'package:path/path.dart' as p;

import '../support/fakes.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('freenote_io'));
  tearDown(() => dir.deleteSync(recursive: true));

  String at(String name) => p.join(dir.path, name);

  test('save then open round-trips the presentation and log', () async {
    final s = DocumentSession.untitled();
    s.edit('Add', (tx) => seedSlide(tx, Slide(id: '')));
    s.edit('Add', (tx) => seedSlide(tx, Slide(id: '')));
    final media = {
      'a.png': Uint8List.fromList([1, 2, 3, 250]),
    };
    final extra = {
      'Fonts/f.ttf': Uint8List.fromList([9, 8, 7]),
    };
    final doc = FreenoteDocument(
      store: s.toDocument().store,
      media: media,
      extraEntries: extra,
    );
    final io = DocumentIo();
    await io.save(doc, at('a.freenote'));
    final r = await io.open(at('a.freenote'), actor: newActorId());
    expect(r.report.isLossless, isTrue);
    expect(
      projectPresentation(r.document.store),
      projectPresentation(doc.store),
    );
    expect(r.document.store.log.length, doc.store.log.length);
    expect(
      [for (final o in r.document.store.log) o.toJson()],
      [for (final o in doc.store.log) o.toJson()],
    );
    expect(r.document.media['a.png'], media['a.png']);
    expect(r.document.extraEntries['Fonts/f.ttf'], extra['Fonts/f.ttf']);
  });

  test('open maps corrupt bytes to DocumentIoException', () async {
    File(at('bad.freenote')).writeAsBytesSync([1, 2, 3, 4, 5]);
    await expectLater(
      DocumentIo().open(at('bad.freenote'), actor: newActorId()),
      throwsA(
        isA<DocumentIoException>()
            .having((e) => e.reason, 'reason', contains('Not a readable ZIP'))
            .having((e) => e.fileName, 'fileName', 'bad.freenote')
            .having((e) => e.saving, 'saving', false),
      ),
    );
  });

  test('open maps newer major to DocumentIoException', () async {
    final bytes = encodeFreenote(
      FreenoteDocument(store: DocumentSession.untitled().toDocument().store),
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    final out = Archive();
    for (final f in archive) {
      if (f.name == 'manifest.json') {
        out.addFile(
          ArchiveFile.string(
            f.name,
            '{"format":"freenote","format_version":"2.0","generator":"x"}',
          ),
        );
      } else {
        out.addFile(f);
      }
    }
    File(at('new.freenote')).writeAsBytesSync(ZipEncoder().encodeBytes(out));
    await expectLater(
      DocumentIo().open(at('new.freenote'), actor: newActorId()),
      throwsA(
        isA<DocumentIoException>().having(
          (e) => e.reason,
          'reason',
          contains('2.0'),
        ),
      ),
    );
  });

  test('unknown extension and missing file are mapped', () async {
    File(at('x.zzz')).writeAsBytesSync([1]);
    await expectLater(
      DocumentIo().open(at('x.zzz'), actor: newActorId()),
      throwsA(isA<DocumentIoException>()),
    );
    await expectLater(
      DocumentIo().open(at('nope.freenote'), actor: newActorId()),
      throwsA(isA<DocumentIoException>()),
    );
  });

  test('exception messages', () {
    expect(
      const DocumentIoException(
        fileName: 'a.freenote',
        reason: 'Bad.',
      ).toString(),
      '“a.freenote” couldn\'t be opened. Bad.',
    );
    expect(
      const DocumentIoException(
        fileName: 'a.freenote',
        reason: 'Read-only.',
        saving: true,
      ).toString(),
      '“a.freenote” couldn\'t be saved. Read-only.',
    );
  });

  test('save maps FileSystemException to the OS message', () async {
    final io = DocumentIo(
      write: (_, _) async => throw FileSystemException(
        'Cannot write',
        '/x',
        const OSError('Read-only file system', 30),
      ),
    );
    await expectLater(
      io.save(DocumentSession.untitled().toDocument(), at('a.freenote')),
      throwsA(
        isA<DocumentIoException>()
            .having((e) => e.reason, 'reason', 'Read-only file system')
            .having((e) => e.saving, 'saving', true),
      ),
    );
  });

  test('save maps any other error too', () async {
    final io = DocumentIo(write: (_, _) async => throw StateError('boom'));
    await expectLater(
      io.save(DocumentSession.untitled().toDocument(), at('a.freenote')),
      throwsA(isA<DocumentIoException>().having((e) => e.saving, 's', true)),
    );
  });

  test('registered lossy adapter reports its fidelity', () async {
    File(at('a.fake')).writeAsBytesSync([0]);
    final registry = FormatRegistry.withBuiltIns()
      ..register(FakeLossyAdapter());
    final r = await DocumentIo(registry: registry)
        .open(at('a.fake'), actor: newActorId());
    expect(r.report.summary(), '3 animations simplified');
  });

  test('ensureFreenoteExtension appends only when missing', () {
    expect(ensureFreenoteExtension('/a/b'), '/a/b.freenote');
    expect(ensureFreenoteExtension('/a/b.freenote'), '/a/b.freenote');
    expect(ensureFreenoteExtension('/a/b.FREENOTE'), '/a/b.FREENOTE');
  });
}
