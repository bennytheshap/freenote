import 'package:flutter/widgets.dart';

import '../document/document_io.dart';
import '../document/file_dialogs.dart';
import '../shell/alerts.dart';
import 'app_state.dart';

/// The app's services: document IO, file dialogs and alerts. Later tasks add
/// the autosaver and recent files.
class AppServices {
  AppServices({
    DocumentIo? io,
    this.dialogs = const FileSelectorDialogs(),
    this.alerts = const SilentAlertPresenter(),
  }) : io = io ?? DocumentIo();

  final DocumentIo io;
  final FileDialogs dialogs;
  final AlertPresenter alerts;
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
