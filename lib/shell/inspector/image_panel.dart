import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ImageInfo;
import 'package:freenote_core/freenote_core.dart' as core;
import 'package:macos_ui/macos_ui.dart';

import '../../app/app_state.dart';
import '../../app/editor_flush.dart';
import '../../app/icons.dart';
import '../../app/scope.dart';
import '../../canvas/geometry_math.dart';
import '../../canvas/shape_geometry.dart';
import '../../document/document_session.dart';
import '../../document/image_import.dart';
import '../../document/object_commands.dart';
import '../../document/selection.dart';
import 'fields.dart';

/// Cache of decoded pixel dimensions keyed by media id + byte length (or
/// base64 length for inline images), so rebuilds do not re-inspect.
final Map<String, ImageInfo> _imageInfoCache = {};

/// The Format > Image tab: mask preset popup, non-destructive crop mode
/// toggle, Reset Crop, accessibility description, and source pixel dimensions.
class ImagePanel extends StatefulWidget {
  const ImagePanel({super.key, required this.session});

  final DocumentSession session;

  @override
  State<ImagePanel> createState() => _ImagePanelState();
}

class _ImagePanelState extends State<ImagePanel> {
  static const _maskPresets = <(String, String)>[
    ('rectangle', 'Rectangle'),
    ('rounded_rectangle', 'Rounded Rectangle'),
    ('ellipse', 'Ellipse'),
    ('triangle', 'Triangle'),
    ('star', 'Star'),
  ];

  late final TextEditingController _descController = TextEditingController();
  late final FocusNode _descFocus = FocusNode(onKeyEvent: _onDescKey);
  late final String _flushKey = 'image_desc_${identityHashCode(this)}';
  EditorFlush? _editors;
  AppState? _app;
  bool _descDirty = false;
  core.ObjectId? _descObjectId;

  String? _infoKey;
  ImageInfo? _info;

  @override
  void initState() {
    super.initState();
    _descFocus.addListener(_onDescFocus);
    _syncSelectionData();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = context.getInheritedWidgetOfExactType<FreenoteScope>();
    _app = scope?.notifier;
    final editors = _app?.editors;
    if (!identical(_editors, editors)) {
      _editors?.unregister(_flushKey, ifCurrent: _flushDescription);
      _editors = editors;
      if (_descFocus.hasFocus) {
        _editors?.register(_flushKey, _flushDescription);
      }
    }
  }

  @override
  void didUpdateWidget(ImagePanel old) {
    super.didUpdateWidget(old);
    _syncSelectionData();
  }

