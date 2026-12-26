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
      'Bekanntenkreis. Dort stehen freie Wohnungen und Zimmer, Gesuche und '
      'Wohnungen zum Tauschen.',
  searchLabel: 'Stadt oder Hochschule',
  nameHint: 'Wohnen in Hameln',
  options: [sealedBoard, closedBoard, openBoard],
);

Widget livingStart(LivingStore store) =>
    BoardsView(store: store, words: livingBoards, isStart: true);

/// So breit wird eine Übersicht auf großen Fenstern.
const homesWidth = 1100.0;

/// Einträge in Reihen, so viele nebeneinander, wie gut lesbar sind. Jede Reihe
/// ist ein Kind der Liste, damit nur lädt, was zu sehen ist.
List<Widget> homeRows(double width, List<Widget> tiles) {
  final columns = (width.clamp(0, homesWidth) / 330).floor().clamp(1, 3);
  if (columns == 1) return tiles;
  return [
    for (var i = 0; i < tiles.length; i += columns)
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          for (var j = i; j < i + columns; j++)
            Expanded(
              child: j < tiles.length ? tiles[j] : const SizedBox.shrink(),
            ),
        ],
      ),
  ];
}

/// Merken und wieder vergessen.
class SaveButton extends StatelessWidget {
  const SaveButton({super.key, required this.store, required this.entry});

  final LivingStore store;
  final Entry<Home> entry;

  Future<void> _tap(BuildContext context) async {
    final known = store.savedHome(entry.id);
    if (known != null && known.note.isNotEmpty) {
      final sure = await confirm(
        context,
        title: 'Nicht mehr merken?',
        text: 'Deine Notiz dazu geht verloren.',
        action: 'Vergessen',
      );
      if (!sure || !context.mounted) return;
    }
    await attempt(context, () => store.toggleSaved(entry));
  }

  @override
  Widget build(BuildContext context) {
    final saved = store.savedHome(entry.id) != null;
    return IconButton(
      key: Key('save-${entry.id}'),
      tooltip: saved ? 'Nicht mehr merken' : 'Merken',
      isSelected: saved,
      onPressed: () => _tap(context),
      icon: Icon(
        saved ? Icons.bookmark : Icons.bookmark_outline,
        color: saved ? context.skin.accent : null,
      ),
    );
  }
}

/// Eine Wohnung oder ein Gesuch in der Übersicht.
class HomeTile extends StatelessWidget {
  const HomeTile({
    super.key,
    required this.store,
    required this.entry,
    required this.onOpen,
    this.footer,
  });

  final LivingStore store;
  final Entry<Home> entry;
  final VoidCallback onOpen;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final home = entry.value;
    final image = entry.card.images.firstOrNull;
    final fit = HabitFit.of(store.myHabits, home.habits);
    final open = home.isOpen(store.now);
    final rent = home.showRent;
    final main = home.type.isSeek ? home.title : rent ?? home.title;
    return Panel(
      key: Key('home-${entry.id}'),
      onTap: onOpen,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (home.type.hasHome)
            AspectRatio(
              // Nebeneinander sind alle gleich hoch, untereinander spart das
              // Fehlende Platz.
              aspectRatio:
                  image == null && MediaQuery.sizeOf(context).width < 700
                  ? 4
                  : 16 / 10,
              child: image == null
                  ? NoPicture(icon: home.type.icon)
                  : store.host.picture(image),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (home.type.isSeek) ...[
                      store.host.avatar(entry.sender, size: 44),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Facts([
                            home.type.label,
                            if (!open)
                              'abgelaufen'
                            else if (home.reserved)
                              'reserviert',
                          ]),
                          const SizedBox(height: 2),
                          EmojiText(
                            main,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: skin.text,
                              fontSize: home.type.isSeek ? 16 : 19,
                              height: 1.3,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!entry.isOwn) SaveButton(store: store, entry: entry),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (home.details.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            home.details.join(' · '),
                            style: TextStyle(color: skin.text, height: 1.35),
                          ),
                        ),
                      if (main != home.title)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: EmojiText(
                            home.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: skin.text, height: 1.35),
                          ),
                        ),
                      const SizedBox(height: 4),
                      Facts([
                        home.place?.name,
                        showDistance(store.filter.place, home.place),
                        if (home.place case final place?)
                          for (final spot in store.spots) spot.to(place),
                        if (home.type.shared &&
                            !entry.isOwn &&
                            fit.agreed.isNotEmpty)
                          'ähnlich: '
                              '${fit.agreed.take(3).map((h) => h.label).join(', ')}',
                      ]),
                      ?footer,
                    ],
                  ),
                ),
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
