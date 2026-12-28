import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'meeting_time.dart';
import 'meetings.dart';

/// Zeigt die nächsten Besprechungen aus allen Chats. Ein Tipp führt zur
/// Nachricht im Chat.
Future<void> showAgendaDialog(
  BuildContext context, {
  required void Function(String roomId, String eventId) onOpen,
}) async {
  final picked = await showDialog<PlannedMeetingInfo>(
    context: context,
    builder: (_) => const _AgendaDialog(),
  );
  if (picked != null) onOpen(picked.roomId, picked.eventId);
}

class _AgendaDialog extends ConsumerWidget {
  const _AgendaDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final now = ref.watch(nowProvider);
    final meetings = ref.watch(meetingsProvider);
    final names = {
      for (final r in ref.watch(roomsProvider).value ?? const <RoomInfo>[])
        r.id: r.name,
    };
    return AlertDialog(
      title: const Text('Termine'),
      content: SizedBox(
        width: 420,
        height: 420,
        child: meetings.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(child: Text('$error')),
          data: (all) {
            final list = upcoming(all, now);
            if (list.isEmpty) {
              return const EmptyHint(
                icon: Icons.event_available_outlined,
                text: 'Nichts geplant',
              );
            }
            return ListView.builder(
              itemCount: list.length,
              itemBuilder: (context, index) {
                final (:planned, :start) = list[index];
                final day = longDay(start, now);
                final newDay =
                    index == 0 || longDay(list[index - 1].start, now) != day;
                final open = isMeetingOpen(planned.meeting, now);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (newDay)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                        child: Text(
                          day,
                          style: TextStyle(
                            color: skin.textMuted,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ListTile(
                      key: Key('agenda-${planned.eventId}'),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      leading: Text(
                        timeOf(start),
                        style: TextStyle(
                          color: open ? skin.accent : skin.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      title: EmojiText(
                        planned.meeting.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: skin.text,
                          decoration: planned.declined
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      subtitle: EmojiText(
                        [
                          names[planned.roomId] ?? '',
                          if (planned.meeting.repeat != Repeat.never)
                            repeatLabel(planned.meeting.repeat),
                          if (planned.declined) 'ohne dich',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: skin.textMuted, fontSize: 13),
                      ),
                      onTap: () => Navigator.of(context).pop(planned),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Schließen'),
        ),
      ],
    );
  }
}
