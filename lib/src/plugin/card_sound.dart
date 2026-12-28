import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../call/call_controller.dart';
import '../core/messenger_core.dart';
import '../lock/app_lock.dart';
import '../voice/voice_audio.dart';
import '../voice/voice_controller.dart';
import '../voice/waveform.dart';
import 'api.dart';

/// Lässt etwas aufsprechen. `null`: abgebrochen. Das Mikrofon läuft nur nach dem
/// Tippen und solange es zu sehen ist.
Future<NewSound?> showSoundRecorder(BuildContext context, String audience) =>
    showDialog<NewSound>(
      context: context,
      // Ein Tipp daneben soll keine lange Geschichte kosten.
      barrierDismissible: false,
      builder: (_) => _SoundRecorder(audience: audience),
    );

String showLength(Duration time) =>
    '${time.inMinutes}:${'${time.inSeconds % 60}'.padLeft(2, '0')}';

class _SoundRecorder extends ConsumerStatefulWidget {
  const _SoundRecorder({required this.audience});

  final String audience;

  @override
  ConsumerState<_SoundRecorder> createState() => _SoundRecorderState();
}

class _SoundRecorderState extends ConsumerState<_SoundRecorder>
    with WidgetsBindingObserver {
  final _token = Object();
  VoiceRecorder? _recorder;
  StreamSubscription<double>? _listening;
  Timer? _limit;
  final _clock = Stopwatch();
  var _levels = <double>[];
  bool _busy = false;
  NewSound? _done;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_release());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_stop());
    }
  }

  /// Gibt das Mikrofon frei und löscht, was nicht fertig ist.
  Future<void> _release() async {
    final recorder = _recorder;
    _recorder = null;
    _rest();
    await recorder?.dispose();
  }

  void _rest() {
    _clock.stop();
    _limit?.cancel();
    unawaited(_listening?.cancel());
    _listening = null;
  }

  Future<void> _start() async {
    if (_busy || _recorder != null) return;
    if (ref.read(callProvider) != null) {
      return setState(() => _error = 'Während eines Anrufs nicht möglich');
    }
    setState(() {
      _busy = true;
      _done = null;
      _error = null;
      _levels = [];
    });
    final recorder = _recorder = ref.read(voiceRecorderProvider)();
    try {
      // Sonst nimmt das Mikrofon die laufende Wiedergabe mit auf.
      ref.read(_playingProvider.notifier).take(_token);
      await ref.read(voicePlaybackProvider.notifier).pause();
      if (_recorder != recorder) return;
      final levels = await recorder.start();
      // Inzwischen geschlossen, gesperrt oder angerufen: Dann läuft es nicht an.
      if (!mounted || _recorder != recorder) return await recorder.dispose();
      _clock
        ..reset()
        ..start();
      _limit = Timer(CardSound.longest, _stop);
      _listening = levels.listen((level) => setState(() => _levels.add(level)));
    } on VoiceException catch (error) {
      if (_recorder == recorder) await _release();
      _error = error.message;
    } finally {
      _busy = false;
      if (mounted) setState(() {});
    }
  }

  /// Beendet die Aufnahme und behält sie, auch bei Sperre und Anruf: Was erzählt
  /// ist, soll nicht verloren gehen.
  Future<void> _stop() async {
    final recorder = _recorder;
    if (recorder == null) return;
    if (_listening == null) {
      // Noch nicht angelaufen, es gibt also nichts zu behalten.
      await _release();
      if (mounted) setState(() => _busy = false);
      return;
    }
    _recorder = null;
    final elapsed = _clock.elapsed;
    // Nach dem Warten kann der Dialog schon zu sein.
    final read = ref.read(recordedBytesProvider);
    _rest();
    if (mounted) setState(() => _busy = true);
    try {
      final path = await recorder.stop();
      try {
        final bytes = await read(path);
        if (elapsed < VoiceRecordingController.minimum) {
          _error = 'Die Aufnahme war zu kurz';
        } else {
          _done = NewSound(
            bytes,
            duration: elapsed,
            wave: waveformOf(_levels, max: CardSound.maxWave),
          );
        }
      } finally {
        await recorder.discard(path);
      }
    } on VoiceException catch (error) {
      _error = error.message;
    } on FileSystemException {
      _error = 'Die Aufnahme ist fehlgeschlagen';
    } finally {
      await recorder.dispose();
      _busy = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _close() async {
    if (_done != null || _recorder != null) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Aufnahme verwerfen?'),
          content: const Text('Sie wird gelöscht.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Behalten'),
            ),
            FilledButton(
              key: const Key('sound-drop'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Verwerfen'),
            ),
          ],
        ),
      );
      if (sure != true) return;
    }
    await _release();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(callProvider, (_, call) {
      if (call != null) unawaited(_stop());
    });
    ref.listen(appLockProvider.select((lock) => lock.locked), (_, locked) {
      if (locked) unawaited(_stop());
    });
    final skin = context.skin;
    final running = _listening != null;
    final muted = TextStyle(color: skin.textMuted, height: 1.4);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_close());
      },
      child: AlertDialog(
        title: Text(
          running
              ? 'Simul hört zu'
              : _done == null
              ? 'Erzählen'
              : 'Aufgenommen',
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(widget.audience, style: muted),
                const SizedBox(height: 16),
                if (_error case final error?) ...[
                  Text(error, style: TextStyle(color: skin.danger)),
                  const SizedBox(height: 16),
                ],
                if (running) ...[
                  SizedBox(
                    height: 56,
                    child: Waveform(
                      levels: _levels,
                      color: skin.danger,
                      alignEnd: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    showLength(_clock.elapsed),
                    key: const Key('sound-time'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: skin.text,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    key: const Key('sound-stop'),
                    style: FilledButton.styleFrom(
                      backgroundColor: skin.danger,
                      foregroundColor: readableOn(skin.danger),
                    ),
                    onPressed: _stop,
                    icon: const Icon(Icons.stop),
                    label: const Text('Fertig'),
                  ),
                ] else if (_done case final done?) ...[
                  SoundPlayer(area: '', sound: done),
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const Key('sound-use'),
                    onPressed: () => Navigator.pop(context, done),
                    child: const Text('Übernehmen'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    key: const Key('sound-again'),
                    onPressed: _busy ? null : _start,
                    child: const Text('Noch einmal'),
                  ),
                ] else
                  FilledButton.icon(
                    key: const Key('sound-start'),
                    onPressed: _busy ? null : _start,
                    icon: const Icon(Icons.mic),
                    label: const Text('Aufnahme beginnen'),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            key: const Key('sound-cancel'),
            onPressed: _close,
            child: const Text('Abbrechen'),
          ),
        ],
      ),
    );
  }
}

