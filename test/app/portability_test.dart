import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Source trees the scan covers (relative to the app root).
const _roots = [
  'lib',
  'test',
  'integration_test',
  'packages/freenote_core/lib',
  'packages/freenote_core/test',
];

/// Library trees, where `Platform.isMacOS` must stay confined to
/// [_allowedPlatformMacOS]. Tests may branch on it freely (to skip
/// macOS-only checks or pick the expected behaviour).
const _libRoots = ['lib', 'packages/freenote_core/lib'];

/// Files allowed to branch on `Platform.isMacOS` (each has a non-macOS
/// fallback or guards macOS-only window-chrome setup).
const _allowedPlatformMacOS = {'lib/main.dart'};

/// Whole files the slash rules skip, each with its reason.
const _allowedFiles = {
  // Holds the seeded bad snippets for the scanner's own self-test.
  'test/app/portability_test.dart',
};

/// Per-file line fragments the slash rules accept, each with its reason.
/// A line is accepted when it contains one of its file's fragments.
const _allowedLines = <String, List<String>>{
  // Zip entry names always use '/', whatever the host (APPNOTE 4.4.17).
  'packages/freenote_core/lib/src/format/freenote_package.dart': [
    "name.split('/')",
  ],
};

/// Fragments that mark a line as not being a file-system path at all:
/// URLs, package URIs, bundled asset keys and JSON pointers.
const _notAPath = ['://', 'package:', 'assets/', "'#/", '"#/'];

/// A string interpolation directly followed by '/': `'$dir/x'`,
/// `'${d.path}/x'`.
final _interpolationSlashRe = RegExp(
  r'''['"][^'"]*\$(?:\{[^}]*\}|[A-Za-z_]\w*)/''',
);

/// A '/' or '\' string concatenated onto something: `a + '/' + b`.
final _concatSlashRe = RegExp(
  r'''\+\s*r?['"](?:/|\\\\|\\)['"]|r?['"](?:/|\\\\|\\)['"]\s*\+''',
);

/// Splitting on a separator: `.split('/')`, `.split(r'\')`, `.split('\\')`.
final _splitSlashRe = RegExp(r'''\.split\(\s*r?['"](?:/|\\\\|\\)['"]\s*\)''');

final _platformMacRe = RegExp(r'\bPlatform\.isMacOS\b');

/// Returns human-readable portability violations in [source] for [relPath]
/// (a '/'-separated path relative to the app root).
List<String> scanDartSource(String relPath, String source) {
  final violations = <String>[];
  final lines = source.split('\n');
  final checkSlashes = !_allowedFiles.contains(relPath);
  final allowedLines = _allowedLines[relPath] ?? const <String>[];
  final isLib = _libRoots.any((r) => p.posix.isWithin(r, relPath));
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('//') ||
        trimmed.startsWith('import ') ||
        trimmed.startsWith('export ') ||
        trimmed.startsWith('part ')) {
      continue;
    }
    final allowed =
        !checkSlashes ||
        _notAPath.any(line.contains) ||
        allowedLines.any(line.contains);
    if (!allowed) {
      if (_interpolationSlashRe.hasMatch(line)) {
        violations.add('$relPath:${i + 1}: hardcoded "/" path join: $trimmed');
      }
      if (_concatSlashRe.hasMatch(line)) {
        violations.add(
          '$relPath:${i + 1}: separator concatenated by hand: $trimmed',
        );
      }
      if (_splitSlashRe.hasMatch(line)) {
        violations.add(
          '$relPath:${i + 1}: split on a path separator: $trimmed',
        );
      }
    }
    if (isLib &&
        _platformMacRe.hasMatch(line) &&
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

/// [f]'s path relative to the app root, '/'-separated on every host.
String _rel(File f) => p.posix.joinAll(p.split(p.relative(f.path)));

void main() {
  group('portability scanner catches seeded violations', () {
    final bad = <String, String>{
      'interpolated path': r"final f = File('${dir.path}/deck.freenote');",
      'interpolated variable': r"final f = '$base/x.freenote';",
      'interpolated call': r"final f = '${tmp()}/x';",
      'concat after': "final f = dir + '/' + name;",
      'concat before': r"final f = dir + r'\' + name;",
      'split slash': "final name = path.split('/').last;",
      'split raw backslash': r"final name = path.split(r'\').last;",
      'split escaped backslash': r"final name = path.split('\\').last;",
    };
    for (final MapEntry(:key, :value) in bad.entries) {
      test(key, () {
        expect(scanDartSource('test/bad_test.dart', value), isNotEmpty);
        expect(scanDartSource('lib/bad.dart', value), isNotEmpty);
      });
    }

    test('Platform.isMacOS outside the allow-list in lib/', () {
      expect(
        scanDartSource('lib/bad.dart', 'if (Platform.isMacOS) doThing();'),
        isNotEmpty,
      );
      expect(
        scanDartSource(
          'packages/freenote_core/lib/bad.dart',
          'if (Platform.isMacOS) doThing();',
        ),
        isNotEmpty,
      );
    });
  });

  group('portability scanner accepts', () {
    final ok = <String, (String, String)>{
      'main.dart may branch on macOS': (
        'lib/main.dart',
        'if (Platform.isMacOS) setup();',
      ),
      'tests may branch on macOS': (
        'test/x_test.dart',
        "skip: Platform.isMacOS ? false : 'macOS only'",
      ),
      'p.join': ('lib/x.dart', "p.join(dir.path, 'deck.freenote')"),
      'URLs': ('lib/x.dart', r"Uri.parse('https://$host/x')"),
      'asset keys': ('lib/x.dart', r"'assets/fonts/$family/x.ttf'"),
      'JSON pointers': ('lib/x.dart', r"'#/$defs/$name'"),
      'comments': ('lib/x.dart', r"// e.g. '${dir.path}/deck'"),
      'non-path slashes in text': ('lib/x.dart', r"'Slide $n / $total'"),
      'zip entry names in the package codec': (
        'packages/freenote_core/lib/src/format/freenote_package.dart',
        "if (name.split('/').contains('..')) return 'bad';",
      ),
    };
    for (final MapEntry(key: name, value: (path, src)) in ok.entries) {
      test(name, () => expect(scanDartSource(path, src), isEmpty));
    }
  });

  test('no hardcoded path separators or unguarded Platform.isMacOS in '
      '${_roots.join(', ')}', () {
    var scanned = 0;
    final violations = <String>[];
    for (final root in _roots) {
      for (final f in _dartFiles(root)) {
        scanned++;
        violations.addAll(scanDartSource(_rel(f), f.readAsStringSync()));
      }
    }
    expect(scanned, greaterThan(100));
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('POSIX chmod tests are skipped or guarded on Windows', () {
    final violations = <String>[];
    for (final root in const [
      'test',
      'integration_test',
      'packages/freenote_core/test',
    ]) {
      for (final f in _dartFiles(root)) {
        final src = f.readAsStringSync();
        if (src.contains("'chmod'") && !src.contains('Platform.isWindows')) {
          violations.add(
            '${_rel(f)} calls chmod without a Platform.isWindows guard/skip',
          );
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}
