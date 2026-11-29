import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Iterable<File> _libDartFiles() =>
    Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));

void main() {
  test('lib/ never imports material', () {
    final hits = _libDartFiles().where((f) {
      final s = f.readAsStringSync();
      return s.contains('package:flutter/material.dart') ||
          s.contains('package:flutter/src/material') ||
          s.contains('package:material_ui');
    });
    expect(hits.map((f) => f.path), isEmpty);
  });

  test('only icons.dart imports lucide', () {
    final hits = _libDartFiles()
        .where((f) => !p.equals(f.path, p.join('lib', 'app', 'icons.dart')))
        .where((f) => f.readAsStringSync().contains('lucide_icons_flutter'));
    expect(hits.map((f) => f.path), isEmpty);
  });
}
