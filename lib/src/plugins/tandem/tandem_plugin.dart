import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'chat_parts.dart';
import 'pages.dart';
import 'store.dart';

const _dates = Proposals(
  label: 'Tandemstunde vorschlagen',
  title: 'Tandemstunde',
  ways: {'call': 'Anruf', 'video': 'Video', 'meet': 'Treffen'},
  minutes: 60,
);

/// Sprachtandem: Zwei Menschen bringen sich ihre Sprache bei. Aufbau in
/// `docs/menschen.md`.
class TandemPlugin extends SimulPlugin {
  const TandemPlugin();

  @override
  String get id => 'tandem';
  @override
  String get name => 'Sprachtandem';
  @override
  String get tagline => 'Zu zweit Sprachen lernen: deine gegen meine.';
  @override
  IconData get icon => Icons.translate;
  @override
  Color get color => const Color(0xFF1D6B8A);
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
      'Dein Profil lesen die Mitglieder deiner Treffpunkte, mit deinem Namen '
      'und deiner Matrix-ID. Der Vergleich und deine Wörter bleiben auf diesem '
      'Gerät. Der Server sieht, an welchem Treffpunkt du bist und mit wem du '
      'schreibst, aber nicht was.';

  @override
  void start(PluginHost host) => TandemStore.of(host);
  @override
  void stop(PluginHost host) => TandemStore.slot.close(host);

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'people',
      label: 'Finden',
      icon: Icons.people_outline,
      build: (context, host) => PeoplePage(host: host),
    ),
    PluginSection(
      id: 'words',
      label: 'Wörter',
      icon: Icons.style_outlined,
      build: (context, host) => WordsPage(host: host),
    ),
    PluginSection(
      id: 'me',
      label: 'Profil',
      icon: Icons.badge_outlined,
      build: (context, host) => MePage(host: host),
    ),
  ];

  @override
  Widget? buildCard(BuildContext context, PluginHost host, PluginCard card) =>
      tandemCard(context, host, card) ?? _dates.card(host, card);

  @override
  List<PluginChatAction> chatActions(PluginHost host, PluginChat chat) => [
    _dates.action(host, chat),
    ...tandemActions(host, chat),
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
      SessionHeader(host: host, chat: chat),
      NextDate(host: host, chat: chat, proposals: _dates),
      RiskNotice(chat: chat),
    ],
  );

  @override
  Widget? buildSettings(BuildContext context, PluginHost host) =>
      OwnData(store: TandemStore.of(host));

  @override
  Widget? buildTile(BuildContext context, PluginHost host) {
    final store = TandemStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final (due, found) = (
          store.due.length,
          store.matches.where((m) => m.$2.isMutual).length,
        );
        return Text(
          store.profile == null
              ? 'Sag, welche Sprache du lernst'
              : due > 0
              ? (due == 1
                    ? '1 Wort zum Wiederholen'
                    : '$due Wörter zum Wiederholen')
              : found == 0
              ? 'Noch kein passendes Tandem'
              : found == 1
              ? '1 passendes Tandem'
              : '$found passende Tandems',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}
