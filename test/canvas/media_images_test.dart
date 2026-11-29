import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/canvas/media_images.dart';
import 'package:freenote_core/freenote_core.dart' as core;

import '../support/images.dart';

void main() {
  testWidgets('caches, returns null for missing, evicts', (t) async {
    await t.runAsync(() async {
      final images = MediaImages();
      Uint8List? lookup(String id) {
        return id == 'a.png' ? kTinyPng : null;
      }

      final r = core.Resource.indirect('a.png');
      final one = await images.load(r, lookup);
      expect(one, isNotNull);
      expect(one!.width, 1);
      final two = await images.load(r, lookup);
      expect(identical(one, two), isTrue);

      expect(await images.load(core.Resource.indirect('nope'), lookup), isNull);

      images.evict('a.png');
      final three = await images.load(r, lookup);
      expect(identical(one, three), isFalse);
    });
  });

  testWidgets('replacing bytes under the same name invalidates', (t) async {
    await t.runAsync(() async {
      final images = MediaImages();
      var bytes = kTinyPng;
      final r = core.Resource.indirect('a.png');
      final one = await images.load(r, (_) => bytes);
      bytes = Uint8List.fromList([...kTinyPng, 0]); // different length
      final two = await images.load(r, (_) => bytes);
      expect(identical(one, two), isFalse);
    });
  });

  testWidgets('decode failure is null, base64 works, in-flight shared', (
    t,
  ) async {
    await t.runAsync(() async {
      final images = MediaImages();
      final bad = Uint8List.fromList([1, 2, 3, 4]);
      expect(
        await images.load(core.Resource.indirect('bad'), (_) => bad),
        isNull,
      );
      expect(
        await images.load(core.Resource.base64('!!!notbase64'), (_) => null),
        isNull,
      );

      final b64 = core.Resource.base64(base64Encode(kTinyPng));
      final f1 = images.load(b64, (_) => null);
      final f2 = images.load(b64, (_) => null);
      expect(identical(f1, f2), isTrue);
      final img = await f1;
      expect(img!.width, 1);
      expect(identical(img, await images.load(b64, (_) => null)), isTrue);
    });
  });

  testWidgets('clear drops every cached image', (t) async {
    await t.runAsync(() async {
      final images = MediaImages();
      final indirect = core.Resource.indirect('a.png');
      final b64 = core.Resource.base64(base64Encode(kTinyPng));

      final firstIndirect = await images.load(indirect, (_) => kTinyPng);
      final firstB64 = await images.load(b64, (_) => null);
      expect(firstIndirect, isNotNull);
      expect(firstB64, isNotNull);

      images.clear();

      final secondIndirect = await images.load(indirect, (_) => kTinyPng);
      final secondB64 = await images.load(b64, (_) => null);
      expect(identical(firstIndirect, secondIndirect), isFalse);
      expect(identical(firstB64, secondB64), isFalse);
    });
  });
}
