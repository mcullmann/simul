import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'chat_parts.dart';
import 'pages.dart';
import 'store.dart';

const _dates = Proposals(
  label: 'Termin vorschlagen',
  title: 'Terminvorschlag',
  ways: {'call': 'Anruf', 'meet': 'Treffen'},
  minutes: 60,
);

/// Generationen: Jung und Alt reden, erklären und lernen voneinander. Aufbau in
/// `docs/menschen.md`.
class GenerationsPlugin extends SimulPlugin {
  const GenerationsPlugin();

  @override
  String get id => 'generations';
  @override
  String get name => 'Generationen';
  @override
  String get tagline => 'Jung und Alt erzählen, erklären und lernen.';
  @override
  IconData get icon => Icons.diversity_1_outlined;
  @override
  Color get color => const Color(0xFF84506A);
  @override
  PluginGroup get group => PluginGroup.people;
  @override
  Set<PluginNeed> get needs => const {
    PluginNeed.boards,
    PluginNeed.chats,
    PluginNeed.calls,
  };
  @override
  String get privacyNote =>
      'Deinen Eintrag und deine Geschichten lesen die Mitglieder deiner '
      'Kreise, mit deinem Namen und deiner Matrix-ID. Der Merkzettel bleibt auf '
      'diesem Gerät. Der Server sieht, in welchem Kreis du bist und mit wem du '
      'schreibst, aber nicht was. Ob jemand wirklich volljährig ist, kann Simul '
      'nicht prüfen.';

  @override
  void start(PluginHost host) => GenerationsStore.of(host);
  @override
  void stop(PluginHost host) => GenerationsStore.slot.close(host);

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'people',
      label: 'Menschen',
      icon: Icons.people_outline,
      build: (context, host) => PeoplePage(host: host),
    ),
    PluginSection(
      id: 'stories',
      label: 'Erzählen',
      icon: Icons.menu_book_outlined,
      build: (context, host) => StoriesPage(host: host),
    ),
    PluginSection(
      id: 'help',
      label: 'Hilfe',
      icon: Icons.checklist_outlined,
      build: (context, host) => HelpPage(host: host),
    ),
  ];

  @override
  Widget? buildCard(BuildContext context, PluginHost host, PluginCard card) =>
      generationsCard(context, host, card) ?? _dates.card(host, card);

  @override
  List<PluginChatAction> chatActions(PluginHost host, PluginChat chat) => [
    _dates.action(host, chat),
    ...generationsActions(host, chat),
  ];

  @override
  Widget? buildChatHeader(
    BuildContext context,
    PluginHost host,
    PluginChat chat,
  ) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      NextDate(host: host, chat: chat, proposals: _dates),
      RiskNotice(chat: chat),
    ],
  );

  @override
  Widget? buildSettings(BuildContext context, PluginHost host) =>
      OwnData(store: GenerationsStore.of(host));

  @override
  Widget? buildTile(BuildContext context, PluginHost host) => ListenableBuilder(
    listenable: GenerationsStore.of(host),
    builder: (context, _) => Text(
      GenerationsStore.of(host).prompt,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    ),
  );
}
