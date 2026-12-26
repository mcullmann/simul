import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'calm_page.dart';
import 'own_store.dart';
import 'plan_page.dart';
import 'post.dart';
import 'store.dart';

/// Rufnummern, geordnet nach Land. Hierher führt jeder Hinweis auf eine Krise.
class HelpPage extends StatelessWidget {
  HelpPage({super.key, required this.host})
    : store = SupportStore.of(host),
      own = OwnStore.of(host);

  final PluginHost host;
  final SupportStore store;
  final OwnStore own;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([store, own]),
    builder: (context, _) {
      final skin = context.skin;
      return PageList(
        children: [
          const Notice(
            strong: true,
            icon: Icons.emergency_outlined,
            text:
                'Bist du oder ist jemand anderes in Gefahr, ruf den Notruf. '
                'Bleib nicht allein, bis Hilfe da ist.',
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('help-quit'),
              onPressed: host.leaveArea,
              icon: const Icon(Icons.exit_to_app),
              label: const Text('Schnell weg von hier'),
            ),
          ),
          if (!own.plan.isEmpty)
            FilledButton(
              key: const Key('help-plan'),
              onPressed: () =>
                  openPage<void>(context, PlanPage(host: host, store: own)),
              child: const Text('Mein Plan'),
            ),
          const Heading('Mit jemandem sprechen'),
          Segments(
            values: HelpCountry.values,
            selected: store.country,
            label: (country) => country.label,
            keyOf: (country) => Key('country-${country.name}'),
            onSelected: (country) =>
                attempt(context, () => store.setCountry(country)),
          ),
          const SizedBox(height: 12),
          for (final (name, number, hint) in helpNumbers[store.country]!)
            PhoneLine(name: name, number: number, hint: hint, host: host),
          const Heading('Für den Moment'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                key: const Key('help-breathe'),
                onPressed: () => openPage<void>(context, const BreathePage()),
                child: const Text('Ruhig atmen'),
              ),
              OutlinedButton(
                key: const Key('help-senses'),
                onPressed: () => openPage<void>(context, const SensesPage()),
                child: const Text('Im Raum ankommen'),
              ),
              if (own.isReady && own.plan.isEmpty)
                OutlinedButton(
                  key: const Key('help-plan-new'),
                  onPressed: () =>
                      openPage<void>(context, PlanPage(host: host, store: own)),
                  child: const Text('Plan anlegen'),
                ),
            ],
          ),
          if (store.country == HelpCountry.de) ...[
            const Heading('Lieber schreiben?'),
            Text(
              'Die TelefonSeelsorge berät auch im Chat und per Mail auf '
              'online.telefonseelsorge.de. Unter 25 hilft krisenchat.de rund um '
              'die Uhr.',
              style: TextStyle(color: skin.text, height: 1.5),
            ),
            const Heading('Eine Gruppe vor Ort finden'),
            Text(
              'Selbsthilfekontaktstellen kennen die Gruppen in deiner Nähe und '
              'helfen beim Gründen. Die Adressen stehen bei NAKOS auf nakos.de.',
              style: TextStyle(color: skin.text, height: 1.5),
            ),
          ],
          const SizedBox(height: 20),
          Text(
            'Austausch in einer Gruppe ersetzt keine Behandlung und keine '
            'Beratung.',
            style: TextStyle(color: skin.textMuted, height: 1.4),
          ),
        ],
      );
    },
  );
}

void openHelp(BuildContext context, PluginHost host) => openPage<void>(
  context,
  Scaffold(
    appBar: AppBar(title: const Text('Hilfe jetzt')),
    body: HelpPage(host: host),
  ),
);

/// Steht da, sobald ein Text nach einer Krise klingt.
class CrisisNotice extends StatelessWidget {
  const CrisisNotice({
    super.key,
    required this.host,
    this.own = true,
    this.alone = false,
  });

  final PluginHost host;

  /// Ob man selbst schreibt oder den Text von jemand anderem liest.
  final bool own;

  static const _phone =
      'Am Telefon erreichst du rund um die Uhr jemanden, kostenlos und ohne '
      'deinen Namen. Ist besetzt, versuch es noch einmal oder nimm die zweite '
      'Nummer.';

  /// Im Tagebuch, wo niemand mitliest.
  final bool alone;

  @override
  Widget build(BuildContext context) => Notice(
    key: const Key('crisis'),
    icon: Icons.support_outlined,
    title: own ? 'Du musst da nicht allein durch' : 'Das kann schwer wiegen',
    text: alone
        ? 'Das hier liest niemand außer dir. $_phone'
        : own
        ? 'Hier antwortet vielleicht erst morgen jemand. $_phone'
        : 'Du musst das nicht auffangen. Nenn der Person die Nummern, und sag '
              'der Begleitung Bescheid, wenn du dir Sorgen machst.',
    actions: [
      TextButton(
        key: const Key('crisis-help'),
        onPressed: () => openHelp(context, host),
        child: const Text('Hilfe zeigen'),
      ),
    ],
  );
}
