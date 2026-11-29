import 'package:flutter/foundation.dart';

import '../document/document_session.dart';
import '../shell/notes/notes_controller.dart';

enum InspectorMode { format, animate, document }

/// Which panels of the document window are showing.
final class PanelState {
  const PanelState({
    this.navigator = true,
    this.inspector = true,
    this.notes = false,
    this.toolbar = true,
    this.mode = InspectorMode.format,
  });

  final bool navigator, inspector, notes, toolbar;
  final InspectorMode mode;

  PanelState copyWith({
    bool? navigator,
    bool? inspector,
    bool? notes,
    bool? toolbar,
    InspectorMode? mode,
  }) => PanelState(
    navigator: navigator ?? this.navigator,
    inspector: inspector ?? this.inspector,
    notes: notes ?? this.notes,
    toolbar: toolbar ?? this.toolbar,
    mode: mode ?? this.mode,
  );
}

/// How the canvas is scaled: to fit the viewport, or a fixed scale.
sealed class CanvasZoom {
  const CanvasZoom();
}

final class ZoomFit extends CanvasZoom {
  const ZoomFit();

  @override
  bool operator ==(Object other) => other is ZoomFit;

  @override
  int get hashCode => (ZoomFit).hashCode;
}

final class ZoomPercent extends CanvasZoom {
  const ZoomPercent(this.scale);

  final double scale;

  @override
  bool operator ==(Object other) =>
      other is ZoomPercent && other.scale == scale;

  @override
  int get hashCode => scale.hashCode;
}

const kZoomLevels = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0, 4.0];

/// Window-level state: the open document, panels and zoom. Notifies when any
/// of them, or the session itself, changes.
final class AppState extends ChangeNotifier {
  AppState({DocumentSession? session}) {
    _session = session;
    _session?.addListener(notifyListeners);
  }

  @visibleForTesting
  AppState.forTest(DocumentSession? session) : this(session: session);

  DocumentSession? _session;
  PanelState _panels = const PanelState();
  CanvasZoom _zoom = const ZoomFit();
  double _fitScale = 1.0;
  final NotesController notes = NotesController();

  DocumentSession? get session => _session;
  PanelState get panels => _panels;
  CanvasZoom get zoom => _zoom;
  set zoom(CanvasZoom z) {
    if (z == _zoom) return;
    _zoom = z;
    notifyListeners();
  }

  /// The viewport's current fit scale; 1.0 until the canvas reports one.
  double get fitScale => _fitScale;
  set fitScale(double v) {
    if (v == _fitScale) return;
    _fitScale = v;
    notifyListeners();
  }

  void setPanels(PanelState p) {
    _panels = p;
    notifyListeners();
  }

  /// Swaps in [next] (or none), disposing the previous session and resetting
  /// zoom to fit.
  void replaceSession(DocumentSession? next) {
    final old = _session;
    old?.removeListener(notifyListeners);
    _session = next;
    next?.addListener(notifyListeners);
    _zoom = const ZoomFit();
    notifyListeners();
    old?.dispose();
  }

  // Flow methods. Tasks 11-13 replace these stubs with the real
  // dialog/IO/autosave flows.

  Future<void> newDocument() async =>
      replaceSession(DocumentSession.untitled());
  Future<void> open() async {}
  Future<void> openPath(String path) async {}
  Future<void> close() async {}
  Future<void> save() async {}
  Future<void> saveAs() async {}
  Future<void> duplicate() async {}

  @override
  void dispose() {
    _session?.removeListener(notifyListeners);
    super.dispose();
  }
}