/// Liest eine fertige Aufnahme ein. Tests ersetzen es.
final recordedBytesProvider = Provider<Future<Uint8List> Function(String path)>(
  (ref) =>
      (path) => File(path).readAsBytes(),
);

/// Wer gerade spielt oder aufnimmt. Alle anderen halten an.
class _Playing extends Notifier<Object?> {
  @override
  Object? build() => null;

  void take(Object player) => state = player;
}

final _playingProvider = NotifierProvider<_Playing, Object?>(_Playing.new);

/// Spielt die Aufnahme einer Karte. Geladen wird erst beim Antippen, und mit der
/// Seite verschwindet sie wieder aus Speicher und Ablage.
class SoundPlayer extends ConsumerStatefulWidget {
  const SoundPlayer({super.key, required this.area, required this.sound});

  final String area;
  final CardSound sound;

  @override
  ConsumerState<SoundPlayer> createState() => _SoundPlayerState();
}

class _SoundPlayerState extends ConsumerState<SoundPlayer> {
  final _token = Object();
  VoicePlayer? _player;
  final _subscriptions = <StreamSubscription<void>>[];
  bool _loading = false;
  bool _plays = false;
  Duration _position = Duration.zero;
  Duration? _measured;
  String? _error;

  /// Die Angabe des Absenders gilt nur, bis die wirkliche Länge bekannt ist.
  Duration get _length => _measured ?? widget.sound.duration;

