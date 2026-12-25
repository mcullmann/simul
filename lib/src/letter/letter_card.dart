import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../meeting/meetings.dart';
import '../plugin/kit/kit.dart';
import '../skin/skin.dart';
import '../together/together.dart';
import 'letter_page.dart';
import 'letters.dart';
import 'write_letter.dart';

/// Ein Brief oder eine Zeitkapsel im Verlauf, bis zur Öffnung versiegelt.
class LetterPart extends ConsumerWidget {
  const LetterPart({
    super.key,
    required this.roomId,
    required this.message,
    required this.nameOf,
  });

  final String roomId;
  final MessageInfo message;
  final String Function(String userId) nameOf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final eventId = message.eventId;
    final shown = message.together!;
    final capsule = shown.kind == capsuleKind;
    final title = capsule ? shown.title : 'Brief';
    if (eventId == null) {
      return ChatPanel(
        icon: capsule ? Icons.inventory_2_outlined : Icons.mail_outlined,
        title: title,
        children: [
          Text('Wird gesendet', style: TextStyle(color: skin.textMuted)),
        ],
      );
    }
    final ref_ = (roomId: roomId, eventId: eventId);
    // Die Nachricht im Verlauf bleibt, wie sie geladen wurde. Ob inzwischen
    // geöffnet ist, weiß nur der Kern.
    final card = shown.data != null
        ? shown
        : ref.watch(cardProvider(ref_)).value ?? shown;
    final open = card.data != null;
    final now = ref.watch(nowProvider);
    final opens = switch (shown.opensMs) {
      final ms? => timeFrom(ms),
      null => now,
    };
    final letter = LetterView(
      card: ref_,
      kind: shown.kind,
      title: shown.title,
      sender: message.sender,
      sent: timeFrom(message.timestampMs),
      opens: opens,
    );
    final contributors = !capsule
        ? const <String>[]
        : {
            for (final move
                in ref.watch(capsuleProvider(ref_)).value?.moves ??
                    const <MoveInfo>[])
              move.sender,
          }.toList();
    final own = ref.watch(sessionProvider).value?.userId;
    final muted = TextStyle(color: skin.textMuted, height: 1.35);
    return ChatPanel(
      icon: capsule
          ? Icons.inventory_2_outlined
          : open
          ? Icons.drafts_outlined
          : Icons.mail_outlined,
      title: title,
      children: [
        Text(
          open
              ? capsule
                    ? 'Offen seit ${longTime(opens, now)}'
                    : 'Angekommen am ${longTime(opens, now)}'
              : '${capsule ? 'Geht auf' : 'Kommt an'} am '
                    '${longTime(opens, now)}, ${daysUntil(opens, now)}',
          key: Key('letter-when-${message.id}'),
          style: TextStyle(color: skin.text, height: 1.35),
        ),
        if (contributors.isNotEmpty)
          EmojiText(
            'Etwas hineingelegt haben: '
            '${contributors.map((u) => u == own ? 'du' : nameOf(u)).join(', ')}',
            style: muted,
          )
        else if (!open && message.isOwn && !capsule)
          Text('Bis dahin bleibt er zu, auch für dich.', style: muted),
        if (open)
          FilledButton(
            key: Key('letter-read-${message.id}'),
            onPressed: () => openPage<void>(context, LetterPage(letter)),
            child: Text(capsule ? 'Ansehen' : 'Lesen'),
          )
        else if (capsule)
          OutlinedButton(
            key: Key('capsule-add-${message.id}'),
            onPressed: () => addToCapsule(context, ref_, shown.title),
            child: const Text('Etwas hineinlegen'),
          ),
      ],
    );
  }
}
