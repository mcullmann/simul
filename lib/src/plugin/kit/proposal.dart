import 'package:material_ui/material_ui.dart';

import '../api.dart';
import 'data.dart';
import 'talk.dart';
import 'ui.dart';
import 'when.dart';

/// Terminvorschlag in einem Gespräch zu zweit. Das Plugin gibt nur Beschriftung
/// und Arten mit:
///
/// ```dart
/// chatActions: (host, chat) => [proposals.action(host, chat)],
/// buildCard: (context, host, card) => proposals.card(host, card),
/// ```
///
/// Es gilt immer der jüngste Vorschlag. Ein Gegenvorschlag löst ihn also ab.
class Proposals {
  const Proposals({
    this.label = 'Termin vorschlagen',
    this.title = 'Terminvorschlag',
    this.ways = const {},
    this.placeLabel = 'Treffpunkt',
    this.minutes = 60,
  });

  /// Beschriftung des Knopfs im Gespräch.
  final String label;
  final String title;

  /// Arten des Treffens, etwa `{'call': 'Anruf', 'meet': 'Vor Ort'}`.
  final Map<String, String> ways;
  final String placeLabel;

  /// So lange dauert ein Termin. Danach gilt er als vorbei.
  final int minutes;

  static const kind = 'slot';
  static const answerKind = 'slot-answer';

  PluginChatAction action(PluginHost host, PluginChat chat) => PluginChatAction(
    id: 'slot',
    label: label,
    icon: Icons.event_outlined,
    run: (context) => propose(context, host, chat.id),
  );

  /// Fragt nach Tag, Uhrzeit, Art und Ort und sendet den Vorschlag.
  Future<void> propose(BuildContext context, PluginHost host, String chatId) =>
      openSheet<void>(context, _ProposalSheet(this, host, chatId));

  /// Die Darstellung einer Karte. `null`: Sie gehört nicht hierher.
  Widget? card(PluginHost host, PluginCard card) => switch (card.kind) {
    kind when Proposal.of(card) != null => ChatCards(
      host: host,
      chatId: card.roomId,
      builder: (context, cards) =>
          _ProposalCard(this, host, Proposal.of(card)!, cards),
    ),
    answerKind when card.data.text('for', 40).isNotEmpty => ChatPanel(
      icon: card.data.flag('yes')
          ? Icons.event_available_outlined
          : Icons.event_busy_outlined,
      title: switch ((card.isOwn, card.data.flag('yes'))) {
        (true, true) => 'Du hast zugesagt',
        (true, false) => 'Du hast abgesagt',
        (false, true) => '${shortName(card.sender)} hat zugesagt',
        (false, false) => '${shortName(card.sender)} hat abgesagt',
      },
    ),
    _ => null,
  };

  /// Der nächste zugesagte Termin eines Gesprächs.
  Proposal? next(List<PluginCard> cards, DateTime now) {
    final latest = _latest(cards);
    if (latest == null || latest.end(minutes).isBefore(now)) return null;
    return latest.state(cards) == ProposalState.accepted ? latest : null;
  }

  static Proposal? _latest(List<PluginCard> cards) {
    Proposal? latest;
    for (final card in cards) {
      final slot = card.kind == kind ? Proposal.of(card) : null;
      if (slot != null &&
          (latest == null || !card.at.isBefore(latest.card.at))) {
        latest = slot;
      }
    }
    return latest;
  }
}

enum ProposalState { open, accepted, declined }

/// Ein vorgeschlagener Termin.
class Proposal {
  const Proposal({
    required this.card,
    required this.key,
    required this.start,
    this.way = '',
    this.place = '',
    this.note = '',
  });

  final PluginCard card;
  final String key;
  final DateTime start;
  final String way;
  final String place;
  final String note;

  DateTime end(int minutes) => start.add(Duration(minutes: minutes));

  static Proposal? of(PluginCard card) {
    final (key, start) = (card.data.text('key', 40), card.data.time('start'));
    if (key.isEmpty || start == null) return null;
    return Proposal(
      card: card,
      key: key,
      start: start,
      way: card.data.text('way', 20),
      place: card.data.text('place', 120),
      note: card.data.text('note', 300),
    );
  }

