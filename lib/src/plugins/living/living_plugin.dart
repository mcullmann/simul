import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'home.dart';
import 'pages.dart';
import 'store.dart';

const _dates = Proposals(
  label: 'Besichtigung vorschlagen',
  title: 'Besichtigung',
  ways: {'meet': 'Vor Ort', 'video': 'Per Video'},
  minutes: 45,
);

/// Wohnen: Zimmer in Wohngemeinschaften, Zwischenmiete und Wohnungstausch.
/// Aufbau in `docs/menschen.md`.
class LivingPlugin extends SimulPlugin {
  const LivingPlugin();

  @override
  String get id => 'living';
  @override
  String get name => 'Wohnen';
  @override
  String get tagline =>
      'Mitbewohner finden, zwischenmieten, Wohnungen tauschen.';
  @override
  IconData get icon => Icons.apartment_outlined;
  @override
  Color get color => const Color(0xFF6B5A40);
  @override
  PluginGroup get group => PluginGroup.local;
  @override
  Set<PluginNeed> get needs => const {
    PluginNeed.boards,
    PluginNeed.chats,
    PluginNeed.pictures,
    PluginNeed.calls,
  };
  @override
  String get privacyNote =>
      'Einträge lesen die Mitglieder des Wohnbretts, auf öffentlichen jeder, '
      'mit deinem Namen, deiner Matrix-ID und dem Postleitzahlgebiet. Der '
      'Vergleich für den Tausch läuft auf diesem Gerät. Der Server sieht, mit '
      'wem du schreibst, aber nicht was.';

  @override
  void start(PluginHost host) => LivingStore.of(host);
  @override
  void stop(PluginHost host) => LivingStore.slot.close(host);

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'find',
      label: 'Finden',
      icon: Icons.search,
      build: (context, host) => FindPage(host: host),
    ),
    PluginSection(
      id: 'swap',
      label: 'Tauschen',
      icon: Icons.swap_horiz,
      build: (context, host) => SwapPage(host: host),
    ),
    PluginSection(
      id: 'mine',
      label: 'Meine',
      icon: Icons.edit_note,
      build: (context, host) => MinePage(host: host),
    ),
  ];

  @override
  List<PluginChatAction> chatActions(PluginHost host, PluginChat chat) => [
    _dates.action(host, chat),
  ];

  @override
  Widget? buildCard(BuildContext context, PluginHost host, PluginCard card) {
    if (card.kind != introKind) return _dates.card(host, card);
    final home = card.data.text('home', 160);
    if (home.isEmpty) return null;
    final text = card.data.text('text', 2000);
    return ChatPanel(
      icon: Icons.apartment_outlined,
      title: home,
      children: [if (text.isNotEmpty) EmojiText(text)],
    );
  }

  @override
  Widget? buildChatHeader(
    BuildContext context,
    PluginHost host,
    PluginChat chat,
  ) {
    final store = LivingStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final entry = store.home(entryOf(chat, host.me.id));
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (entry != null)
              ListTile(
                dense: true,
                leading: Icon(entry.value.type.icon),
                title: Text(
                  entry.value.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    if (entry.value.reserved) 'reserviert',
                    ...entry.value.facts,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => openHome(context, store, entry),
              ),
            NextDate(host: host, chat: chat, proposals: _dates),
            RiskNotice(chat: chat),
          ],
        );
      },
    );
  }

  @override
  Widget? buildSettings(BuildContext context, PluginHost host) =>
      OwnData(store: LivingStore.of(host));

  @override
  Widget? buildTile(BuildContext context, PluginHost host) {
    final store = LivingStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final (rings, shown) = (store.rings.length, store.shown.length);
        return Text(
          store.boards.isEmpty
              ? 'Finde ein Wohnbrett'
              : rings > 0
              ? (rings == 1
                    ? '1 Tauschmöglichkeit'
                    : '$rings Tauschmöglichkeiten')
              : shown == 1
              ? '1 Eintrag'
              : '$shown Einträge',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}
