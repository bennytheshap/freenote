import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' show FidelityReport;
import 'package:macos_ui/macos_ui.dart';

import '../document/document_io.dart';

/// What the user chose for an untitled presentation that has content.
enum KeepChoice { delete, cancel, save }

/// How the app reports problems and asks questions. Flows depend on this
/// interface, not on widgets, so they run without a widget tree.
abstract interface class AlertPresenter {
  Future<void> error(DocumentIoException e);

  /// `“$displayName” can't be found.`
  Future<void> notFound(String displayName);

  /// Shown only when [r] is not lossless.
  Future<void> fidelity(String fileName, FidelityReport r);

  Future<KeepChoice> keepNewPresentation();

  /// A plain alert with a [title], a [detail] line and an OK button.
  Future<void> message(String title, String detail);
}

/// Presents nothing; answers [KeepChoice.cancel]. For a state with no window.
final class SilentAlertPresenter implements AlertPresenter {
  const SilentAlertPresenter();

  @override
  Future<void> error(DocumentIoException e) async {}
  @override
  Future<void> notFound(String displayName) async {}
  @override
  Future<void> fidelity(String fileName, FidelityReport r) async {}
  @override
  Future<KeepChoice> keepNewPresentation() async => KeepChoice.cancel;
  @override
  Future<void> message(String title, String detail) async {}
}

/// Shows macOS-style alert dialogs over the navigator behind [navigatorKey].
final class MacosAlertPresenter implements AlertPresenter {
  const MacosAlertPresenter(this.navigatorKey);

  final GlobalKey<NavigatorState> navigatorKey;

  BuildContext? get _context => navigatorKey.currentContext;

  @override
  Future<void> error(DocumentIoException e) async {
    final context = _context;
    if (context != null && context.mounted) await showErrorAlert(context, e);
  }

  @override
  Future<void> notFound(String displayName) =>
      _message('“$displayName” can\'t be found.');

  @override
  Future<void> fidelity(String fileName, FidelityReport r) async {
    final context = _context;
    if (context != null && context.mounted) {
      await showFidelitySheet(context, fileName, r);
    }
  }

  @override
  Future<KeepChoice> keepNewPresentation() async {
    final context = _context;
    if (context == null || !context.mounted) return KeepChoice.cancel;
    final choice = await showMacosAlertDialog<KeepChoice>(
      context: context,
      builder: (context) => MacosAlertDialog(
        appIcon: _appIcon,
        title: const Text('Do you want to keep this new presentation?'),
        message: const Text('You can save it, or delete it now.'),
        horizontalActions: false,
        primaryButton: PushButton(
          controlSize: ControlSize.large,
          onPressed: () => Navigator.of(context).pop(KeepChoice.save),
          child: const Text('Save…'),
        ),
        secondaryButton: PushButton(
          controlSize: ControlSize.large,
          secondary: true,
          onPressed: () => Navigator.of(context).pop(KeepChoice.delete),
          child: const Text('Delete'),
        ),
        // The dialog has two button slots; Cancel goes below them.
        suppress: PushButton(
          controlSize: ControlSize.large,
          secondary: true,
          onPressed: () => Navigator.of(context).pop(KeepChoice.cancel),
          child: const Text('Cancel'),
        ),
      ),
    );
    return choice ?? KeepChoice.cancel;
  }

  @override
  Future<void> message(String title, String detail) async {
    final context = _context;
    if (context == null || !context.mounted) return;
    await showMacosAlertDialog<void>(
      context: context,
      builder: (context) =>
          _okDialog(context, title: Text(title), message: Text(detail)),
    );
  }

  Future<void> _message(String text) async {
    final context = _context;
    if (context == null || !context.mounted) return;
    await showMacosAlertDialog<void>(
      context: context,
      builder: (context) => _okDialog(context, title: Text(text)),
    );
  }
}

const Widget _appIcon = SizedBox(width: 64, height: 64);

MacosAlertDialog _okDialog(
  BuildContext context, {
  required Widget title,
  Widget message = const SizedBox.shrink(),
}) => MacosAlertDialog(
  appIcon: _appIcon,
  title: title,
  message: message,
  primaryButton: PushButton(
    controlSize: ControlSize.large,
    onPressed: () => Navigator.of(context).pop(),
    child: const Text('OK'),
  ),
);

/// An alert with the exception's message and an OK button.
Future<void> showErrorAlert(BuildContext context, DocumentIoException e) =>
    showMacosAlertDialog<void>(
      context: context,
      builder: (context) => _okDialog(context, title: Text(e.toString())),
    );

/// Tells the user what an import changed. Does nothing for a lossless
/// report.
Future<void> showFidelitySheet(
  BuildContext context,
  String fileName,
  FidelityReport r,
) async {
  if (r.isLossless) return;
  await showMacosAlertDialog<void>(
    context: context,
    builder: (context) => _okDialog(
      context,
      title: Text('Some content in “$fileName” was changed.'),
      message: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 180),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(r.summary()),
              const SizedBox(height: 8),
              for (final i in r.issues)
                Text(
                  i.message,
                  style: MacosTheme.of(context).typography.caption1,
                  textAlign: TextAlign.center,
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