  @override
  void dispose() {
    _editors?.unregister(_flushKey, ifCurrent: _flushDescription);
    _descFocus.removeListener(_onDescFocus);
    // Unmounting without a blur (e.g. switching inspector tabs): commit the
    // typed description once the tree is unlocked.
    final id = _descObjectId;
    if (_descDirty && id != null) {
      _commitDescriptionLater(id, _descController.text);
    }
    _descDirty = false;
    _descFocus.dispose();
    _descController.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------- selection

  List<core.ObjectLocation> _selectedImages() {
    final sel = widget.session.selection;
    if (sel is! ObjectSelection || sel.objects.isEmpty) return const [];
    final p = widget.session.presentation;
    return [
      for (final id in sel.objects)
        if (core.locateObject(p, id) case final loc?
            when loc.slide?.id == sel.slide &&
                loc.object.object is core.ImageObject)
          loc,
    ];
  }

  static bool _isLocked(core.ObjectLocation l) =>
      l.object.object.locked || l.ancestors.any((a) => a.object.locked);

  void _syncSelectionData() {
    final images = _selectedImages();
    final single = images.length == 1 ? images.single : null;
    final id = single?.object.id;
    final obj = single?.object.object as core.ImageObject?;

    // Sync description text field when not actively editing or when target changed.
    final wantText = obj?.description ?? '';
    if (id != _descObjectId || !_descFocus.hasFocus) {
      if (id != _descObjectId && _descDirty && _descObjectId != null) {
        // Runs from didUpdateWidget (during build): write afterwards.
        _commitDescriptionLater(_descObjectId!, _descController.text);
      }
      _descObjectId = id;
      _descDirty = false;
      if (_descController.text != wantText) {
        _descController.value = TextEditingValue(
          text: wantText,
          selection: TextSelection.collapsed(offset: wantText.length),
        );
      }
    }

    // Load cached pixel dimensions for a single image.
    if (obj == null) {
      _infoKey = null;
      _info = null;
      return;
    }
    final (key, bytes) = _resourceBytes(obj.resource);
    if (key == _infoKey) return;
    _infoKey = key;
    if (key == null || bytes == null) {
      _info = null;
      return;
    }
    final cached = _imageInfoCache[key];
    if (cached != null) {
      _info = cached;
      return;
    }
    _info = null;
    inspectImage(bytes)
        .then((info) {
          _imageInfoCache[key] = info;
          if (mounted && _infoKey == key) {
            setState(() => _info = info);
          }
        })
        .catchError((_) {});
  }

  (String?, Uint8List?) _resourceBytes(core.Resource r) {
    switch (r) {
      case core.IndirectResource(:final identifier):
        final bytes = widget.session.media[identifier];
        if (bytes == null) return (null, null);
        return ('indirect:$identifier:${bytes.length}', bytes);
      case core.Base64Resource(:final data):
        try {
          final bytes = base64Decode(data);
          return ('base64:${data.length}:${data.hashCode}', bytes);
        } on Object {
          return (null, null);
        }
    }
  }

  void _onDescFocus() {
    if (_descFocus.hasFocus) {
      _editors?.register(_flushKey, _flushDescription);
    } else {
      _editors?.unregister(_flushKey, ifCurrent: _flushDescription);
      _flushDescription();
    }
  }

  void _flushDescription() {
    if (!_descDirty) return;
    final id = _descObjectId;
    _descDirty = false;
    if (id != null) {
      _commitDescription(id, _descController.text);
    }
  }

  /// Commits [raw] to [id] in a microtask (never during build or unmount),
  /// unless the session was replaced meanwhile. A gone object is skipped by
  /// [ObjectCommands.setProps].
  void _commitDescriptionLater(core.ObjectId id, String raw) {
    final session = widget.session;
    final app = _app;
    scheduleMicrotask(() {
      if (app != null && !identical(app.session, session)) return;
      _writeDescription(session, id, raw);
    });
  }

  /// Enter commits the description; Shift+Enter inserts a newline.
  KeyEventResult _onDescKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey != LogicalKeyboardKey.enter &&
        e.logicalKey != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    _flushDescription();
    return KeyEventResult.handled;
  }

  void _commitDescription(core.ObjectId id, String raw) =>
      _writeDescription(widget.session, id, raw);

  static void _writeDescription(
    DocumentSession session,
    core.ObjectId id,
    String raw,
  ) {
    final value = raw.isEmpty ? null : raw;
    session.setProps('Change Description', {id}, (so) {
      if (so.object is! core.ImageObject) return const {};
      return {core.Prop.description: value};
    });
  }

  // ------------------------------------------------------------- mutations

  void _setMask(Set<core.ObjectId> editableIds, String? preset) {
    widget.session.setProps('Change Mask', editableIds, (so) {
      if (so.object is! core.ImageObject) return const {};
      if (preset == null) return const {core.Prop.mask: null};
      final params = kShapeDefaults[preset] ?? const <String, double>{};
      return {core.Prop.mask: core.ShapePath(preset, Map.of(params)).toJson()};
    });
  }

  void _resetCrop(core.ObjectLocation loc, AppState? app) {
    if (_isLocked(loc)) return;
    final id = loc.object.id;
    final img = loc.object.object as core.ImageObject;
    final g = repairedSize(img.geometry);
    if (g == null) return;
    final c = img.crop.isValid ? img.crop : core.CropRect.full;
    final fullW = math.max(g.size.width / c.width, kMinObjectSize);
    final info = _info;
    final fullH = info != null && info.width > 0 && info.height > 0
        ? math.max(fullW * (info.height / info.width), kMinObjectSize)
        : math.max(g.size.height / c.height, kMinObjectSize);
    final center = objectCenter(g);
    final nextGeom = core.Geometry(
      position: (x: center.dx - fullW / 2, y: center.dy - fullH / 2),
      size: (width: fullW, height: fullH),
      rotation: g.rotation,
      flipHorizontal: g.flipHorizontal,
      flipVertical: g.flipVertical,
      positionUnknown: g.positionUnknown,
      sizeUnknown: g.sizeUnknown,
      unknown: g.unknown,
    );
    app?.setCropObject(null);
    widget.session.setPropsAndGeometry('Reset Crop', id, const {
      core.Prop.crop: null,
    }, geometry: nextGeom);
  }

