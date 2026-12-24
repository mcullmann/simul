import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'home.dart';
import 'store.dart';

const livingBoards = BoardWords(
  one: 'Wohnbrett',
  many: 'Wohnbretter',
  newOne: 'Wohnbrett eröffnen',
  icon: Icons.apartment_outlined,
  headline: 'Wohnen, ohne Makler',
  intro:
      'Ein Wohnbrett gehört zu einer Stadt, einer Hochschule oder einem '
      'Bekanntenkreis. Dort stehen freie Zimmer, Gesuche und Wohnungen zum '
      'Tauschen.',
  searchLabel: 'Stadt oder Hochschule',
  nameHint: 'Wohnen in Hameln',
  options: [sealedBoard, closedBoard, openBoard],
);

/// Eine Wohnung oder ein Gesuch in der Übersicht.
class HomeTile extends StatelessWidget {
  const HomeTile({
    super.key,
    required this.store,
    required this.entry,
    required this.onOpen,
  });

  final LivingStore store;
  final Entry<Home> entry;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final home = entry.value;
    final image = entry.card.images.firstOrNull;
    final fit = HabitFit.of(store.myHabits, home.habits);
    final open = home.isOpen(store.now);
    return Panel(
      key: Key('home-${entry.id}'),
      onTap: onOpen,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(skin.controlRadius),
            child: SizedBox.square(
              dimension: 92,
              child: image != null
                  ? store.host.picture(image)
                  : home.type == HomeType.seek
                  ? Center(child: store.host.avatar(entry.sender, size: 60))
                  : ColoredBox(
                      color: skin.divider,
                      child: Icon(home.type.icon, color: skin.textMuted),
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Facts([
                  home.type.label,
                  if (!open) 'abgelaufen' else if (home.reserved) 'reserviert',
                ], lines: 1),
                const SizedBox(height: 2),
                EmojiText(
                  home.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: skin.text,
                    fontSize: 16,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  home.facts.join(' · '),
                  style: TextStyle(color: skin.text, height: 1.3),
                ),
                const SizedBox(height: 4),
                Facts([
                  home.place?.name,
                  showDistance(store.filter.place, home.place),
                  if (home.type.shared && !entry.isOwn && fit.agreed.isNotEmpty)
                    'ähnlich: ${fit.agreed.take(3).map((h) => h.label).join(', ')}',
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Vergleicht Wohngewohnheiten in Worten statt in Prozent.
class HabitTable extends StatelessWidget {
  const HabitTable({super.key, required this.theirs, required this.mine});

  final Map<Habit, int> theirs;
  final Map<Habit, int> mine;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final fit = HabitFit.of(mine, theirs);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final MapEntry(key: habit, value: answer) in theirs.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 116,
                  child: Text(
                    habit.label,
                    style: TextStyle(color: skin.textMuted),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        habit.answers[answer],
                        style: TextStyle(color: skin.text),
                      ),
                      if (fit.talk.contains(habit))
                        Text(
                          'Bei dir: ${habit.answers[mine[habit]!]}',
                          style: TextStyle(color: skin.textMuted, fontSize: 13),
                        ),
                    ],
                  ),
                ),
                if (fit.agreed.contains(habit))
                  Icon(
                    Icons.check,
                    size: 20,
                    color: skin.accent,
                    semanticLabel: 'Passt',
                  )
                else if (fit.talk.contains(habit))
                  Icon(
                    Icons.forum_outlined,
                    size: 20,
                    color: skin.textMuted,
                    semanticLabel: 'Darüber reden',
                  ),
              ],
            ),
          ),
        if (fit.talk.isNotEmpty)
          Notice(
            text:
                'Über ${fit.talk.map((h) => '„${h.label}“').join(' und ')} '
                'solltet ihr vorher reden.',
          ),
      ],
    );
  }
}
