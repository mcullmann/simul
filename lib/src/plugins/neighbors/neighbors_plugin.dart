import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'note.dart';
import 'pages.dart';
import 'store.dart';

const _dates = Proposals(
  label: 'Termin vorschlagen',
  title: 'Terminvorschlag',
  ways: {},
  minutes: 60,
);

/// Nachbarschaft: der Aushang für Haus, Straße oder Dorf. Aufbau in
/// `docs/menschen.md`.
class NeighborsPlugin extends SimulPlugin {
  const NeighborsPlugin();

  @override
  String get id => 'neighbors';
  @override
  String get name => 'Nachbarschaft';
  @override
  String get tagline => 'Hilfe, Pakete, Leihen und Hinweise im Haus oder Dorf.';
  @override
  IconData get icon => Icons.holiday_village_outlined;
  @override
  Color get color => const Color(0xFF5C6B1E);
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
      'Zettel lesen nur die Mitglieder deiner Nachbarschaft, mit deinem Namen '
      'und deiner Matrix-ID. Der Server kennt den Namen der Nachbarschaft und '
      'ihre Mitglieder, aber nicht die Zettel. Auch er sieht, mit wem du '
      'schreibst.';

  @override
  void start(PluginHost host) => NeighborStore.of(host);
  @override
  void stop(PluginHost host) => NeighborStore.slot.close(host);

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'street',
      label: 'Aushang',
      icon: Icons.push_pin_outlined,
      build: (context, host) => StreetPage(host: host),
    ),
    PluginSection(
      id: 'shelf',
      label: 'Leihen',
      icon: Icons.shelves,
      build: (context, host) => ShelfPage(host: host),
    ),
    PluginSection(
      id: 'facts',
      label: 'Gut zu wissen',
      icon: Icons.lightbulb_outline,
      build: (context, host) => FactsPage(host: host),
    ),
  ];

  @override
  List<PluginChatAction> chatActions(PluginHost host, PluginChat chat) => [
    // Beides ist für zwei gedacht.
    if (!chat.isGroup) ...[
      _dates.action(host, chat),
      NeighborStore.of(host).loans.action(chat),
    ],
  ];

  @override
  Widget? buildCard(BuildContext context, PluginHost host, PluginCard card) {
    if (card.kind != introKind) {
      return NeighborStore.of(host).loans.card(card) ?? _dates.card(host, card);
    }
    final title = card.data.text('title', Note.maxTitle);
    final type = card.data.pick('type', NoteType.values);
    if (title.isEmpty || type == null) return null;
    return ChatPanel(
      icon: type.icon,
      title: type.answer,
      children: [EmojiText(title)],
    );
  }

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
  Widget? buildSettings(BuildContext context, PluginHost host) {
    final store = NeighborStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Heading('Bei neuen Zetteln melden'),
          Choices(
            values: NoteType.values,
            selected: store.wanted.contains,
            label: (type) => type.label,
            onTap: (type) => attempt(
              context,
              () => store.setWanted(
                store.wanted.contains(type)
                    ? ({...store.wanted}..remove(type))
                    : {...store.wanted, type},
              ),
            ),
          ),
          SwitchListTile(
            key: const Key('alarms'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Eiliges immer melden'),
            value: store.alarms,
            onChanged: (value) =>
                attempt(context, () => store.setAlarms(value)),
          ),
          const SizedBox(height: 16),
          OwnData(store: store),
        ],
      ),
    );
  }

  @override
  Widget? buildTile(BuildContext context, PluginHost host) {
    final store = NeighborStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Text(
        store.boards.isEmpty
            ? 'Wer wohnt nebenan?'
            : store.open.firstOrNull?.value.title ?? 'Alles ruhig',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