  @override
  Widget build(BuildContext context) {
    final app = context
        .dependOnInheritedWidgetOfExactType<FreenoteScope>()
        ?.notifier;
    final images = _selectedImages();
    final editableIds = {
      for (final l in images)
        if (!_isLocked(l)) l.object.id,
    };
    final canEdit = editableIds.isNotEmpty;
    final single = images.length == 1 ? images.single : null;
    final singleUnlocked = single != null && !_isLocked(single);
    final singleImage = single?.object.object as core.ImageObject?;

    // Determine mask selection ('none' sentinel for null mask).
    String? maskValue;
    var maskMixed = false;
    if (images.isNotEmpty) {
      final masks = [
        for (final l in images)
          (l.object.object as core.ImageObject).mask?.preset ?? 'none',
      ];
      final first = masks.first;
      if (masks.every((m) => m == first)) {
        maskValue = first;
      } else {
        maskMixed = true;
      }
    }
    final isKnownMask =
        maskValue == null ||
        maskValue == 'none' ||
        _maskPresets.any((e) => e.$1 == maskValue);

    final isCropping =
        single != null && app != null && app.cropObject == single.object.id;
    final canCrop = singleUnlocked && (app == null || app.canCropSelection);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InspectorSection(
            title: 'Mask',
            divider: false,
            child: Align(
              alignment: Alignment.centerLeft,
              child: MacosPopupButton<String>(
                key: const Key('image_mask'),
                value: maskMixed ? null : maskValue,
                hint: const Text('Mixed'),
                onChanged: canEdit
                    ? (v) => v == null
                          ? null
                          : _setMask(editableIds, v == 'none' ? null : v)
                    : null,
                items: [
                  const MacosPopupMenuItem(value: 'none', child: Text('None')),
                  for (final (preset, label) in _maskPresets)
                    MacosPopupMenuItem(
                      value: preset,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 180),
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  if (!isKnownMask)
                    MacosPopupMenuItem(
                      value: maskValue,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 180),
                        child: Text(
                          maskValue,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          InspectorSection(
            title: 'Crop',
            child: Row(
              children: [
                Expanded(
                  child: PanelButton(
                    key: const Key('image_edit_crop'),
                    active: isCropping,
                    onPressed: canCrop
                        ? () => app?.setCropObject(
                            isCropping ? null : single.object.id,
                          )
                        : null,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(FreenoteIcons.crop),
                        SizedBox(width: 4),
                        Text('Edit Crop'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                PanelButton(
                  key: const Key('image_reset_crop'),
                  onPressed: singleUnlocked
                      ? () => _resetCrop(single, app)
                      : null,
                  child: const Text('Reset'),
                ),
              ],
            ),
          ),
          if (singleImage != null)
            InspectorSection(
              title: 'Description',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MacosTextField(
                    key: const Key('image_description'),
                    controller: _descController,
                    focusNode: _descFocus,
                    enabled: singleUnlocked,
                    placeholder: 'Accessibility description',
                    maxLines: 3,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 5,
                    ),
                    style: MacosTheme.of(context).typography.caption1,
                    onChanged: (_) => _descDirty = true,
                    onSubmitted: (v) {
                      _descDirty = false;
                      _commitDescription(single!.object.id, v);
                    },
                  ),
                  if (_info case final info?) ...[
                    const SizedBox(height: 8),
                    Text(
                      '${info.width} × ${info.height} px',
                      key: const Key('image_dimensions'),
                      style: MacosTheme.of(context).typography.caption2
                          .copyWith(color: MacosColors.secondaryLabelColor),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
