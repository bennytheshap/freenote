import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/document/image_import.dart';

import '../support/images.dart';

Future<Object?> _failure(Uint8List bytes, {int maxBytes = 50 << 20}) async {
  try {
    await inspectImage(bytes, maxBytes: maxBytes);
  } catch (e) {
    return e;
  }
  return null;
}

void main() {
  testWidgets('1x1 PNG decodes with width and height 1', (t) async {
    final info = await t.runAsync(() => inspectImage(kTinyPng));
    expect(info!.width, 1);
    expect(info.height, 1);
  });

  testWidgets('undecodable data is rejected with ImageImportException', (
    t,
  ) async {
    final cases = <String, Uint8List>{
      'empty': Uint8List(0),
      'random': Uint8List.fromList(List.generate(200, (i) => (i * 37) % 251)),
      'svg': Uint8List.fromList(
        utf8.encode('<svg xmlns="http://www.w3.org/2000/svg"></svg>'),
      ),
      'truncated': Uint8List.sublistView(kTinyPng, 0, 30),
    };
    for (final MapEntry(:key, :value) in cases.entries) {
      final e = await t.runAsync(() => _failure(value));
      expect(e, isA<ImageImportException>(), reason: key);
      expect((e as ImageImportException).reason, isNotEmpty);
    }
  });

  testWidgets('oversize is rejected before decoding', (t) async {
    // Not an image at all: only the size check can explain the reason.
    final e = await t.runAsync(() => _failure(Uint8List(100), maxBytes: 50));
    expect(e, isA<ImageImportException>());
    expect((e as ImageImportException).reason, contains('large'));
  });

  testWidgets('over maxPixels is rejected', (t) async {
    Object? e;
    await t.runAsync(() async {
      try {
        await inspectImage(kTinyPng, maxPixels: 0);
      } catch (x) {
        e = x;
      }
    });
    expect(e, isA<ImageImportException>());
  });
}
