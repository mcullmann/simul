import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../call/call_controller.dart';
import '../core/messenger_core.dart';
import 'voice_audio.dart';

/// Eine laufende Aufnahme.
class VoiceRecording {
  const VoiceRecording({
    this.elapsed = Duration.zero,
    this.levels = const [],
    this.sending = false,
  });

  final Duration elapsed;

  /// Lautstärke von 0 bis 1, ein Wert je Zehntelsekunde.
  final List<double> levels;

  /// Die Aufnahme ist fertig und wird gerade übergeben.
  final bool sending;
}

/// Nimmt eine Sprachnachricht für einen Chat auf. Wird der Chat verlassen,
/// verfällt die Aufnahme und das Mikrofon ist wieder frei.
class VoiceRecordingController extends Notifier<VoiceRecording?> {
  VoiceRecordingController(this.roomId);

  /// Kürzere Aufnahmen sind meist ein Versehen und werden verworfen.
  static const minimum = Duration(milliseconds: 500);

  final String roomId;
  VoiceRecorder? _recorder;
  StreamSubscription<double>? _levels;
  final _clock = Stopwatch();
  bool _starting = false;

  @override
  VoiceRecording? build() {
    ref.watch(sessionProvider);
    ref.onDispose(_release);
    // Ein Anruf braucht das Mikrofon.
    ref.listen(callProvider, (_, call) {
      if (call != null) cancel();
    });
    return null;
  }

  Future<void> start() async {
    if (state != null || _starting) return;
    if (ref.read(callProvider) != null) {
      throw const VoiceException('Während eines Anrufs nicht möglich');
    }
    _starting = true;
    // Sonst nimmt das Mikrofon die laufende Wiedergabe mit auf.
    await ref.read(voicePlaybackProvider.notifier).pause();
    if (!ref.mounted) return;
    final recorder = _recorder = ref.read(voiceRecorderProvider)();
    try {
      final levels = await recorder.start();
      // Inzwischen verlassen oder abgebrochen: _release hat aufgeräumt.
      if (!ref.mounted || _recorder != recorder) return;
      _clock
        ..reset()
        ..start();
      state = const VoiceRecording();
      _levels = levels.listen((level) {
        final current = state;
        if (current == null || current.sending) return;
        state = VoiceRecording(
          elapsed: _clock.elapsed,
          levels: [...current.levels, level],
        );
      });
    } catch (_) {
      if (_recorder == recorder) await _release();
      rethrow;
    } finally {
      _starting = false;
    }
  }

  Future<void> cancel() async {
    await _release();
    if (ref.mounted) state = null;
  }

  /// Beendet die Aufnahme und sendet sie.
  Future<void> send({String? replyTo}) async {
    final recorder = _recorder;
    final current = state;
    if (recorder == null || current == null || current.sending) return;
    final elapsed = _clock.elapsed;
    if (elapsed < minimum) {
      await cancel();
      throw const VoiceException('Die Aufnahme war zu kurz');
    }
    state = VoiceRecording(
      elapsed: elapsed,
      levels: current.levels,
      sending: true,
    );
    // Das Senden läuft auch weiter, wenn der Chat inzwischen zugeht.
    final core = ref.read(coreProvider);
    _recorder = null;
    _stopLevels();
    try {
      final path = await recorder.stop();
      try {
        await core.sendVoice(
          roomId,
          path,
          duration: elapsed,
          waveform: waveformOf(current.levels),
          replyTo: replyTo,
        );
      } finally {
        await recorder.discard(path);
      }
    } finally {
      await recorder.dispose();
      if (ref.mounted) state = null;
    }
  }

  void _stopLevels() {
    _clock.stop();
    unawaited(_levels?.cancel());
    _levels = null;
  }

  Future<void> _release() async {
    final recorder = _recorder;
    _recorder = null;
    _stopLevels();
    await recorder?.dispose();
  }
}

final voiceRecordingProvider = NotifierProvider.autoDispose
    .family<VoiceRecordingController, VoiceRecording?, String>(
      VoiceRecordingController.new,
    );

/// Die Sprachnachricht, die gerade geladen, gespielt oder angehalten ist.
class VoicePlayback {
  const VoicePlayback({
    required this.eventId,
    this.loading = false,
    this.playing = false,
    this.position = Duration.zero,
    this.duration,
  });

