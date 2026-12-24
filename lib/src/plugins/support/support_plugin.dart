import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'help_page.dart';
import 'post.dart';
import 'store.dart';
import 'talk_page.dart';

/// Selbsthilfe: kleine, geschützte Gruppen. Für Fremde nur mit einem Träger, der
/// sie begleitet. Aufbau und Grenzen in `docs/menschen.md`.
class SupportPlugin extends SimulPlugin {
  const SupportPlugin();

  @override
  String get id => 'support';
  @override
  String get name => 'Selbsthilfe';
  @override
  String get tagline => 'Austausch in kleinen, geschützten Gruppen.';
  @override
  IconData get icon => Icons.spa_outlined;
  @override
  Color get color => const Color(0xFF4A6470);
  @override
  PluginGroup get group => PluginGroup.help;
  @override
  bool get discreet => true;
  @override
  Set<PluginNeed> get needs => const {
    PluginNeed.boards,
    PluginNeed.chats,
    PluginNeed.signals,
  };
  @override
  String get privacyNote =>
      'Was du schreibst, lesen nur die Mitglieder der Gruppe, verschlüsselt. '
      'Der Server sieht aber, in welcher Gruppe dein Konto ist, und wie sie '
      'heißt. Mitglieder können deine Matrix-ID herausfinden, auch wenn über '
      'deinen Beiträgen ein anderer Name steht. Die Gruppen ersetzen keine '
      'Behandlung.';

  @override
  void start(PluginHost host) => SupportStore.of(host);
  @override
  void stop(PluginHost host) => SupportStore.slot.close(host);

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'talk',
      label: 'Gruppe',
      icon: Icons.forum_outlined,
      build: (context, host) => TalkPage(host: host),
    ),
    PluginSection(
      id: 'help',
      label: 'Hilfe jetzt',
      icon: Icons.support_outlined,
      build: (context, host) => HelpPage(host: host),
    ),
  ];

  @override
  Widget? buildCard(BuildContext context, PluginHost host, PluginCard card) {
    if (card.kind != helloKind) return null;
    final (alias, text) = (
      card.data.text('alias', Post.maxAlias),
      card.data.text('text', 1000),
    );
    if (text.isEmpty) return null;
    return ChatPanel(
      icon: icon,
      title: alias.isEmpty ? 'Aus deiner Gruppe' : '$alias aus deiner Gruppe',
      children: [EmojiText(text)],
    );
  }

  @override
  Widget? buildChatHeader(
    BuildContext context,
    PluginHost host,
    PluginChat chat,
  ) => soundsLikeCrisis(chat.lastText ?? '')
      ? CrisisNotice(host: host, own: false)
      : RiskNotice(chat: chat);

  /// Auf der Startseite steht nie, worum es geht.
  @override
  Widget? buildTile(BuildContext context, PluginHost host) => null;
}
