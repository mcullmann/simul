import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../chat/format.dart';
import '../core/messenger_core.dart';
import 'voice_audio.dart';
import 'voice_controller.dart';
import 'waveform.dart';

/// Eine Sprachnachricht im Verlauf: abspielen, springen, Tempo.
class VoicePart extends ConsumerWidget {
  const VoicePart({
    super.key,
    required this.roomId,
    required this.message,
    required this.foreground,
  });

  final String roomId;
  final MessageInfo message;
  final Color foreground;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final attachment = message.attachment!;
    final playback = ref.watch(
      voicePlaybackProvider.select(
        (p) => p != null && p.eventId == message.eventId ? p : null,
      ),
    );
    final speed = ref.watch(voiceSpeedProvider);
    final total =
        playback?.duration ??
        Duration(milliseconds: attachment.durationMs?.toInt() ?? 0);
    final position = playback?.position ?? Duration.zero;
    final progress = total > Duration.zero
        ? (position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final controller = ref.read(voicePlaybackProvider.notifier);

    Future<void> run(Future<void> Function() call) async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await call();
      } on CoreException catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(e.message)));
      } on VoiceException catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(e.message)));
      }
    }

    void seek(double dx, double width) {
      if (total <= Duration.zero || message.eventId == null) return;
      final target = total * (dx / width).clamp(0.0, 1.0);
      run(
        () => playback == null
            ? controller.toggle(roomId, message, from: target)
            : controller.seek(target),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: Row(
          children: [
            IconButton(
              key: Key('voice-play-${message.id}'),
              tooltip: playback?.playing ?? false ? 'Anhalten' : 'Abspielen',
              style: IconButton.styleFrom(
                backgroundColor: foreground.withValues(alpha: 0.12),
                foregroundColor: foreground,
                disabledForegroundColor: foreground.withValues(alpha: 0.4),
              ),
              onPressed: message.eventId == null
                  ? null
                  : () => run(() => controller.toggle(roomId, message)),
              icon: playback?.loading ?? false
                  ? SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: foreground,
                      ),
                    )
                  : Icon(
                      playback?.playing ?? false
                          ? Icons.pause
                          : Icons.play_arrow,
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => GestureDetector(
                  key: Key('voice-wave-${message.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => seek(d.localPosition.dx, box.maxWidth),
                  child: SizedBox(
                    height: 32,
                    child: Waveform(
                      levels: [for (final v in attachment.waveform) v / 100],
                      color: foreground,
                      progress: progress,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  // Vor dem Abspielen die Länge, danach die Stelle.
                  length(playback == null ? total : position),
                  key: Key('voice-time-${message.id}'),
                  style: TextStyle(
                    color: foreground.withValues(alpha: 0.8),
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (playback != null)
                  InkWell(
                    key: Key('voice-speed-${message.id}'),
                    borderRadius: BorderRadius.circular(6),
                    onTap: ref.read(voiceSpeedProvider.notifier).next,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        '${speed == 1.5 ? '1,5' : speed.toStringAsFixed(0)}×',
                        style: TextStyle(
                          color: foreground,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
