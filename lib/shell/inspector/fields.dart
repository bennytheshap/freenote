import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:freenote_core/freenote_core.dart' as core;
import 'package:macos_ui/macos_ui.dart';

import '../../app/app_state.dart';
import '../../app/editor_flush.dart';
import '../../app/scope.dart';
import '../../app/theme.dart';
import '../../canvas/fill_paint.dart';
import '../../document/document_session.dart';

/// Formats [value] with up to [decimals] fractional digits (trimming trailing
/// zeroes after the decimal point), or `''` when null or non-finite.
String formatInspectorNumber(double? value, {int decimals = 0}) {
  if (value == null || !value.isFinite) return '';
  if (decimals <= 0) return value.round().toString();
  final fixed = value.toStringAsFixed(decimals);
  if (!fixed.contains('.')) return fixed;
  return fixed.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// Parses a numeric string allowing `,` or `.` as the decimal mark and an
/// optional trailing [suffix]. Returns null for empty, garbled, or non-finite
/// input.
double? parseInspectorNumber(String raw, {String? suffix}) {
  var s = raw.trim();
  if (suffix != null && suffix.isNotEmpty && s.endsWith(suffix)) {
    s = s.substring(0, s.length - suffix.length).trim();
  }
  if (s.isEmpty) return null;
  s = s.replaceAll(',', '.');
  final parsed = double.tryParse(s);
  if (parsed == null || !parsed.isFinite) return null;
  return parsed;
}

/// A numeric inspector field backed by [MacosTextField].
///
/// Commits on Enter or blur (and, deferred to a microtask, when it unmounts
/// with typed text), accepts `,` or `.` as the decimal mark, steps by 1 (10
/// with Shift) on Up/Down arrows (not while mixed or blank), clamps to
/// [min]..[max], rounds to [decimals] so the committed value is the shown
/// one, and reverts garbled, empty, or non-finite entries without calling
/// [onCommit]. After a commit it shows the value it is given back (the
/// stored one), not the typed text.
class NumberField extends StatefulWidget {
  const NumberField({
    super.key,
    required this.value,
    required this.onCommit,
    this.min,
    this.max,
    this.decimals = 0,
    this.suffix,
    this.mixed = false,
    this.enabled = true,
    this.rejectNonPositive = false,
  });

  final double? value;
  final ValueChanged<double> onCommit;
  final double? min;
  final double? max;
  final int decimals;
  final String? suffix;
  final bool mixed;
  final bool enabled;

  /// When true, values `<= 0` are rejected (reverting the field) instead of
  /// being clamped to [min]. Used for object width/height fields.
  final bool rejectNonPositive;

  @override
  State<NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<NumberField> {
  late final TextEditingController _controller;
  late final FocusNode _focus;
  late final String _flushKey = 'inspector_number_${identityHashCode(this)}';
  EditorFlush? _editors;
  AppState? _app;
  DocumentSession? _session;
  bool _dirty = false;

  String _formatted() => widget.mixed || widget.value == null
      ? ''
      : formatInspectorNumber(widget.value, decimals: widget.decimals);

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _formatted());
    _focus = FocusNode(onKeyEvent: _onKeyEvent);
    _focus.addListener(_onFocusChange);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = context.getInheritedWidgetOfExactType<FreenoteScope>();
    final prevApp = _app;
    _app = scope?.notifier;
    if (!identical(_app, prevApp)) {
      _session = _app?.session;
    } else {
      _session ??= _app?.session;
    }
    final editors = _app?.editors;
    if (!identical(_editors, editors)) {
      _editors?.unregister(_flushKey, ifCurrent: _flush);
      _editors = editors;
      if (_focus.hasFocus) {
        _editors?.register(_flushKey, _flush);
      }
    }
  }

  @override
  void didUpdateWidget(NumberField old) {
    super.didUpdateWidget(old);
    if (_app != null && !identical(_app!.session, _session)) {
      _session = _app!.session;
      _syncText();
      return;
    }
    // Typed text survives rebuilds; otherwise show what the store holds.
    if (!_dirty || !_focus.hasFocus) _syncText();
  }

  @override
  void dispose() {
    _editors?.unregister(_flushKey, ifCurrent: _flush);
    _focus.removeListener(_onFocusChange);
    // Unmounting without a blur (e.g. switching inspector tabs): commit
    // the typed value, but not now - the tree is locked while unmounting.
    if (_dirty && widget.enabled) {
      final value = _valueOf(_controller.text);
      final commit = widget.onCommit;
      final app = _app;
      final session = _session;
      if (value != null && (app == null || identical(app.session, session))) {
        scheduleMicrotask(() {
          if (app != null && !identical(app.session, session)) return;
          commit(value);
        });
      }
    }
    _dirty = false;
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _syncText() {
    final text = _formatted();
    if (_controller.text != text) {
      _controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    _dirty = false;
  }

  void _onFocusChange() {
    if (_focus.hasFocus) {
      _editors?.register(_flushKey, _flush);
    } else {
      _editors?.unregister(_flushKey, ifCurrent: _flush);
      if (_dirty) _commitText(_controller.text);
    }
  }

  void _flush() {
    if (_dirty) _commitText(_controller.text);
  }

  /// [v] clamped to [NumberField.min]..[NumberField.max] and rounded to
  /// [NumberField.decimals] (the value the field displays).
  double _normalize(double v) {
    var out = v;
    if (widget.min != null && out < widget.min!) out = widget.min!;
    if (widget.max != null && out > widget.max!) out = widget.max!;
    final d = widget.decimals.clamp(0, 10);
    final rounded = double.parse(out.toStringAsFixed(d));
    // Rounding must not leave the range (e.g. min 0.25 with 0 decimals).
    if ((widget.min != null && rounded < widget.min!) ||
        (widget.max != null && rounded > widget.max!)) {
      return out;
    }
    return rounded;
  }

  /// The value [raw] commits, or null when it is rejected.
  double? _valueOf(String raw) {
    final parsed = parseInspectorNumber(raw, suffix: widget.suffix);
    if (parsed == null || (widget.rejectNonPositive && parsed <= 0)) {
      return null;
    }
    return _normalize(parsed);
  }

  void _commitText(String raw) {
    _dirty = false;
    final value = _valueOf(raw);
    if (value == null) {
      _syncText();
      return;
    }
    _commit(value);
  }

  /// Shows [value], hands it to [NumberField.onCommit], then shows the value
  /// the field is given back after the next frame (the store may refuse or
  /// adjust the write without rebuilding the field with a new value).
  void _commit(double value) {
    final text = formatInspectorNumber(value, decimals: widget.decimals);
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    widget.onCommit(value);
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_dirty) _syncText();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (!widget.enabled) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _syncText();
      _focus.unfocus();
      return KeyEventResult.handled;
    }
    if (key != LogicalKeyboardKey.arrowUp &&
        key != LogicalKeyboardKey.arrowDown) {
      return KeyEventResult.ignored;
    }
    // A mixed or blank field has no common value to step from: stepping
    // from 0 would collapse every object to the same value. Typed text is
    // a value, though.
    final blank = widget.mixed || widget.value == null;
    final double? base = _dirty || !blank
        ? parseInspectorNumber(_controller.text, suffix: widget.suffix) ??
              (blank ? null : widget.value)
        : null;
    if (base == null) return KeyEventResult.handled;
    final dir = key == LogicalKeyboardKey.arrowUp ? 1.0 : -1.0;
    final step = HardwareKeyboard.instance.isShiftPressed ? 10.0 : 1.0;
    _dirty = false;
    _commit(_normalize(base + dir * step));
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final showMixed = widget.mixed || widget.value == null;
    final suffix = widget.suffix;
    return MacosTextField(
      controller: _controller,
      focusNode: _focus,
      enabled: widget.enabled,
      placeholder: showMixed ? '—' : null,
      textAlign: TextAlign.right,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      style: MacosTheme.of(context).typography.caption1,
      placeholderStyle: MacosTheme.of(context).typography.caption1
          .copyWith(color: MacosColors.secondaryLabelColor),
      suffix: suffix == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(right: 5),
              child: Text(
                suffix,
                style: MacosTheme.of(context).typography.caption2
                    .copyWith(color: MacosColors.secondaryLabelColor),
              ),
            ),
      suffixMode: OverlayVisibilityMode.always,
      onChanged: (_) => _dirty = true,
      onSubmitted: _commitText,
    );
  }
}

