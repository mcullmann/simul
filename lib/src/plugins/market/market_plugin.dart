import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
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
  Color get color => const Color(0xFF1D5C7A);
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
      'Mitglieder. Gespräche lesen nur die Beteiligten. Der Server '
      'sieht, mit wem du zu welcher Anzeige schreibst. Suchen, Gemerktes und '
      'dein Ort bleiben auf diesem Gerät.';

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
                    ? '1 neuer Treffer für deine Suchaufträge'
                    : '$news neue Treffer für deine Suchaufträge')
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
