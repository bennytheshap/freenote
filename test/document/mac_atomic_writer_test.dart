import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/document/document_io.dart';
import 'package:freenote/document/document_session.dart';
import 'package:freenote/document/mac_atomic_writer.dart';
import 'package:freenote/document/recent_files.dart';
import 'package:freenote/main.dart' as app_main;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(MacAtomicWriter.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('freenote_writer'));
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    dir.deleteSync(recursive: true);
  });

  test('sends the path and bytes to the native writer', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    final fallbacks = <String>[];
    final writer = MacAtomicWriter(fallback: (p, _) async => fallbacks.add(p));
    await writer.write('/x/a.freenote', Uint8List.fromList([1, 2, 3]));
    expect(calls.single.method, 'writeAtomically');
    final args = calls.single.arguments as Map;
    expect(args['path'], '/x/a.freenote');
    expect(args['bytes'], [1, 2, 3]);
    expect(fallbacks, isEmpty);
  });

  test(
    'a native error becomes a DocumentIoException through DocumentIo',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'write_failed',
          message: 'You don’t have permission to save the file.',
        );
      });
      final io = DocumentIo(write: MacAtomicWriter().write);
      final s = DocumentSession.untitled();
      addTearDown(s.dispose);
      await expectLater(
        io.save(s.toDocument(), p.join(dir.path, 'a.freenote')),
        throwsA(
          isA<DocumentIoException>()
              .having((e) => e.saving, 'saving', isTrue)
              .having(
                (e) => e.reason,
                'reason',
                'You don’t have permission to save the file.',
              ),
        ),
      );
      expect(File(p.join(dir.path, 'a.freenote')).existsSync(), isFalse);
    },
  );

  test('without the native channel it falls back to the Dart writer', () async {
    // No handler registered: invokeMethod throws MissingPluginException.
    final path = p.join(dir.path, 'a.freenote');
    await MacAtomicWriter().write(path, Uint8List.fromList([7, 8]));
    expect(File(path).readAsBytesSync(), [7, 8]);
  });

  test('on macOS the app saves documents through the native writer', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add((call.arguments as Map)['path'] as String);
      return null;
    });
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final services = await app_main.createServices(
      supportDirectory: dir,
      prefs: SharedPreferencesAsync(),
      bookmarks: const PlainPathBookmarkStore(),
    );
    final s = DocumentSession.untitled();
    addTearDown(s.dispose);
    await services.io.save(s.toDocument(), p.join(dir.path, 'a.freenote'));
    expect(
      calls,
      Platform.isMacOS ? [p.join(dir.path, 'a.freenote')] : isEmpty,
    );
  });
}
