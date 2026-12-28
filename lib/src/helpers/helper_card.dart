import 'package:material_ui/material_ui.dart';

import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';

/// Eine Helferliste im Verlauf: je Aufgabe, wer sich eingetragen hat, und der
/// Knopf zum Ein- und Austragen.
class HelperPart extends StatelessWidget {
  const HelperPart({
    super.key,
    required this.message,
    required this.foreground,
    required this.nameOf,
    required this.onToggle,
  });

  final MessageInfo message;
  final Color foreground;
  final String Function(String userId) nameOf;

  /// Trägt für die Aufgabe mit diesem Zeichen ein oder aus. `null`: Die Liste
  /// ist noch nicht gesendet.
  final void Function(String key)? onToggle;

  @override
  Widget build(BuildContext context) {
    final list = message.helpers!;
    final muted = foreground.withValues(alpha: 0.75);
    final taken = {for (final r in message.reactions) r.key: r};
    var wanted = 0;
    var filled = 0;
    for (final task in list.tasks) {
      wanted += task.wanted;
      filled += (taken[task.key]?.count.toInt() ?? 0).clamp(0, task.wanted);
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: Column(
        key: Key('helpers-${message.id}'),
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.volunteer_activism_outlined, size: 16, color: muted),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  filled == wanted
                      ? 'Helferliste · alle Plätze besetzt'
                      : 'Helferliste · $filled von $wanted Plätzen besetzt',
                  style: TextStyle(color: muted, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          EmojiText(
            list.title,
            style: TextStyle(
              color: foreground,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (list.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: EmojiText(
                list.note,
                style: TextStyle(color: foreground, fontSize: 14),
              ),
            ),
          const SizedBox(height: 6),
          for (final (i, task) in list.tasks.indexed)
            _task(i, task, taken[task.key], muted),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _task(int i, HelperTaskInfo task, ReactionInfo? given, Color muted) {
    final mine = given?.mine ?? false;
    final count = given?.count.toInt() ?? 0;
    final full = count >= task.wanted;
    final toggle = onToggle;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(
                  task.name,
                  style: TextStyle(color: foreground, fontSize: 15),
                ),
                EmojiText(
                  [
                    '$count von ${task.wanted}',
                    if (given != null) given.senders.map(nameOf).join(', '),
                  ].join(' · '),
                  key: Key('helper-names-$i-${message.id}'),
                  style: TextStyle(color: muted, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton(
            key: Key('helper-$i-${message.id}'),
            style: OutlinedButton.styleFrom(
              foregroundColor: foreground,
              disabledForegroundColor: muted,
              backgroundColor: mine ? foreground.withValues(alpha: 0.2) : null,
              side: BorderSide(color: mine ? foreground : muted),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              visualDensity: VisualDensity.compact,
            ),
            // Austragen geht immer, eintragen nur, solange Platz ist.
            onPressed: toggle == null || full && !mine
                ? null
                : () => toggle(task.key),
            child: Text(
              mine
                  ? 'Dabei ✓'
                  : full
                  ? 'Voll'
                  : 'Mache ich',
            ),
          ),
        ],
      ),
    );
  }
}
