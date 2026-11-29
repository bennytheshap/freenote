import 'package:flutter/widgets.dart';

import '../document/autosave.dart';
import '../document/document_io.dart';
import '../document/file_dialogs.dart';
import '../document/recent_files.dart';
import '../document/save_queue.dart';
import '../shell/alerts.dart';
import 'app_state.dart';

/// The app's services: document IO, file dialogs, alerts, and the save
/// queue with autosave and crash recovery, and the recent files list.
///
/// Without a [recovery] store there is no autosave (the default for states
/// built in tests); pass [autosaver] to supply one with custom timing.
class AppServices {
  AppServices({
    DocumentIo? io,
    this.dialogs = const FileSelectorDialogs(),
    this.alerts = const SilentAlertPresenter(),
    this.recovery,
    this.recents,
    SaveQueue? saveQueue,
    Autosaver? autosaver,
  }) : io = io ?? DocumentIo(),
       saveQueue = saveQueue ?? SaveQueue(),
       _autosaver = autosaver; // ignore: prefer_initializing_formals

  final DocumentIo io;
  final FileDialogs dialogs;
  final AlertPresenter alerts;

  /// Where untitled documents are autosaved; null disables autosave.
  final RecoveryStore? recovery;

  /// Recently used documents; null in states that don't track them.
  final RecentFiles? recents;

  /// Every write of a document file or recovery file goes through this queue
  /// (manual save, autosave), so none interleave.
  final SaveQueue saveQueue;

  final Autosaver? _autosaver;

  late final Autosaver? autosaver =
      _autosaver ??
      (recovery == null
          ? null
          : Autosaver(
              io: io,
              recovery: recovery!,
              alerts: alerts,
              queue: saveQueue,
            ));
}

/// Exposes [AppState] and [AppServices] to the widget tree. Dependents
/// rebuild when the state notifies.
class FreenoteScope extends InheritedNotifier<AppState> {
  const FreenoteScope({
    super.key,
    required AppState state,
    required super.child,
  }) : super(notifier: state);

  AppServices get services => notifier!.services;

  static FreenoteScope _scope(BuildContext context) {
    final s = context.dependOnInheritedWidgetOfExactType<FreenoteScope>();
    assert(s != null, 'No FreenoteScope above this context');
    return s!;
  }

  static AppState of(BuildContext context) => _scope(context).notifier!;

  static AppServices servicesOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<FreenoteScope>()!.services;
}
