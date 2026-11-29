import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;
import 'package:macos_ui/macos_ui.dart';

import '../../app/app_state.dart';
import '../../app/icons.dart';
import '../../canvas/text_edit/rich_buffer.dart';
import '../../canvas/text_edit/text_edit_handle.dart';
import '../../canvas/text_edit/text_edit_session.dart';
import '../../canvas/text_style.dart';
import '../../document/document_session.dart';
import '../../document/object_commands.dart';
import '../../document/selection.dart';
import '../../themes/font_catalog.dart';
import 'fields.dart';

export '../../themes/font_catalog.dart' show kBundledFonts;

/// Sizes offered by the font size menu; any other size can be typed.
const _kFontSizePresets = [
  8, 9, 10, 11, 12, 14, 18, 24, 28, 32, 36, 48, 60, 72, 96, 120, 144, //
];

final _kDefaultTextColor = core.Color(0, 0, 0, 1);

/// The Format > Text tab: font, style (bold/italic/underline), size, color,
/// alignment, list style & indent, line spacing, and auto-grow (textbox only).
///
/// While a canvas text editor is open ([AppState.textEdit] != null), controls
/// read and edit the editor's selection through [TextEditHandle]. Otherwise
/// they apply to every run/paragraph of the selected text objects in one
/// undoable edit. Locked and [core.UnknownObject] items are skipped.
class TextPanel extends StatefulWidget {
  const TextPanel({super.key, required this.session, required this.app});

  final DocumentSession session;
  final AppState app;

  @override
  State<TextPanel> createState() => _TextPanelState();
}

class _TextPanelState extends State<TextPanel> {
  static const _eps = 1e-4;
  Listenable? _editorChanges;

  @override
  void initState() {
    super.initState();
    _attachEditor();
  }

  @override
  void didUpdateWidget(TextPanel old) {
    super.didUpdateWidget(old);
    _attachEditor();
  }

  @override
  void dispose() {
    _editorChanges?.removeListener(_onEditorChange);
    super.dispose();
  }

  void _attachEditor() {
    final next = widget.app.textEdit?.changes;
    if (identical(_editorChanges, next)) return;
    _editorChanges?.removeListener(_onEditorChange);
    _editorChanges = next;
    _editorChanges?.addListener(_onEditorChange);
  }

