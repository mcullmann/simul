import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Ein Programm auf diesem Rechner, das gerade Ton ausgibt.
@immutable
class SoundApp {
  const SoundApp(this.id, this.name, {this.volume = 1, this.muted = false});

  final String id;
  final String name;

  /// 1 ist die volle Lautstärke.
  final double volume;
  final bool muted;
}

/// Wessen Ton beim Teilen mitgeht. Der Anruf selbst gehört nie dazu.
@immutable
class SharedSound {
  const SharedSound.everything() : everything = true, apps = const {};
  const SharedSound.only(this.apps) : everything = false;

  final bool everything;

  /// Kennungen aus [SoundApp.id].
  final Set<String> apps;

  @override
  bool operator ==(Object other) =>
      other is SharedSound &&
      other.everything == everything &&
      setEquals(other.apps, apps);

  @override
  int get hashCode => Object.hash(everything, Object.hashAllUnordered(apps));
}

/// Die Lautstärken der Programme auf diesem Rechner. Tests ersetzen das durch
/// eine Attrappe.
abstract interface class SoundMixer {
  /// Ob sich andere Programme regeln lassen.
  bool get available;

  /// Ob sich beim Teilen einzelne Programme auswählen lassen.
  bool get canChooseShared;

  /// Was gerade zu hören ist, Simul selbst ausgenommen. Leer auch dann, wenn
  /// der Tondienst nicht antwortet.
  Future<List<SoundApp>> apps();

  Future<void> setVolume(String id, double volume);
  Future<void> setMuted(String id, bool muted);

  /// Bereitet das Teilen vor. Danach muss die Aufnahme beginnen und
  /// [attachShare] bestätigen, dass sie nur das Gewählte hört.
  Future<bool> startShare(SharedSound sound);
  Future<bool> attachShare();

  /// Ändert die Auswahl, während schon geteilt wird.
  Future<void> updateShare(SharedSound sound);
  Future<void> stopShare();
}

class NativeSoundMixer implements SoundMixer {
  const NativeSoundMixer();

  static const _channel = MethodChannel('app.simul/sound');

  static bool get _linux =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

  @override
  bool get available =>
      _linux || !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  @override
  bool get canChooseShared => _linux;

  @override
  Future<List<SoundApp>> apps() async {
    if (!available) return const [];
    // Beim ersten Mal muss sich der Tondienst erst melden.
    for (var attempt = 0; attempt < 20; attempt++) {
      final List<Object?>? list;
      try {
        list = await _channel.invokeListMethod<Object?>('apps');
      } on PlatformException {
        return const [];
      } on MissingPluginException {
        return const [];
      }
      if (list != null) return [for (final item in list) ?_read(item)];
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return const [];
  }

  static SoundApp? _read(Object? item) => switch (item) {
    {
      'id': final String id,
      'name': final String name,
      'volume': final double volume,
      'muted': final bool muted,
    } =>
      SoundApp(id, name, volume: volume, muted: muted),
    _ => null,
  };

  Future<void> _tell(String method, [Map<String, Object?>? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on PlatformException {
      // Das Programm ist weg oder der Tondienst antwortet nicht.
    } on MissingPluginException {
      // Auf diesem System gibt es nichts zu regeln.
    }
  }

  @override
  Future<void> setVolume(String id, double volume) =>
      _tell('setVolume', {'id': id, 'volume': volume});

  @override
  Future<void> setMuted(String id, bool muted) =>
      _tell('setMuted', {'id': id, 'muted': muted});

  Future<bool> _wait(String method) async {
    for (var attempt = 0; attempt < 60; attempt++) {
      try {
        if (await _channel.invokeMethod<bool>(method) ?? false) return true;
      } on PlatformException {
        return false;
      } on MissingPluginException {
        return false;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return false;
  }

  @override
  Future<bool> startShare(SharedSound sound) async {
    if (!canChooseShared) return false;
    await apps();
    await updateShare(sound);
    return _wait('shareReady');
  }

  @override
  Future<bool> attachShare() => _wait('shareAttached');

  @override
  Future<void> updateShare(SharedSound sound) => _tell('startShare', {
    'everything': sound.everything,
    'ids': sound.apps.toList(),
  });

  @override
  Future<void> stopShare() async {
    if (canChooseShared) await _tell('stopShare');
  }
}

final soundMixerProvider = Provider<SoundMixer>(
  (ref) => const NativeSoundMixer(),
);

/// Die Programme mit Ton, jede Sekunde neu, solange jemand hinsieht.
final soundAppsProvider = StreamProvider.autoDispose<List<SoundApp>>((ref) {
  final mixer = ref.watch(soundMixerProvider);
  final updates = StreamController<List<SoundApp>>();
  Future<void> look() async {
    final apps = mixer.available ? await mixer.apps() : const <SoundApp>[];
    if (!updates.isClosed) updates.add(apps);
  }

  look();
  final timer = Timer.periodic(const Duration(seconds: 1), (_) => look());
  ref.onDispose(() {
    timer.cancel();
    updates.close();
  });
  return updates.stream;
});
