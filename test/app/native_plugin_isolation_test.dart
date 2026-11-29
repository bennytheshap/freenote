import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _forbidden = <String>[
  'MacosWindow',
  'Sidebar(',
  'MacosScaffold',
  'ContentArea(',
  'ToolBar(',
  'MacosWindowScope',
  'MacosWindowUtilsConfig',
  'WindowManipulator',
  'macos_window_utils',
  'macos_secure_bookmarks',
  "MethodChannel('org.getdown.freenote/file_writer')",
];

/// Files the Windows / Linux UI builds from: the plain window shell, the
/// start view (the first screen when no session is recovered), the recents
/// list it shows, and the alert dialogs every platform uses.
const _plainEntries = [
  'lib/shell/plain_shell.dart',
  'lib/shell/start_view.dart',
  'lib/shell/recents_list.dart',
  'lib/shell/alerts.dart',
];

/// macOS-only branches the walk does not follow, each built only behind a
/// `defaultTargetPlatform == TargetPlatform.macOS` check in its importer.
const _macosBranches = {'lib/shell/macos_start_view.dart'};

/// Collects [entry] and every file under `lib/shell/` reachable from it via
/// relative `import` / `export` directives, except [_macosBranches].
Set<String> _shellImports(String entry) {
  final shellRoot = p.canonicalize(p.join('lib', 'shell'));
  final skipped = {for (final f in _macosBranches) p.canonicalize(f)};
  final visited = <String>{};
  final queue = <String>[p.canonicalize(entry)];
  final importRe = RegExp(r'''(?:import|export)\s+['"]([^'"]+)['"]''');
  while (queue.isNotEmpty) {
    final current = queue.removeLast();
    if (!visited.add(current)) continue;
    final src = File(current).readAsStringSync();
    for (final m in importRe.allMatches(src)) {
      final uri = m.group(1)!;
      if (uri.startsWith('dart:') || uri.startsWith('package:')) continue;
      final resolved = p.canonicalize(p.join(p.dirname(current), uri));
      if (skipped.contains(resolved)) continue;
      if (p.isWithin(shellRoot, resolved) && File(resolved).existsSync()) {
        queue.add(resolved);
      }
    }
  }
  return visited;
}

void main() {
  for (final entry in _plainEntries) {
    test('${p.basename(entry)} and its imports use no native-plugin-backed '
        'widget', () {
      final files = _shellImports(entry);
      expect(files, isNotEmpty);
      final violations = <String>[];
      for (final path in files) {
        final src = File(path).readAsStringSync();
        for (final token in _forbidden) {
          if (src.contains(token)) {
            violations.add('${p.relative(path)} references $token');
          }
        }
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
    });
  }

  test('macOS-only branches are built only on macOS', () {
    final src = File(p.join('lib', 'shell', 'start_view.dart'))
        .readAsStringSync();
    final guard = src.indexOf(
      'if (defaultTargetPlatform == TargetPlatform.macOS) {',
    );
    final use = src.indexOf('MacosStartChrome(');
    expect(guard, isNonNegative);
    expect(use, greaterThan(guard));
    expect('MacosStartChrome('.allMatches(src), hasLength(1));
    // The skipped file is where the native-backed chrome actually lives.
    final mac = File(p.join('lib', 'shell', 'macos_start_view.dart'))
        .readAsStringSync();
    expect(mac, contains('MacosWindow('));
  });
}
