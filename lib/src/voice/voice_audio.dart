import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Fehler beim Aufnehmen oder Abspielen mit einem Text für die Anzeige.
class VoiceException implements Exception {
  const VoiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Nimmt über das Mikrofon auf. Tests ersetzen sie durch eine Attrappe.
abstract interface class VoiceRecorder {
  /// Beginnt die Aufnahme und liefert laufend die Lautstärke von 0 bis 1.
  Future<Stream<double>> start();

  /// Beendet die Aufnahme und liefert den Pfad der Datei. Die Datei gehört
  /// danach dem Aufrufer, der sie mit [discard] löscht.
  Future<String> stop();

  /// Löscht eine fertige Aufnahme.
  Future<void> discard(String path);

  /// Bricht eine laufende Aufnahme ab, löscht sie und gibt das Mikrofon frei.
  Future<void> dispose();
}

/// Spielt eine Sprachnachricht ab.
abstract interface class VoicePlayer {
  /// Lädt die Aufnahme. [mime] ist der Typ, den der Absender nennt.
  Future<void> load(Uint8List bytes, String? mime);

  Future<void> play();

  Future<void> pause();

  Future<void> seek(Duration position);

  Future<void> setSpeed(double speed);

  Stream<Duration> get position;

  /// Die tatsächliche Länge, sobald sie bekannt ist.
  Stream<Duration> get duration;

  /// Meldet sich, wenn die Aufnahme zu Ende gespielt ist.
  Stream<void> get completed;

  /// Hält an und löscht die entschlüsselte Datei.
  Future<void> dispose();
}

/// Ein eigener Ordner, den nur der eigene Benutzer lesen kann.
Future<Directory> _privateDir() async =>
    (await getTemporaryDirectory()).createTemp('simul-voice-');

Future<void> _delete(Directory? dir) async {
  try {
    await dir?.delete(recursive: true);
  } on FileSystemException {
    // Schon weg.
  }
}

/// Lautstärke in dBFS als Wert von 0 bis 1. Unter -50 dB gilt als still.
double levelFromDecibel(double db) =>
    db.isFinite ? ((db + 50) / 50).clamp(0.0, 1.0) : 0;

class SystemVoiceRecorder implements VoiceRecorder {
  final _recorder = AudioRecorder();
  Directory? _dir;

  @override
  Future<Stream<double>> start() async {
    if (!await _recorder.hasPermission()) {
      throw const VoiceException('Simul darf das Mikrofon nicht benutzen');
    }
    // Matrix sieht Opus in Ogg vor. Windows und Apple können das nicht
    // aufnehmen, dort wird es AAC.
    final ogg =
        (Platform.isLinux || Platform.isAndroid) &&
        await _recorder.isEncoderSupported(AudioEncoder.opus);
    final dir = _dir = await _privateDir();
    try {
      await _recorder.start(
        RecordConfig(
          encoder: ogg ? AudioEncoder.opus : AudioEncoder.aacLc,
          bitRate: ogg ? 32000 : 64000,
          sampleRate: 48000,
          numChannels: 1,
        ),
        path: '${dir.path}/aufnahme.${ogg ? 'ogg' : 'm4a'}',
      );
    } catch (e) {
      await _delete(dir);
      _dir = null;
      throw VoiceException(_startError(e));
    }
    return _recorder
        .onAmplitudeChanged(const Duration(milliseconds: 100))
        .map((a) => levelFromDecibel(a.current));
  }

  static String _startError(Object error) {
    final text = error is PlatformException ? '${error.message}' : '$error';
    if (text.contains('No input device')) return 'Kein Mikrofon gefunden';
    if (Platform.isLinux && text.contains('Cannot run')) {
      return 'Zum Aufnehmen fehlen die Pakete ffmpeg und pulseaudio-utils';
    }
    return 'Die Aufnahme lässt sich nicht starten';
  }

  @override
  Future<String> stop() async {
    final path = await _recorder.stop();
    if (path == null || !await File(path).exists()) {
      await _delete(_dir);
      _dir = null;
      throw const VoiceException('Die Aufnahme ist fehlgeschlagen');
    }
    // Die Datei gehört jetzt dem Aufrufer.
    _dir = null;
    return path;
  }

  @override
  Future<void> discard(String path) => _delete(File(path).parent);

  @override
  Future<void> dispose() async {
    try {
      await _recorder.cancel();
    } finally {
      await _recorder.dispose();
      await _delete(_dir);
      _dir = null;
    }
  }
}

class SystemVoicePlayer implements VoicePlayer {
  final _player = AudioPlayer();
  Directory? _dir;

  @override
  Future<void> load(Uint8List bytes, String? mime) async {
    // Nicht alle Plattformen spielen aus dem Speicher. Ein eigener Ordner
    // statt der Zwischenablage des Pakets, damit nichts liegen bleibt.
    final dir = _dir = await _privateDir();
    final file = File('${dir.path}/nachricht.${_extension(mime)}');
    await file.writeAsBytes(bytes, flush: true);
    try {
      await _player.setReleaseMode(ReleaseMode.stop);
      await _player.setSourceDeviceFile(file.path, mimeType: mime);
    } catch (_) {
      throw const VoiceException(
        'Dieses Gerät kann die Aufnahme nicht abspielen. '
        'Über das Menü lässt sie sich speichern.',
      );
    }
  }

  static String _extension(String? mime) =>
      switch (mime?.split(';').first.trim()) {
        'audio/mp4' || 'audio/m4a' || 'audio/x-m4a' || 'audio/aac' => 'm4a',
        'audio/mpeg' => 'mp3',
        'audio/wav' || 'audio/x-wav' => 'wav',
        'audio/webm' => 'webm',
        _ => 'ogg',
      };

  @override
  Future<void> play() => _player.resume();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setSpeed(double speed) => _player.setPlaybackRate(speed);

  @override
  Stream<Duration> get position => _player.onPositionChanged;

  @override
  Stream<Duration> get duration => _player.onDurationChanged;

  @override
  Stream<void> get completed => _player.onPlayerComplete;

  @override
  Future<void> dispose() async {
    try {
      await _player.dispose();
    } finally {
      await _delete(_dir);
      _dir = null;
    }
  }
}

/// Fasst [levels] zu höchstens [max] Werten von 0 bis 100 zusammen. Jeder
/// steht für die lauteste Stelle seines Abschnitts.
List<int> waveformOf(List<double> levels, {int max = 100}) {
  final count = math.min(levels.length, max);
  return [
    for (var i = 0; i < count; i++)
      (levels
                  .sublist(
                    i * levels.length ~/ count,
                    (i + 1) * levels.length ~/ count,
                  )
                  .reduce(math.max) *
              100)
          .round(),
  ];
}

/// Erzeugt für jede Aufnahme einen eigenen Rekorder.
final voiceRecorderProvider = Provider<VoiceRecorder Function()>(
  (ref) => SystemVoiceRecorder.new,
);

/// Erzeugt für jede Wiedergabe einen eigenen Abspieler.
final voicePlayerProvider = Provider<VoicePlayer Function()>(
  (ref) => SystemVoicePlayer.new,
);