  @override
  void didUpdateWidget(SoundPlayer old) {
    super.didUpdateWidget(old);
    final same = switch ((old.sound, widget.sound)) {
      (PluginSound(source: final a), PluginSound(source: final b)) => a == b,
      (final a, final b) => identical(a, b),
    };
    if (!same) unawaited(_release());
  }

  @override
  void dispose() {
    unawaited(_release());
    super.dispose();
  }

  Future<void> _release() async {
    final player = _player;
    _player = null;
    _plays = false;
    _loading = false;
    _position = Duration.zero;
    _measured = null;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    await player?.dispose();
  }

  Future<void> _pause() async {
    if (_loading) {
      await _release();
    } else if (_plays) {
      _plays = false;
      await _player?.pause();
    }
    if (mounted) setState(() {});
  }

  Future<void> _toggle() async {
    if (_loading) return;
    if (_plays) return _pause();
    if (ref.read(callProvider) != null) {
      return setState(() => _error = 'Während eines Anrufs nicht möglich');
    }
    ref.read(_playingProvider.notifier).take(_token);
    await ref.read(voicePlaybackProvider.notifier).pause();
    if (!mounted) return;
    if (_player case final player?) {
      setState(() => _plays = true);
      return player.play();
    }
    final player = _player = ref.read(voicePlayerProvider)();
    setState(() {
      _loading = true;
      _error = null;
    });
    // Nach jedem Warten kann die Seite schon weg sein.
    bool isCurrent() => mounted && _player == player;
    try {
      final bytes = switch (widget.sound) {
        NewSound(:final bytes) => bytes,
        PluginSound(:final source) =>
          await ref.read(coreProvider).cardSound(widget.area, source),
      };
      if (!isCurrent()) return;
      await player.load(bytes, soundType(bytes));
      if (!isCurrent()) return;
      _subscriptions.addAll([
        player.position.listen((p) {
          if (_plays) setState(() => _position = p);
        }),
        player.duration.listen((d) {
          if (d > Duration.zero) setState(() => _measured = d);
        }),
        player.completed.listen((_) {
          unawaited(_release());
          setState(() {});
        }),
      ]);
      setState(() {
        _loading = false;
        _plays = true;
      });
      await player.play();
    } on Exception catch (error) {
      if (!isCurrent()) return;
      await _release();
      if (!mounted) return;
      setState(
        () => _error = switch (error) {
          CoreException(:final message) => message,
          VoiceException() => 'Dieses Gerät kann die Aufnahme nicht abspielen',
          _ => 'Die Aufnahme lässt sich nicht abspielen',
        },
      );
    }
  }

  void _seek(double x, double width) {
    final player = _player;
    if (player == null || _loading || width <= 0) return;
    final to = _length * (x / width).clamp(0.0, 1.0);
    setState(() => _position = to);
    unawaited(player.seek(to));
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(_playingProvider, (_, playing) {
        if (playing != _token) unawaited(_pause());
      })
      ..listen(callProvider, (_, call) {
        if (call != null) unawaited(_pause());
      })
      ..listen(voicePlaybackProvider.select((p) => p?.playing ?? false), (
        _,
        playing,
      ) {
        if (playing) unawaited(_pause());
      })
      ..listen(appLockProvider.select((lock) => lock.locked), (_, locked) {
        if (locked) unawaited(_pause());
      });
    final skin = context.skin;
    final length = _length;
    final progress = length > Duration.zero
        ? (_position.inMilliseconds / length.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton.filled(
              key: const Key('sound-play'),
              tooltip: _plays ? 'Anhalten' : 'Anhören',
              iconSize: 28,
              onPressed: _toggle,
              icon: _loading
                  ? SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: skin.onAccent,
                      ),
                    )
                  : Icon(_plays ? Icons.pause : Icons.play_arrow),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => _seek(d.localPosition.dx, box.maxWidth),
                  child: SizedBox(
                    height: 36,
                    child: Waveform(
                      levels: [for (final v in widget.sound.wave) v / 100],
                      color: skin.accent,
                      progress: _player == null ? 1 : progress,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              showLength(_player == null ? length : _position),
              style: TextStyle(
                color: skin.textMuted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(error, style: TextStyle(color: skin.danger)),
          ),
      ],
    );
  }
}
