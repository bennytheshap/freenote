import 'dart:io';
import 'dart:typed_data';

import 'package:freenote_core/freenote_core.dart';
import 'package:freenote_core/src/format/atomic_write.dart' show writeFileVia;
import 'package:test/test.dart';

Directory _tempDir() {
  final dir = Directory.systemTemp.createTempSync('freenote_atomic_');
  addTearDown(() async {
    // Restore write permission in case a test left the directory read-only.
    if (!Platform.isWindows) {
      await Process.run('chmod', ['-R', 'u+rwx', dir.path]);
    }
    dir.deleteSync(recursive: true);
  });
  return dir;
}

String _join(String a, String b) => '$a${Platform.pathSeparator}$b';

List<String> _names(Directory dir) =>
    [for (final e in dir.listSync()) e.path.split(Platform.pathSeparator).last]
      ..sort();

bool _isRoot() =>
    !Platform.isWindows &&
    (Process.runSync('id', ['-u']).stdout as String).trim() == '0';

void main() {
  final v1 = Uint8List.fromList([1, 2, 3, 4]);
  final v2 = Uint8List.fromList(List.generate(100000, (i) => i % 251));

  test('atomic write replaces file; failure leaves original', () async {
    final dir = _tempDir();
    final path = _join(dir.path, 'deck.freenote');

    await writeFileAtomically(path, v1);
    expect(File(path).readAsBytesSync(), v1);
    await writeFileAtomically(path, v2);
    expect(File(path).readAsBytesSync(), v2);
    expect(_names(dir), ['deck.freenote']);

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
          expect(tmp.uri.pathSegments.last, startsWith('deck.freenote.tmp-'));
          throw const FileSystemException('injected');
        },
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(seenTemp, isNotNull);
    expect(File(path).readAsBytesSync(), v2);
    expect(_names(dir), ['deck.freenote']);
  });

  test(
    'read-only directory fails cleanly without modifying original',
    () async {
      if (_isRoot()) return;
      final dir = _tempDir();
      final path = _join(dir.path, 'deck.freenote');
      await writeFileAtomically(path, v2);
      await Process.run('chmod', ['a-w', dir.path]);
      await expectLater(
        writeFileAtomically(path, v1),
        throwsA(isA<FileSystemException>()),
      );
      await Process.run('chmod', ['u+w', dir.path]);
      expect(File(path).readAsBytesSync(), v2);
      expect(_names(dir), ['deck.freenote']);
    },
    skip: Platform.isWindows ? 'POSIX permissions' : false,
  );

  test('a failed rename removes the temp file', () async {
    final dir = _tempDir();
    // A non-empty directory at the target path makes the rename fail.
    final path = _join(dir.path, 'deck.freenote');
    Directory(path).createSync();
    File(_join(path, 'keep')).writeAsBytesSync(v1);

    await expectLater(
      writeFileAtomically(path, v2),
      throwsA(isA<FileSystemException>()),
    );
    expect(_names(dir), ['deck.freenote']);
    expect(File(_join(path, 'keep')).readAsBytesSync(), v1);
  });

  test('writes a new file when none exists', () async {
    final dir = _tempDir();
    final path = _join(dir.path, 'new.freenote');
    await writeFileAtomically(path, v2);
    expect(File(path).readAsBytesSync(), v2);
    expect(_names(dir), ['new.freenote']);
  });
}
