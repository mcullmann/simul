import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'livekit_media.dart';

/// Ton eines Anrufs. Die Oberfläche kennt nur diese Schnittstelle, nicht
/// LiveKit. Tests ersetzen sie durch eine Attrappe.
abstract interface class CallMedia {
  /// Fragt, wo nötig, nach dem Mikrofon. `false` heißt: verweigert.
  Future<bool> requestMicrophone();

  /// Verbindet mit dem Medienserver. `key` ist der eigene Medienschlüssel.
  Future<CallConnection> connect({
    required String url,
    required String token,
    required String identity,
    required Uint8List key,
    required int keyIndex,
  });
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
  /// Hinterlegt den Medienschlüssel eines anderen Teilnehmers.
  Future<void> setKey(String identity, int index, Uint8List key);

  Future<void> setMicrophone(bool enabled);

  /// Wird fertig, wenn die Verbindung von außen endet.
  Future<void> get closed;

  Future<void> close();
}

final callMediaProvider = Provider<CallMedia>(
  (ref) => const LiveKitCallMedia(),
);
