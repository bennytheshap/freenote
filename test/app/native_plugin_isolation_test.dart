import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _forbidden = <String>[
  'MacosWindow',
  'Sidebar(',
  'MacosScaffold',
  'ToolBar(',
  'MacosWindowScope',
  'MacosWindowUtilsConfig',
  'macos_window_utils',
  'macos_secure_bookmarks',
  "MethodChannel('org.getdown.freenote/file_writer')",
];

/// Collects [entry] and every file under `lib/shell/` reachable from it via
/// relative `import` / `export` directives.
Set<String> _shellImports(String entry) {
  final shellRoot = p.canonicalize('lib/shell');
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
      if (p.isWithin(shellRoot, resolved) && File(resolved).existsSync()) {
        queue.add(resolved);
      }
    }
  }
  return visited;
}

void main() {
  test(
    'plain_shell.dart and its imports use no native-plugin-backed widget',
    () {
      final files = _shellImports('lib/shell/plain_shell.dart');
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
    },
  );
}
