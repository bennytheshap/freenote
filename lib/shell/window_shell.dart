import 'package:flutter/foundation.dart';

import 'macos_shell.dart';
import 'plain_shell.dart';
import 'shell_contract.dart';

export 'macos_shell.dart';
export 'plain_shell.dart';
export 'shell_contract.dart';

/// Selects the window shell for [platform]: [MacosShell] on macOS,
/// [PlainShell] on Windows, Linux, and any other platform.
WindowShell shellFor(TargetPlatform platform) =>
    platform == TargetPlatform.macOS ? const MacosShell() : const PlainShell();
