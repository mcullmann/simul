import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus_platform_interface/connectivity_plus_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:permission_handler/permission_handler.dart';

import 'call_media.dart';

/// Ton über LiveKit, Ende-zu-Ende verschlüsselt mit einem Schlüssel je Gerät.
class LiveKitCallMedia implements CallMedia {
  const LiveKitCallMedia();

  @override
  Future<bool> requestMicrophone() async {
    // Auf dem Desktop fragt das System selbst oder gar nicht.
    final mobile =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (kIsWeb || !mobile) return true;
    return (await Permission.microphone.request()).isGranted;
  }

  @override
  Future<AudioDevices> audioDevices() async {
    // Ohne Tondienst stürzt WebRTC beim Abfragen ab.
    if (!_hasAudioSystem()) return const AudioDevices();
    List<AudioDevice> named(List<lk.MediaDevice> devices) => [
      for (final d in devices)
        if (d.deviceId.isNotEmpty)
          AudioDevice(d.deviceId, d.label.isEmpty ? d.deviceId : d.label),
    ];
    return AudioDevices(
      inputs: _canSelectInput
          ? named(await lk.Hardware.instance.audioInputs())
          : const [],
      outputs: _canSelectOutput
          ? named(await lk.Hardware.instance.audioOutputs())
          : const [],
    );
  }

  @override
  Future<CallConnection> connect({
    required String url,
    required String token,
    required String identity,
    required Uint8List key,
    required int keyIndex,
  }) async {
    if (!_hasAudioSystem()) {
      throw const CallMediaException(
        'Auf diesem Rechner gibt es kein Tongerät',
      );
    }
    _TolerantConnectivity.install();
    // Werte wie bei Element Call, damit beide Seiten gleich rechnen.
    final keys = await lk.BaseKeyProvider.create(
      sharedKey: false,
      ratchetWindowSize: 10,
      keyRingSize: 256,
    );
    await keys.setRawKey(key, participantId: identity, keyIndex: keyIndex);
    final room = lk.Room(
      roomOptions: lk.RoomOptions(
        encryption: lk.E2EEOptions(keyProvider: keys),
      ),
    );
    try {
      await room.connect(url, token);
    } catch (_) {
      await room.dispose();
      rethrow;
    }
    return _LiveKitConnection(room, keys, identity);
  }
}

/// Auf dem Handy bestimmt das System das Mikrofon, auf dem iPhone auch den
/// Lautsprecher.
bool get _canSelectInput =>
    !kIsWeb &&
    defaultTargetPlatform != TargetPlatform.android &&
    defaultTargetPlatform != TargetPlatform.iOS;

bool get _canSelectOutput =>
    !kIsWeb && defaultTargetPlatform != TargetPlatform.iOS;

/// Unter Linux beendet WebRTC die ganze App, wenn es weder ein Tongerät noch
/// einen Tondienst (PulseAudio, PipeWire) findet. Deshalb vorher nachsehen.
bool _hasAudioSystem() {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.linux) return true;
  bool exists(String path) =>
      FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;
  final env = Platform.environment;
  if ((env['PULSE_SERVER'] ?? '').isNotEmpty) return true;
  final runtime = env['XDG_RUNTIME_DIR'];
  if (runtime != null &&
      (exists('$runtime/pulse/native') || exists('$runtime/pipewire-0'))) {
    return true;
  }
  try {
    return Directory('/dev/snd').listSync().isNotEmpty;
  } on FileSystemException {
    return false;
  }
}

class _LiveKitConnection implements CallConnection {
  _LiveKitConnection(this._room, this._keys, this._identity) {
    _listener = _room.createListener()
      ..on<lk.RoomDisconnectedEvent>((_) {
        if (!_closed.isCompleted) _closed.complete();
      });
  }

  final lk.Room _room;
  final lk.BaseKeyProvider _keys;
  final String _identity;
  late final lk.EventsListener<lk.RoomEvent> _listener;
  final _closed = Completer<void>();
  bool _closing = false;

  @override
  Future<void> get closed => _closed.future;

  @override
  Future<void> setKey(String identity, int index, Uint8List key) async {
    await _keys.setRawKey(key, participantId: identity, keyIndex: index);
    // Welcher Schlüssel eines anderen gilt, steht in jedem seiner Pakete.
    // Beim eigenen muss der Umstieg ausdrücklich erfolgen.
    if (identity == _identity) {
      await _room.e2eeManager?.setKeyIndex(
        index,
        participantIdentity: identity,
      );
    }
  }

  @override
  Future<void> setMicrophone(bool enabled) async {
    await _room.localParticipant?.setMicrophoneEnabled(enabled);
  }

  @override
  Future<void> selectMicrophone(String? id) async {
    if (!_canSelectInput) return;
    final device = _find(await lk.Hardware.instance.audioInputs(), id);
    if (device == null) return;
    await _room.setAudioInputDevice(device);
    final track = _room.localParticipant
        ?.getTrackPublicationBySource(lk.TrackSource.microphone)
        ?.track;
    // Sonst käme nach dem nächsten Stummschalten das alte Gerät zurück.
    if (track is lk.LocalAudioTrack) await track.setDeviceId(device.deviceId);
  }

  @override
  Future<void> selectSpeaker(String? id) async {
    if (!_canSelectOutput) return;
    final device = _find(await lk.Hardware.instance.audioOutputs(), id);
    if (device != null) await _room.setAudioOutputDevice(device);
  }

  /// Das gewünschte Gerät, sonst das erste: Das ist die Vorgabe des Systems.
  static lk.MediaDevice? _find(List<lk.MediaDevice> devices, String? id) =>
      devices.where((d) => d.deviceId == id).firstOrNull ?? devices.firstOrNull;

  @override
  Future<void> close() async {
    if (_closing) return;
    _closing = true;
    await _listener.dispose();
    await _room.disconnect();
    await _room.dispose();
  }
}

/// LiveKit fragt vor dem Verbinden nach der Art des Netzes. Unter Linux geht
/// das nur mit NetworkManager; fehlt er, scheiterte sonst jeder Anruf. Dann
/// gilt das Netz einfach als vorhanden.
class _TolerantConnectivity extends ConnectivityPlatform {
  _TolerantConnectivity(this._inner);

  final ConnectivityPlatform _inner;
  bool _unavailable = false;

  static void install() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.linux) return;
    final current = ConnectivityPlatform.instance;
    if (current is _TolerantConnectivity) return;
    ConnectivityPlatform.instance = _TolerantConnectivity(current);
  }

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async {
    if (_unavailable) return const [ConnectivityResult.other];
    try {
      // Ohne erreichbaren System-Bus wirft die Abfrage ihren Fehler an einer
      // Stelle, an der ihn niemand fangen kann. Deshalb vorher anklopfen.
      final bus = await Socket.connect(
        InternetAddress(
          '/var/run/dbus/system_bus_socket',
          type: InternetAddressType.unix,
        ),
        0,
        timeout: const Duration(seconds: 2),
      );
      bus.destroy();
      return await _inner.checkConnectivity();
    } catch (_) {
      _unavailable = true;
      return const [ConnectivityResult.other];
    }
  }

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => _unavailable
      ? const Stream.empty()
      : _inner.onConnectivityChanged.handleError((Object _) {});
}
