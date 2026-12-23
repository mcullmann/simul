import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// Was rund um einen Anruf zu hören ist.
enum CallTone {
  /// Klingelton beim Angerufenen.
  ringtone,

  /// Freizeichen beim Anrufer.
  ringback,
}

/// Spielt einen Anrufton in Schleife. Tests ersetzen ihn durch eine Attrappe.
abstract interface class Ringer {
  /// Beginnt den Ton; ein laufender anderer Ton endet. Ohne Tonausgabe
  /// bleibt es still, ein Anruf scheitert daran nie.
  Future<void> play(CallTone tone);

  Future<void> stop();
}

class SystemRinger implements Ringer {
  AudioPlayer? _player;

  @override
  Future<void> play(CallTone tone) async {
    await stop();
    final player = _player = AudioPlayer();
    try {
      if (tone == CallTone.ringtone &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        // Lautstärke und Stummschaltung des Klingeltons beachten.
        await player.setAudioContext(
          AudioContext(
            android: const AudioContextAndroid(
              usageType: AndroidUsageType.notificationRingtone,
              contentType: AndroidContentType.sonification,
              audioFocus: AndroidAudioFocus.gainTransient,
            ),
            iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
          ),
        );
      }
      await player.setReleaseMode(ReleaseMode.loop);
      final file = await _file(tone);
      // Inzwischen angenommen oder aufgelegt?
      if (!identical(_player, player)) return;
      await player.play(DeviceFileSource(file.path, mimeType: 'audio/wav'));
      // Kam das Ende während des Starts, darf nichts weiterklingeln.
      if (!identical(_player, player)) await player.dispose();
    } catch (_) {
      // Ohne Tonausgabe klingelt es nur auf dem Bildschirm.
    }
  }

  @override
  Future<void> stop() async {
    final player = _player;
    _player = null;
    try {
      await player?.dispose();
    } catch (_) {
      // Lief schon nicht mehr.
    }
  }

  static Future<File> _file(CallTone tone) async {
    final dir = await getTemporaryDirectory();
    final target = File('${dir.path}/simul-${tone.name}.wav');
    final bytes = callToneWav(tone);
    if (!await target.exists() || await target.length() != bytes.length) {
      await dir.create(recursive: true);
      await target.writeAsBytes(bytes, flush: true);
    }
    return target;
  }
}

const _sampleRate = 22050;

/// Erzeugt einen Durchlauf des Tons als WAV-Datei (16 Bit, mono).
///
/// Der Klingelton ist eine kurze eigene Tonfolge, das Freizeichen der in
/// Deutschland übliche Ton: 425 Hz, eine Sekunde an, vier Sekunden Pause.
Uint8List callToneWav(CallTone tone) {
  final (seconds, notes) = switch (tone) {
    CallTone.ringtone => (
      3.0,
      const [
        (at: 0.0, length: 0.5, hz: 659.26, volume: 0.32),
        (at: 0.18, length: 0.5, hz: 783.99, volume: 0.32),
        (at: 0.36, length: 0.9, hz: 987.77, volume: 0.32),
        (at: 0.9, length: 0.5, hz: 783.99, volume: 0.28),
        (at: 1.08, length: 1.1, hz: 987.77, volume: 0.28),
      ],
    ),
    CallTone.ringback => (
      5.0,
      const [(at: 0.0, length: 1.0, hz: 425.0, volume: 0.15)],
    ),
  };
  final samples = Float64List((seconds * _sampleRate).round());
  for (final note in notes) {
    final start = (note.at * _sampleRate).round();
    final length = (note.length * _sampleRate).round();
    for (var i = 0; i < length && start + i < samples.length; i++) {
      final t = i / _sampleRate;
      // Weich ein- und ausblenden, sonst knackt es.
      final edge = math.min(1.0, math.min(i, length - i) / (_sampleRate / 100));
      final fade = tone == CallTone.ringtone ? math.exp(-3.5 * t) : 1.0;
      final phase = 2 * math.pi * note.hz * t;
      final wave = tone == CallTone.ringtone
          ? math.sin(phase) + 0.25 * math.sin(2 * phase)
          : math.sin(phase);
      samples[start + i] += wave * edge * fade * note.volume;
    }
  }

  final size = samples.length * 2;
  final data = ByteData(44 + size);
  void text(int offset, String value) {
    for (var i = 0; i < value.length; i++) {
      data.setUint8(offset + i, value.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  data.setUint32(4, 36 + size, Endian.little);
  text(8, 'WAVEfmt ');
  data
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, _sampleRate, Endian.little)
    ..setUint32(28, _sampleRate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, size, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    final value = (samples[i].clamp(-1.0, 1.0) * 32767).round();
    data.setInt16(44 + i * 2, value, Endian.little);
  }
  return data.buffer.asUint8List();
}

final ringerProvider = Provider<Ringer>((ref) {
  final ringer = SystemRinger();
  ref.onDispose(ringer.stop);
  return ringer;
});
