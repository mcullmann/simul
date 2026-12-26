import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import '../kit.dart';
import 'area.dart';
import 'coming.dart';
import 'pages.dart';
import 'round.dart';
import 'store.dart';

/// Was in der Gruppe einer Runde steht. `null`: Die Karte gehört nicht hierher.
Widget? roundCard(PluginHost host, PluginCard card) {
  switch (card.kind) {
    case meetKind:
      final meet = Meet.of(card);
      if (meet == null) return null;
      return ChatPanel(
        icon: meet.cancelled
            ? Icons.event_busy_outlined
            : meet.isMove
            ? Icons.update_outlined
            : Icons.event_available_outlined,
        title: meet.cancelled
            ? 'Abgesagt'
            : meet.isOver(DateTime.now())
            ? 'Vorbei'
            : meet.isMove
            ? 'Verlegt'
            : 'So treffen wir uns',
        children: [
          Text(
            meet.title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          if (!meet.cancelled) ...[
            if (meet.was case final was? when meet.isMove)
              Text('Bisher ${was.plainWhen(DateTime.now())}'),
            Text(
              meet.isMove
                  ? 'Jetzt ${meet.plainWhen(DateTime.now())}'
                  : meet.when(DateTime.now()),
            ),
            if (meet.skips(DateTime.now()) case final skips?) Text(skips),
            if (meet.spot.isNotEmpty) SelectableText(meet.spot),
            if (meet.note.isNotEmpty) EmojiText(meet.note),
          ],
        ],
      );
    case stayKind:
      return ChatPanel(
        icon: Icons.check_circle_outline,
        title: card.isOwn
            ? 'Du bleibst dabei'
            : '${shortName(card.sender)} bleibt dabei',
      );
    case comingKind:
      final answer = Arrival.of(card);
      if (answer == null) return null;
      return ChatPanel(
        icon: answer.coming.icon,
        title: card.isOwn
            ? answer.toDraft().text
            : '${shortName(card.sender)} ${answer.label}',
        children: [Text(showDayNear(answer.start, DateTime.now()))],
      );
    default:
      return null;
  }
}

/// Knöpfe in der Gruppe einer Runde.
List<PluginChatAction> roundActions(
  RoundArea area,
  PluginHost host,
  PluginChat chat,
) {
  final store = area.storeOf(host);
  final entry = store.round(RoundStore.groupId(chat));
  return [
    if (entry != null && entry.isOwn && !entry.value.cancelled)
      PluginChatAction(
        id: 'spot',
        label: '${area.spotLabelFor(entry.value)} ändern',
        icon: Icons.place_outlined,
        run: (context) => openSheet<void>(
          context,
          SpotSheet(area: area, store: store, round: entry),
        ),
      ),
    if (chat.isGroup)
      PluginChatAction(
        id: 'next',
        label: 'Nächsten Termin finden',
        icon: Icons.event_outlined,
        run: (context) => host.openTool(context, chat.id, GroupTool.meeting),
      ),
  ];
}

/// Ändert den genauen Treffpunkt und den Hinweis dazu.
class SpotSheet extends StatefulWidget {
  const SpotSheet({
    super.key,
    this.hint = 'Sehen nur die Zugesagten.',
    required this.area,
    required this.store,
    required this.round,
  });

  final String hint;
  final RoundArea area;
  final RoundStore store;
  final Entry<Round> round;

  @override
  State<SpotSheet> createState() => _SpotSheetState();
}

class _SpotSheetState extends State<SpotSheet> {
  late final _spot = TextEditingController(
    text: widget.store.spotOf(widget.round.key),
  );
  late final _note = TextEditingController(
    text: widget.store.noteOf(widget.round.key),
  );

  @override
  void dispose() {
    _spot.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Heading(widget.area.spotLabelFor(widget.round.value), hint: widget.hint),
      FormText(
        key: const Key('spot-text'),
        controller: _spot,
        label: widget.area.spotLabelFor(widget.round.value),
        maxLength: Meet.maxSpot,
      ),
      FormText(
        controller: _note,
        label: '${widget.area.noteLabel} (freiwillig)',
        lines: 3,
        maxLength: 500,
      ),
      const SizedBox(height: 16),
      FilledButton(
        key: const Key('spot-save'),
        onPressed: () async {
          final done = await attempt(
            context,
            () => widget.store.change(
              widget.round,
              widget.round.value,
              text: widget.round.card.text,
              spot: _spot.text.trim(),
              note: _note.text.trim(),
            ),
          );
          if (done && context.mounted) Navigator.pop(context);
        },
        child: const Text('Speichern'),
      ),
    ],
  );
}

