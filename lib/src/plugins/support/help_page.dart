import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'post.dart';
import 'store.dart';

/// Rufnummern, geordnet nach Land. Hierher führt jeder Hinweis auf eine Krise.
class HelpPage extends StatelessWidget {
  HelpPage({super.key, required PluginHost host})
    : store = SupportStore.of(host);

  final SupportStore store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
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
          const SizedBox(height: 8),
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
            PhoneLine(name: name, number: number, hint: hint),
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
  const CrisisNotice({super.key, required this.host, this.own = true});

  final PluginHost host;

  /// Ob man selbst schreibt oder den Text von jemand anderem liest.
  final bool own;

  @override
  Widget build(BuildContext context) => Notice(
    key: const Key('crisis'),
    icon: Icons.support_outlined,
    title: own ? 'Du musst da nicht allein durch' : 'Das kann schwer wiegen',
    text: own
        ? 'Hier antwortet vielleicht erst morgen jemand. Am Telefon ist sofort '
              'jemand da, kostenlos und ohne deinen Namen.'
        : 'Du musst das nicht auffangen. Nenn der Person die Nummern, und sag '
              'der Begleitung Bescheid, wenn du dir Sorgen machst.',
    actions: [
      TextButton(
        key: const Key('crisis-help'),
        onPressed: () => openHelp(context, host),
        child: const Text('Nummern zeigen'),
      ),
    ],
  );
}
