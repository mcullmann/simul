import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'pages.dart';
import 'question.dart';
import 'safety.dart';
import 'solve.dart';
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
    PluginNeed.pictures,
    PluginNeed.signals,
  };
  @override
  PluginGroup get group => PluginGroup.help;
  @override
  String get privacyNote =>
      'Fragen, Antworten, Bilder und wer sich um etwas kümmert, sehen alle in '
      'deinem Kreis, mit Namen und Matrix-ID. In öffentlichen Kreisen kann '
      'jeder mitlesen, auch der Server. Schreibst du mit jemandem zu zweit, '
      'erfährt der Server mit wem und zu welcher Frage, aber nicht was. Womit '
      'du helfen magst und was du vormerkst, bleibt auf diesem Gerät. '
      'Beantwortete Fragen bleiben ein Jahr zum Nachlesen, danach zeigt Simul '
      'sie nicht mehr, der Server behält sie. Eigene Fragen ohne Antwort '
      'entfernt Simul 30 Tage nach dem Ablauf.';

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
      label: 'Nachlesen',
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
              : '${shortName(card.sender)} bietet Hilfe an',
          children: [EmojiText('Zur Frage „$title“')],
        );
      case solvedKind:
        final solution = card.data.text('solution', Question.maxText);
        final name = shortName(card.sender);
        // Abschließen kann nur, wer gefragt hat.
        final closes = _asker(host, card.roomId) == card.sender.id;
        if (!closes && solution.isEmpty) return const SizedBox.shrink();
        return ChatPanel(
          icon: closes ? Icons.check_circle_outline : Icons.chat_bubble_outline,
          title: !closes
              ? '$name schreibt'
              : card.isOwn
              ? 'Du hast Danke gesagt'
              : '$name sagt Danke, die Frage ist gelöst',
          children: [if (solution.isNotEmpty) EmojiText('„$solution“')],
        );
      default:
        return _dates.card(host, card);
    }
  }

  /// Wem die Frage gehört, um die es in einem Gespräch geht.
  static String? _asker(PluginHost host, String chatId) {
    final chat = AskStore.of(host).chats
        .where((c) => c.id == chatId)
        .firstOrNull;
    if (chat == null || entryOf(chat, host.me.id) == null) return null;
    return chat.about.text('owner', 255);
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
            if (entry != null &&
                entry.isOwn &&
                !store.knowsScreen &&
                (entry.value.ways.contains(Way.screen) ||
                    entry.value.ways.contains(Way.call)))
              Notice(
                key: const Key('screen-advice'),
                icon: Icons.shield_outlined,
                text: screenAdvice,
                actions: [
                  TextButton(
                    key: const Key('screen-known'),
                    onPressed: () => attempt(context, store.rememberScreen),
                    child: const Text('Verstanden'),
                  ),
                ],
              ),
            RiskNotice(chat: chat),
          ],
        );
      },
    );
  }

  @override
  Widget? buildSettings(BuildContext context, PluginHost host) {
    final store = AskStore.of(host);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListenableBuilder(
          listenable: store,
          builder: (context, _) => SwitchListTile(
            key: const Key('ask-verbatim'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Fragen in Meldungen zeigen'),
            subtitle: const Text(
              'Name und Wortlaut stehen dann auch auf dem Sperrbildschirm.',
            ),
            value: store.verbatim,
            onChanged: (on) => attempt(context, () => store.setVerbatim(on)),
          ),
        ),
        OwnData(store: store),
      ],
    );
  }

  @override
  Widget? buildTile(BuildContext context, PluginHost host) {
    final store = AskStore.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final (open, fitting) = (store.open.length, store.fitting.length);
        final news = [
          for (final q in [...store.mine, ...store.watched])
            if (store.unread(q) > 0) q,
        ].length;
        return Text(
          store.boards.isEmpty
              ? 'Finde deinen Kreis'
              : news > 0
              ? (news == 1 ? 'Neues zu einer Frage' : 'Neues zu $news Fragen')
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
