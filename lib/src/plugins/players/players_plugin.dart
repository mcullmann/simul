import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'area.dart';
import 'game.dart';
import 'shelf.dart';
import 'table_page.dart';

/// Mitspieler: Leute für Brettspiel, Sport und Computerspiel, nach Zeit und
/// Können. Aufbau in `docs/gemeinschaft.md`.
class PlayersPlugin extends RoundPlugin {
  const PlayersPlugin();

  @override
  String get id => 'players';
  @override
  String get name => 'Mitspieler';
  @override
  String get tagline => 'Leute für Brettspiel, Sport und Computerspiel.';
  @override
  IconData get icon => Icons.extension_outlined;
  @override
  Color get color => const Color(0xFF7A3A86);
  @override
  PluginGroup get group => PluginGroup.together;
  @override
  String get homeLabel => 'Runden';
  @override
  IconData get homeIcon => Icons.extension_outlined;
  @override
  String get privacyNote =>
      'Runden und Gesuche lesen die Mitglieder der Tafel, mit deinem Namen '
      'und deiner Matrix-ID, den Ort nur als Postleitzahlgebiet. Anfragen '
      'liest nur, wer die Runde anbietet. Der Server kennt die Mitglieder der '
      'Tafel und der Gruppen und deren Namen, sonst keine Inhalte. Dein Regal '
      'liegt nur auf diesem Gerät, die Gruppe sieht daraus nur, was du '
      'mitbringst.';

  @override
  Set<PluginNeed> get needs => {...super.needs, PluginNeed.services};

  @override
  List<ServiceUse> get services => const [
    ServiceUse(
      ServiceKind.lichess,
      why:
          'Legt auf deinen Wunsch eine offene Schachpartie an und stellt den '
          'Link in eure Gruppe. Lichess erfährt deine IP-Adresse, den '
          'Zeitpunkt und die Bedenkzeit, nicht deinen Namen.',
      writes: true,
    ),
  ];

  @override
  RoundArea get area => const PlayArea();

  @override
  List<PluginSection> get sections => [
    ...super.sections,
    PluginSection(
      id: 'shelf',
      label: 'Spiele',
      icon: Icons.shelves,
      build: (context, host) => ShelfPage(host: host),
    ),
  ];

  @override
  Widget? buildSettings(BuildContext context, PluginHost host) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ?super.buildSettings(context, host),
      ShelfData(host: host),
    ],
  );

  @override
  Widget? buildCard(BuildContext context, PluginHost host, PluginCard card) =>
      tableCard(host, card) ?? super.buildCard(context, host, card);

  @override
  Widget? buildChatHeader(
    BuildContext context,
    PluginHost host,
    PluginChat chat,
  ) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      ?super.buildChatHeader(context, host, chat),
      if (chat.isGroup) PickKeeper(host: host, chatId: chat.id),
    ],
  );

  @override
  List<PluginChatAction> chatActions(PluginHost host, PluginChat chat) {
    final round = area.storeOf(host).round(RoundStore.groupId(chat))?.value;
    final topic = round?.topic ?? '';
    return [
      if (chat.isGroup)
        PluginChatAction(
          id: 'table',
          label: TablePage.titleFor(topic),
          icon: Icons.extension_outlined,
          run: (context) => openPage<void>(
            context,
            TablePage(
              host: host,
              chatId: chat.id,
              topic: topic,
              game: round == null ? '' : Game.of(round).name,
            ),
          ),
        ),
      ...super.chatActions(host, chat),
    ];
  }
}
