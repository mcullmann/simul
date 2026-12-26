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
              if ((dating.interested(mode), dating.sentLikes(mode))
                  case (final list, final sent)
                  when list.isNotEmpty || sent.isNotEmpty)
                (mode, list, sent),
        ];
        if (groups.isEmpty) {
          return const EmptyHint(
            icon: Icons.favorite_outline,
            text:
                'Hier steht, wer sich für dich interessiert und wem du '
                'geschrieben hast',
          );
        }
        return ListView(
          children: [
            for (final (mode, list, sent) in groups)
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
                        if (sent.isNotEmpty)
                          _Sent(dating: dating, mode: mode, sent: sent),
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

/// Wem man selbst Interesse gezeigt hat, zugeklappt: Es soll niemanden zum
/// Warten verleiten.
class _Sent extends StatelessWidget {
  const _Sent({required this.dating, required this.mode, required this.sent});

  final DatingController dating;
  final Mode mode;
  final List<Liked> sent;

  @override
  Widget build(BuildContext context) => Surface(
    padding: EdgeInsets.zero,
    child: ExpansionTile(
      key: Key('dating-sent-${mode.name}'),
      shape: const Border(),
      title: Text('Von dir (${sent.length})'),
      children: [
        for (final liked in sent)
          ListTile(
            title: EmojiText(
              liked.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: EmojiText(
              liked.text.isEmpty ? 'Ohne Text' : liked.text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: switch (liked.person) {
              final person? => () => openPage<void>(
                context,
                mode,
                PersonPage(dating: dating, person: person),
              ),
              null => null,
            },
            trailing: TextButton(
              key: Key('dating-withdraw-${liked.id}'),
              onPressed: () =>
                  attempt(context, () => dating.withdrawLike(liked)),
              child: const Text('Zurückziehen'),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Text(
            'Zurückgezogenes verschwindet beim anderen. Ob es schon gelesen '
            'wurde, weiß Simul nicht.',
            style: TextStyle(color: context.skin.textMuted, fontSize: 13),
          ),
        ),
      ],
    ),
  );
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
            Row(
              children: [
                if (interested.about.kind == AboutKind.photo)
                  if (dating
                          .photos(p.mode)
                          .elementAtOrNull(interested.about.photo)
                      case final own?)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(skin.controlRadius),
                        child: Image.memory(
                          own,
                          width: 40,
                          height: 50,
                          fit: BoxFit.cover,
                          cacheWidth: 120,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                Expanded(
                  child: EmojiText(
                    'Zu ${interested.about.label}',
                    style: TextStyle(color: skin.textMuted, fontSize: 13),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            EmojiText(
              interested.text,
              style: const TextStyle(fontSize: 17, height: 1.4),
            ),
          ],
          if (DatingController.warningsIn(interested.text).firstOrNull
              case final warning?) ...[
            const SizedBox(height: 10),
            Notice(
              key: Key('dating-like-warning-${person.id}'),
              strong: true,
              icon: Icons.gpp_maybe_outlined,
              text: warning.advice,
              actions: [ReportButton(dating: dating, person: person)],
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: Key('dating-decline-${person.id}'),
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
