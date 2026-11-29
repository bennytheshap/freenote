/// Placeholder for the presenter-notes controller. Task 10 replaces it.
class NotesController {
  /// Called with pending edits that must be written before the document is
  /// saved or closed. Null when nothing is pending.
  void Function()? pending;

  /// Commits any pending notes edit to the document.
  void flush() {}
}
