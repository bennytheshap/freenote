import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Files allowed to branch on `Platform.isMacOS` (each has a non-macOS
/// fallback or guards macOS-only window-chrome setup).
const _allowedPlatformMacOS = {'lib/main.dart'};

final _slashJoinRe = RegExp(
  r'''['"][^'"]*(?:\$\{[^}]*(?:path|dir)[^}]*\}|\$(?:path|dir))\s*/''',
  caseSensitive: false,
);

final _platformMacRe = RegExp(r'\bPlatform\.isMacOS\b');

/// Returns human-readable portability violations in [source] for [relPath].
List<String> scanDartSource(String relPath, String source) {
  final violations = <String>[];
  final lines = source.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('//') ||
        trimmed.startsWith('///') ||
        trimmed.startsWith('import ') ||
        trimmed.startsWith('export ')) {
      continue;
    }
    if (_slashJoinRe.hasMatch(line)) {
      violations.add('$relPath:${i + 1}: hardcoded "/" path join: $trimmed');
    }
    if (_platformMacRe.hasMatch(line) &&
        !_allowedPlatformMacOS.contains(relPath)) {
      violations.add(
        '$relPath:${i + 1}: unallowlisted Platform.isMacOS check: $trimmed',
      );
    }
  }
  return violations;
}

Iterable<File> _dartFiles(String root) sync* {
  final dir = Directory(root);
  if (!dir.existsSync()) return;
  for (final e in dir.listSync(recursive: true)) {
    if (e is File && e.path.endsWith('.dart')) yield e;
  }
}

void main() {
  test('portability scanner catches seeded violations', () {
    expect(
      scanDartSource(
        'lib/bad.dart',
        "final f = File('\${dir.path}/deck.freenote');",
      ),
      isNotEmpty,
    );
    expect(
      scanDartSource('lib/bad.dart', 'if (Platform.isMacOS) doThing();'),
      isNotEmpty,
    );
    expect(
      scanDartSource('lib/main.dart', 'if (Platform.isMacOS) setup();'),
      isEmpty,
    );
  });

  test(
    'lib/ has no hardcoded slash path joins or unguarded Platform.isMacOS',
    () {
      final violations = <String>[];
      for (final f in _dartFiles('lib')) {
        final rel = p.posix.joinAll(p.split(p.relative(f.path)));
        violations.addAll(scanDartSource(rel, f.readAsStringSync()));
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
    },
  );

  test('POSIX chmod tests are skipped or guarded on Windows', () {
    final violations = <String>[];
    for (final root in const ['test', 'packages/freenote_core/test']) {
      for (final f in _dartFiles(root)) {
        final src = f.readAsStringSync();
        if (src.contains("'chmod'") && !src.contains('Platform.isWindows')) {
          violations.add(
            '${p.relative(f.path)} calls chmod without a Platform.isWindows guard/skip',
          );
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}
