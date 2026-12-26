import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'offer.dart';
import 'store.dart';

const _weekdays = [
  'Montag',
  'Dienstag',
  'Mittwoch',
  'Donnerstag',
  'Freitag',
  'Samstag',
  'Sonntag',
];

/// Eine feste Zeit zu zweit, etwa jeden Dienstag um 15 Uhr telefonieren.
///
/// Es gilt immer die jüngste. Sie steht, wenn der andere zugesagt hat, und endet,
/// wenn einer von beiden absagt.
class Rhythm {
  const Rhythm({
    required this.key,
    required this.first,
    required this.weeks,
    required this.way,
    this.card,
  });

  /// `null` auch bei bearbeiteten Karten: Kennung und Zeitpunkt bleiben dabei
  /// gleich, zugesagt wurde aber etwas anderes. Ändern heißt neu vorschlagen.
  static Rhythm? of(PluginCard card) =>
      card.edited ? null : fromData(card.data, card);

  static Rhythm? fromData(Map<dynamic, dynamic> data, [PluginCard? card]) {
    final (key, first) = (data.text('key', 40), data.time('first'));
    final (weeks, way) = (
      data.whole('weeks', min: 1, max: 4),
      data.pick('way', Way.values),
    );
    if (key.isEmpty || first == null || weeks == null || way == null) {
      return null;
    }
    return Rhythm(key: key, first: first, weeks: weeks, way: way, card: card);
  }

  final String key;
  final DateTime first;

  /// Alle wie viele Wochen.
  final int weeks;
  final Way way;
  final PluginCard? card;

  static const _length = Duration(hours: 1);

  /// Was vereinbart ist, für die Zusage. Trägt sie etwas anderes, gilt sie
  /// nicht.
  String get terms => '${first.millisecondsSinceEpoch}/$weeks/${way.name}';

  /// Der nächste Termin, auch einer, der gerade läuft.
  DateTime next(DateTime now) {
    final step = weeks * 7;
    final passed = daysBetween(first, now);
    var next = first;
    if (passed > 0) next = addDays(first, passed ~/ step * step);
    return next.add(_length).isBefore(now) ? after(next) : next;
  }

  DateTime after(DateTime date) => addDays(date, weeks * 7);

  String get text =>
      '${weeks == 1 ? 'Jeden' : 'Alle $weeks Wochen am'} '
      '${_weekdays[first.weekday - 1]}, ${showTime(first)}';

  Map<String, dynamic> toData() => {
    'v': 1,
    'key': key,
    'first': first.millisecondsSinceEpoch,
    'weeks': weeks,
    'way': way.name,
  };

  /// Alle Vorschläge, der jüngste zuerst.
  static List<Rhythm> _all(List<PluginCard> cards) => [
    for (final card in _inOrder(cards).reversed)
      if (card.kind == rhythmKind) ?Rhythm.of(card),
  ];

  static List<PluginCard> _inOrder(List<PluginCard> cards) {
    final all = cards.indexed.toList()
      ..sort((a, b) {
        final time = a.$2.at.compareTo(b.$2.at);
        return time != 0 ? time : a.$1.compareTo(b.$1);
      });
    return [for (final (_, card) in all) card];
  }

  RhythmState state(List<PluginCard> cards) {
    var agreed = false;
    final owner = card!.sender.id;
    for (final answer in _inOrder(cards)) {
      final data = answer.data;
      if (answer.kind != rhythmAnswerKind ||
          answer.edited ||
          data.text('for', 40) != key ||
          data.text('owner', 255) != owner ||
          data.text('terms', 60) != terms) {
        continue;
      }
      if (!data.flag('yes')) {
        // Beendet bleibt beendet. Wer weitermachen will, fragt neu.
        return agreed ? RhythmState.ended : RhythmState.declined;
      }
      // Zusagen kann nur, wer gefragt wurde.
      if (answer.sender.id != owner) agreed = true;
    }
    return agreed ? RhythmState.agreed : RhythmState.open;
  }

  /// Was gilt. Ein neuer Vorschlag löst das Alte erst mit der Zusage ab, und
  /// was abgelöst ist, lebt nicht wieder auf.
  static Rhythm? current(List<PluginCard> cards) {
    for (final rhythm in _all(cards)) {
      switch (rhythm.state(cards)) {
        case RhythmState.agreed:
          return rhythm;
        case RhythmState.ended:
          return null;
        case RhythmState.open || RhythmState.declined:
      }
    }
    return null;
  }

  static bool hasEnded(List<PluginCard> cards, Rhythm known) =>
      _all(cards)
          .where((r) => r.key == known.key && r.terms == known.terms)
          .any((r) => r.state(cards) == RhythmState.ended);

