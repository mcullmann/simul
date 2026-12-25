import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../meeting/meetings.dart';
import '../plugin/host.dart' show localName;
import '../plugin/kit/kit.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'letter_page.dart';
import 'letters.dart';

/// Alle Briefe und Zeitkapseln aus allen Chats. [onOpen] führt zur Karte im
/// Chat.
Future<void> showLetters(
  BuildContext context, {
  required void Function(String roomId, String eventId) onOpen,
}) async {
  final picked = await openPage<LetterInfo>(context, const _LettersPage());
  if (picked != null) onOpen(picked.roomId, picked.eventId);
}

class _LettersPage extends ConsumerWidget {
  const _LettersPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final letters = ref.watch(lettersProvider);
    return Scaffold(
      backgroundColor: skin.background,
      appBar: AppBar(title: const Text('Briefe und Zeitkapseln')),
      body: letters.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('$error')),
        data: (all) {
          if (all.isEmpty) {
            return const EmptyHint(
              icon: Icons.mail_outlined,
              text:
                  'Hier stehen Briefe, die unterwegs oder angekommen sind. '
                  'Schreiben kannst du sie in jedem Chat über das Pluszeichen.',
            );
          }
          final sealed = all.where((l) => l.card.data == null).toList();
          final open = all.where((l) => l.card.data != null).toList().reversed;
          return PageList(
            children: [
              if (sealed.isNotEmpty) const Heading('Unterwegs'),
              for (final letter in sealed) _tile(context, ref, letter),
              if (open.isNotEmpty) const Heading('Angekommen'),
              for (final letter in open) _tile(context, ref, letter),
            ],
          );
        },
      ),
    );
  }

  Widget _tile(BuildContext context, WidgetRef ref, LetterInfo letter) {
    final skin = context.skin;
    final now = ref.watch(nowProvider);
    final room = ref.watch(roomProvider(letter.roomId))?.name ?? '';
    final capsule = letter.card.kind == capsuleKind;
    final open = letter.card.data != null;
    final opens = timeFrom(letter.card.opensMs!);
    return Panel(
      key: Key('letter-${letter.eventId}'),
      onTap: () => open
          ? openPage<void>(
              context,
              LetterPage(
                LetterView(
                  card: (roomId: letter.roomId, eventId: letter.eventId),
                  kind: letter.card.kind,
                  title: letter.card.title,
                  sender: letter.sender,
                  sent: timeFrom(letter.sentMs),
                  opens: opens,
                ),
              ),
            )
          : Navigator.pop(context, letter),
      child: Row(
        children: [
          Icon(
            capsule
                ? Icons.inventory_2_outlined
                : open
                ? Icons.drafts_outlined
                : Icons.mail_outlined,
            size: 22,
            color: skin.accent,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(
                  letterTitle(letter, localName(letter.sender)),
                  style: TextStyle(
                    color: skin.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Facts([
                  room,
                  open
                      ? longTime(opens, now)
                      : '${longTime(opens, now)}, ${daysUntil(opens, now)}',
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
