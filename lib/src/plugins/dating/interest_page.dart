import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'catalog.dart';
import 'controller.dart';
import 'look.dart';
import 'model.dart';
import 'person_view.dart';

/// Wer Interesse an einem hat, vollständig und für alle gleich.
class InterestPage extends StatelessWidget {
  const InterestPage({super.key, required this.host});

  final PluginHost host;

  @override
  Widget build(BuildContext context) {
    final dating = DatingController.of(host);
    return ListenableBuilder(
      listenable: dating,
      builder: (context, _) {
        final groups = [
          for (final mode in Mode.values)
            if (dating.hasProfile(mode))
              if (dating.interested(mode) case final list when list.isNotEmpty)
                (mode, list),
        ];
        if (groups.isEmpty) {
          return const EmptyHint(
            icon: Icons.favorite_outline,
            text: 'Hier steht, wer sich für dich interessiert',
          );
        }
        return ListView(
          children: [
            for (final (mode, list) in groups)
              ModeScope(
                mode: mode,
                child: LayoutBuilder(
                  builder: (context, box) => Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: ((box.maxWidth - 680) / 2).clamp(
                        16,
                        double.infinity,
                      ),
                      vertical: 20,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          mode.label,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        for (final i in list)
                          _InterestedCard(
                            key: ValueKey(i.signalId),
                            dating: dating,
                            interested: i,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _InterestedCard extends StatelessWidget {
  const _InterestedCard({
    super.key,
    required this.dating,
    required this.interested,
  });

  final DatingController dating;
  final Interested interested;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final person = interested.person;
    final p = person.profile;
    return Surface(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => openPage<void>(
              context,
              p.mode,
              PersonPage(dating: dating, person: person),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(skin.controlRadius),
                  child: SizedBox(
                    width: 72,
                    height: 88,
                    child: ProfilePhoto(
                      host: dating.host,
                      person: person,
                      showHint: false,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      EmojiText(
                        '${p.name}, ${p.age}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        distanceLabel(person.fit.km),
                        style: TextStyle(color: skin.textMuted),
                      ),
                      if (interested.text.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text('mag dein Profil'),
                        ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: skin.textMuted),
              ],
            ),
          ),
          if (interested.text.isNotEmpty) ...[
            const SizedBox(height: 12),
            EmojiText(
              'Zu ${interested.about.label}',
              style: TextStyle(color: skin.textMuted, fontSize: 13),
            ),
            const SizedBox(height: 2),
            EmojiText(
              interested.text,
              style: const TextStyle(fontSize: 17, height: 1.4),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: Key('dating-decline-${person.id}'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: skin.text,
                    side: BorderSide(color: skin.divider),
                  ),
                  onPressed: () => attempt(
                    context,
                    () => dating.decline(p.mode, interested),
                  ),
                  child: const Text('Kein Interesse'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  key: Key('dating-accept-${person.id}'),
                  onPressed: () => p.mode == Mode.tonight
                      ? sendLike(context, dating, person)
                      : react(
                          context,
                          dating,
                          person,
                          const About(AboutKind.profile),
                        ),
                  child: Text(p.mode == Mode.tonight ? 'Ja' : 'Antworten'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
