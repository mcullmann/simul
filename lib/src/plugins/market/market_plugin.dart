import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/own_data.dart';
import '../../plugin/kit/ui.dart';
import 'browse_page.dart';
import 'chat_parts.dart';
import 'mine_page.dart';
import 'saved_page.dart';
import 'store.dart';

/// Marktplatz: Anzeigen auf Matrix, ohne Werbung und ohne Vermittler. Aufbau
/// in `docs/marktplatz.md`.
class MarketPlugin extends SimulPlugin {
  const MarketPlugin();

  @override
  String get id => 'market';
  @override
  String get name => 'Marktplatz';
  @override
  String get tagline =>
      'Verkaufen, verschenken, leihen, tauschen und einander helfen.';
  @override
  IconData get icon => Icons.sell_outlined;
  @override
  Color get color => const Color(0xFF1E6470);
  @override
  Set<PluginNeed> get needs => const {
    PluginNeed.boards,
    PluginNeed.chats,
    // Etwas im Videoanruf vorführen, bevor man hinfährt.
    PluginNeed.calls,
    PluginNeed.pictures,
  };
  @override
  PluginGroup get group => PluginGroup.local;
  @override
  String get privacyNote =>
      'Anzeigen sind öffentlich, mit deinem Namen, deiner Matrix-ID und dem '
      'Postleitzahlgebiet. In geschlossenen Märkten lesen sie nur die '
      'Mitglieder. Gespräche lesen nur die Beteiligten. Der Server sieht, mit '
      'wem du schreibst, aber nicht, um welche Anzeige es geht. Suchen und '
      'Gemerktes bleiben auf diesem Gerät, dein Ort auch, solange du keine '
      'Anzeige aufgibst. Wer hier nicht mit dem privaten Namen auftreten '
      'möchte, richtet für den Marktplatz ein eigenes Konto ein.';

  /// Damit Suchaufträge auch melden, wenn der Bereich nicht offen ist.
  @override
  void start(PluginHost host) => MarketStore.of(host);

  @override
  void stop(PluginHost host) => MarketStore.close(host);

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'browse',
      label: 'Stöbern',
      icon: Icons.storefront_outlined,
      build: (context, host) => BrowsePage(host: host),
    ),
    PluginSection(
      id: 'saved',
      label: 'Gemerkt',
      icon: Icons.bookmark_border,
      build: (context, host) => SavedPage(host: host),
    ),
    PluginSection(
      id: 'mine',
      label: 'Meine',
      icon: Icons.sell_outlined,
      build: (context, host) => MinePage(host: host),
    ),
  ];

  @override
  Widget? buildChatHeader(
    BuildContext context,
    PluginHost host,
    PluginChat chat,
  ) => DealHeader(key: ValueKey(chat.id), host: host, chat: chat);

  @override
  Widget? buildCard(BuildContext context, PluginHost host, PluginCard card) =>
      dealCard(context, host, card);

  @override
  List<PluginChatAction> chatActions(PluginHost host, PluginChat chat) =>
      dealActions(host, chat);

  @override
  Widget? buildSettings(BuildContext context, PluginHost host) {
    final store = MarketStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: const Icon(Icons.place_outlined),
            title: const Text('Dein Ort'),
            subtitle: Text(store.home?.name ?? 'Nicht gewählt'),
            onTap: () => showPlaceDialog(context, store),
          ),
          ListTile(
            leading: const Icon(Icons.visibility_outlined),
            title: const Text('Ausgeblendete Anzeigen wieder zeigen'),
            subtitle: Text('${store.hidden.length} ausgeblendet'),
            enabled: store.hidden.isNotEmpty,
            onTap: store.unhideAll,
          ),
          SwitchListTile(
            key: const Key('market-drops'),
            secondary: const Icon(Icons.trending_down),
            title: const Text('Preissenkungen melden'),
            subtitle: const Text('Für Anzeigen, die du dir gemerkt hast'),
            value: store.tellsDrops,
            onChanged: (value) =>
                attempt(context, () => store.setTellsDrops(value)),
          ),
          ListTile(
            key: const Key('market-forget'),
            leading: const Icon(Icons.history_toggle_off),
            title: const Text('Suchen und Gemerktes vergessen'),
            subtitle: const Text(
              'Auch Suchaufträge, Personen, dein Ort und Entwürfe. Nur auf '
              'diesem Gerät.',
            ),
            onTap: () async {
              final sure = await confirm(
                context,
                title: 'Alles vergessen?',
                text:
                    'Suchaufträge, Personen, Gemerktes, Ausgeblendetes, dein '
                    'Ort und Entwürfe verschwinden von diesem Gerät. Deine Anzeigen und '
                    'Gespräche bleiben.',
                action: 'Vergessen',
              );
              if (!sure || !context.mounted) return;
              await attempt(context, store.forget, done: 'Vergessen');
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OwnData(store: store),
          ),
        ],
      ),
    );
  }

  @override
  Widget? buildTile(BuildContext context, PluginHost host) {
    final store = MarketStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final news = store.newCount;
        final open = store.visible.length;
        return Text(
          news > 0
              ? (news == 1
                    ? '1 neue Anzeige für dich'
                    : '$news neue Anzeigen für dich')
              : (store.boards.isEmpty
                    ? 'Finde deinen Markt'
                    : (open == 1 ? '1 Anzeige' : '$open Anzeigen')),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}
