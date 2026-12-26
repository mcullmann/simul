import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../background/app_window.dart';
import '../meeting/meetings.dart';
import '../settings/settings.dart';
import 'device_unlock.dart';

/// Nach wie vielen Sekunden im Hintergrund Simul sich sperrt.
const lockChoices = {
  0: 'Sofort',
  60: 'Nach 1 Minute',
  300: 'Nach 5 Minuten',
  3600: 'Nach 1 Stunde',
};

@immutable
class AppLockState {
  const AppLockState({
    required this.locked,
    this.covered = false,
    this.asking = false,
  });

  final bool locked;

  /// Verdeckt, weil Simul gerade nicht vorne ist. Dann soll auch die Übersicht
  /// der offenen Apps nichts zeigen.
  final bool covered;

  /// Das Gerät fragt gerade nach.
  final bool asking;

  AppLockState copyWith({bool? locked, bool? covered, bool? asking}) =>
      AppLockState(
        locked: locked ?? this.locked,
        covered: covered ?? this.covered,
        asking: asking ?? this.asking,
      );
}

/// Sperrt Simul nach dem Start und nach einer Weile im Hintergrund.
class AppLock extends Notifier<AppLockState> with WidgetsBindingObserver {
  DateTime? _awaySince;
  Timer? _timer;

  DeviceUnlock get _device => ref.read(deviceUnlockProvider);
  int? get _after => ref.read(settingsProvider).lockAfter;

  @override
  AppLockState build() {
    if (!ref.watch(deviceUnlockProvider).supported) {
      return const AppLockState(locked: false);
    }
    WidgetsBinding.instance.addObserver(this);
    ref.onDispose(() {
      WidgetsBinding.instance.removeObserver(this);
      _timer?.cancel();
    });
    unawaited(_start());
    // Bis die Einstellungen gelesen sind, bleibt Simul zu.
    return const AppLockState(locked: true);
  }

  Future<void> _start() async {
    await ref.read(settingsProvider.notifier).loaded;
    if (!ref.mounted) return;
    if (_after == null) {
      state = state.copyWith(locked: false);
      return;
    }
    await _device.hideFromRecents(true);
    if (!ref.mounted) return;
    if (ref.read(startedHiddenProvider)) {
      // Niemand sitzt davor. Gefragt wird, wenn das Fenster erscheint.
      _awaySince = _now();
      return;
    }
    await unlock();
  }

  /// Bittet das Gerät um die Entsperrung.
  Future<void> unlock() async {
    if (!state.locked || state.asking) return;
    final result = await _ask('Chats anzeigen');
    if (result == null || result == Unlock.refused) return;
    // Wer die Sperre des Geräts abschalten konnte, kannte sie. Ohne sie käme
    // hier niemand mehr hinein.
    if (result == Unlock.noDeviceLock) await _set(null);
    if (ref.mounted) state = state.copyWith(locked: false, covered: false);
  }

  /// Stellt die Sperre ein oder mit `null` aus. Beides braucht die Entsperrung.
  /// Liefert einen Fehlertext, wenn nichts daraus wurde.
  Future<String?> change(int? after) async {
    if (after == _after) return null;
    switch (await _ask('App-Sperre ändern')) {
      case Unlock.done:
        await _set(after);
        return null;
      case Unlock.noDeviceLock when after == null:
        await _set(null);
        return null;
      case Unlock.noDeviceLock:
        return 'Richte zuerst in den Einstellungen des Geräts eine Sperre ein';
      case Unlock.refused:
        return 'Nicht entsperrt, die App-Sperre bleibt, wie sie war';
      case null:
        return null;
    }
  }

  Future<void> _set(int? after) async {
    final settings = ref.read(settingsProvider);
    await ref
        .read(settingsProvider.notifier)
        .change(settings.copyWith(lockAfter: () => after));
    await _device.hideFromRecents(after != null);
  }

  Future<Unlock?> _ask(String reason) async {
    if (state.asking) return null;
    state = state.copyWith(asking: true);
    try {
      final result = await _device.ask(reason);
      return ref.mounted ? result : null;
    } finally {
      // Die Abfrage selbst schiebt Simul in den Hintergrund.
      _awaySince = null;
      if (ref.mounted) state = state.copyWith(asking: false, covered: false);
    }
  }

  @override
  // ignore: avoid_renaming_method_parameters, `state` heißt hier der Zustand.
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    final after = _after;
    if (after == null || state.asking) return;
    switch (lifecycle) {
      case AppLifecycleState.resumed:
        _timer?.cancel();
        final since = _awaySince;
        _awaySince = null;
        if (since != null) {
          final away = _now().difference(since).inSeconds;
          // Eine zurückgestellte Uhr soll nicht helfen.
          if (away >= after || away < 0) state = state.copyWith(locked: true);
        }
        state = state.copyWith(covered: false);
        // Nicht nach jeder Abfrage: Wer abbricht, bekäme sonst gleich die nächste.
        if (state.locked && since != null) unawaited(unlock());
      case AppLifecycleState.inactive:
        // Am Rechner heißt das nur, dass ein anderes Fenster vorne ist.
        if (_onPhone) state = state.copyWith(covered: true);
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        state = state.copyWith(covered: true, locked: after == 0 ? true : null);
        if (_awaySince != null) return;
        _awaySince = _now();
        _timer?.cancel();
        _timer = Timer(Duration(seconds: after), () {
          if (ref.mounted) state = state.copyWith(locked: true);
        });
      case AppLifecycleState.detached:
        break;
    }
  }

  DateTime _now() => ref.read(clockProvider)();

  bool get _onPhone =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// Die Zurück-Taste soll hinter der Sperre nichts bewegen.
  @override
  Future<bool> didPopRoute() async => state.locked;
}

final appLockProvider = NotifierProvider<AppLock, AppLockState>(AppLock.new);