  /// Ob diese Karte noch zählt: Sie gilt, oder sie ist der jüngste Vorschlag.
  bool isLive(List<PluginCard> cards) {
    bool same(Rhythm? other) =>
        other?.card!.sender.id == card!.sender.id &&
        other?.key == key &&
        other?.terms == terms;
    return same(current(cards)) ||
        same(_all(cards).firstOrNull) && state(cards) == RhythmState.open;
  }
}

enum RhythmState { open, agreed, declined, ended }

PluginChatAction rhythmAction(PluginHost host, PluginChat chat) =>
    PluginChatAction(
      id: 'rhythm',
      label: 'Feste Zeit',
      icon: Icons.event_repeat_outlined,
      run: (context) => openSheet<void>(context, _RhythmSheet(host, chat.id)),
    );

/// Die Darstellung im Gespräch. `null`: Die Karte gehört nicht hierher.
Widget? rhythmCard(PluginHost host, PluginCard card) {
  if (card.kind == rhythmAnswerKind) {
    final (yes, name) = (card.data.flag('yes'), shortName(card.sender));
    return ChatPanel(
      icon: yes ? Icons.event_available_outlined : Icons.event_busy_outlined,
      title: switch ((card.isOwn, yes)) {
        (true, true) => 'Du hast der festen Zeit zugesagt',
        (true, false) => 'Du hast die feste Zeit beendet',
        (false, true) => '$name hat der festen Zeit zugesagt',
        (false, false) => '$name hat die feste Zeit beendet',
      },
    );
  }
  if (card.kind != rhythmKind) return null;
  if (card.edited) {
    return const ChatPanel(
      icon: Icons.event_busy_outlined,
      title: 'Feste Zeit',
      children: [Text('Nachträglich geändert, bitte neu vorschlagen')],
    );
  }
  final rhythm = Rhythm.of(card);
  if (rhythm == null) return null;
  return ChatCards(
    host: host,
    chatId: card.roomId,
    builder: (context, cards) => _RhythmCard(host, rhythm, cards),
  );
}

class _RhythmCard extends StatelessWidget {
  const _RhythmCard(this.host, this.rhythm, this.cards);

  final PluginHost host;
  final Rhythm rhythm;
  final List<PluginCard> cards;

