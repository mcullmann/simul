import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../core/picked_file.dart';
import '../rust/api/account.dart' show PreviewPicture;

const _channel = MethodChannel('app.simul/video');

/// Der Spieler für Linux, für das `video_player` keinen mitbringt. Er arbeitet
/// mit GStreamer, siehe linux/runner/video_player.cc, und nimmt nur Dateien.
class LinuxVideoPlayer extends VideoPlayerPlatform {
  final Map<int, StreamController<VideoEvent>> _events = {};
  final Map<int, int> _textures = {};
  final Map<int, Completer<void>> _seeks = {};
  int _newest = 0;

  @override
  Future<void> init() async {
    _channel.setMethodCallHandler(_onCall);
    await _channel.invokeMethod<void>('init');
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final uri = options.dataSource.uri;
    if (options.dataSource.sourceType != DataSourceType.file || uri == null) {
      throw UnsupportedError('Nur Dateien lassen sich abspielen');
    }
    final created = await _channel.invokeMapMethod<String, int>('create', {
      'uri': uri,
    });
    final id = created!['id']!;
    _newest = max(_newest, id);
    _textures[id] = created['texture']!;
    _streamFor(id);
    return id;
  }

  // Was kommt, bevor jemand zuhört, hält der Strom fest.
  StreamController<VideoEvent> _streamFor(int id) =>
      _events.putIfAbsent(id, StreamController<VideoEvent>.new);

  Future<void> _onCall(MethodCall call) async {
    final event = (call.arguments as Map).cast<String, Object?>();
    final id = event['id']! as int;
    // Neue Kennungen sind immer größer. Eine unbekannte kleinere gehört zu
    // einem geschlossenen Video, eine größere zu einem, dessen Antwort auf
    // `create` noch unterwegs ist.
    if (id <= _newest && !_textures.containsKey(id)) return;
    final events = _streamFor(id);
    switch (event['type']) {
      case 'ready':
        events.add(
          VideoEvent(
            eventType: VideoEventType.initialized,
            duration: Duration(milliseconds: event['duration']! as int),
            size: Size(
              (event['width']! as int).toDouble(),
              (event['height']! as int).toDouble(),
            ),
          ),
        );
      case 'seeked':
        _seeks.remove(id)?.complete();
      case 'completed':
        events.add(VideoEvent(eventType: VideoEventType.completed));
      case 'failed':
        _seeks.remove(id)?.complete();
        final reason = event['reason']! as String;
        // `video_player` verlangt einen Text.
        events.addError(PlatformException(code: reason, message: reason));
    }
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) =>
      _streamFor(playerId).stream;

  @override
  Future<void> dispose(int playerId) async {
    _textures.remove(playerId);
    _seeks.remove(playerId)?.complete();
    unawaited(_events.remove(playerId)?.close());
    await _call(playerId, 'dispose');
  }

  Future<void> _call(int id, String method, [Map<String, Object>? args]) =>
      _channel.invokeMethod<void>(method, {'id': id, ...?args});

  @override
  Future<void> play(int playerId) => _call(playerId, 'play');

  @override
  Future<void> pause(int playerId) => _call(playerId, 'pause');

  @override
  Future<void> setLooping(int playerId, bool looping) =>
      _call(playerId, 'looping', {'value': looping});

  @override
  Future<void> setVolume(int playerId, double volume) =>
      _call(playerId, 'volume', {'value': volume});

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) =>
      _call(playerId, 'speed', {'value': speed});

  @override
  Future<void> seekTo(int playerId, Duration position) =>
      _call(playerId, 'seek', {'position': position.inMilliseconds});

  @override
  Future<Duration> getPosition(int playerId) async => Duration(
    milliseconds:
        await _channel.invokeMethod<int>('position', {'id': playerId}) ?? 0,
  );

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      Texture(textureId: _textures[options.playerId]!);

  /// Tut hier nichts: Der Tondienst mischt immer.
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Future<void> setAllowBackgroundPlayback(bool allowBackgroundPlayback) async {}

  /// Maße, Dauer und ein Bild aus dem Video unter [path], das höchstens
  /// [maxSide] Pixel breit und hoch ist.
  Future<PickedFile> inspect(String path, {required int maxSide}) async {
    // Vor dem ersten Abspielen hat noch niemand `init` gerufen.
    _channel.setMethodCallHandler(_onCall);
    final id = await createWithOptions(
      VideoCreationOptions(
        dataSource: DataSource(
          sourceType: DataSourceType.file,
          uri: Uri.file(path).toString(),
        ),
        viewType: VideoViewType.textureView,
      ),
    );
    try {
      final ready = await videoEventsFor(id!).first
          .timeout(const Duration(seconds: 10));
      final duration = ready.duration!;
      // Ganz am Anfang ist oft noch alles schwarz.
      final at = duration ~/ 10;
      const second = Duration(seconds: 1);
      final picture = await _pictureAt(id, at < second ? at : second, maxSide);
      return PickedFile(
        path: path,
        width: ready.size!.width.round(),
        height: ready.size!.height.round(),
        duration: duration,
        preview: picture,
      );
    } finally {
      await dispose(id!);
    }
  }

  Future<PreviewPicture?> _pictureAt(int id, Duration at, int maxSide) async {
    final arrived = _seeks[id] = Completer<void>();
    await seekTo(id, at);
    await arrived.future.timeout(const Duration(seconds: 5), onTimeout: () {});
    final picture = await _channel.invokeMapMethod<String, Object>('snapshot', {
      'id': id,
      'maxSide': maxSide,
    });
    if (picture == null) return null;
    return PreviewPicture(
      jpeg: picture['jpeg']! as Uint8List,
      width: picture['width']! as int,
      height: picture['height']! as int,
    );
  }
}
