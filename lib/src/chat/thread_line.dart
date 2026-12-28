import 'package:material_ui/material_ui.dart';

import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import 'format.dart';
import 'rich_text.dart';

/// Eine Antwort aus einer Unterhaltung, im Chat nur als Zeile: Sie geht nicht
/// unter, drängt sich aber auch nicht dazwischen. Ein Tipp öffnet die
/// Unterhaltung.
class ThreadLine extends StatelessWidget {
  const ThreadLine({
    super.key,
    required this.message,
    required this.name,
    required this.onOpen,
  });

  final MessageInfo message;
  final String name;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final text = switch (message.kind) {
      MessageKind.redacted => 'Nachricht gelöscht',
      MessageKind.undecryptable => 'Noch nicht entschlüsselt',
      _ => oneLine(message),
    };
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 3 * skin.gap),
      child: InkWell(
        key: Key('thread-line-${message.id}'),
        borderRadius: BorderRadius.circular(skin.controlRadius),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(
            children: [
              Icon(Icons.forum_outlined, size: 15, color: skin.textMuted),
              const SizedBox(width: 8),
              Flexible(
                child: EmojiText(
                  '$name in Unterhaltung: $text',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                clock(message.timestampMs),
                style: TextStyle(color: skin.textMuted, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Unter der ersten Nachricht einer Unterhaltung: wie viele geantwortet haben.
class ThreadChip extends StatelessWidget {
  const ThreadChip({super.key, required this.replies, required this.onOpen});

  final int replies;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Material(
      color: skin.accent.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.forum_outlined, size: 14, color: skin.accent),
              const SizedBox(width: 6),
              Text(
                replies == 1 ? '1 Antwort' : '$replies Antworten',
                style: TextStyle(
                  color: skin.accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
