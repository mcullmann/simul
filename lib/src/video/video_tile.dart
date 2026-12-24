import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../chat/format.dart';
import '../core/messenger_core.dart';

/// Ein Video im Verlauf: Vorschaubild, Abspielknopf und Länge.
class VideoTile extends StatelessWidget {
  const VideoTile({
    super.key,
    required this.id,
    required this.attachment,
    required this.preview,
    required this.onOpen,
  });

  /// Kennung der Nachricht.
  final String id;
  final AttachmentInfo attachment;
  final Uint8List? preview;

  /// Fehlt, solange das Video noch gesendet wird.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final duration = attachment.durationMs;
    final facts = [
      if (duration != null && duration > BigInt.zero)
        length(Duration(milliseconds: duration.toInt())),
      if (attachment.size != null) fileSize(attachment.size),
    ].join(' · ');
    return Semantics(
      button: true,
      label: 'Video ${attachment.name}',
      child: GestureDetector(
        key: Key('video-$id'),
        onTap: onOpen,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Color(0xff1c1f26)),
            if (preview case final preview?)
              Image.memory(
                preview,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              )
            else
              Positioned(
                left: 10,
                right: 10,
                top: 8,
                child: Text(
                  attachment.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ),
            Center(
              child: Container(
                width: 52,
                height: 52,
                decoration: const BoxDecoration(
                  color: Colors.black54,
                  shape: BoxShape.circle,
                ),
                child: onOpen == null
                    ? const Padding(
                        padding: EdgeInsets.all(15),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 34,
                      ),
              ),
            ),
            if (facts.isNotEmpty)
              Positioned(
                left: 8,
                bottom: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    facts,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