  /// Zusagen kann nur der andere, absagen können beide.
  ProposalState state(List<PluginCard> cards) {
    var state = ProposalState.open;
    // Zugesagt ist nur, was der andere gelesen hat. Kennung und Zeitpunkt
    // bleiben beim Bearbeiten gleich, deshalb zählt dann keine Zusage.
    if (card.edited) return state;
    DateTime? last;
    for (final card in cards) {
      if (card.kind != Proposals.answerKind ||
          card.data.text('for', 40) != key ||
          card.data.text('owner', 255) != this.card.sender.id) {
        continue;
      }
      final yes = card.data.flag('yes');
      if (yes &&
          (card.edited ||
              card.sender.id == this.card.sender.id ||
              !_isMeant(card, cards))) {
        continue;
      }
      if (last != null && card.at.isBefore(last)) continue;
      last = card.at;
      state = yes ? ProposalState.accepted : ProposalState.declined;
    }
    return state;
  }

  /// Ob [answer] genau dieser Karte gilt. Die Kennung wählt der Absender, er
  /// könnte sie für einen anderen Termin noch einmal verwenden.
  bool _isMeant(PluginCard answer, List<PluginCard> cards) {
    final meant = answer.data.text('card', 255);
    if (meant.isNotEmpty) return meant == card.id;
    // Ältere Fassungen nennen die Karte nicht.
    return !answer.at.isBefore(card.at) &&
        !cards.any(
          (c) =>
              c.kind == Proposals.kind &&
              c.id != card.id &&
              c.sender.id == card.sender.id &&
              c.data.text('key', 40) == key,
        );
  }
}

class _ProposalCard extends StatelessWidget {
  const _ProposalCard(this.words, this.host, this.slot, this.cards);

  final Proposals words;
  final PluginHost host;
  final Proposal slot;
  final List<PluginCard> cards;

  Future<void> _answer(BuildContext context, bool yes) => attempt(
    context,
    () => host.post(
      slot.card.roomId,
      CardDraft(
        kind: Proposals.answerKind,
        data: {
          'v': 1,
          'for': slot.key,
          'owner': slot.card.sender.id,
          'card': slot.card.id,
          'yes': yes,
        },
        text: yes
            ? 'Zugesagt: ${showWhen(slot.start, DateTime.now())}'
            : 'Abgesagt: ${showWhen(slot.start, DateTime.now())}',
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final now = DateTime.now();
    final own = slot.card.isOwn;
    final state = slot.state(cards);
    final latest = Proposals._latest(cards);
    final replaced =
        latest != null &&
        latest.card.id != slot.card.id &&
        latest.card.at.isAfter(slot.card.at);
    final over = slot.end(words.minutes).isBefore(now);
    final changed = slot.card.edited;
    final live = !replaced && !over && !changed;
    return ChatPanel(
      icon: Icons.event_outlined,
      title: words.title,
      children: [
        Text(
          showWhen(slot.start, now),
          style: TextStyle(
            color: skin.text,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (words.ways[slot.way] != null || slot.place.isNotEmpty)
          EmojiText(
            [
              ?words.ways[slot.way],
              if (slot.place.isNotEmpty) slot.place,
            ].join(' · '),
            style: TextStyle(color: skin.text),
          ),
        if (slot.note.isNotEmpty)
          EmojiText(slot.note, style: TextStyle(color: skin.textMuted)),
        if (switch (state) {
              ProposalState.accepted => 'Zugesagt',
              ProposalState.declined => 'Abgesagt',
              _ when replaced => 'Durch einen neuen Vorschlag ersetzt',
              _ when over => 'Vorbei',
              _ when changed => 'Nachträglich geändert, bitte neu vorschlagen',
              _ when own => 'Noch keine Antwort',
              _ => null,
            }
            case final text?)
          Text(
            text,
            key: Key('slot-state-${slot.key}'),
            style: TextStyle(color: skin.textMuted, fontSize: 13),
          ),
        if (live && state == ProposalState.open)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!own)
                FilledButton(
                  key: Key('slot-yes-${slot.key}'),
                  onPressed: () => _answer(context, true),
                  child: const Text('Zusagen'),
                ),
              if (!own)
                OutlinedButton(
                  key: Key('slot-other-${slot.key}'),
                  onPressed: () =>
                      words.propose(context, host, slot.card.roomId),
                  child: const Text('Anderer Termin'),
                ),
              TextButton(
                key: Key('slot-no-${slot.key}'),
                onPressed: () => _answer(context, false),
                child: Text(own ? 'Zurückziehen' : 'Ablehnen'),
              ),
            ],
          ),
        if (live && state == ProposalState.accepted)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: Key('slot-cancel-${slot.key}'),
              onPressed: () => _answer(context, false),
              child: const Text('Absagen'),
            ),
          ),
      ],
    );
  }
}