/// Classic Keynote-style preset swatches shown by [ColorField].
const List<Color> kInspectorColorPalette = [
  // Row 1: neutrals
  Color(0xFFFFFFFF),
  Color(0xFFD9D9D9),
  Color(0xFFA6A6A6),
  Color(0xFF737373),
  Color(0xFF404040),
  Color(0xFF000000),
  // Row 2: vivid primaries
  Color(0xFFFF0000),
  Color(0xFFFF9500),
  Color(0xFFFFCC00),
  Color(0xFF34C759),
  Color(0xFF2F7CF6),
  Color(0xFFAF52DE),
  // Row 3: soft tints
  Color(0xFFFFD6D6),
  Color(0xFFFFE5C2),
  Color(0xFFFFF4C2),
  Color(0xFFD4F5DC),
  Color(0xFFD6E6FF),
  Color(0xFFEDD6FA),
  // Row 4: deep tones
  Color(0xFF991B1B),
  Color(0xFF9A3412),
  Color(0xFF854D0E),
  Color(0xFF166534),
  Color(0xFF1E40AF),
  Color(0xFF6B21A8),
];

/// Formats an sRGB [Color] as uppercase `RRGGBB`.
String hexRgb(Color c) {
  String ch(double v) =>
      (v * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  return '${ch(c.r)}${ch(c.g)}${ch(c.b)}'.toUpperCase();
}

/// Parses `#RRGGBB` or `RRGGBB` (optionally with alpha `RRGGBBAA` or 3-digit
/// `RGB`) into a [core.Color], or null if invalid.
core.Color? parseHexColor(String raw) {
  var s = raw.trim();
  if (s.startsWith('#')) s = s.substring(1);
  if (s.length == 3) {
    s = '${s[0]}${s[0]}${s[1]}${s[1]}${s[2]}${s[2]}';
  }
  if (s.length != 6 && s.length != 8) return null;
  final v = int.tryParse(s, radix: 16);
  if (v == null) return null;
  if (s.length == 6) {
    return coreColor(Color(0xFF000000 | v));
  }
  final r = ((v >> 24) & 0xFF) / 255.0;
  final g = ((v >> 16) & 0xFF) / 255.0;
  final b = ((v >> 8) & 0xFF) / 255.0;
  final a = (v & 0xFF) / 255.0;
  return core.Color(r, g, b, a);
}

/// A compact cross-platform color well with a swatch popover and hex input.
///
/// Works without native `NSColorPanel` so it behaves identically on macOS,
/// Windows, Linux, and widget tests.
class ColorField extends StatefulWidget {
  const ColorField({
    super.key,
    required this.color,
    required this.onChanged,
    this.mixed = false,
    this.enabled = true,
  });

  final core.Color? color;
  final ValueChanged<core.Color> onChanged;
  final bool mixed;
  final bool enabled;

  @override
  State<ColorField> createState() => _ColorFieldState();
}

class _ColorFieldState extends State<ColorField> {
  final LayerLink _link = LayerLink();
  final OverlayPortalController _portal = OverlayPortalController();
  late final TextEditingController _hex;

  @override
  void initState() {
    super.initState();
    _hex = TextEditingController(text: _hexText());
  }

  String _hexText() {
    if (widget.mixed || widget.color == null) return '';
    return '#${hexRgb(uiColor(widget.color!))}';
  }

  @override
  void didUpdateWidget(ColorField old) {
    super.didUpdateWidget(old);
    if (old.color != widget.color || old.mixed != widget.mixed) {
      _hex.text = _hexText();
    }
    if (!widget.enabled && _portal.isShowing) {
      _portal.hide();
    }
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _toggle() {
    if (!widget.enabled) return;
    if (_portal.isShowing) {
      _portal.hide();
    } else {
      _hex.text = _hexText();
      _portal.show();
    }
  }

  void _pick(core.Color c) {
    _portal.hide();
    widget.onChanged(c);
  }

  void _submitHex(String raw) {
    final c = parseHexColor(raw);
    if (c == null) {
      _hex.text = _hexText();
      return;
    }
    _pick(c);
  }

  Widget _buildPopover(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _portal.hide,
          ),
        ),
        CompositedTransformFollower(
          link: _link,
          targetAnchor: Alignment.bottomRight,
          followerAnchor: Alignment.topRight,
          offset: const Offset(0, 4),
          showWhenUnlinked: false,
          child: Container(
            width: 176,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFFFF),
              border: Border.all(color: const Color(0xFFCCCCCC)),
              borderRadius: BorderRadius.circular(6),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x28000000),
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final c in kInspectorColorPalette)
                      GestureDetector(
                        key: Key('color_swatch_${hexRgb(c)}'),
                        onTap: () => _pick(coreColor(c)),
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: c,
                            border: Border.all(color: const Color(0x33000000)),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                MacosTextField(
                  key: const Key('color_hex_input'),
                  controller: _hex,
                  placeholder: '#RRGGBB',
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  style: MacosTheme.of(context).typography.caption1,
                  onSubmitted: _submitHex,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final showMixed = widget.mixed || widget.color == null;
    final swatch = showMixed ? null : uiColor(widget.color!);
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: _buildPopover,
        child: GestureDetector(
          onTap: widget.enabled ? _toggle : null,
          child: Opacity(
            opacity: widget.enabled ? 1.0 : 0.45,
            child: Container(
              width: 36,
              height: 22,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFFFF),
                border: Border.all(color: const Color(0xFFB5B5B5)),
                borderRadius: BorderRadius.circular(4),
              ),
              child: showMixed
                  ? Center(
                      child: Text(
                        '—',
                        style: MacosTheme.of(context).typography.caption2
                            .copyWith(color: MacosColors.secondaryLabelColor),
                      ),
                    )
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        color: swatch,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A titled inspector section with a subtle top divider (when [divider] is
/// true).
class InspectorSection extends StatelessWidget {
  const InspectorSection({
    super.key,
    required this.title,
    required this.child,
    this.divider = true,
    this.trailing,
  });

  final String title;
  final Widget child;
  final bool divider;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final titleStyle = MacosTheme.of(context).typography.caption1
        .copyWith(fontWeight: FontWeight.w600);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (divider) ...[
          const SizedBox(height: 10),
          const ColoredBox(
            color: Color(0xFFDCDCDC),
            child: SizedBox(height: 1),
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Expanded(child: Text(title, style: titleStyle)),
            ?trailing,
          ],
        ),
        const SizedBox(height: 6),
        child,
      ],
    );
  }
}

/// A compact caption-labelled wrapper placed under a numeric field.
class InspectorCaptionedField extends StatelessWidget {
  const InspectorCaptionedField({
    super.key,
    required this.label,
    required this.field,
  });

  final String label;
  final Widget field;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field,
        const SizedBox(height: 2),
        Text(
          label,
          textAlign: TextAlign.center,
          style: MacosTheme.of(context).typography.caption2
              .copyWith(color: MacosColors.secondaryLabelColor),
        ),
      ],
    );
  }
}

/// A compact flat Keynote-style button used inside inspector panels.
class PanelButton extends StatelessWidget {
  const PanelButton({
    super.key,
    required this.child,
    required this.onPressed,
    this.active = false,
    this.tooltip,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
  });

  final Widget child;
  final VoidCallback? onPressed;
  final bool active;
  final String? tooltip;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final bg = active ? FreenoteTheme.selectionAccent : const Color(0xFFFFFFFF);
    final fg = active
        ? const Color(0xFFFFFFFF)
        : enabled
        ? const Color(0xFF1E1E1E)
        : const Color(0xFF9E9E9E);
    Widget box = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onPressed,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: enabled ? bg : const Color(0xFFF0F0F0),
          border: Border.all(
            color: active
                ? FreenoteTheme.selectionAccent
                : const Color(0xFFC8C8C8),
          ),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Padding(
          padding: padding,
          child: DefaultTextStyle(
            style: MacosTheme.of(context).typography.caption1
                .copyWith(color: fg),
            child: IconTheme(
              data: IconThemeData(size: 14, color: fg),
              child: Center(child: child),
            ),
          ),
        ),
      ),
    );
    if (tooltip != null) {
      box = MacosTooltip(message: tooltip!, child: box);
    }
    return box;
  }
}
