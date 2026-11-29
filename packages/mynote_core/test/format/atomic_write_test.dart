import 'dart:io';
import 'dart:typed_data';

import 'package:mynote_core/mynote_core.dart';
import 'package:mynote_core/src/format/atomic_write.dart' show writeFileVia;
import 'package:test/test.dart';

Directory _tempDir() {
  final dir = Directory.systemTemp.createTempSync('mynote_atomic_');
  addTearDown(() async {
    // Restore write permission in case a test left the directory read-only.
    await Process.run('chmod', ['-R', 'u+rwx', dir.path]);
    dir.deleteSync(recursive: true);
  });
  return dir;
}

List<String> _names(Directory dir) =>
    [for (final e in dir.listSync()) e.path.split(Platform.pathSeparator).last]
      ..sort();

bool _isRoot() =>
    (Process.runSync('id', ['-u']).stdout as String).trim() == '0';

void main() {
  final v1 = Uint8List.fromList([1, 2, 3, 4]);
  final v2 = Uint8List.fromList(List.generate(100000, (i) => i % 251));

  test('atomic write replaces file; failure leaves original', () async {
    final dir = _tempDir();
    final path = '${dir.path}/deck.mynote';

    await writeFileAtomically(path, v1);
    expect(File(path).readAsBytesSync(), v1);
    await writeFileAtomically(path, v2);
    expect(File(path).readAsBytesSync(), v2);
    expect(_names(dir), ['deck.mynote']);

    // Injected failure after the temp file is written, before the rename.
    Object? seenTemp;
    await expectLater(
      writeFileVia(
        path,
        v1,
        beforeRename: (tmp) async {
          seenTemp = tmp.path;
          expect(tmp.existsSync(), isTrue);
          expect(tmp.readAsBytesSync(), v1);
          expect(tmp.parent.path, dir.path);
          expect(tmp.uri.pathSegments.last, startsWith('deck.mynote.tmp-'));
          throw const FileSystemException('injected');
        },
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(seenTemp, isNotNull);
    expect(File(path).readAsBytesSync(), v2);
    expect(_names(dir), ['deck.mynote']);

    // A real failure: the directory is read-only, so no temp file can be
    // created.
    if (!_isRoot()) {
      await Process.run('chmod', ['a-w', dir.path]);
      await expectLater(
        writeFileAtomically(path, v1),
        throwsA(isA<FileSystemException>()),
      );
      await Process.run('chmod', ['u+w', dir.path]);
      expect(File(path).readAsBytesSync(), v2);
      expect(_names(dir), ['deck.mynote']);
    }
  });

  test('a failed rename removes the temp file', () async {
    final dir = _tempDir();
    // A non-empty directory at the target path makes the rename fail.
    final path = '${dir.path}/deck.mynote';
    Directory(path).createSync();
    File('$path/keep').writeAsBytesSync(v1);

    await expectLater(
      writeFileAtomically(path, v2),
      throwsA(isA<FileSystemException>()),
    );
    expect(_names(dir), ['deck.mynote']);
    expect(File('$path/keep').readAsBytesSync(), v1);
  });

  test('writes a new file when none exists', () async {
    final dir = _tempDir();
    final path = '${dir.path}/new.mynote';
    await writeFileAtomically(path, v2);
    expect(File(path).readAsBytesSync(), v2);
    expect(_names(dir), ['new.mynote']);
  });
}