/// Sagt nach einer Rückfrage ab und verlässt die Gruppe.
Future<void> leaveRound(
  BuildContext context,
  RoundStore store,
  PluginChat group,
  Entry<Round>? round,
) async {
  final sure = await confirm(
    context,
    title: 'Absagen?',
    text:
        'Du verlässt das Gespräch, dein Platz wird frei. Die Gruppe sieht das.',
    action: 'Absagen',
  );
  if (!sure || !context.mounted) return;
  await attempt(
    context,
    () =>
        round == null ? store.host.leaveChat(group.id) : store.withdraw(round),
  );
}

/// Steht über dem Gespräch einer Runde: wann und wo, und nach dem Abend die
/// Frage, ob die Gruppe bestehen bleibt.
class RoundHeader extends StatelessWidget {
  const RoundHeader({
    super.key,
    required this.area,
    required this.host,
    required this.chat,
  });

  final RoundArea area;
  final PluginHost host;
  final PluginChat chat;

  @override
  Widget build(BuildContext context) {
    final store = area.storeOf(host);
    final id = RoundStore.groupId(chat);
    if (id == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => ChatCards(
        host: host,
        chatId: chat.id,
        builder: (context, cards) {
          final owner = chat.about.text('owner', 255);
          final (_, meet) = Meet.latest(cards, owner) ?? (null, null);
          if (meet == null) return const SizedBox.shrink();
          final entry = store.round(id);
          if (meet.isOver(store.now)) {
            return _After(host: host, chat: chat, cards: cards);
          }
          final line = ListTile(
            key: const Key('round-header'),
            leading: Icon(
              meet.cancelled
                  ? Icons.event_busy_outlined
                  : area.topicIcon(entry?.value.topic ?? ''),
              color: context.skin.accent,
            ),
            title: Text(meet.cancelled ? 'Abgesagt' : meet.when(store.now)),
            subtitle: meet.cancelled || meet.spot.isEmpty
                ? null
                : Text(meet.spot, maxLines: 2, overflow: TextOverflow.ellipsis),
            trailing: entry == null ? null : const Icon(Icons.chevron_right),
            onTap: entry == null
                ? null
                : () => openPage<void>(
                    context,
                    RoundPage(area: area, store: store, id: id),
                  ),
          );
          if (meet.cancelled) return line;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              line,
              RoomMembers(
                host: host,
                roomId: chat.id,
                builder: (context, members) => ComingBar(
                  host: host,
                  chatId: chat.id,
                  what: meet,
                  now: store.now,
                  cards: cards,
                  members: members,
                  owner: owner,
                  was: meet.movedFor(
                    host.me.id,
                    lastArrival(cards, host.me.id),
                  ),
                  onLeave: (context) => leaveRound(context, store, chat, entry),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _After extends StatelessWidget {
  const _After({required this.host, required this.chat, required this.cards});

  final PluginHost host;
  final PluginChat chat;
  final List<PluginCard> cards;

  Future<void> _leave(BuildContext context) async {
    final sure = await confirm(
      context,
      title: 'Gruppe verlassen?',
      text: 'Du kommst nur mit einer neuen Einladung zurück.',
      action: 'Verlassen',
    );
    if (sure && context.mounted) {
      await attempt(context, () => host.leaveChat(chat.id));
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: host.members(chat.id),
    builder: (context, members) {
      final people = [
        for (final member in members.data ?? const <PluginMember>[])
          if (!member.invited) member,
      ];
      if (people.isEmpty) return const SizedBox.shrink();
      final stay = stayersIn(cards);
      final open = [
        for (final member in people)
          if (!stay.contains(member.user.id)) member,
      ];
      // Alle bleiben: Ab jetzt ist es eine feste Gruppe.
      if (open.isEmpty) return const SizedBox.shrink();
      if (!open.any((m) => m.isOwn)) {
        return Notice(
          key: const Key('stay-open'),
          icon: Icons.hourglass_empty,
          text:
              'Die Gruppe bleibt bestehen, wenn alle zustimmen. Offen: '
              '${open.map((m) => shortName(m.user)).join(', ')}',
        );
      }
      return Notice(
        key: const Key('stay-ask'),
        icon: Icons.groups_outlined,
        title: 'Soll die Gruppe bestehen bleiben?',
        text: 'Sie bleibt, wenn alle zustimmen, die noch dabei sind.',
        actions: [
          FilledButton(
            key: const Key('stay-yes'),
            onPressed: () => attempt(
              context,
              () => host.post(
                chat.id,
                const CardDraft(
                  kind: stayKind,
                  data: {'v': 1},
                  text: 'Ich bleibe dabei',
                ),
              ),
            ),
            child: const Text('Ich bleibe'),
          ),
          TextButton(
            key: const Key('stay-no'),
            onPressed: () => _leave(context),
            child: const Text('Verlassen'),
          ),
        ],
      );
    },
  );
}
