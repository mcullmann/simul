import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';

/// Ein kleines Plugin für die Tests: ein schwarzes Brett.
class ExamplePlugin extends SimulPlugin {
  ExamplePlugin({
    this.id = 'brett',
    this.name = 'Brett',
    this.discreet = false,
    this.needs = const {...PluginNeed.values},
  });

  @override
  final String id;
  @override
  final String name;
  @override
  final bool discreet;
  @override
  final Set<PluginNeed> needs;

  /// Was gelaufen ist: `start` und `stop`.
  final List<String> log = [];
  PluginHost? host;

  /// Titel nach Raum, die der Server nicht kennt.
  final Map<String, Stream<String?>> titles = {};

  @override
  Stream<String?>? chatTitle(PluginHost host, PluginChat chat) =>
      titles[chat.id];

  @override
  String get tagline => 'Zettel aus der Nähe';
  @override
  IconData get icon => Icons.push_pin_outlined;
  @override
  Color get color => const Color(0xFFB4531A);
  @override
  String get privacyNote => 'Alle sehen deine Zettel und deinen Namen.';

  @override
  List<ServiceUse> get services => const [
    ServiceUse(
      ServiceKind.vikunja,
      why: 'Zeigt deine Aufgaben auf dem Brett.',
      writes: true,
    ),
    ServiceUse(ServiceKind.ics, why: 'Zeigt Termine auf dem Brett.'),
  ];

  /// Was der Bereich noch nicht an seinen Dienst gesendet hat.
  String? waiting;

  @override
  String? unsent(PluginHost host, String serviceId) => waiting;

  @override
  Future<void> forgetService(PluginHost host, String serviceId) {
    log.add('forget $serviceId');
    return hangs ? Completer<void>().future : Future.value();
  }

  /// [forgetService] kehrt nie zurück.
  bool hangs = false;

  @override
  void start(PluginHost host) {
    this.host = host;
    log.add('start');
  }

  @override
  void stop(PluginHost host) => log.add('stop');

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'wall',
      label: 'Zettel',
      icon: Icons.push_pin_outlined,
      build: (context, host) => const Text('Alle Zettel'),
    ),
    PluginSection(
      id: 'mine',
      label: 'Meine',
      icon: Icons.person_outline,
      build: (context, host) => const Text('Meine Zettel'),
    ),
  ];

  @override
  Widget? buildCard(BuildContext context, PluginHost host, PluginCard card) =>
      switch (card.data['titel']) {
        final String title => Text('Zettel: $title'),
        _ => null,
      };

  @override
  Widget? buildChatHeader(
    BuildContext context,
    PluginHost host,
    PluginChat chat,
  ) => switch (chat.about['titel']) {
    final String title => Text('Es geht um $title'),
    _ => null,
  };

  @override
  List<PluginChatAction> chatActions(PluginHost host, PluginChat chat) => [
    PluginChatAction(
      id: 'thanks',
      label: 'Danke',
      icon: Icons.favorite_border,
      run: (context) => host.sendText(chat.id, 'Danke!'),
    ),
  ];

  @override
  List<PluginChatAction> messageActions(
    PluginHost host,
    PluginChat chat,
    PluginMessage message,
  ) => [
    PluginChatAction(
      id: 'echo',
      label: 'Wiederholen',
      icon: Icons.repeat,
      run: (context) => host.sendText(
        chat.id,
        '${message.isOwn ? 'Ich' : 'Du'}: ${message.text}',
      ),
    ),
  ];

  @override
  Widget? buildTile(BuildContext context, PluginHost host) =>
      const Text('Drei neue Zettel');
}
