import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../chat/format.dart';
import '../core/messenger_core.dart';
import '../voice/voice_controller.dart';
import 'video_files.dart';

/// Spielt ein Video groß ab. Es wird dafür ganz geladen und entschlüsselt.
class VideoViewer extends ConsumerStatefulWidget {
  const VideoViewer({
    super.key,
    required this.roomId,
    required this.message,
    required this.onSave,
  });

  final String roomId;
  final MessageInfo message;
  final VoidCallback onSave;

  @override
  ConsumerState<VideoViewer> createState() => _VideoViewerState();
}

class _VideoViewerState extends ConsumerState<VideoViewer> {
  /// So lange bleibt die Leiste nach der letzten Bewegung stehen.
  static const _visibleFor = Duration(seconds: 3);
  static const _step = Duration(seconds: 5);

  late final VideoFiles _files = ref.read(videoFilesProvider);
  File? _file;
  VideoPlayerController? _controller;
  String? _error;
  bool _controls = true;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void dispose() {
    _hide?.cancel();
    unawaited(_close());
    super.dispose();
  }

  /// Erst den Spieler schließen: Windows löscht keine offene Datei.
  Future<void> _close() async {
    final (controller, file) = (_controller, _file);
    _controller = null;
    _file = null;
    await controller?.dispose();
    if (file != null) await _files.close(file);
  }

  Future<void> _open() async {
    try {
      final file = await _files.open(
        widget.roomId,
        widget.message.eventId!,
        widget.message.attachment!.name,
      );
      if (!mounted) return await _files.close(file);
      _file = file;
      // Eine Sprachnachricht und ein Video zugleich versteht niemand.
      unawaited(ref.read(voicePlaybackProvider.notifier).stop());
      final controller = VideoPlayerController.file(file);
      _controller = controller;
      await controller.initialize();
      if (!mounted) return;
      setState(() {});
      await controller.play();
      _wake();
    } catch (error) {
      if (!mounted) return;
      await _close();
      if (mounted) setState(() => _error = videoError(error));
    }
  }

  bool get _ready => _controller?.value.isInitialized ?? false;

  /// Zeigt die Leiste. Solange das Video steht, bleibt sie.
  void _wake() {
    if (!mounted) return;
    _hide?.cancel();
    if (!_controls) setState(() => _controls = true);
    _hide = Timer(_visibleFor, () {
      if (_controller?.value.isPlaying ?? false) {
        setState(() => _controls = false);
      }
    });
  }

  void _toggle() {
    if (!_ready) return;
    final controller = _controller!;
    controller.value.isPlaying ? controller.pause() : controller.play();
    _wake();
  }

  void _skip(Duration by) {
    if (!_ready) return;
    final controller = _controller!;
    final to = controller.value.position + by;
    controller.seekTo(
      to < Duration.zero
          ? Duration.zero
          : to > controller.value.duration
          ? controller.value.duration
          : to,
    );
    _wake();
  }

  void _toggleSound() {
    if (!_ready) return;
    final controller = _controller!;
    controller.setVolume(controller.value.volume > 0 ? 0 : 1);
    _wake();
  }

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    backgroundColor: Colors.black,
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): _toggle,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _skip(-_step),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _skip(_step),
        const SingleActivator(LogicalKeyboardKey.keyM): _toggleSound,
      },
      child: Focus(
        autofocus: true,
        child: MouseRegion(
          onHover: (_) => _wake(),
          child: Stack(
            children: [
              Positioned.fill(child: _picture()),
              Positioned(
                top: 8,
                right: 8,
                child: _Fading(visible: _controls, child: _buttons()),
              ),
              if (_ready)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _Fading(
                    visible: _controls,
                    child: _ControlBar(
                      controller: _controller!,
                      onToggle: _toggle,
                      onToggleSound: _toggleSound,
                      onUse: _wake,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _picture() {
    if (_error case final error?) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                error,
                key: const Key('video-error'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: widget.onSave,
                icon: const Icon(Icons.download_outlined),
                label: const Text('Video speichern'),
              ),
            ],
          ),
        ),
      );
    }
    if (!_ready) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    return GestureDetector(
      key: const Key('video-picture'),
      behavior: HitTestBehavior.opaque,
      // Am Handy holt der erste Tipp nur die Leiste zurück.
      onTap: () => _controls ? _toggle() : _wake(),
      child: Center(
        child: AspectRatio(
          aspectRatio: _controller!.value.aspectRatio,
          child: VideoPlayer(_controller!),
        ),
      ),
    );
  }

  Widget _buttons() => SafeArea(
    child: Row(
      children: [
        IconButton(
          tooltip: 'Speichern',
          color: Colors.white,
          onPressed: widget.onSave,
          icon: const Icon(Icons.download_outlined),
        ),
        IconButton(
          key: const Key('viewer-close'),
          tooltip: 'Schließen',
          color: Colors.white,
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
      ],
    ),
  );
}

class _Fading extends StatelessWidget {
  const _Fading({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !visible,
    child: AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 200),
      child: child,
    ),
  );
}

class _ControlBar extends StatelessWidget {
  const _ControlBar({
    required this.controller,
    required this.onToggle,
    required this.onToggleSound,
    required this.onUse,
  });

  final VideoPlayerController controller;
  final VoidCallback onToggle;
  final VoidCallback onToggleSound;

  /// Hält die Leiste sichtbar, solange sie jemand benutzt.
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [Colors.black87, Colors.transparent],
      ),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 24, 16, 8),
        child: ValueListenableBuilder(
          valueListenable: controller,
          builder: (context, value, _) {
            final end = value.duration.inMilliseconds.toDouble();
            final at = value.position.inMilliseconds.toDouble();
            return Row(
              children: [
                IconButton(
                  key: const Key('video-toggle'),
                  tooltip: value.isPlaying ? 'Anhalten' : 'Abspielen',
                  color: Colors.white,
                  onPressed: onToggle,
                  icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
                ),
                Expanded(
                  child: Slider(
                    key: const Key('video-position'),
                    max: end > 0 ? end : 1,
                    value: at.clamp(0, end > 0 ? end : 1),
                    onChanged: (to) {
                      controller.seekTo(Duration(milliseconds: to.round()));
                      onUse();
                    },
                  ),
                ),
                Text(
                  '${length(value.position)} / ${length(value.duration)}',
                  key: const Key('video-time'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  key: const Key('video-sound'),
                  tooltip: value.volume > 0 ? 'Ton aus' : 'Ton an',
                  color: Colors.white,
                  onPressed: onToggleSound,
                  icon: Icon(
                    value.volume > 0 ? Icons.volume_up : Icons.volume_off,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