  Future<void> _answer(BuildContext context, bool yes) => attempt(
    context,
    () => host.post(
      rhythm.card!.roomId,
      CardDraft(
        kind: rhythmAnswerKind,
        data: {
          'v': 1,
          'for': rhythm.key,
          'owner': rhythm.card!.sender.id,
          'terms': rhythm.terms,
          'yes': yes,
        },
        text: '${yes ? 'Zugesagt' : 'Beendet'}: ${rhythm.text}',
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final now = DateTime.now();
    final own = rhythm.card!.isOwn;
    final live = rhythm.isLive(cards);
    final state = rhythm.state(cards);
    return ChatPanel(
      icon: Icons.event_repeat_outlined,
      title: 'Feste Zeit',
      children: [
        Text(
          rhythm.text,
          style: TextStyle(
            color: skin.text,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          '${rhythm.way.label}, zuerst ${showWhen(rhythm.first, now)}',
          style: TextStyle(color: skin.text),
        ),
        if (switch (state) {
              RhythmState.ended => 'Beendet',
              RhythmState.declined => 'Abgelehnt oder zurückgezogen',
              _ when !live => 'Durch eine neue ersetzt',
              RhythmState.agreed => 'Zugesagt',
              RhythmState.open => own ? 'Noch keine Antwort' : null,
            }
            case final text?)
          Text(text, style: TextStyle(color: skin.textMuted, fontSize: 13)),
        if (live)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!own && state == RhythmState.open)
                FilledButton(
                  key: Key('rhythm-yes-${rhythm.key}'),
                  onPressed: () => _answer(context, true),
                  child: const Text('Zusagen'),
                ),
              TextButton(
                key: Key('rhythm-no-${rhythm.key}'),
                onPressed: () => _answer(context, false),
                child: Text(
                  state == RhythmState.agreed
                      ? 'Beenden'
                      : own
                      ? 'Zurückziehen'
                      : 'Ablehnen',
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// Steht über dem Gespräch: die feste Zeit, wann es wieder so weit ist, und die
/// Erinnerung daran.
class NextRhythm extends StatelessWidget {
  const NextRhythm({super.key, required this.store, required this.chat});

  final GenerationsStore store;
  final PluginChat chat;

  Future<void> _toggle(BuildContext context, Rhythm rhythm, bool on) => attempt(
    context,
    () => on ? store.remindOf(chat.id, rhythm) : store.stopReminding(chat.id),
    done: on
        ? 'Simul erinnert dich zehn Minuten vorher, auf diesem Gerät.'
        : 'Keine Erinnerung mehr',
  );

  Future<void> _save(BuildContext context, Rhythm rhythm) =>
      attempt(context, () async {
        final start = rhythm.next(DateTime.now());
        final path = await store.host.saveFile(
          'Feste Zeit.ics',
          utf8.encode(
            writeIcs('', [
              IcsDraft(
                uid: '${rhythm.key}@simul',
                // Ohne Namen: Kalender liegen oft bei einem Anbieter.
                title: 'Feste Zeit: ${rhythm.way.label}',
                start: start,
                end: start.add(Rhythm._length),
                rule: 'FREQ=WEEKLY;INTERVAL=${rhythm.weeks}',
              ),
            ], now: DateTime.now()),
          ),
        );
        if (path != null && context.mounted) {
          showNote(context, 'Gespeichert: $path');
        }
      });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => ChatCards(
      host: store.host,
      chatId: chat.id,
      builder: (context, cards) {
        final rhythm = Rhythm.current(cards);
        if (rhythm == null) return const SizedBox.shrink();
        final now = DateTime.now();
        final skin = context.skin;
        final reminded = store.isReminded(chat.id);
        return Padding(
          padding: const EdgeInsets.only(left: 16, right: 4),
          child: Row(
            children: [
              Icon(Icons.event_repeat_outlined, size: 20, color: skin.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${rhythm.text}, wieder '
                  '${showDayNear(rhythm.next(now), now)}',
                  key: const Key('rhythm-next'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: skin.text),
                ),
              ),
              if (store.host.canSaveFile)
                IconButton(
                  key: const Key('rhythm-calendar'),
                  tooltip: 'In den Kalender',
                  onPressed: () => _save(context, rhythm),
                  icon: const Icon(Icons.edit_calendar_outlined),
                ),
              IconButton(
                key: const Key('rhythm-remind'),
                tooltip: reminded ? 'Nicht mehr erinnern' : 'Erinnern',
                onPressed: () => _toggle(context, rhythm, !reminded),
                icon: Icon(
                  reminded
                      ? Icons.notifications_active
                      : Icons.notifications_none,
                  color: reminded ? skin.accent : null,
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _RhythmSheet extends StatefulWidget {
  const _RhythmSheet(this.host, this.chatId);

  final PluginHost host;
  final String chatId;

  @override
  State<_RhythmSheet> createState() => _RhythmSheetState();
}

class _RhythmSheetState extends State<_RhythmSheet> {
  late DateTime _day = addDays(dayOf(DateTime.now()), 1);
  int _minutes = 15 * 60;
  int _weeks = 1;
  Way _way = Way.call;
  bool _busy = false;

  DateTime get _first => timeOn(_day, _minutes);

  Future<void> _send() async {
    setState(() => _busy = true);
    final rhythm = Rhythm(
      key: newKey(),
      first: _first,
      weeks: _weeks,
      way: _way,
    );
    final done = await attempt(
      context,
      () => widget.host.post(
        widget.chatId,
        CardDraft(
          kind: rhythmKind,
          data: rhythm.toData(),
          text: 'Feste Zeit: ${rhythm.text}, ${_way.label}',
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
    final now = DateTime.now();
    final past = _first.isBefore(now);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Heading(
          'Feste Zeit',
          hint: 'Wählt den ersten Termin, danach wiederholt er sich.',
        ),
        DayTimeField(
          keyName: 'rhythm',
          day: _day,
          minutes: _minutes,
          now: now,
          onDay: (day) => setState(() => _day = day),
          onMinutes: (minutes) => setState(() => _minutes = minutes),
        ),
        const SizedBox(height: 14),
        Choices(
          values: const [1, 2, 4],
          selected: (weeks) => weeks == _weeks,
          label: (weeks) => weeks == 1 ? 'Jede Woche' : 'Alle $weeks Wochen',
          keyOf: (weeks) => Key('rhythm-weeks-$weeks'),
          onTap: (weeks) => setState(() => _weeks = weeks),
        ),
        const SizedBox(height: 14),
        Choices(
          values: Way.values,
          selected: (way) => way == _way,
          label: (way) => way.label,
          icon: (way) => way.icon,
          onTap: (way) => setState(() => _way = way),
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
          key: const Key('rhythm-send'),
          onPressed: _busy || past ? null : _send,
          child: const Text('Vorschlagen'),
        ),
      ],
    );
  }
}
