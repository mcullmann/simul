import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'offer.dart';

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

  static Rhythm? of(PluginCard card) {
    final data = card.data;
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

  /// Der nächste Termin, auch einer, der gerade läuft.
  DateTime next(DateTime now) {
    final step = weeks * 7;
    final passed = daysBetween(first, now);
    var next = first;
    if (passed > 0) next = addDays(first, passed ~/ step * step);
    while (next.add(_length).isBefore(now)) {
      next = addDays(next, step);
    }
    return next;
  }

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

  static Rhythm? latest(List<PluginCard> cards) {
    Rhythm? latest;
    for (final card in cards) {
      if (card.kind != rhythmKind) continue;
      final rhythm = Rhythm.of(card);
      if (rhythm != null &&
          (latest == null || !card.at.isBefore(latest.card!.at))) {
        latest = rhythm;
      }
    }
    return latest;
  }

  /// `null`: noch offen. Zusagen kann nur, wer gefragt wurde.
  bool? agreed(List<PluginCard> cards) {
    bool? agreed;
    DateTime? last;
    for (final answer in cards) {
      if (answer.kind != rhythmAnswerKind ||
          answer.data.text('for', 40) != key ||
          answer.data.text('owner', 255) != card!.sender.id) {
        continue;
      }
      final yes = answer.data.flag('yes');
      if (yes && answer.sender.id == card!.sender.id) continue;
      // Beendet bleibt beendet, wer weitermachen will, fragt neu.
      if (agreed == false) break;
      if (last != null && answer.at.isBefore(last)) continue;
      last = answer.at;
      agreed = yes;
    }
    return agreed;
  }

  /// Was gilt, sonst `null`.
  static Rhythm? current(List<PluginCard> cards) {
    final rhythm = latest(cards);
    return rhythm?.agreed(cards) ?? false ? rhythm : null;
  }
}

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
  final rhythm = card.kind == rhythmKind ? Rhythm.of(card) : null;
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
    final replaced = Rhythm.latest(cards)?.key != rhythm.key;
    final agreed = rhythm.agreed(cards);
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
        if (switch (agreed) {
              false => 'Beendet',
              _ when replaced => 'Durch eine neue ersetzt',
              true => 'Zugesagt',
              null when own => 'Noch keine Antwort',
              null => null,
            }
            case final text?)
          Text(text, style: TextStyle(color: skin.textMuted, fontSize: 13)),
        if (!replaced && agreed != false)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!own && agreed == null)
                FilledButton(
                  key: Key('rhythm-yes-${rhythm.key}'),
                  onPressed: () => _answer(context, true),
                  child: const Text('Zusagen'),
                ),
              TextButton(
                key: Key('rhythm-no-${rhythm.key}'),
                onPressed: () => _answer(context, false),
                child: Text(switch ((agreed, own)) {
                  (true, _) => 'Beenden',
                  (_, true) => 'Zurückziehen',
                  _ => 'Ablehnen',
                }),
              ),
            ],
          ),
      ],
    );
  }
}

/// Nennt über einem Gespräch die feste Zeit und wann sie das nächste Mal ist.
class NextRhythm extends StatelessWidget {
  const NextRhythm({super.key, required this.host, required this.chat});

  final PluginHost host;
  final PluginChat chat;

  @override
  Widget build(BuildContext context) => ChatCards(
    host: host,
    chatId: chat.id,
    builder: (context, cards) {
      final rhythm = Rhythm.current(cards);
      if (rhythm == null) return const SizedBox.shrink();
      final now = DateTime.now();
      final skin = context.skin;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(Icons.event_repeat_outlined, size: 20, color: skin.accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${rhythm.text} · ${rhythm.way.label} · wieder '
                '${showDayNear(rhythm.next(now), now)}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: skin.text),
              ),
            ),
          ],
        ),
      );
    },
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
