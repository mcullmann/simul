import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../auth/session_controller.dart';
import '../video/video_files.dart';
import '../voice/voice_audio.dart';
import '../voice/voice_controller.dart';
import 'watch.dart';

/// Spielt ein Stück ab, egal ob Film oder Musik.
abstract class WatchPlayer {
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<Duration> position();

  /// `null`: noch nicht bekannt.
  Duration? get duration;

  /// Das Bild. `null` bei Musik.
  Widget? get picture;

  Future<void> dispose();
}

/// Öffnet [item]. Mit [path] die eigene Datei, sonst die aus dem Chat.
Future<WatchPlayer> openWatchPlayer(
  WidgetRef ref,
  String roomId,
  WatchItem item, {
  String? path,
}) async {
  // Eine Sprachnachricht dazwischen versteht niemand.
  unawaited(ref.read(voicePlaybackProvider.notifier).stop());
  final files = ref.read(videoFilesProvider);
  if (item.video) {
    final file = path != null
        ? File(path)
        : await files.open(roomId, item.eventId!, item.name);
    Future<void> clean() async {
      if (path == null) await files.close(file);
    }

    try {
      // Eigene Dateien hat noch niemand geprüft.
      if (path != null && !await isVideoFile(file)) throw const NotAVideo();
      final controller = VideoPlayerController.file(file);
      try {
        await controller.initialize();
      } catch (_) {
        await controller.dispose();
        rethrow;
      }
      return _VideoWatchPlayer(controller, clean);
    } catch (_) {
      await clean();
      rethrow;
    }
  }
  final player = ref.read(voicePlayerProvider)();
  final core = ref.read(coreProvider);
  try {
    final bytes = path != null
        ? await File(path).readAsBytes()
        : await core.attachmentBytes(roomId, item.eventId!, preview: false);
    final audio = _AudioWatchPlayer(player);
    await player.load(bytes, item.mime ?? _mimeOf(path ?? item.name));
    return audio;
  } catch (_) {
    await player.dispose();
    rethrow;
  }
}

String? _mimeOf(String name) => switch (name.split('.').last.toLowerCase()) {
  'mp3' => 'audio/mpeg',
  'm4a' || 'aac' => 'audio/mp4',
  'wav' => 'audio/wav',
  'flac' => 'audio/flac',
  _ => null,
};

class _VideoWatchPlayer implements WatchPlayer {
  _VideoWatchPlayer(this._controller, this._clean);

  final VideoPlayerController _controller;
  final Future<void> Function() _clean;

  @override
  Future<void> play() => _controller.play();

  @override
  Future<void> pause() => _controller.pause();

  @override
  Future<void> seek(Duration position) => _controller.seekTo(position);

  @override
  Future<Duration> position() async =>
      await _controller.position ?? Duration.zero;

  @override
  Duration get duration => _controller.value.duration;

  @override
  Widget get picture => AspectRatio(
    aspectRatio: _controller.value.aspectRatio,
    child: VideoPlayer(_controller),
  );

  /// Erst den Spieler schließen: Windows löscht keine offene Datei.
  @override
  Future<void> dispose() async {
    await _controller.dispose();
    await _clean();
  }
}

class _AudioWatchPlayer implements WatchPlayer {
  _AudioWatchPlayer(this._player) {
    _subscriptions = [
      _player.position.listen((p) => _position = p),
      _player.duration.listen((d) => _duration = d),
    ];
  }

  final VoicePlayer _player;
  late final List<StreamSubscription<Duration>> _subscriptions;
  Duration _position = Duration.zero;
  Duration? _duration;

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) async {
    _position = position;
    await _player.seek(position);
  }

  @override
  Future<Duration> position() async => _position;

  @override
  Duration? get duration => _duration;

  @override
  Widget? get picture => null;

  @override
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _player.dispose();
  }
}

/// Was der Nutzer liest, wenn ein Stück nicht läuft.
String watchError(Object error, WatchItem item) => switch (error) {
  VoiceException(:final message) => message,
  NotAVideo() => 'Das ist kein Video, das Simul öffnen kann',
  FileSystemException() => 'Die Datei lässt sich nicht lesen',
  _ when item.video => videoError(error),
  _ => 'Das Stück lässt sich hier nicht abspielen',
};
