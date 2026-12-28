import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../sound/sound_mixer.dart';
import 'livekit_media.dart';

/// Ton und Bild eines Anrufs. Die Oberfläche kennt nur diese Schnittstelle, nicht
/// LiveKit. Tests ersetzen sie durch eine Attrappe.
abstract interface class CallMedia {
  /// Fragt, wo nötig, nach dem Mikrofon. `false` heißt: verweigert.
  Future<bool> requestMicrophone();

  /// Fragt, wo nötig, nach der Kamera. `false` heißt: verweigert.
  Future<bool> requestCamera();

  /// Ob sich auf diesem Gerät der Bildschirm teilen lässt.
  bool get canShareScreen;

  /// Ob beim Teilen auch der Ton des Computers mitgehen kann.
  bool get canShareAudio;

  /// Was sich teilen lässt, laufend aktuell, solange jemand zuhört. Bleibt die
  /// Liste leer, fragt das System beim Teilen selbst (Wayland).
  Stream<List<ScreenSource>> screenSources();

  /// Was sich als Mikrofon, Lautsprecher und Kamera auswählen lässt. Leer, wo das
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

/// Ein Mikrofon, ein Lautsprecher oder eine Kamera.
class AudioDevice {
  const AudioDevice(this.id, this.label);

  final String id;
  final String label;
}

class AudioDevices {
  const AudioDevices({
    this.inputs = const [],
    this.outputs = const [],
    this.cameras = const [],
  });

  final List<AudioDevice> inputs;
  final List<AudioDevice> outputs;
  final List<AudioDevice> cameras;

  bool get isEmpty => inputs.isEmpty && outputs.isEmpty && cameras.isEmpty;
}

/// Ein Bildschirm oder ein Fenster, das sich teilen lässt.
class ScreenSource {
  const ScreenSource(this.id, this.name, {this.window = false, this.thumbnail});

  final String id;
  final String name;

  /// Ein einzelnes Fenster, kein ganzer Bildschirm.
  final bool window;

  /// Kleines Vorschaubild, fertig kodiert.
  final Uint8List? thumbnail;
}

/// Worauf es beim Teilen ankommt.
enum ScreenQuality {
  /// Jede Ecke scharf, wenige Bilder je Sekunde.
  text,

  /// Ausgewogen, 30 Bilder je Sekunde.
  video,

  /// 60 Bilder je Sekunde.
  game,
}

class ScreenShare {
  const ScreenShare({
    this.sourceId,
    this.quality = ScreenQuality.text,
    this.sound,
  });

  /// `null`: der erste Bildschirm, oder das System fragt.
  final String? sourceId;
  final ScreenQuality quality;

  /// Welcher Ton des Computers mitgeht. `null`: keiner.
  final SharedSound? sound;
}

/// Ein laufendes Bild im Anruf: eine Kamera oder ein geteilter Bildschirm.
abstract interface class CallVideo {
  /// Bleibt gleich, solange das Bild läuft.
  String get id;

  /// Matrix-ID des Teilnehmers.
  String get userId;

  bool get own;

  /// Ein geteilter Bildschirm, keine Kamera.
  bool get screen;

  Widget view();
}

/// Was bei einem Teilnehmer gerade zu hören ist.
@immutable
class CallPerson {
  const CallPerson({this.muted = false, this.speaking = false});

  final bool muted;
  final bool speaking;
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

  Future<void> setCamera(bool enabled);

  /// Teilt einen Bildschirm oder ein Fenster. `null` hört damit auf.
  Future<void> setScreenShare(ScreenShare? share);

  /// Lautstärke der anderen, 0 bis 2. Gilt auch für alle, die noch kommen.
  Future<void> setVolume(double volume);

  /// Lautstärke eines Einzelnen, 0 bis 2. Sie kommt zu [setVolume] dazu.
  Future<void> setPersonVolume(String userId, double volume);

  /// Alle laufenden Bilder, die eigenen eingeschlossen, bei jeder Änderung.
  Stream<List<CallVideo>> get videos;

  /// Alle Teilnehmer nach Matrix-ID, man selbst eingeschlossen, bei jeder
  /// Änderung.
  Stream<Map<String, CallPerson>> get people;

  /// Wechselt die Kamera, sonst wie [selectMicrophone].
  Future<void> selectCamera(String? id);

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
  (ref) => LiveKitCallMedia(ref.watch(soundMixerProvider)),
);
