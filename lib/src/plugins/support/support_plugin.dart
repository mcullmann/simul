import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'help_page.dart';
import 'own_page.dart';
import 'own_store.dart';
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
  String get tagline =>
      'Tagebuch und Plan nur für dich, Austausch in geschützten Gruppen.';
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
      'Tagebuch und Plan liegen verschlüsselt nur auf diesem Gerät. Was du in '
      'einer Gruppe schreibst, lesen nur die Mitglieder der Gruppe, verschlüsselt. '
      'Der Server sieht aber, in welcher Gruppe dein Konto ist, und wie sie '
      'heißt. Mitglieder können deine Matrix-ID herausfinden, auch wenn über '
      'deinen Beiträgen ein anderer Name steht. Die Gruppen ersetzen keine '
      'Behandlung. Eigene Beiträge entfernt Simul nach 90 Tagen ohne Antwort '
      'auch vom Server, abschaltbar in der Gruppe.';

  @override
  void start(PluginHost host) {
    SupportStore.of(host);
    OwnStore.of(host);
  }

  @override
  void stop(PluginHost host) {
    SupportStore.slot.close(host);
    OwnStore.close(host);
  }

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'own',
      label: 'Für dich',
      icon: Icons.edit_note_outlined,
      build: (context, host) => OwnPage(host: host),
    ),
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
    final store = SupportStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        // Woher jemand kommt, behauptet nur die Karte. Es steht deshalb nur da,
        // wenn die Person in einer gemeinsamen Gruppe so geschrieben hat.
        final name = card.isOwn ? alias : store.knownAs(card.sender.id, alias);
        return ChatPanel(
          icon: icon,
          title: card.isOwn
              ? 'Du schreibst als $alias'
              : name == null
              ? 'Nachricht'
              : '$name aus deiner Gruppe',
          children: [
            EmojiText(text),
            if (name == null && store.restored && !store.isFilling)
              const Notice(
                icon: Icons.help_outline,
                text:
                    'Diese Person hat in keiner deiner Gruppen unter diesem '
                    'Namen geschrieben.',
              ),
          ],
        );
      },
    );
  }

  @override
  Widget? buildChatHeader(
    BuildContext context,
    PluginHost host,
    PluginChat chat,
  ) {
    final text = chat.lastText ?? '';
    return soundsLikeCrisis(text)
        ? CrisisNotice(host: host, own: false)
        : leadsElsewhere(text)
        ? const Notice(
            key: Key('elsewhere'),
            strong: true,
            icon: Icons.shield_outlined,
            text:
                'Bleib lieber hier, wenn dich jemand zu einem anderen Dienst '
                'oder an deine Nummer lotsen will. So beginnen viele '
                'Betrugsversuche, und dort hilft dir niemand aus der Gruppe.',
          )
        : RiskNotice(chat: chat);
  }

  /// Auf der Startseite steht nie, worum es geht.
  @override
  Widget? buildTile(BuildContext context, PluginHost host) => null;
}
