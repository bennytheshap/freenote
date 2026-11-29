import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:freenote/themes/font_catalog.dart';
import 'package:path/path.dart' as p;

void main() {
  test('every bundled font family has registered assets and an OFL.txt', () {
    expect(kBundledFonts, [
      'Inter',
      'Source Serif 4',
      'Plus Jakarta Sans',
      'Playfair Display',
      'JetBrains Mono',
    ]);

    // pubspec.yaml: `- family: X` followed by `- asset: path` lines.
    final assetsByFamily = <String, List<String>>{};
    String? family;
    var inFonts = false;
    for (final line in File('pubspec.yaml').readAsLinesSync()) {
      if (line.startsWith('flutter:')) inFonts = true;
      if (!inFonts) continue;
      final fam = RegExp(r'^\s*-\s*family:\s*(.+?)\s*$').firstMatch(line);
      if (fam != null) {
        family = fam.group(1)!.replaceAll(RegExp('''^["']|["']\$'''), '');
        assetsByFamily[family] = [];
      }
      final asset = RegExp(r'^\s*-\s*asset:\s*(\S+)').firstMatch(line);
      if (asset != null && family != null) {
        assetsByFamily[family]!.add(asset.group(1)!);
      }
    }

    for (final f in kBundledFonts) {
      final assets = assetsByFamily[f];
      expect(assets, isNotNull, reason: '$f declared under flutter.fonts');
      expect(assets, isNotEmpty, reason: '$f has assets');
      for (final a in assets!) {
        final file = File(a);
        expect(file.existsSync(), isTrue, reason: '$a exists');
        expect(file.lengthSync(), greaterThan(0), reason: '$a is non-empty');
        expect(
          File(p.join(p.dirname(a), 'OFL.txt')).existsSync(),
          isTrue,
          reason: '${p.dirname(a)} has OFL.txt',
        );
      }
    }
  });

  test('isBundledFont and fallbackFontFamily handle bundled and unknown', () {
    expect(isBundledFont('Source Serif 4'), isTrue);
    expect(isBundledFont('Comic Sans MS'), isFalse);
    expect(fallbackFontFamily('Playfair Display'), 'Playfair Display');
    expect(fallbackFontFamily('Unknown Font'), 'Inter');
    expect(fallbackFontFamily(null), 'Inter');
  });
}
