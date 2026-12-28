import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import '../kit.dart';
import 'round.dart';

/// Kartenart in der Gruppe einer Runde: ob jemand kommt.
const comingKind = 'coming';

/// Was jemand zu einem Termin meldet.
enum Coming {
  yes('kommt', Icons.check_circle_outline),
  late('kommt später', Icons.schedule_outlined),
  here('ist da', Icons.where_to_vote_outlined),
  no('kommt nicht', Icons.cancel_outlined);

  const Coming(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Eine Meldung. Sie gilt nur für den Termin, zu dem sie gegeben wurde: Wird
/// er verlegt, ist die Frage wieder offen.
class Arrival {
  const Arrival(this.coming, this.start, {this.late});

  static const maxLate = 180;

  final Coming coming;
  final DateTime start;

  /// So viele Minuten später.
  final int? late;

  static Arrival? of(PluginCard card) {
    final coming = card.data.pick('coming', Coming.values);
    final start = card.data.time('start');
    if (card.kind != comingKind || coming == null || start == null) return null;
    return Arrival(
      coming,
      start,
      late: coming == Coming.late
          ? card.data.whole('late', min: 1, max: maxLate)
          : null,
    );
  }

  CardDraft toDraft() => CardDraft(
    kind: comingKind,
    data: {
      'v': 1,
      'coming': coming.name,
      'start': start.millisecondsSinceEpoch,
      'late': ?late,
    },
    text: switch (coming) {
      Coming.yes => 'Ich komme',
      Coming.late when late != null => 'Ich komme $late Minuten später',
      Coming.late => 'Ich komme später',
      Coming.here => 'Ich bin da',
      Coming.no => 'Ich komme diesmal nicht',
    },
  );

  String get label => switch (late) {
    final late? => 'kommt $late Min. später',
    null => coming.label,
  };
}

/// Die jüngste Meldung je Person zum Termin um [start].
Map<String, Arrival> arrivalsIn(List<PluginCard> cards, DateTime start) {
  final all = <String, Arrival>{};
  for (final card in cards) {
    if (card.kind != comingKind) continue;
    final answer = Arrival.of(card);
    if (answer == null || !answer.start.isAtSameMomentAs(start)) continue;
    all[card.sender.id] = answer;
  }
  return all;
}

/// Zu welchem Termin sich [userId] zuletzt gemeldet hat.
DateTime? lastArrival(List<PluginCard> cards, String userId) => cards.reversed
    .where((card) => card.sender.id == userId)
    .map(Arrival.of)
    .nonNulls
    .firstOrNull
    ?.start;

/// Meldet sich in der Gruppe. Frühere eigene Meldungen verschwinden, damit der
/// Verlauf lesbar bleibt und nichts Überholtes liegen bleibt.
Future<void> sayComing(PluginHost host, String chatId, Arrival arrival) async {
  final old = [
    for (final card in await host.cards(chatId).first)
      if (card.isOwn && card.kind == comingKind && !card.pending) card,
  ];
  await host.post(chatId, arrival.toDraft());
  for (final card in old) {
    await host.remove(chatId, card.id);
  }
}

/// Ab wann nach dem Kommen gefragt wird: einen Tag vorher, bei Regelmäßigem
/// drei, weil dort niemand eigens zugesagt hat.
/// Wurde es verlegt, sofort: Die Zusage galt der alten Zeit.
bool asksNow(
  Scheduled what,
  DateTime start,
  DateTime now, {
  bool moved = false,
}) => moved || daysBetween(now, start) <= (what.isRegular ? 3 : 1);

/// Ab wann man melden kann, dass man da ist oder später kommt.
bool startsSoon(DateTime start, DateTime now) =>
    start.difference(now) <= const Duration(hours: 2);

/// Fragt „Kommst du?“ und zeigt am Tag selbst „Bin da“ und „Später“. Steht über
/// dem Gespräch.
class ComingBar extends StatelessWidget {
  const ComingBar({
    super.key,
    required this.host,
    required this.chatId,
    required this.what,
    required this.now,
    required this.cards,
    required this.members,
    required this.onLeave,
    this.owner,
    this.was,
  });

  final PluginHost host;
  final String chatId;
  final Scheduled what;
  final DateTime now;
  final List<PluginCard> cards;
  final List<PluginMember> members;

  /// Wann es vor einer Verlegung sein sollte, solange das eigene Ja dazu fehlt.
  final Slot? was;

  /// Wer die Runde anbietet. Diese Person wird nicht gefragt, ob sie kommt.
  final String? owner;

  /// Sagt einen einmaligen Termin ganz ab.
  final Future<void> Function(BuildContext context) onLeave;

  Future<void> _send(BuildContext context, Arrival value) =>
      attempt(context, () => sayComing(host, chatId, value));

  Future<void> _late(BuildContext context, DateTime start) async {
    final minutes = await openSheet<int>(context, const _LateSheet());
    if (minutes == null || !context.mounted) return;
    await _send(context, Arrival(Coming.late, start, late: minutes));
  }

  @override
  Widget build(BuildContext context) {
    final start = what.current(now);
    if (!asksNow(what, start, now, moved: was != null)) {
      return const SizedBox.shrink();
    }
    final answers = arrivalsIn(cards, start);
    final own = answers[host.me.id]?.coming;
    final isOwner = owner == host.me.id;
    final soon = startsSoon(start, now);
    final summary = _summary(answers);
    final buttons = <Widget>[
      if (soon && own != Coming.no) ...[
        if (own != Coming.here)
          FilledButton(
            key: const Key('coming-here'),
            onPressed: () => _send(context, Arrival(Coming.here, start)),
            child: const Text('Bin da'),
          ),
        if (own != Coming.here)
          OutlinedButton(
            key: const Key('coming-late'),
            onPressed: () => _late(context, start),
            child: const Text('Komme später'),
          ),
      ] else if (!isOwner && own != Coming.yes)
        FilledButton(
          key: const Key('coming-yes'),
          onPressed: () => _send(context, Arrival(Coming.yes, start)),
          child: Text(own == Coming.no ? 'Ich komme doch' : 'Ich komme'),
        ),
      if (!isOwner && own != Coming.no && own != Coming.here)
        TextButton(
          key: const Key('coming-no'),
          onPressed: () => what.isRegular
              ? _send(context, Arrival(Coming.no, start))
              : onLeave(context),
          child: Text(what.isRegular ? 'Diesmal nicht' : 'Absagen'),
        ),
    ];
    if (buttons.isEmpty && summary.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (was case final was? when own == null && !isOwner)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'Verlegt, bisher ${was.plainWhen(now)}. Passt es dir noch?',
                key: const Key('coming-moved'),
                style: TextStyle(
                  color: context.skin.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          if (summary.isNotEmpty)
            Text(
              summary,
              key: const Key('coming-summary'),
              style: TextStyle(color: context.skin.textMuted, fontSize: 13),
            ),
          if (buttons.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: buttons),
          ],
        ],
      ),
    );
  }

