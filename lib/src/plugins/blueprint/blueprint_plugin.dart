import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'blueprint.dart';
import 'pages.dart';
import 'store.dart';
import 'values.dart';

/// Ein Bereich aus einer Datei. Aufbau der Datei in
/// `docs/bereich-aus-datei.md`.
class BlueprintPlugin extends SimulPlugin {
  BlueprintPlugin(this.blueprint);

  final Blueprint blueprint;
  late final _slot = StoreSlot((host) => BlueprintStore(host, blueprint));

  @override
  String get id => blueprint.id;
  @override
  String get name => blueprint.name;
  @override
  String get tagline => blueprint.tagline;
  @override
  IconData get icon => blueprint.icon;
  @override
  Color get color => blueprint.color;
  @override
  PluginGroup get group => blueprint.group;
  @override
  bool get discreet => blueprint.discreet;
  @override
  Set<PluginNeed> get needs => {
    PluginNeed.boards,
    PluginNeed.chats,
    if (blueprint.calls) PluginNeed.calls,
    if (blueprint.images > 0) PluginNeed.pictures,
  };

  /// Den Text schreibt Simul, nicht die Datei: Er soll stimmen.
  @override
  String get privacyNote => [
    'Dieser Bereich stammt aus einer Datei',
    blueprint.author.isEmpty ? '' : ' von ${blueprint.author}',
    '. Sie enthält kein Programm, nur Beschriftungen und Felder. ',
    'Deine Einträge lesen alle Mitglieder deiner ${blueprint.boardMany}, mit '
        'deinem Namen und deiner Matrix-ID. ',
    if (blueprint.access.contains(BoardAccess.open))
      'Was öffentlich ist, liest jeder und auch der Server. ',
    'Der Server sieht, wo du Mitglied bist und mit wem du schreibst, aber nicht '
        'was. Gemerktes und dein Ort für die Suche bleiben auf diesem Gerät.',
  ].join();

  @override
  void start(PluginHost host) => _slot.of(host);
  @override
  void stop(PluginHost host) => _slot.close(host);

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'entries',
      label: blueprint.entryMany,
      icon: blueprint.icon,
      build: (context, host) => BrowsePage(store: _slot.of(host)),
    ),
    PluginSection(
      id: 'mine',
      label: 'Meine',
      icon: Icons.person_outline,
      build: (context, host) => MinePage(store: _slot.of(host)),
    ),
  ];

  BlueprintProposal? _proposal(PluginCard card) => blueprint.proposals
      .where((p) => p.id == card.data['proposal'])
      .firstOrNull;

  @override
  Widget? buildCard(BuildContext context, PluginHost host, PluginCard card) {
    final skin = context.skin;
    switch (card.kind) {
      case helloKind:
        final text = card.data.text('text', 1000);
        return ChatPanel(
          icon: blueprint.icon,
          title: card.data.text('title', 200),
          children: [
            if (text.isNotEmpty)
              EmojiText(text, style: TextStyle(color: skin.text)),
          ],
        );
      case proposalKind:
        final proposal = _proposal(card);
        if (proposal == null) return null;
        final values = readValues(proposal.fields, card.data.child('values'));
        return ChatCards(
          host: host,
          chatId: card.roomId,
          builder: (context, cards) {
            final answer = BlueprintStore.answerTo(card, cards);
            return ChatPanel(
              icon: proposal.icon,
              title: proposal.label,
              children: [
                Details([
                  for (final field in proposal.fields)
                    (field.label, showValue(field, values[field.id])),
                ]),
                if (answer != null)
                  Tag(
                    answer ? proposal.accept : proposal.decline,
                    icon: answer ? Icons.check : Icons.close,
                    strong: answer,
                  )
                else if (card.isOwn)
                  Text(
                    'Wartet auf eine Antwort',
                    style: TextStyle(color: skin.textMuted),
                  )
                else
                  _Answers(
                    onAnswer: (yes) =>
                        _slot.of(host).answer(card, proposal, yes: yes),
                    proposal: proposal,
                  ),
              ],
            );
          },
        );
      case answerKind:
        final proposal = _proposal(card);
        final yes = card.data['yes'];
        if (proposal == null || yes is! bool) return null;
        return ChatPanel(
          icon: yes ? Icons.check : Icons.close,
          title:
              '${proposal.label}: ${yes ? proposal.accept : proposal.decline}',
        );
    }
    return null;
  }

  @override
  Widget? buildChatHeader(
    BuildContext context,
    PluginHost host,
    PluginChat chat,
  ) {
    final store = _slot.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final entry = store.find(entryOf(chat, host.me.id));
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RiskNotice(chat: chat),
            if (entry != null)
              ListTile(
                key: const Key('chat-entry'),
                leading: Icon(blueprint.icon, color: context.skin.accent),
                title: Text(
                  store.titleOf(entry.value),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => openPage<void>(
                  context,
                  EntryPage(store: store, id: entry.id),
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  List<PluginChatAction> chatActions(PluginHost host, PluginChat chat) => [
    for (final proposal in blueprint.proposals)
      PluginChatAction(
        id: proposal.id,
        label: proposal.label,
        icon: proposal.icon,
        run: (context) async {
          await openPage<void>(
            context,
            ProposalPage(
              host: host,
              proposal: proposal,
              onSend: (values) =>
                  _slot.of(host).propose(chat.id, proposal, values),
            ),
          );
        },
      ),
  ];

  @override
  Widget? buildTile(BuildContext context, PluginHost host) {
    final store = _slot.of(host);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final newest = store.all.where((e) => !e.isOwn).firstOrNull;
        return Text(
          newest == null ? blueprint.tagline : store.titleOf(newest.value),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}

class _Answers extends StatefulWidget {
  const _Answers({required this.onAnswer, required this.proposal});

  final Future<void> Function(bool yes) onAnswer;
  final BlueprintProposal proposal;

  @override
  State<_Answers> createState() => _AnswersState();
}

class _AnswersState extends State<_Answers> {
  bool _busy = false;

  Future<void> _answer(bool yes) async {
    setState(() => _busy = true);
    await attempt(context, () => widget.onAnswer(yes));
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      FilledButton(
        key: const Key('proposal-yes'),
        onPressed: _busy ? null : () => _answer(true),
        child: Text(widget.proposal.accept),
      ),
      OutlinedButton(
        key: const Key('proposal-no'),
        onPressed: _busy ? null : () => _answer(false),
        child: Text(widget.proposal.decline),
      ),
    ],
  );
}

/// Füllt einen Vorschlag aus.
class ProposalPage extends StatefulWidget {
  const ProposalPage({
    super.key,
    required this.host,
    required this.proposal,
    required this.onSend,
  });

  final PluginHost host;
  final BlueprintProposal proposal;
  final Future<void> Function(Values values) onSend;

  @override
  State<ProposalPage> createState() => _ProposalPageState();
}

class _ProposalPageState extends State<ProposalPage> {
  Values _values = const {};

  @override
  Widget build(BuildContext context) => FormPage(
    title: widget.proposal.label,
    action: 'Senden',
    missing: missingIn(widget.proposal.fields, _values),
    onSave: (context) => attempt(context, () => widget.onSend(_values)),
    children: [
      FieldForm(
        host: widget.host,
        fields: widget.proposal.fields,
        values: _values,
        onChanged: (values) => setState(() => _values = values),
      ),
    ],
  );
}
