/// Lets the app flush uncommitted presenter-notes text. The notes pane
/// registers [pending] while it holds text that has not been written to the
/// document yet; quit, save and close call [flush] first.
class NotesController {
  /// Commits the pane's uncommitted text. Set by the mounted notes pane and
  /// cleared when it goes away; null when no pane is listening.
  void Function()? pending;

  /// Commits any pending notes edit to the document now. A no-op when there
  /// is nothing pending or no pane is mounted.
  void flush() => pending?.call();
}