  void _onEditorChange() {
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------- selection

  List<core.ObjectLocation> _selectedLocations() {
    final sel = widget.session.selection;
    if (sel is! ObjectSelection || sel.objects.isEmpty) return const [];
    final p = widget.session.presentation;
    return [
      for (final id in sel.objects)
        if (core.locateObject(p, id) case final loc?
            when loc.slide?.id == sel.slide)
          loc,
    ];
  }

  static bool _isLocked(core.ObjectLocation l) =>
      l.object.object.locked || l.ancestors.any((a) => a.object.locked);

  static bool _supportsText(core.CanvasObject o) =>
      o is core.Textbox || o is core.ShapeObject;

  static core.Text? _textOf(core.CanvasObject o) => switch (o) {
    core.Textbox(:final text) => text,
    core.ShapeObject(:final text) => text,
    _ => null,
  };

  static (T?, bool) _common<T>(Iterable<T> items) {
    T? first;
    var has = false;
    for (final v in items) {
      if (!has) {
        first = v;
        has = true;
      } else if (v != first) {
        return (null, true);
      }
    }
    return (first, false);
  }

  static (double?, bool) _commonDouble(Iterable<double> items) {
    double? first;
    for (final v in items) {
      if (first == null) {
        first = v;
      } else if ((v - first).abs() > _eps) {
        return (null, true);
      }
    }
    return (first, false);
  }

  // --------------------------------------------------------- reading state

  _TextState _readState(List<core.ObjectLocation> textTargets) {
    final editor = widget.app.textEdit;
    if (editor != null) {
      return _readFromEditor(editor);
    }
    return _readFromObjects(textTargets);
  }

  _TextState _readFromEditor(TextEditHandle editor) {
    if (editor is TextEditSession) {
      final c = editor.controller;
      final sel = c.selection;
      final text = c.toText();
      if (sel.isValid && !sel.isCollapsed) {
        final runs = _runsInRange(text, sel.start, sel.end);
        if (runs.isNotEmpty) {
          final (font, fontMixed) = _common(
            runs.map((r) => r.properties.fontName ?? kBundledFonts.first),
          );
          final (size, sizeMixed) = _commonDouble(
            runs.map((r) => r.properties.fontSize ?? kDefaultTextSize),
          );
          final (bold, boldMixed) = _common(
            runs.map((r) => r.properties.bold ?? false),
          );
          final (italic, italicMixed) = _common(
            runs.map((r) => r.properties.italic ?? false),
          );
          final (underline, underlineMixed) = _common(
            runs.map((r) => r.properties.underline ?? false),
          );
          final (color, colorMixed) = _common(
            runs.map((r) => r.properties.color ?? _kDefaultTextColor),
          );
          final p = editor.paragraphStyle;
          return _TextState(
            fontName: font,
            fontMixed: fontMixed,
            extraFonts: {
              for (final r in runs)
                if (r.properties.fontName case final f?
                    when !kBundledFonts.contains(f))
                  f,
            },
            fontSize: size,
            fontSizeMixed: sizeMixed,
            bold: boldMixed ? null : bold,
            italic: italicMixed ? null : italic,
            underline: underlineMixed ? null : underline,
            color: color,
            colorMixed: colorMixed,
            alignment: p.alignment,
            listStyle: p.listStyle,
            listLevel: p.listLevel,
            lineSpacing: p.lineSpacing,
            lineSpacingMixed: false,
          );
        }
      }
    }
    final ch = editor.selectionStyle;
    final p = editor.paragraphStyle;
    final fontName = ch.fontName ?? kBundledFonts.first;
    return _TextState(
      fontName: fontName,
      fontMixed: false,
      extraFonts: {if (!kBundledFonts.contains(fontName)) fontName},
      fontSize: ch.fontSize ?? kDefaultTextSize,
      fontSizeMixed: false,
      bold: ch.bold ?? false,
      italic: ch.italic ?? false,
      underline: ch.underline ?? false,
      color: ch.color ?? _kDefaultTextColor,
      colorMixed: false,
      alignment: p.alignment,
      listStyle: p.listStyle,
      listLevel: p.listLevel,
      lineSpacing: p.lineSpacing,
      lineSpacingMixed: false,
    );
  }

  static List<core.TextRun> _runsInRange(core.Text t, int start, int end) {
    final s = start < end ? start : end;
    final e = start < end ? end : start;
    final out = <core.TextRun>[];
    var pos = 0;
    for (final p in t.paragraphs) {
      for (final r in p.runs) {
        final rEnd = pos + r.text.length;
        if (rEnd > s && pos < e && r.text.isNotEmpty) {
          out.add(r);
        }
        pos = rEnd;
      }
      pos += 1; // '\n'
    }
    return out;
  }

  _TextState _readFromObjects(List<core.ObjectLocation> targets) {
    final runs = <core.TextRun>[];
    final paras = <core.Paragraph>[];
    for (final l in targets) {
      final t = _textOf(l.object.object);
      if (t == null) continue;
      for (final p in t.paragraphs) {
        paras.add(p);
        for (final r in p.runs) {
          if (r.text.isNotEmpty) runs.add(r);
        }
      }
    }
    final (font, fontMixed) = runs.isEmpty
        ? (kBundledFonts.first, false)
        : _common(
            runs.map((r) => r.properties.fontName ?? kBundledFonts.first),
          );
    final (size, sizeMixed) = runs.isEmpty
        ? (kDefaultTextSize, false)
        : _commonDouble(
            runs.map((r) => r.properties.fontSize ?? kDefaultTextSize),
          );
    final (bold, boldMixed) = runs.isEmpty
        ? (false, false)
        : _common(runs.map((r) => r.properties.bold ?? false));
    final (italic, italicMixed) = runs.isEmpty
        ? (false, false)
        : _common(runs.map((r) => r.properties.italic ?? false));
    final (underline, underlineMixed) = runs.isEmpty
        ? (false, false)
        : _common(runs.map((r) => r.properties.underline ?? false));
    final (color, colorMixed) = runs.isEmpty
        ? (_kDefaultTextColor, false)
        : _common(runs.map((r) => r.properties.color ?? _kDefaultTextColor));

    final (align, _) = paras.isEmpty
        ? (core.ParagraphAlignment.left, false)
        : _common(paras.map((p) => p.properties.alignment));
    final (listStyle, _) = paras.isEmpty
        ? (core.ListStyle.none, false)
        : _common(paras.map((p) => p.properties.listStyle));
    final (listLevel, _) = paras.isEmpty
        ? (0, false)
        : _common(paras.map((p) => p.properties.listLevel));
    final (lineSpacing, lineSpacingMixed) = paras.isEmpty
        ? (1.0, false)
        : _commonDouble(paras.map((p) => p.properties.lineSpacing));

    return _TextState(
      fontName: font,
      fontMixed: fontMixed,
      extraFonts: {
        for (final r in runs)
          if (r.properties.fontName case final f?
              when !kBundledFonts.contains(f))
            f,
      },
      fontSize: size,
      fontSizeMixed: sizeMixed,
      bold: boldMixed ? null : bold,
      italic: italicMixed ? null : italic,
      underline: underlineMixed ? null : underline,
      color: color,
      colorMixed: colorMixed,
      alignment: align,
      listStyle: listStyle,
      listLevel: listLevel,
      lineSpacing: lineSpacing,
      lineSpacingMixed: lineSpacingMixed,
    );
  }

  // ------------------------------------------------------------- mutations

  void _applyChar(
    String label,
    Set<core.ObjectId> editableIds,
    core.CharacterProperties patch,
  ) {
    final editor = widget.app.textEdit;
    if (editor != null) {
      editor.applyCharacter(patch);
      return;
    }
    widget.session.setTextProps(label, editableIds, (so) {
      final t = _textOf(so.object);
      if (t == null) return const {};
      final b = RichBuffer.fromText(t)..applyCharacter(0, 1 << 30, patch);
      return {core.Prop.text: b.toText().toJson()};
    });
  }

  void _applyPara(
    String label,
    Set<core.ObjectId> editableIds,
    core.ParagraphProperties Function(core.ParagraphProperties) update,
  ) {
    final editor = widget.app.textEdit;
    if (editor != null) {
      editor.applyParagraph(update);
      return;
    }
    widget.session.setTextProps(label, editableIds, (so) {
      final t = _textOf(so.object);
      if (t == null) return const {};
      final source = t.paragraphs.isEmpty
          ? core.Text([core.Paragraph(core.ParagraphProperties(), const [])])
          : t;
      final b = RichBuffer.fromText(source)..applyParagraph(0, 1 << 30, update);
      return {core.Prop.text: b.toText().toJson()};
    });
  }

  static core.ParagraphProperties _copyPara(
    core.ParagraphProperties p, {
    core.ParagraphAlignment? alignment,
    core.ListStyle? listStyle,
    int? listLevel,
    double? lineSpacing,
  }) => core.ParagraphProperties(
    alignment: alignment ?? p.alignment,
    listLevel: (listLevel ?? p.listLevel).clamp(0, 8),
    listStyle: listStyle ?? p.listStyle,
    lineSpacing: (lineSpacing ?? p.lineSpacing).clamp(0.5, 5.0),
    styleName: p.styleName,
    unknown: p.unknown,
  );

  void _setAutoGrow(Set<core.ObjectId> editableTextboxIds, bool value) {
    widget.session.setTextProps('Auto-grow', editableTextboxIds, (so) {
      if (so.object is! core.Textbox) return const {};
      return {core.Prop.autoGrow: value ? null : false};
    });
  }

  @override
  Widget build(BuildContext context) {
    final all = _selectedLocations();
    final textTargets = [
      for (final l in all)
        if (_supportsText(l.object.object)) l,
    ];
    final editableIds = {
      for (final l in textTargets)
        if (!_isLocked(l)) l.object.id,
    };
    final canEdit = widget.app.textEdit != null || editableIds.isNotEmpty;

    // Locked objects never change, so they must not steer what a toggle
    // does either: read from the editable targets when there are any.
    final editableTargets = [
      for (final l in textTargets)
        if (editableIds.contains(l.object.id)) l,
    ];
    final state = _readState(
      editableTargets.isNotEmpty ? editableTargets : textTargets,
    );
    final fontOptions = <String>[
      ...kBundledFonts,
      ...[...state.extraFonts]..sort(),
    ];

    final textboxes = [
      for (final l in textTargets)
        if (l.object.object is core.Textbox) l,
    ];
    final editableTextboxIds = {
      for (final l in textboxes)
        if (!_isLocked(l)) l.object.id,
    };
    final growBoxes = editableTextboxIds.isEmpty
        ? textboxes
        : [
            for (final l in textboxes)
              if (editableTextboxIds.contains(l.object.id)) l,
          ];
    final bool? autoGrowState;
    if (growBoxes.isEmpty) {
      autoGrowState = null;
    } else if (growBoxes.every(
      (l) => (l.object.object as core.Textbox).autoGrow,
    )) {
      autoGrowState = true;
    } else if (growBoxes.every(
      (l) => !(l.object.object as core.Textbox).autoGrow,
    )) {
      autoGrowState = false;
    } else {
      autoGrowState = null;
    }

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InspectorSection(
            title: 'Font',
            divider: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: MacosPopupButton<String>(
                    key: const Key('text_font'),
                    value: state.fontMixed ? null : state.fontName,
                    hint: const Text('Mixed'),
                    onChanged: canEdit
                        ? (v) => v == null
                              ? null
                              : _applyChar(
                                  'Font',
                                  editableIds,
                                  core.CharacterProperties(fontName: v),
                                )
                        : null,
                    items: [
                      for (final f in fontOptions)
                        MacosPopupMenuItem(
                          value: f,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 180),
                            child: Text(
                              kBundledFonts.contains(f)
                                  ? f
                                  : '$f (not bundled)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _StyleToggleButton(
                        key: const Key('text_bold'),
                        mixedKey: const Key('text_bold_mixed'),
                        icon: FreenoteIcons.bold,
                        tooltip: 'Bold',
                        state: state.bold,
                        onPressed: canEdit
                            ? () => _applyChar(
                                'Bold',
                                editableIds,
                                core.CharacterProperties(
                                  bold: state.bold != true,
                                ),
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: _StyleToggleButton(
                        key: const Key('text_italic'),
                        mixedKey: const Key('text_italic_mixed'),
                        icon: FreenoteIcons.italic,
                        tooltip: 'Italic',
                        state: state.italic,
                        onPressed: canEdit
                            ? () => _applyChar(
                                'Italic',
                                editableIds,
                                core.CharacterProperties(
                                  italic: state.italic != true,
                                ),
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: _StyleToggleButton(
                        key: const Key('text_underline'),
                        mixedKey: const Key('text_underline_mixed'),
                        icon: FreenoteIcons.underline,
                        tooltip: 'Underline',
                        state: state.underline,
                        onPressed: canEdit
                            ? () => _applyChar(
                                'Underline',
                                editableIds,
                                core.CharacterProperties(
                                  underline: state.underline != true,
                                ),
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: NumberField(
                        key: const Key('text_size'),
                        value: state.fontSize,
                        mixed: state.fontSizeMixed,
                        min: 1,
                        max: 999,
                        decimals: 1,
                        suffix: 'pt',
                        enabled: canEdit,
                        rejectNonPositive: true,
                        onCommit: (v) => _applyChar(
                          'Font Size',
                          editableIds,
                          core.CharacterProperties(fontSize: v),
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    MacosPulldownButton(
                      key: const Key('text_size_presets'),
                      icon: FreenoteIcons.chevronDown,
                      items: canEdit
                          ? [
                              for (final size in _kFontSizePresets)
                                MacosPulldownMenuItem(
                                  title: Text('$size'),
                                  onTap: () => _applyChar(
                                    'Font Size',
                                    editableIds,
                                    core.CharacterProperties(
                                      fontSize: size.toDouble(),
                                    ),
                                  ),
                                ),
                            ]
                          : null,
                    ),
                    const SizedBox(width: 8),
                    ColorField(
                      key: const Key('text_color'),
                      color: state.color,
                      mixed: state.colorMixed,
                      enabled: canEdit,
                      onChanged: (c) => _applyChar(
                        'Text Color',
                        editableIds,
                        core.CharacterProperties(color: c),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          InspectorSection(
            title: 'Alignment',
            child: Row(
              children: [
                for (final (k, icon, tip, align) in const [
                  (
                    'text_align_left',
                    FreenoteIcons.textAlignLeft,
                    'Align Left',
                    core.ParagraphAlignment.left,
                  ),
                  (
                    'text_align_center',
                    FreenoteIcons.textAlignCenter,
                    'Align Center',
                    core.ParagraphAlignment.center,
                  ),
                  (
                    'text_align_right',
                    FreenoteIcons.textAlignRight,
                    'Align Right',
                    core.ParagraphAlignment.right,
                  ),
                  (
                    'text_align_justified',
                    FreenoteIcons.textAlignJustify,
                    'Justify',
                    core.ParagraphAlignment.justified,
                  ),
                ]) ...[
                  if (align != core.ParagraphAlignment.left)
                    const SizedBox(width: 4),
                  Expanded(
                    child: PanelButton(
                      key: Key(k),
                      tooltip: tip,
                      active: state.alignment == align,
                      onPressed: canEdit
                          ? () => _applyPara(
                              'Alignment',
                              editableIds,
                              (p) => _copyPara(p, alignment: align),
                            )
                          : null,
                      child: Icon(icon),
                    ),
                  ),
                ],
              ],
            ),
          ),
          InspectorSection(
            title: 'Lists & Spacing',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: MacosPopupButton<core.ListStyle>(
                        key: const Key('text_list_style'),
                        value: state.listStyle,
                        hint: const Text('Mixed'),
                        onChanged: canEdit
                            ? (v) => v == null
                                  ? null
                                  : _applyPara(
                                      'List Style',
                                      editableIds,
                                      (p) => _copyPara(p, listStyle: v),
                                    )
                            : null,
                        items: const [
                          MacosPopupMenuItem(
                            value: core.ListStyle.none,
                            child: Text('None'),
                          ),
                          MacosPopupMenuItem(
                            value: core.ListStyle.bullet,
                            child: Text('Bullet'),
                          ),
                          MacosPopupMenuItem(
                            value: core.ListStyle.number,
                            child: Text('Number'),
                          ),
                          MacosPopupMenuItem(
                            value: core.ListStyle.letter,
                            child: Text('Letter'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    PanelButton(
                      key: const Key('text_indent_dec'),
                      tooltip: 'Decrease Indent',
                      padding: const EdgeInsets.all(5),
                      onPressed: canEdit
                          ? () => _applyPara(
                              'List Indent',
                              editableIds,
                              (p) => _copyPara(p, listLevel: p.listLevel - 1),
                            )
                          : null,
                      child: const Icon(FreenoteIcons.indentDecrease),
                    ),
                    const SizedBox(width: 4),
                    PanelButton(
                      key: const Key('text_indent_inc'),
                      tooltip: 'Increase Indent',
                      padding: const EdgeInsets.all(5),
                      onPressed: canEdit
                          ? () => _applyPara(
                              'List Indent',
                              editableIds,
                              (p) => _copyPara(p, listLevel: p.listLevel + 1),
                            )
                          : null,
                      child: const Icon(FreenoteIcons.indentIncrease),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Line spacing',
                        style: MacosTheme.of(context).typography.caption1,
                      ),
                    ),
                    SizedBox(
                      width: 84,
                      child: NumberField(
                        key: const Key('text_line_spacing'),
                        value: state.lineSpacing,
                        mixed: state.lineSpacingMixed,
                        min: 0.5,
                        max: 5.0,
                        decimals: 2,
                        suffix: '×',
                        enabled: canEdit,
                        onCommit: (v) => _applyPara(
                          'Line Spacing',
                          editableIds,
                          (p) => _copyPara(p, lineSpacing: v),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (textboxes.isNotEmpty)
            InspectorSection(
              title: 'Layout',
              child: Row(
                children: [
                  MacosCheckbox(
                    key: const Key('text_auto_grow'),
                    value: autoGrowState,
                    onChanged: editableTextboxIds.isEmpty
                        ? null
                        : (_) => _setAutoGrow(
                            editableTextboxIds,
                            autoGrowState != true,
                          ),
                    semanticLabel: 'Auto-grow',
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: editableTextboxIds.isEmpty
                        ? null
                        : () => _setAutoGrow(
                            editableTextboxIds,
                            autoGrowState != true,
                          ),
                    child: Text(
                      'Auto-grow height',
                      style: MacosTheme.of(context).typography.caption1,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _StyleToggleButton extends StatelessWidget {
  const _StyleToggleButton({
    super.key,
    required this.mixedKey,
    required this.icon,
    required this.tooltip,
    required this.state,
    required this.onPressed,
  });

  final Key mixedKey;
  final IconData icon;
  final String tooltip;

  /// `true` = on, `false` = off, `null` = mixed.
  final bool? state;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final isMixed = state == null;
    return PanelButton(
      tooltip: tooltip,
      active: state == true,
      onPressed: onPressed,
      child: isMixed
          ? Row(
              key: mixedKey,
              mainAxisSize: MainAxisSize.min,
              children: [Icon(icon), const SizedBox(width: 2), const Text('—')],
            )
          : Icon(icon),
    );
  }
}

final class _TextState {
  const _TextState({
    required this.fontName,
    required this.fontMixed,
    required this.extraFonts,
    required this.fontSize,
    required this.fontSizeMixed,
    required this.bold,
    required this.italic,
    required this.underline,
    required this.color,
    required this.colorMixed,
    required this.alignment,
    required this.listStyle,
    required this.listLevel,
    required this.lineSpacing,
    required this.lineSpacingMixed,
  });

  final String? fontName;
  final bool fontMixed;
  final Set<String> extraFonts;
  final double? fontSize;
  final bool fontSizeMixed;
  final bool? bold;
  final bool? italic;
  final bool? underline;
  final core.Color? color;
  final bool colorMixed;
  final core.ParagraphAlignment? alignment;
  final core.ListStyle? listStyle;
  final int? listLevel;
  final double? lineSpacing;
  final bool lineSpacingMixed;
}
