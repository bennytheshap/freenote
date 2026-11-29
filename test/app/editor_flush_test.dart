import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/app/editor_flush.dart';

void main() {
  test('flushAll runs every registered flusher synchronously and survives a '
      'throwing one', () {
    final e = EditorFlush();
    final calls = <String>[];
    final reported = <Object>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (d) => reported.add(d.exception);
    addTearDown(() => FlutterError.onError = previous);
    e.register('a', () => calls.add('a'));
    e.register('boom', () => throw StateError('boom'));
    e.register('b', () => calls.add('b'));
    e.flushAll(); // never throws
    expect(calls, ['a', 'b']);
    expect(reported.single, isA<StateError>());
  });

  test('register replaces, unregister removes, ifCurrent guards', () {
    final e = EditorFlush();
    var n = 0;
    void one() => n += 1;
    void ten() => n += 10;
    e.register('k', one);
    e.register('k', ten);
    e.flushAll();
    expect(n, 10);
    e.unregister('k', ifCurrent: one); // not current: kept
    expect(e.isRegistered('k'), isTrue);
    e.unregister('k');
    expect(e.isRegistered('k'), isFalse);
    e.flushAll();
    expect(n, 10);
  });

  test('flushAll is re-entrancy safe and tolerates registry changes', () {
    final e = EditorFlush();
    var n = 0;
    void c() => n += 100;
    e.register('a', () {
      n++;
      e.flushAll(); // nested call is ignored
      e.unregister('b');
      e.register('c', c);
    });
    e.register('b', () => n += 10);
    e.flushAll();
    // b was unregistered before its turn; c was registered mid-pass.
    expect(n, 1);
    e.flushAll();
    expect(n, 102);
  });

  test('no stale NotesController references remain', () {
    final stale = <String>[];
    for (final root in ['lib', 'test']) {
      for (final f in Directory(root).listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        if (f.path.endsWith('editor_flush_test.dart')) continue;
        final src = f.readAsStringSync();
        if (src.contains('NotesController') || src.contains('notes.flush')) {
          stale.add(f.path);
        }
      }
    }
    expect(stale, isEmpty);
  });
}
