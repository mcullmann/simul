import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'catalog.dart';
import 'controller.dart';
import 'look.dart';
import 'matching.dart';
import 'model.dart';
import 'person_view.dart';

/// Freundschaft: Zuerst steht, was man zusammen tun könnte, dann erst, wer es
/// ist. Bilder bleiben klein.
class FriendsView extends StatefulWidget {
  const FriendsView({super.key, required this.dating});

  final DatingController dating;

  @override
  State<FriendsView> createState() => _FriendsViewState();
}

class _FriendsViewState extends State<FriendsView> {
  /// Nur Leute mit diesem Interesse.
  String? _only;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final dating = widget.dating;
    final all = dating.fresh(Mode.friends);
    bool shares(Person p, String key) =>
        p.fit.common.any((c) => c.mine.key == key);
    final mine = [
      for (final i in dating.profile(Mode.friends).interests)
        (i, all.where((p) => shares(p, i.key)).length),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final only = _only;
    final people = only == null
        ? all
        : all.where((p) => shares(p, only)).toList();
    return LayoutBuilder(
      builder: (context, box) {
        final side = ((box.maxWidth - 1120) / 2).clamp(16.0, double.infinity);
        final columns = box.maxWidth >= 820 ? 2 : 1;
        return ListView(
          padding: const EdgeInsets.only(bottom: 28),
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side, 10, side, 10),
              child: const Text(
                'Worauf hast du Lust?',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
            ),
            SizedBox(
              height: 96,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: side),
                children: [
                  for (final (interest, count) in mine)
                    _InterestTile(
                      interest: interest,
                      count: count,
                      selected: _only == interest.key,
                      onTap: () => setState(
                        () =>
                            _only = _only == interest.key ? null : interest.key,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            if (people.isEmpty)
              Padding(
                padding: const EdgeInsets.all(40),
                child: EmptyHint(
                  icon: Icons.groups_outlined,
                  text: only == null
                      ? 'Gerade ist niemand Neues da'
                      : 'Dafür hat sich noch niemand gefunden',
                ),
              ),
            for (var i = 0; i < people.length; i += columns)
              Padding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 14),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var c = 0; c < columns; c++) ...[
                        if (c > 0) const SizedBox(width: 14),
                        Expanded(
                          child: i + c < people.length
                              ? _FriendCard(
                                  dating: dating,
                                  person: people[i + c],
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            if (dating.lastPassed != null)
              Center(
                child: TextButton.icon(
                  key: const Key('dating-undo'),
                  onPressed: () => dating.undoPass(Mode.friends),
                  icon: Icon(Icons.undo, color: skin.accent),
                  label: const Text('Letzten zurückholen'),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _InterestTile extends StatelessWidget {
  const _InterestTile({
    required this.interest,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final Interest interest;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final color = interestColor(context, interest.name);
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          key: Key('dating-interest-${interest.key}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(skin.cardRadius),
          child: Ink(
            width: 132,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: skin.surface,
              borderRadius: BorderRadius.circular(skin.cardRadius),
              border: Border.all(
                color: selected ? skin.accent : skin.surface,
                width: 1.5,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(interestIcon(interest.name), color: color, size: 24),
                    const Spacer(),
                    Text(
                      '$count',
                      style: TextStyle(
                        color: skin.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                EmojiText(
                  interest.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FriendCard extends StatelessWidget {
  const _FriendCard({required this.dating, required this.person});

  final DatingController dating;
  final Person person;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final p = person.profile;
    final fit = person.fit;
    final plan = planFor(person);
    return Surface(
      key: Key('dating-friend-${person.id}'),
      margin: EdgeInsets.zero,
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: () => openPage<void>(
          context,
          Mode.friends,
          PersonPage(dating: dating, person: person),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox.square(
                    dimension: 48,
                    child: ClipOval(
                      child: ProfilePhoto(
                        host: dating.host,
                        person: person,
                        showHint: false,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        EmojiText(
                          '${p.name}, ${p.age}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          distanceLabel(fit.km),
                          style: TextStyle(color: skin.textMuted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: Key('dating-hide-${person.id}'),
                    tooltip: 'Ausblenden',
                    onPressed: () => dating.pass(Mode.friends, person),
                    icon: Icon(Icons.close, color: skin.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (fit.common.isEmpty)
                Text(
                  p.interests.take(4).map((i) => i.name).join(', '),
                  style: TextStyle(color: skin.textMuted),
                )
              else
                for (final common in fit.common.take(3))
                  _CommonLine(common: common, name: p.name),
              if (fit.common.length > 3)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    'und ${fit.common.length - 3} weitere',
                    style: TextStyle(color: skin.textMuted),
                  ),
                ),
              const Spacer(),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonal(
                  onPressed: () => react(
                    context,
                    dating,
                    person,
                    fit.common.isEmpty
                        ? const About(AboutKind.profile)
                        : About(AboutKind.interest, fit.common.first.mine.name),
                    draft: plan?.message ?? '',
                  ),
                  child: Text(
                    plan?.label ?? 'Anschreiben',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CommonLine extends StatelessWidget {
  const _CommonLine({required this.common, required this.name});

  final Common common;
  final String name;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final theirs = common.theirs;
    final detail = common.teaches
        ? theirs.wish == Wish.teach
              ? '$name zeigt es dir gern'
              : '$name möchte es von dir lernen'
        : [
            interestLevels[theirs.level],
            if (theirs.note.isNotEmpty) theirs.note,
          ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(
            interestIcon(theirs.name),
            color: interestColor(context, theirs.name),
            size: 24,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(
                  theirs.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                EmojiText(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ein konkreter Vorschlag aus dem, was beide mögen und wann beide können.
({String label, String message})? planFor(Person person) {
  final best = person.fit.common.firstOrNull;
  if (best == null) return null;
  final slots = person.fit.sharedTimes.toList()..sort();
  final name = best.mine.name;
  if (slots.isEmpty) {
    return (
      label: '$name vorschlagen',
      message: 'Hallo ${person.profile.name}, hast du Lust auf $name?',
    );
  }
  final when = slotName(slots.first);
  return (
    label: '$name, $when',
    message:
        'Hallo ${person.profile.name}, hast du Lust auf $name? '
        'Bei mir ginge es $when.',
  );
}
