import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import '../kit.dart';
import 'area.dart';
import 'pages.dart';
import 'store.dart';
import 'talk.dart';

/// Ein Bereich, der aus Runden besteht. Er nennt nur noch Namen, Farbe und seine
/// [RoundArea].
abstract class RoundPlugin extends SimulPlugin {
  const RoundPlugin();

  RoundArea get area;

  /// Beschriftung der ersten Seite und die Seite selbst.
  String get homeLabel;
  IconData get homeIcon;
  Widget home(PluginHost host) => RoundsPage(area: area, host: host);
  String get wishesLabel => 'Gesuche';

  @override
  Set<PluginNeed> get needs => const {
    PluginNeed.boards,
    PluginNeed.chats,
    PluginNeed.signals,
    PluginNeed.calls,
  };

  @override
  void start(PluginHost host) => area.storeOf(host);
  @override
  void stop(PluginHost host) => area.slot.close(host);

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'home',
      label: homeLabel,
      icon: homeIcon,
      build: (context, host) => home(host),
    ),
    PluginSection(
      id: 'wishes',
      label: wishesLabel,
      icon: Icons.person_search_outlined,
      build: (context, host) => WishesPage(area: area, host: host),
    ),
    PluginSection(
      id: 'mine',
      label: 'Meine',
      icon: Icons.event_available_outlined,
      build: (context, host) => MyRoundsPage(area: area, host: host),
    ),
  ];

  @override
  Widget? buildCard(BuildContext context, PluginHost host, PluginCard card) =>
      roundCard(host, card);

  @override
  Stream<String?>? chatTitle(PluginHost host, PluginChat chat) =>
      chat.isGroup ? area.storeOf(host).watchTitle(chat) : null;

  @override
  Widget? buildChatHeader(
    BuildContext context,
    PluginHost host,
    PluginChat chat,
  ) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      RiskNotice(chat: chat),
      if (chat.isGroup) RoundHeader(area: area, host: host, chat: chat),
    ],
  );

  @override
  List<PluginChatAction> chatActions(PluginHost host, PluginChat chat) =>
      roundActions(area, host, chat);

  @override
  Widget? buildSettings(BuildContext context, PluginHost host) =>
      OwnData(store: area.storeOf(host));

  @override
  Widget? buildTile(BuildContext context, PluginHost host) {
    final store = area.storeOf(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) =>
          Text(_summary(store), maxLines: 2, overflow: TextOverflow.ellipsis),
    );
  }

  String _summary(RoundStore store) {
    final requests = store.requests.length;
    if (requests > 0) {
      return requests == 1 ? '1 offene Anfrage' : '$requests offene Anfragen';
    }
    final next =
        [
          for (final round in store.attending)
            if (!round.value.cancelled) round,
          for (final round in store.mine)
            if (round.value.isRegular || round.value.start.isAfter(store.now))
              round,
        ]..sort(
          (a, b) => a.value.next(store.now).compareTo(b.value.next(store.now)),
        );
    if (next.firstOrNull?.value case final round?) {
      return '${round.when(store.now)}: ${round.title}';
    }
    return tagline;
  }
}
