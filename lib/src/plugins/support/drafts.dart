import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Hebt Angefangenes auf, wenn jemand eine Seite ohne Speichern verlässt oder
/// Simul währenddessen schließt.
mixin KeepsDraft<T extends StatefulWidget> on State<T> {
  Timer? _keep;
  bool _changed = false;

  /// Gespeichert oder verworfen, es gibt nichts mehr aufzuheben.
  bool isDone = false;

  /// Legt den jetzigen Stand ab.
  void keepDraft();

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _changed = true;
    _keep?.cancel();
    _keep = Timer(const Duration(seconds: 2), _run);
  }

  void _run() {
    if (!_changed || isDone) return;
    _changed = false;
    keepDraft();
  }

  /// In `dispose` aufrufen, bevor Textfelder verschwinden.
  void closeDraft() {
    _keep?.cancel();
    _run();
  }
}