  /// „Kommen: Bert, Cem · Offen: Dora“.
  String _summary(Map<String, Arrival> answers) {
    String names(bool Function(Coming? coming) wanted) => [
      for (final member in members)
        if (!member.invited &&
            wanted(
              answers[member.user.id]?.coming ??
                  (member.user.id == owner ? Coming.yes : null),
            ))
          member.isOwn ? 'du' : shortName(member.user),
    ].join(', ');
    return [
      if (names((c) => c == Coming.here) case final all when all.isNotEmpty)
        'Da: $all',
      if (names((c) => c == Coming.late) case final all when all.isNotEmpty)
        'Später: $all',
      if (names((c) => c == Coming.yes) case final all when all.isNotEmpty)
        'Dabei: $all',
      if (names((c) => c == Coming.no) case final all when all.isNotEmpty)
        'Nicht dabei: $all',
      if (names((c) => c == null) case final all when all.isNotEmpty)
        'Offen: $all',
    ].join(' · ');
  }
}

class _LateSheet extends StatelessWidget {
  const _LateSheet();

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Heading('Wie viel später?', hint: 'Das liest nur die Gruppe.'),
      Choices(
        values: const [10, 20, 30, 45, 60],
        selected: (_) => false,
        label: (minutes) => '$minutes Min.',
        keyOf: (minutes) => Key('late-$minutes'),
        onTap: (minutes) => Navigator.pop(context, minutes),
      ),
    ],
  );
}

/// Wer in der Gruppe ist und was er zum nächsten Termin gemeldet hat. Wer
/// anbietet, kann dort jemanden ausschließen.
class ComingList extends StatelessWidget {
  const ComingList({
    super.key,
    required this.host,
    required this.chatId,
    required this.what,
    required this.now,
    required this.owner,
    this.onExclude,
  });

  final PluginHost host;
  final String chatId;
  final Scheduled what;
  final DateTime now;
  final String owner;
  final Future<void> Function(BuildContext context, PluginUser user)? onExclude;

  @override
  Widget build(BuildContext context) => ChatCards(
    host: host,
    chatId: chatId,
    builder: (context, cards) => RoomMembers(
      host: host,
      roomId: chatId,
      builder: (context, members) {
        final answers = arrivalsIn(cards, what.current(now));
        return Column(
          children: [
            for (final member in members)
              ListTile(
                key: Key('coming-${member.user.id}'),
                contentPadding: EdgeInsets.zero,
                leading: host.avatar(member.user, size: 36),
                title: Text(member.isOwn ? 'Du' : shortName(member.user)),
                subtitle: switch ((
                  member.invited,
                  answers[member.user.id],
                  member.user.id == owner,
                )) {
                  (true, _, _) => const Text('eingeladen'),
                  (_, final answer?, _) => Text(answer.label),
                  (_, _, true) => const Text('bietet es an'),
                  _ => null,
                },
                trailing: onExclude == null || member.isOwn
                    ? null
                    : IconButton(
                        key: Key('exclude-${member.user.id}'),
                        tooltip: 'Ausschließen',
                        icon: const Icon(Icons.person_remove_outlined),
                        onPressed: () => onExclude!(context, member.user),
                      ),
              ),
          ],
        );
      },
    ),
  );
}

/// Die Mitglieder eines Raums, bei jeder Änderung neu.
class RoomMembers extends StatefulWidget {
  const RoomMembers({
    super.key,
    required this.host,
    required this.roomId,
    required this.builder,
  });

  final PluginHost host;
  final String roomId;
  final Widget Function(BuildContext context, List<PluginMember> members)
  builder;

  @override
  State<RoomMembers> createState() => _RoomMembersState();
}

class _RoomMembersState extends State<RoomMembers> {
  late Stream<List<PluginMember>> _members = widget.host.members(widget.roomId);

  @override
  void didUpdateWidget(RoomMembers old) {
    super.didUpdateWidget(old);
    if (old.roomId != widget.roomId || old.host != widget.host) {
      _members = widget.host.members(widget.roomId);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: _members,
    builder: (context, members) =>
        widget.builder(context, members.data ?? const []),
  );
}
