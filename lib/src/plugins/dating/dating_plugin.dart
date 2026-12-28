import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'chat_cards.dart';
import 'controller.dart';
import 'discover_page.dart';
import 'interest_page.dart';
import 'profile_page.dart';

/// Menschen kennenlernen: für eine Beziehung, für eine Nacht oder als Freunde.
/// Aufbau und Grenzen stehen in `docs/dating.md`.
class DatingPlugin extends SimulPlugin {
  const DatingPlugin();

  @override
  String get id => 'dating';
  @override
  String get name => 'Kennenlernen';
  @override
  String get tagline => 'Neue Leute in deiner Nähe';
  @override
  IconData get icon => Icons.favorite_outline;
  @override
  Color get color => const Color(0xFF8E2C48);
  @override
  PluginGroup get group => PluginGroup.people;
  @override
  bool get discreet => true;

  @override
  Set<PluginNeed> get needs => const {
    PluginNeed.boards,
    PluginNeed.chats,
    PluginNeed.signals,
    PluginNeed.pictures,
    PluginNeed.calls,
  };

  @override
  String get privacyNote =>
      'Dein Profil ist verschlüsselt, der Server kann es nicht lesen. Alle '
      'Mitglieder eines Treffpunkts können es aber lesen und kopieren, und '
      'beitreten darf jeder. Sie sehen auch deine Matrix-ID. Der Server sieht, '
      'dass du Mitglied eines Treffpunkts zum Kennenlernen bist und mit wem du '
      'dort schreibst. Wer schon Mitglied ist, dein Alter und deine Bilder '
      'prüft niemand. Deine Bedingungen, Übersprungenes und verdeckte Bilder '
      'bleiben auf deinem Gerät. Bevor dein Profil an einen neuen Treffpunkt '
      'geht, zählt Simul auf diesem Gerät, wie viele deiner privaten Kontakte '
      'dort sind. Die Zahl siehst nur du.';

  @override
  void start(PluginHost host) => DatingController.of(host);

  @override
  void stop(PluginHost host) => DatingController.drop(host);

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'discover',
      label: 'Entdecken',
      icon: Icons.explore_outlined,
      build: (context, host) => DiscoverPage(host: host),
    ),
    PluginSection(
      id: 'interest',
      label: 'Interesse',
      icon: Icons.favorite_outline,
      build: (context, host) => InterestPage(host: host),
    ),
    PluginSection(
      id: 'profile',
      label: 'Profil',
      icon: Icons.person_outline,
      build: (context, host) => ProfilePage(host: host),
    ),
  ];

  @override
  Widget? buildCard(BuildContext context, PluginHost host, PluginCard card) =>
      buildDatingCard(host, card);

  @override
  Widget? buildChatHeader(
    BuildContext context,
    PluginHost host,
    PluginChat chat,
  ) => DatingChatHeader(host: host, chat: chat);

  @override
  List<PluginChatAction> chatActions(PluginHost host, PluginChat chat) =>
      datingChatActions(host, chat);
}
