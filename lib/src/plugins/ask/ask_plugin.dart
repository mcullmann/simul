import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'pages.dart';
import 'question.dart';
import 'store.dart';

const _dates = Proposals(
  label: 'Termin vorschlagen',
  title: 'Terminvorschlag',
  ways: {'call': 'Anruf', 'meet': 'Treffen'},
  minutes: 60,
);

/// Frag jemanden: kurze Hilfe von einem Menschen, der es kann. Aufbau in
/// `docs/menschen.md`.
class AskPlugin extends SimulPlugin {
  const AskPlugin();

  @override
  String get id => 'ask';
  @override
  String get name => 'Frag jemanden';
  @override
  String get tagline => 'Kurze Hilfe von einem Menschen, der es kann.';
  @override
  IconData get icon => Icons.contact_support_outlined;
  @override
  Color get color => const Color(0xFF94482C);
  @override
  Set<PluginNeed> get needs => const {
    PluginNeed.boards,
    PluginNeed.chats,
    PluginNeed.calls,
  };
  @override
  PluginGroup get group => PluginGroup.help;
  @override
  String get privacyNote =>
      'Fragen sehen alle in deinem Kreis, mit deinem Namen und deiner '
      'Matrix-ID. Bei offenen Kreisen kann jeder mitlesen. Womit du helfen '
      'magst, bleibt auf diesem Gerät. Der Server sieht, mit wem du schreibst, '
      'aber nicht was.';

  @override
  void start(PluginHost host) => AskStore.of(host);
  @override
  void stop(PluginHost host) => AskStore.slot.close(host);

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'questions',
      label: 'Fragen',
      icon: Icons.question_answer_outlined,
      build: (context, host) => QuestionsPage(host: host),
    ),
    PluginSection(
      id: 'help',
      label: 'Helfen',
      icon: Icons.front_hand_outlined,
      build: (context, host) => HelpPage(host: host),
    ),
    PluginSection(
      id: 'solved',
      label: 'Gelöst',
      icon: Icons.lightbulb_outline,
      build: (context, host) => SolvedPage(host: host),
    ),
  ];

  @override
  List<PluginChatAction> chatActions(PluginHost host, PluginChat chat) => [
    _dates.action(host, chat),
  ];

  @override
  Widget? buildCard(BuildContext context, PluginHost host, PluginCard card) {
    switch (card.kind) {
      case introKind:
        final title = card.data.child('question').text('title', 120);
        if (title.isEmpty) return null;
        return ChatPanel(
          icon: Icons.front_hand_outlined,
          title: card.isOwn
              ? 'Du bietest deine Hilfe an'
              : '${shortName(card.sender)} kann helfen',
          children: [EmojiText(title)],
        );
      case solvedKind:
        final solution = card.data.text('solution', Question.maxText);
        return ChatPanel(
          icon: Icons.check_circle_outline,
          title: card.isOwn ? 'Du hast Danke gesagt' : 'Gelöst, danke',
          children: [if (solution.isNotEmpty) EmojiText(solution)],
        );
      default:
        return _dates.card(host, card);
    }
  }

  @override
  Widget? buildChatHeader(
    BuildContext context,
    PluginHost host,
    PluginChat chat,
  ) {
    final store = AskStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final entry = store.question(entryOf(chat, host.me.id));
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (entry != null)
              ListTile(
                dense: true,
                leading: Icon(entry.value.topic.icon),
                title: Text(
                  entry.value.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  entry.value.solved
                      ? 'Gelöst'
                      : entry.isOwn
                      ? 'Deine Frage'
                      : 'Du hilfst',
                ),
                trailing: entry.isOwn && !entry.value.solved
                    ? TextButton(
                        key: const Key('ask-chat-solved'),
                        onPressed: () =>
                            solve(context, store, entry, chatId: chat.id),
                        child: const Text('Ist gelöst'),
                      )
                    : null,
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
      OwnData(store: AskStore.of(host));

  @override
  Widget? buildTile(BuildContext context, PluginHost host) {
    final store = AskStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final (open, fitting) = (store.open.length, store.fitting.length);
        return Text(
          store.boards.isEmpty
              ? 'Finde deinen Kreis'
              : fitting > 0
              ? (fitting == 1
                    ? 'Bei einer Frage könntest du helfen'
                    : 'Bei $fitting Fragen könntest du helfen')
              : open == 0
              ? 'Gerade ist nichts offen'
              : open == 1
              ? '1 offene Frage'
              : '$open offene Fragen',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}
