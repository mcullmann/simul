import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'livekit_media.dart';

/// Ton eines Anrufs. Die Oberfläche kennt nur diese Schnittstelle, nicht
/// LiveKit. Tests ersetzen sie durch eine Attrappe.
abstract interface class CallMedia {
  /// Fragt, wo nötig, nach dem Mikrofon. `false` heißt: verweigert.
  Future<bool> requestMicrophone();

  /// Was sich als Mikrofon und Lautsprecher auswählen lässt. Leer, wo das
  /// System selbst entscheidet.
  Future<AudioDevices> audioDevices();

  /// Verbindet mit dem Medienserver. `key` ist der eigene Medienschlüssel.
  Future<CallConnection> connect({
    required String url,
    required String token,
    required String identity,
    required Uint8List key,
    required int keyIndex,
  });
}

/// Ein Mikrofon oder Lautsprecher.
class AudioDevice {
  const AudioDevice(this.id, this.label);

  final String id;
  final String label;
}

class AudioDevices {
  const AudioDevices({this.inputs = const [], this.outputs = const []});

  final List<AudioDevice> inputs;
  final List<AudioDevice> outputs;

  bool get isEmpty => inputs.isEmpty && outputs.isEmpty;
}

/// Der Ton lässt sich aus einem Grund nicht aufbauen, den der Nutzer kennen
/// sollte. Der Text ist für die Anzeige gedacht.
class CallMediaException implements Exception {
  const CallMediaException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Eine bestehende Verbindung zum Medienserver.
abstract interface class CallConnection {
  /// Hinterlegt den Medienschlüssel eines Teilnehmers. Beim eigenen wird ab
  /// jetzt mit diesem Schlüssel verschlüsselt.
  Future<void> setKey(String identity, int index, Uint8List key);

  Future<void> setMicrophone(bool enabled);

  /// Wechselt das Mikrofon. `null` heißt: wie im System. Fehlt das Gerät,
  /// gilt ebenfalls das System.
  Future<void> selectMicrophone(String? id);

  /// Wechselt den Lautsprecher, sonst wie [selectMicrophone].
  Future<void> selectSpeaker(String? id);

  /// Wird fertig, wenn die Verbindung von außen endet.
  Future<void> get closed;

  Future<void> close();
}

final callMediaProvider = Provider<CallMedia>(
  (ref) => const LiveKitCallMedia(),
);
