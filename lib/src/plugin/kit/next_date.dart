import 'package:material_ui/material_ui.dart';

import '../api.dart';
import 'proposal.dart';
import 'talk.dart';
import 'when.dart';

/// Nennt über einem Gespräch den nächsten zugesagten Termin. Ohne einen steht
/// nichts da.
class NextDate extends StatelessWidget {
  const NextDate({
    super.key,
    required this.host,
    required this.chat,
    required this.proposals,
  });

  final PluginHost host;
  final PluginChat chat;
  final Proposals proposals;

  @override
  Widget build(BuildContext context) => ChatCards(
    host: host,
    chatId: chat.id,
    builder: (context, cards) {
      final now = DateTime.now();
      final next = proposals.next(cards, now);
      if (next == null) return const SizedBox.shrink();
      final skin = context.skin;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(Icons.event_available_outlined, size: 20, color: skin.accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                [
                  showWhen(next.start, now),
                  ?proposals.ways[next.way],
                  if (next.place.isNotEmpty) next.place,
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: skin.text),
              ),
            ),
          ],
        ),
      );
    },
  );
}
