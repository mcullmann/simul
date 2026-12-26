import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../plugin/area_accounts.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';

/// Eine Umfrage im Verlauf: Antworten zum Antippen, dahinter der Stand.
class PollPart extends ConsumerWidget {
  const PollPart({
    super.key,
    required this.roomId,
    required this.message,
    required this.foreground,
    required this.nameOf,
    required this.onVote,
    required this.onEnd,
  });

  final String roomId;
  final MessageInfo message;
  final Color foreground;

  /// Anzeigename zu einer Matrix-ID, „Du“ für das eigene Konto.
  final String Function(String userId) nameOf;

  /// Bekommt die ganze neue Auswahl.
  final void Function(List<String> answers) onVote;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(ownIdProvider(roomId));
    final poll = message.poll!;
    final muted = foreground.withValues(alpha: 0.75);
    final results = poll.ended || !poll.hidden;
    final multiple = poll.maxSelections > 1;
    final mine = [
      for (final a in poll.answers)
        if (a.voters.contains(me)) a.id,
    ];
    final voters = {for (final a in poll.answers) ...a.voters}.length;
    final open = !poll.ended && message.eventId != null;

    void tap(String id) => onVote(
      mine.contains(id)
          ? [
              for (final other in mine)
                if (other != id) other,
            ]
          : multiple
          ? [...mine, id]
          : [id],
    );

    Widget answer(PollAnswerInfo answer) {
      final chosen = mine.contains(answer.id);
      final full = multiple && mine.length >= poll.maxSelections;
      final share = !results || voters == 0
          ? 0.0
          : answer.voters.length / voters;
      final row = InkWell(
        key: Key('poll-${message.id}-${answer.id}'),
        borderRadius: BorderRadius.circular(8),
        onTap: open && (chosen || !full) ? () => tap(answer.id) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                switch ((multiple, chosen)) {
                  (true, true) => Icons.check_box,
                  (true, false) => Icons.check_box_outline_blank,
                  (false, true) => Icons.radio_button_checked,
                  (false, false) => Icons.radio_button_off,
                },
                size: 20,
                color: chosen ? foreground : muted,
                semanticLabel: chosen ? 'Gewählt' : 'Nicht gewählt',
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: EmojiText(
                            answer.text,
                            style: TextStyle(
                              color: foreground,
                              fontSize: 15,
                              fontWeight: chosen ? FontWeight.w600 : null,
                            ),
                          ),
                        ),
                        if (results) ...[
                          const SizedBox(width: 12),
                          Text(
                            '${answer.voters.length}',
                            key: Key('poll-count-${message.id}-${answer.id}'),
                            style: TextStyle(color: muted, fontSize: 13),
                          ),
                        ],
                      ],
                    ),
                    if (results) ...[
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: share,
                          minHeight: 5,
                          color: foreground,
                          backgroundColor: foreground.withValues(alpha: 0.18),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      if (!results || answer.voters.isEmpty) return row;
      return Tooltip(message: answer.voters.map(nameOf).join(', '), child: row);
    }

    final notes = [
      voters == 1 ? '1 Teilnehmer' : '$voters Teilnehmer',
      if (poll.ended)
        'beendet'
      else ...[
        if (multiple) 'mehrere Antworten möglich',
        if (poll.hidden) 'Ergebnis erst am Ende',
      ],
    ];
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Column(
        key: Key('poll-${message.id}'),
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.poll_outlined, size: 16, color: muted),
              const SizedBox(width: 6),
              Text('Umfrage', style: TextStyle(color: muted, fontSize: 13)),
            ],
          ),
          const SizedBox(height: 4),
          EmojiText(
            poll.question,
            style: TextStyle(
              color: foreground,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          for (final a in poll.answers) answer(a),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              notes.join(' · '),
              style: TextStyle(color: muted, fontSize: 12),
            ),
          ),
          if (message.isOwn && open)
            TextButton(
              key: Key('poll-end-${message.id}'),
              style: TextButton.styleFrom(
                foregroundColor: foreground,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                visualDensity: VisualDensity.compact,
              ),
              onPressed: onEnd,
              child: const Text('Umfrage beenden'),
            ),
        ],
      ),
    );
  }
}
