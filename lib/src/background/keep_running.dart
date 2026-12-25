import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../call/call_controller.dart';
import '../notify/notifier.dart';
import '../settings/settings.dart';
import 'app_window.dart';

/// Lässt Simul nach dem Schließen des Fensters weiterlaufen und hält es dabei
/// wach.
final keepRunningProvider = Provider<void>((ref) {
  final window = ref.watch(appWindowProvider);
  if (!window.supported) return;

  final pump = _HiddenFrames();
  WidgetsBinding.instance.addObserver(pump);
  ref.onDispose(() {
    WidgetsBinding.instance.removeObserver(pump);
    pump.stop();
  });

  Future<void> onHidden() async {
    final settings = ref.read(settingsProvider);
    if (settings.keepRunningTold) return;
    await ref
        .read(settingsProvider.notifier)
        .change(settings.copyWith(keepRunningTold: true));
    await ref
        .read(systemNotifierProvider)
        .show(
          roomId: '',
          title: 'Simul läuft weiter',
          body:
              'Nachrichten und Anrufe kommen weiter an. Ganz beenden '
              'kannst du Simul im Menü über den Chats.',
        );
  }

  Future<void> apply() async {
    await ref.read(settingsProvider.notifier).loaded;
    if (!ref.mounted) return;
    await window.setKeepRunning(
      ref.read(settingsProvider).keepRunning,
      onHidden: () => unawaited(onHidden()),
      onOpenRoom: ref.read(openNotificationProvider),
    );
  }

  ref.listen(
    settingsProvider.select((s) => s.keepRunning),
    (_, _) => unawaited(apply()),
    fireImmediately: true,
  );
  ref.listen(
    callProvider.select((call) => call != null),
    (_, inCall) => unawaited(window.setInCall(inCall)),
  );
});

/// Ohne sichtbares Fenster zeichnet Flutter nicht mehr, und damit bliebe auch
/// alles stehen, was am Aufbau der Oberfläche hängt: Ein Anruf käme an, aber
/// es klingelte nicht. Deshalb gibt es dann ein Bild je Sekunde.
class _HiddenFrames with WidgetsBindingObserver {
  _HiddenFrames() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null) didChangeAppLifecycleState(state);
  }

  Timer? _timer;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive) {
      stop();
      return;
    }
    _timer ??= Timer.periodic(
      const Duration(seconds: 1),
      (_) => SchedulerBinding.instance.scheduleForcedFrame(),
    );
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
