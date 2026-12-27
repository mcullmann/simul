import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dock_state.dart';

/// Was dieses System am Bildschirmrand zulässt.
class DockAbilities {
  const DockAbilities({
    this.dock = false,
    this.reserve = false,
    this.framed = false,
    this.wayland = false,
  });

  /// Simul kann sein Fenster selbst an den Rand legen.
  final bool dock;

  /// Andere Fenster können Platz machen.
  final bool reserve;

  /// Das angeheftete Fenster behält seine Titelleiste.
  final bool framed;

  /// Es scheitert an Wayland, das Programmen ihren Platz nicht überlässt.
  final bool wayland;
}

/// Das Fenster am Bildschirmrand. Tests ersetzen es durch eine Attrappe.
/// Alle Breiten in logischen Pixeln.
abstract interface class DockWindow {
  /// Ob es hier überhaupt Fenster gibt, die sich verschieben lassen.
  bool get supported;

  Future<DockAbilities> abilities();

  /// Legt das Fenster in voller Höhe an den Rand. [listWidth] halten andere
  /// Fenster frei, wenn [reserve] gilt. [totalWidth] ist die Breite des
  /// Fensters; ist sie größer, liegt der Rest über den anderen.
  /// Liefert, ob es geklappt hat.
  Future<bool> dock({
    required DockEdge edge,
    required bool reserve,
    required double listWidth,
    required double totalWidth,
  });

  /// Macht wieder ein gewöhnliches Fenster daraus.
  Future<void> undock();

  /// Schließt das Fenster, als hätte man das Kreuz der Titelleiste benutzt.
  Future<void> close();

  /// Ändert die Breite, solange die Maustaste gedrückt ist. Nur dort nötig, wo
  /// das angeheftete Fenster keinen eigenen Rahmen hat.
  Future<void> resize();

  /// Meldet, wohin der Nutzer das Fenster gezogen hat: an welchen Rand oder
  /// mit `null` davon weg, und wie breit es jetzt ist.
  void onMoved(void Function(DockEdge? edge, double width) moved);
}

class NativeDockWindow implements DockWindow {
  const NativeDockWindow();

  static const _channel = MethodChannel('app.simul/dock');

  @override
  bool get supported => Platform.isLinux || Platform.isWindows;

  Future<T?> _call<T>(String method, [Object? value]) async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<T>(method, value);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<DockAbilities> abilities() async {
    final found = await _call<Map<Object?, Object?>>('abilities');
    bool has(String key) => found?[key] == true;
    return DockAbilities(
      dock: has('dock'),
      reserve: has('reserve'),
      framed: has('framed'),
      wayland: has('wayland'),
    );
  }

  @override
  Future<bool> dock({
    required DockEdge edge,
    required bool reserve,
    required double listWidth,
    required double totalWidth,
  }) async =>
      await _call<bool>('dock', {
        'right': edge == DockEdge.right,
        'reserve': reserve,
        'list': listWidth,
        'total': totalWidth,
      }) ??
      false;

  @override
  Future<void> undock() => _call<void>('undock');

  @override
  Future<void> close() => _call<void>('close');

  @override
  Future<void> resize() => _call<void>('resize');

  @override
  void onMoved(void Function(DockEdge? edge, double width) moved) {
    if (!supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'moved') return;
      final value = call.arguments as Map<Object?, Object?>;
      moved(
        DockEdge.values.asNameMap()[value['edge']],
        (value['width']! as num).toDouble(),
      );
    });
  }
}

final dockWindowProvider = Provider<DockWindow>(
  (ref) => const NativeDockWindow(),
);

final dockAbilitiesProvider = FutureProvider<DockAbilities>(
  (ref) => ref.watch(dockWindowProvider).abilities(),
);
