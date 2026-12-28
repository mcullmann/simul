import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'edit_page.dart';
import 'home.dart';
import 'home_page.dart';
import 'parts.dart';
import 'store.dart';
import 'swap.dart';

/// Tauschmöglichkeiten zu zweit und zu dritt.
class SwapPage extends StatelessWidget {
  SwapPage({super.key, required PluginHost host})
    : store = LivingStore.of(host);

  final LivingStore store;

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: store,
    start: livingStart(store),
    builder: (context) {
      final skin = context.skin;
      final (swaps, rings) = (store.mySwaps, store.rings);
      return PageList(
        children: [
          if (swaps.isEmpty &&
              store.mine.any(
                (h) => h.value.reserved && h.value.type == HomeType.swap,
              )) ...[
            const Heading('Deine Wohnung ist reserviert'),
            Text(
              'Solange sucht Simul keinen Tausch. Unter „Meine“ kannst du sie '
              'wieder freigeben.',
              style: TextStyle(color: skin.text, height: 1.5),
            ),
            const SizedBox(height: 16),
          ] else if (swaps.isEmpty) ...[
            const Heading('Tauschen statt suchen'),
            Text(
              'Trag deine Wohnung ein und was du suchst. Simul vergleicht auf '
              'deinem Gerät, wer zu dir passt, auch über drei Ecken: Du ziehst '
              'zu A, A zu B und B zu dir.',
              style: TextStyle(color: skin.text, height: 1.5),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('swap-new'),
              onPressed: () => openPage<bool>(
                context,
                EditHome(store: store, type: HomeType.swap),
              ),
              child: const Text('Wohnung zum Tausch eintragen'),
            ),
          ] else ...[
            Heading(
              rings.isEmpty
                  ? 'Noch kein passender Tausch'
                  : rings.length == 1
                  ? '1 Tauschmöglichkeit'
                  : '${rings.length} Tauschmöglichkeiten',
              hint: rings.isEmpty
                  ? 'Simul meldet sich, sobald einer entsteht. Je weiter dein '
                        'Umkreis, desto eher klappt es.'
                  : null,
            ),
            for (final ring in rings)
              RingPanel(
                store: store,
                ring: ring,
                onOpen: (entry) => openHome(context, store, entry.id),
              ),
          ],
          const SizedBox(height: 8),
          const Notice(
            icon: Icons.gavel_outlined,
            title: 'Ohne Vermieter geht es nicht',
            text:
                'Alle beteiligten Vermieter müssen schriftlich zustimmen. '
                'Kündigt erst, wenn die neuen Verträge feststehen. Die neue '
                'Miete kann höher sein als die alte.',
          ),
        ],
      );
    },
  );
}

/// Ein Tausch als Liste der Umzüge.
class RingPanel extends StatelessWidget {
  const RingPanel({
    super.key,
    required this.store,
    required this.ring,
    required this.onOpen,
  });

  final LivingStore store;
  final SwapRing ring;
  final ValueChanged<Entry<Home>> onOpen;

  Future<void> _talk(BuildContext context) async {
    if (store.chatOf(ring) case final known?) {
      store.host.openChat(known);
      return;
    }
    if (store.invitesFrom(ring).firstOrNull case final invite?) {
      store.host.openChat(invite.id);
      return;
    }
    final [a, b] = [
      for (final home in ring.homes.skip(1)) shortName(home.sender),
    ];
    final sure = await confirm(
      context,
      title: 'Zu dritt reden?',
      text:
          '$a und $b bekommen eine Einladung in ein gemeinsames, '
          'verschlüsseltes Gespräch. Beide sehen, wer eingeladen ist, und '
          'entscheiden selbst, ob sie beitreten.',
      action: 'Einladen',
    );
    if (!sure || !context.mounted) return;
    await attempt(
      context,
      () async => store.host.openChat(await store.talkTogether(ring)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final homes = ring.homes;
    return Panel(
      key: Key('ring-${homes.skip(1).map((h) => h.sender.name).join('-')}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Facts([ring.isDirect ? 'Direkter Tausch' : 'Tausch zu dritt']),
          for (final (i, from) in homes.indexed)
            if (homes[(i + 1) % homes.length] case final to)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: store.host.avatar(from.sender, size: 36),
                title: Text(
                  '${from.isOwn ? 'Du ziehst' : '${shortName(from.sender)} zieht'} '
                  '${to.isOwn ? 'zu dir' : 'zu ${shortName(to.sender)}'}',
                  style: TextStyle(
                    color: skin.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  [?to.value.place?.name, ...to.value.facts].join(' · '),
                ),
                trailing: to.isOwn ? null : const Icon(Icons.chevron_right),
                onTap: to.isOwn ? null : () => onOpen(to),
              ),
          if (!ring.isDirect)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('ring-talk'),
                onPressed: () => _talk(context),
                icon: const Icon(Icons.forum_outlined),
                label: Text(
                  store.chatOf(ring) != null
                      ? 'Zum gemeinsamen Gespräch'
                      : store.invitesFrom(ring).isEmpty
                      ? 'Zu dritt reden'
                      : 'Einladung ansehen',
                ),
              ),
            ),
        ],
      ),
    );
  }
}