  final String eventId;
  final bool loading;
  final bool playing;
  final Duration position;

  /// Die gemessene Länge, sobald sie bekannt ist.
  final Duration? duration;

  VoicePlayback copyWith({
    bool? loading,
    bool? playing,
    Duration? position,
    Duration? duration,
  }) => VoicePlayback(
    eventId: eventId,
    loading: loading ?? this.loading,
    playing: playing ?? this.playing,
    position: position ?? this.position,
    duration: duration ?? this.duration,
  );
}

/// Spielt Sprachnachrichten ab, immer nur eine zur Zeit. Die Wiedergabe läuft
/// weiter, wenn man den Chat wechselt.
class VoicePlaybackController extends Notifier<VoicePlayback?> {
  VoicePlayer? _player;
  final _subscriptions = <StreamSubscription<void>>[];

  @override
  VoicePlayback? build() {
    ref.watch(sessionProvider);
    ref.onDispose(_release);
    ref.listen(callProvider, (_, call) {
      if (call != null) pause();
    });
    // Ein neues Tempo gilt sofort.
    ref.listen(voiceSpeedProvider, (_, speed) => _player?.setSpeed(speed));
    return null;
  }

  /// Spielt die Nachricht ab oder hält sie an. [from] ist die Stelle, an der
  /// eine noch nicht geladene Nachricht beginnt.
  Future<void> toggle(
    String roomId,
    MessageInfo message, {
    Duration from = Duration.zero,
  }) async {
    final eventId = message.eventId;
    if (eventId == null) return;
    final current = state;
    if (current?.eventId == eventId) {
      if (current!.loading) return;
      if (current.playing) return pause();
      state = current.copyWith(playing: true);
      await _player?.play();
      return;
    }

    await _release();
    if (!ref.mounted) return;
    final player = _player = ref.read(voicePlayerProvider)();
    state = VoicePlayback(eventId: eventId, loading: true, position: from);
    // Nach jedem Warten kann schon eine andere Nachricht dran sein.
    bool isCurrent() => ref.mounted && _player == player;
    try {
      final Uint8List bytes = await ref
          .read(coreProvider)
          .attachmentBytes(roomId, eventId, preview: false);
      if (!isCurrent()) return;
      await player.load(bytes, message.attachment?.mime);
      if (!isCurrent()) return;
      _subscriptions.addAll([
        player.position.listen((p) {
          if (state?.playing ?? false) state = state!.copyWith(position: p);
        }),
        player.duration.listen((d) {
          if (d > Duration.zero) state = state?.copyWith(duration: d);
        }),
        player.completed.listen((_) => stop()),
      ]);
      await player.setSpeed(ref.read(voiceSpeedProvider));
      if (from > Duration.zero) await player.seek(from);
      if (!isCurrent()) return;
      state = state?.copyWith(loading: false, playing: true);
      await player.play();
    } catch (_) {
      if (isCurrent()) await stop();
      rethrow;
    }
  }

  Future<void> pause() async {
    final current = state;
    if (current == null || !current.playing) return;
    state = current.copyWith(playing: false);
    await _player?.pause();
  }

  Future<void> seek(Duration position) async {
    final current = state;
    if (current == null || current.loading) return;
    state = current.copyWith(position: position);
    await _player?.seek(position);
  }

  Future<void> stop() async {
    await _release();
    if (ref.mounted) state = null;
  }

  Future<void> _release() async {
    final player = _player;
    _player = null;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    await player?.dispose();
  }
}

final voicePlaybackProvider =
    NotifierProvider<VoicePlaybackController, VoicePlayback?>(
      VoicePlaybackController.new,
    );

/// Wie schnell Sprachnachrichten spielen. Gilt für alle, bis zum Neustart.
class VoiceSpeed extends Notifier<double> {
  static const steps = [1.0, 1.5, 2.0];

  @override
  double build() => steps.first;

  void next() => state = steps[(steps.indexOf(state) + 1) % steps.length];
}

final voiceSpeedProvider = NotifierProvider<VoiceSpeed, double>(VoiceSpeed.new);
