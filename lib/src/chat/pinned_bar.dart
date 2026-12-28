import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import 'chat_providers.dart';
import 'rich_text.dart';

/// Leiste mit der zuletzt angehefteten Nachricht. Sind es mehrere, öffnet ein
/// Tippen die Liste, sonst springt es zur Nachricht.
class PinnedBar extends ConsumerWidget {
  const PinnedBar({
    super.key,
    required this.roomId,
    required this.onOpen,
    required this.onUnpin,
  });

  final String roomId;
  final void Function(String eventId) onOpen;
  final void Function(String eventId) onUnpin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pinned = ref.watch(pinnedProvider(roomId)).value ?? const [];
    if (pinned.isEmpty) return const SizedBox.shrink();
    final skin = context.skin;
    final last = pinned.last;
    return Material(
      key: const Key('pinned-bar'),
      color: skin.surface,
      child: InkWell(
        onTap: () => pinned.length == 1
            ? onOpen(last.eventId!)
            : showDialog<void>(
                context: context,
                builder: (_) => _PinnedDialog(
                  roomId: roomId,
                  onOpen: onOpen,
                  onUnpin: onUnpin,
                ),
              ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: skin.divider)),
          ),
          child: Row(
            children: [
              Icon(Icons.push_pin_outlined, size: 18, color: skin.accent),
              const SizedBox(width: 10),
              Expanded(
                child: EmojiText(
                  '${last.senderName ?? last.sender}: ${oneLine(last)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: skin.text, fontSize: 13),
                ),
              ),
              if (pinned.length > 1) ...[
                const SizedBox(width: 10),
                Text(
                  '${pinned.length} angeheftet',
                  style: TextStyle(color: skin.textMuted, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PinnedDialog extends ConsumerWidget {
  const _PinnedDialog({
    required this.roomId,
    required this.onOpen,
    required this.onUnpin,
  });

  final String roomId;
  final void Function(String eventId) onOpen;
  final void Function(String eventId) onUnpin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<MessageInfo> pinned =
        ref.watch(pinnedProvider(roomId)).value ?? const [];
    return AlertDialog(
      title: const Text('Angeheftet'),
      content: SizedBox(
        width: 420,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final message in pinned.reversed)
              ListTile(
                key: Key('pinned-${message.eventId}'),
                contentPadding: EdgeInsets.zero,
                title: EmojiText(message.senderName ?? message.sender),
                subtitle: EmojiText(
                  oneLine(message),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  key: Key('unpin-${message.eventId}'),
                  tooltip: 'Lösen',
                  onPressed: () => onUnpin(message.eventId!),
                  icon: const Icon(Icons.close),
                ),
                onTap: () {
                  Navigator.pop(context);
                  onOpen(message.eventId!);
                },
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Schließen'),
        ),
      ],
    );
  }
}
