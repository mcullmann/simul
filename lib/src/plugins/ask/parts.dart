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

/// Wer lesen kann, was in [board] steht.
String showReach(PluginBoard board) => switch (board.access) {
  BoardAccess.open => 'Öffentlich, jeder kann mitlesen, auch der Server',
  BoardAccess.sealed => 'Nur Mitglieder lesen, beitreten darf jeder',
  BoardAccess.onRequest => 'Nur Mitglieder lesen, Neue lässt die Aufsicht ein',
  BoardAccess.closed => 'Nur Eingeladene lesen mit',
};

/// Steht überall, wo etwas in einen Kreis geht: in welchen und wer ihn liest.
class Reach extends StatelessWidget {
  const Reach(this.board, {super.key});

  final PluginBoard? board;

  @override
  Widget build(BuildContext context) {
    final board = this.board;
    if (board == null) return const SizedBox.shrink();
    final skin = context.skin;
    return Row(
      key: const Key('ask-reach'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          board.access == BoardAccess.open ? Icons.public : Icons.lock_outline,
          size: 16,
          color: skin.textMuted,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '${board.name}: ${showReach(board)}',
            style: TextStyle(color: skin.textMuted, fontSize: 13),
          ),
        ),
      ],
    );
  }
}

String showAnswers(int count) => switch (count) {
  0 => 'Noch keine Antwort',
  1 => '1 Antwort',
  _ => '$count Antworten',
};

/// Eine Frage in der Übersicht.
class QuestionTile extends StatelessWidget {
  const QuestionTile({
    super.key,
    required this.store,
    required this.entry,
    this.onOpen,
    this.selected = false,
  });

  final AskStore store;
  final Entry<Question> entry;
  final VoidCallback? onOpen;

  /// Steht auf breiten Fenstern gerade daneben.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final question = entry.value;
    final hands = store.hands(entry);
    final (answers, unread) = (store.proposals(entry), store.unread(entry));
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
              if (unread > 0)
                Tag('$unread neu', strong: true)
              else if (question.solved)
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
                  if (hands.isNotEmpty && !question.solved)
                    hands.any((h) => h.isOwn)
                        ? 'du kümmerst dich'
                        : '${shortName(hands.first.sender)} kümmert sich',
                ]),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.forum_outlined, size: 16, color: skin.textMuted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  showAnswers(answers),
                  style: TextStyle(
                    color: answers > 0 ? skin.text : skin.textMuted,
                    fontSize: 13,
                    fontWeight: answers > 0 ? FontWeight.w600 : null,
                  ),
                ),
              ),
              if (entry.card.images.isNotEmpty)
                Icon(
                  Icons.image_outlined,
                  size: 16,
                  color: skin.textMuted,
                  semanticLabel: 'Mit Bild',
                ),
              if (selected)
                Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: skin.accent,
                  semanticLabel: 'Ausgewählt',
                ),
            ],
          ),
        ],
      ),
    );
  }
}
