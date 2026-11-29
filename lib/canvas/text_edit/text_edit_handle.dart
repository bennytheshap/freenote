import 'package:flutter/foundation.dart' show Listenable;
import 'package:freenote_core/freenote_core.dart' as core;

/// The active canvas text editor, as the command table sees it.
///
/// While one is set on `AppState.textEdit`, character and paragraph
/// commands (Bold, Italic, Underline, the Format panel) act on its
/// selection instead of on whole selected objects. Implemented by the
/// canvas text editor.
abstract interface class TextEditHandle {
  /// Notifies when the editor's text, selection or typing style changes.
  Listenable? get changes;

  /// The character properties of the editor's selection: each field's
  /// common value, null where mixed.
  core.CharacterProperties get selectionStyle;

  /// The properties of the paragraph holding the selection's start.
  core.ParagraphProperties get paragraphStyle;

  /// Overrides the selection's character properties with the non-null
  /// fields of [patch].
  void applyCharacter(core.CharacterProperties patch);

  /// Replaces the properties of every paragraph the selection touches with
  /// [update] of them.
  void applyParagraph(
    core.ParagraphProperties Function(core.ParagraphProperties) update,
  );
}
