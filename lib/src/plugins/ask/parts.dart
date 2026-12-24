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

/// Eine Frage als große Sprechblase. Sie soll klingen wie jemand, der fragt.
class QuestionBubble extends StatelessWidget {
  const QuestionBubble({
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
    final urgent = question.urgency == Urgency.now && !question.solved;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            color: urgent
                ? Color.alphaBlend(
                    skin.accent.withValues(alpha: .16),
                    skin.surfaceRaised,
                  )
                : skin.surfaceRaised,
            shape: _Bubble(skin.cardRadius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: Key('question-${entry.id}'),
              onTap: onOpen,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 26),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    EmojiText(
                      question.title,
                      style: TextStyle(
                        color: skin.text,
                        fontSize: 19,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (question.text.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      EmojiText(
                        question.text,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: skin.textMuted, height: 1.4),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (urgent) const Tag('Jetzt gerade', icon: Icons.bolt),
                        if (question.solved)
                          const Tag('Gelöst', icon: Icons.check),
                        Tag(question.topic.label, icon: question.topic.icon),
                        for (final way in question.ways)
                          Tooltip(
                            message: way.label,
                            child: Icon(
                              way.icon,
                              size: 18,
                              color: skin.textMuted,
                              semanticLabel: way.label,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
            child: Row(
              children: [
                store.host.avatar(entry.sender, size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Facts([
                    entry.isOwn ? 'Du' : shortName(entry.sender),
                    showAgo(entry.since),
                    if (question.place case final place?) place.name,
                    if (hands.isNotEmpty)
                      hands.any((h) => h.isOwn)
                          ? 'du kümmerst dich'
                          : '${shortName(hands.first.sender)} kümmert sich',
                  ]),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Rechteck mit runden Ecken und einer Spitze unten links zum Absender.
class _Bubble extends ShapeBorder {
  const _Bubble(this.radius);

  final double radius;
  static const _tail = 12.0;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final body = Rect.fromLTRB(
      rect.left,
      rect.top,
      rect.right,
      rect.bottom - _tail,
    );
    final tip = Path()
      ..moveTo(rect.left + 24, body.bottom - 1)
      ..lineTo(rect.left + 22, rect.bottom)
      ..lineTo(rect.left + 44, body.bottom - 1)
      ..close();
    return Path.combine(
      PathOperation.union,
      Path()..addRRect(RRect.fromRectAndRadius(body, Radius.circular(radius))),
      tip,
    );
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => _Bubble(radius * t);
}
