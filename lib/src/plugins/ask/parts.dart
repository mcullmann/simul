import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'question.dart';
import 'store.dart';

const askBoards = BoardWords(
  one: 'Kreis',
  many: 'Kreise',
  newOne: 'Eigenen Kreis eröffnen',
  icon: Icons.groups_outlined,
  headline: 'Frag einen Menschen',
  intro:
      'In einem Kreis stellst du eine Frage, und jemand, der es kann, nimmt '
      'sich kurz Zeit. Fang mit Freunden, Verein oder Kollegen an, oder such '
      'einen offenen Kreis.',
  searchLabel: 'Ort oder Thema',
  nameHint: 'Hilfe unter Freunden',
  options: [closedBoard, sealedBoard, openBoard],
);

/// Eine Frage in der Übersicht.
class QuestionTile extends StatelessWidget {
  const QuestionTile({
    super.key,
    required this.store,
    required this.entry,
    this.onOpen,
  });

  final AskStore store;
  final Entry<Question> entry;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final question = entry.value;
    final hands = store.hands(entry);
    return Panel(
      key: Key('question-${entry.id}'),
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(question.topic.icon, size: 18, color: skin.accent),
              const SizedBox(width: 8),
              Expanded(child: Facts([question.topic.label], lines: 1)),
              if (question.solved)
                const Tag('Gelöst')
              else if (question.urgency == Urgency.now)
                Tag('Eilt', color: skin.danger),
            ],
          ),
          const SizedBox(height: 8),
          EmojiText(
            question.title,
            style: TextStyle(
              color: skin.text,
              fontSize: 17,
              height: 1.3,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (question.text.isNotEmpty) ...[
            const SizedBox(height: 4),
            EmojiText(
              question.text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: skin.textMuted, height: 1.4),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              store.host.avatar(entry.sender, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Facts([
                  entry.isOwn ? 'Du' : shortName(entry.sender),
                  showAgo(entry.since),
                  question.place?.name,
                  question.ways.map((w) => w.label).join(', '),
                  if (hands.isNotEmpty)
                    hands.any((h) => h.isOwn)
                        ? 'du kümmerst dich'
                        : '${shortName(hands.first.sender)} kümmert sich',
                ]),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