class _ProposalSheet extends StatefulWidget {
  const _ProposalSheet(this.words, this.host, this.chatId);

  final Proposals words;
  final PluginHost host;
  final String chatId;

  @override
  State<_ProposalSheet> createState() => _ProposalSheetState();
}

class _ProposalSheetState extends State<_ProposalSheet> {
  final _place = TextEditingController();
  final _note = TextEditingController();
  late DateTime _day = addDays(dayOf(DateTime.now()), 1);
  int _minutes = 18 * 60;
  late String _way = widget.words.ways.keys.firstOrNull ?? '';
  bool _busy = false;

  @override
  void dispose() {
    _place.dispose();
    _note.dispose();
    super.dispose();
  }

  DateTime get _start => timeOn(_day, _minutes);

  Future<void> _send() async {
    setState(() => _busy = true);
    final (place, note) = (_place.text.trim(), _note.text.trim());
    final way = widget.words.ways[_way];
    final done = await attempt(
      context,
      () => widget.host.post(
        widget.chatId,
        CardDraft(
          kind: Proposals.kind,
          data: {
            'v': 1,
            'key': newKey(),
            'start': _start.millisecondsSinceEpoch,
            if (_way.isNotEmpty) 'way': _way,
            if (place.isNotEmpty) 'place': place,
            if (note.isNotEmpty) 'note': note,
          },
          text: [
            '${widget.words.title}: ${showDay(_start)}, ${showTime(_start)}',
            ?way,
            if (place.isNotEmpty) place,
            if (note.isNotEmpty) note,
          ].join('\n'),
        ),
      ),
    );
    if (!mounted) return;
    if (done) {
      Navigator.pop(context);
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final words = widget.words;
    final now = DateTime.now();
    final past = _start.isBefore(now);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Heading(words.title),
        DayTimeField(
          keyName: 'slot',
          day: _day,
          minutes: _minutes,
          now: now,
          onDay: (day) => setState(() => _day = day),
          onMinutes: (minutes) => setState(() => _minutes = minutes),
        ),
        if (words.ways.length > 1) ...[
          const SizedBox(height: 14),
          Choices(
            values: words.ways.keys,
            selected: (way) => way == _way,
            label: (way) => words.ways[way]!,
            keyOf: (way) => Key('slot-way-$way'),
            onTap: (way) => setState(() => _way = way),
          ),
        ],
        FormText(
          key: const Key('slot-place'),
          controller: _place,
          label: '${words.placeLabel} (freiwillig)',
          maxLength: 120,
        ),
        FormText(
          controller: _note,
          label: 'Hinweis (freiwillig)',
          maxLength: 300,
        ),
        const SizedBox(height: 16),
        if (past)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'Dieser Zeitpunkt ist schon vorbei.',
              style: TextStyle(color: context.skin.danger),
            ),
          ),
        FilledButton(
          key: const Key('slot-send'),
          onPressed: _busy || past ? null : _send,
          child: const Text('Vorschlagen'),
        ),
      ],
    );
  }
}
