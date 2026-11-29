import 'package:flutter/widgets.dart';

import 'app_state.dart';

/// The app's services. Tasks 11-13 add file dialogs, document IO, the
/// autosaver and recent files.
class AppServices {
  const AppServices();
}

/// Exposes [AppState] and [AppServices] to the widget tree. Dependents
/// rebuild when the state notifies.
class FreenoteScope extends InheritedNotifier<AppState> {
  const FreenoteScope({
    super.key,
    required AppState state,
    this.services = const AppServices(),
    required super.child,
  }) : super(notifier: state);

  final AppServices services;

  static FreenoteScope _scope(BuildContext context) {
    final s = context.dependOnInheritedWidgetOfExactType<FreenoteScope>();
    assert(s != null, 'No FreenoteScope above this context');
    return s!;
  }

  static AppState of(BuildContext context) => _scope(context).notifier!;

  static AppServices servicesOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<FreenoteScope>()!.services;
}
