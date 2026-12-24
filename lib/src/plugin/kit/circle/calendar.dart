import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import '../kit.dart';
import 'edit_occasion.dart';
import 'occasion.dart';
import 'store.dart';

/// Wie ein Kreis über seine Termine spricht.
class CalendarWords {
  const CalendarWords({
    required this.types,
    required this.groupsTitle,
    required this.groups,
    this.asks = false,
    this.birthdays = false,
    this.mayEdit = _always,
  });

  static bool _always(CircleStore store) => true;

  /// Kennung, Name und Symbol der Arten.
  final Map<String, (String, IconData)> types;

  /// „Für wen“ oder „Gruppen“, dazu Kennung und Name.
  final String groupsTitle;
  final Map<String, String> Function(CircleStore store) groups;

  /// Ob neue Termine um Zu- oder Absage bitten.
  final bool asks;

  /// Ob es die Art `birthday` mit Geburtsjahr gibt.
  final bool birthdays;
  final bool Function(CircleStore store) mayEdit;

  IconData icon(String type) => types[type]?.$2 ?? Icons.event_outlined;

  /// Für wen, in Worten. Leer: für alle.
  String groupText(CircleStore store, Occasion occasion) {
    final names = groups(store);
    return [for (final id in occasion.groups) ?names[id]].join(', ');
  }
}

/// Monat und Liste. Die Liste beginnt am gewählten Tag und endet nach zwei
/// Monaten, mehr gibt es auf Wunsch.
class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, required this.store, required this.words});

  final CircleStore store;
  final CalendarWords words;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late DateTime _month = widget.store.now;
  late DateTime _from = dayOf(widget.store.now);
  int _span = 60;
  String? _group;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final (store, words) = (widget.store, widget.words);
      final groups = words.groups(store);
      final group = groups.containsKey(_group) ? _group : null;
      bool shown(Happening next) =>
          group == null ||
          !next.occasion.groups.any(groups.containsKey) ||
          next.occasion.groups.contains(group);
      final marked = {
        for (final next in store.between(
          DateTime(_month.year, _month.month),
          DateTime(_month.year, _month.month + 1, 0),
        ))
          if (shown(next)) next.day,
      };
      final list = store
          .between(_from, addDays(_from, _span))
          .where(shown)
          .toList();
      return WithAction(
        actionKey: const Key('event-new'),
        label: 'Termin eintragen',
        icon: Icons.add,
        onPressed: words.mayEdit(store)
            ? () => openPage<bool>(
                context,
                EditOccasion(store: store, words: words, day: _from),
              )
            : null,
        child: PageList(
          children: [
            Panel(
              padding: const EdgeInsets.all(10),
              child: MonthGrid(
                month: _month,
                now: store.now,
                selected: _from,
                marked: marked,
                onMonth: (month) => setState(() => _month = month),
                onDay: (day) => setState(() {
                  _from = day;
                  _span = 60;
                }),
              ),
            ),
            if (groups.length > 1)
              Choices(
                values: groups.keys,
                selected: (id) => id == group,
                label: (id) => groups[id]!,
                keyOf: (id) => Key('calendar-group-$id'),
                onTap: (id) => setState(() => _group = id == group ? null : id),
              ),
            ...agenda(context, store, words, list, from: _from),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: EmptyHint(
                  icon: Icons.event_outlined,
                  text:
                      'Bis ${showDay(addDays(_from, _span))} steht nichts im '
                      'Kalender',
                ),
              ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                key: const Key('calendar-more'),
                onPressed: () => setState(() => _span += 60),
                child: const Text('Weitere zwei Monate zeigen'),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Termine mit einer Überschrift je Tag. Was vor [from] begonnen hat und noch
/// andauert, steht unter [from].
List<Widget> agenda(
  BuildContext context,
  CircleStore store,
  CalendarWords words,
  List<Happening> list, {
  required DateTime from,
}) {
  DateTime? day;
  return [
    for (final next in list) ...[
      if ((next.day.isBefore(from) ? from : next.day) case final shown
          when shown != day)
        Heading(_dayTitle(day = shown, store.now)),
      OccasionTile(store: store, words: words, next: next),
    ],
  ];
}

String _dayTitle(DateTime day, DateTime now) {
  final name = showDayNear(day, now);
  return name[0].toUpperCase() + name.substring(1);
}

class OccasionTile extends StatelessWidget {
  const OccasionTile({
    super.key,
    required this.store,
    required this.words,
    required this.next,
    this.dated = false,
  });

  final CircleStore store;
  final CalendarWords words;
  final Happening next;

  /// Nennt auch den Tag, wo keine Überschrift ihn nennt.
  final bool dated;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final occasion = next.occasion;
    final mine = occasion.asks ? store.myAnswer(next.item.key, next.day) : null;
    return Panel(
      key: Key('event-${Answer.keyOf(next.item.key, next.day)}'),
      onTap: () => openPage<void>(
        context,
        OccasionPage(
          store: store,
          words: words,
          eventKey: next.item.key,
          day: next.day,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(words.icon(occasion.type), color: skin.accent),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(
                  next.title,
                  style: TextStyle(
                    color: skin.text,
                    fontSize: 16,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    if (dated) showDayNear(next.day, store.now),
                    occasion.timeText(next.day),
                  ].join(', '),
                  style: TextStyle(color: skin.text),
                ),
                const SizedBox(height: 4),
                Facts([words.groupText(store, occasion), occasion.place]),
                if (occasion.asks) ...[
                  const SizedBox(height: 8),
                  Tag(
                    mine?.value.reply.label ?? 'Antwort offen',
                    strong: mine == null && next.end.isAfter(store.now),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class OccasionPage extends StatelessWidget {
  const OccasionPage({
    super.key,
    required this.store,
    required this.words,
    required this.eventKey,
    required this.day,
  });

  final CircleStore store;
  final CalendarWords words;
  final String eventKey;
  final DateTime day;

  Future<void> _skip(BuildContext context, Shared<Occasion> item) async {
    final sure = await confirm(
      context,
      title: 'Am ${showDay(day)} ausfallen lassen?',
      text: 'Die anderen Tage bleiben im Kalender.',
      action: 'Ausfallen lassen',
    );
    if (!sure || !context.mounted) return;
    final value = item.value.copyWith(
      skipped: {...item.value.skipped, dayCode(day)},
    );
    if (await attempt(context, () => store.save(value, key: item.key)) &&
        context.mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _drop(BuildContext context, Shared<Occasion> item) async {
    final sure = await confirm(
      context,
      title: '${item.value.title} entfernen?',
      text: item.value.repeat == Repeat.none
          ? 'Der Termin verschwindet für alle.'
          : 'Alle Wiederholungen verschwinden für alle.',
      action: 'Entfernen',
    );
    if (!sure || !context.mounted) return;
    if (await attempt(context, () => store.drop(item)) && context.mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final item = store.occasion(eventKey);
      if (item == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyHint(
            icon: Icons.event_busy_outlined,
            text: 'Dieser Termin steht nicht mehr im Kalender',
          ),
        );
      }
      final skin = context.skin;
      final occasion = item.value;
      final edits = words.mayEdit(store);
      return Scaffold(
        appBar: AppBar(
          title: Text(words.types[occasion.type]?.$1 ?? 'Termin'),
          actions: [
            if (edits)
              PopupMenuButton<VoidCallback>(
                key: const Key('event-menu'),
                tooltip: 'Mehr',
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    key: const Key('event-edit'),
                    value: () => openPage<bool>(
                      context,
                      EditOccasion(store: store, words: words, item: item),
                    ),
                    child: const MenuLine(Icons.edit_outlined, 'Bearbeiten'),
                  ),
                  if (occasion.repeat != Repeat.none)
                    PopupMenuItem(
                      key: const Key('event-skip'),
                      value: () => _skip(context, item),
                      child: const MenuLine(
                        Icons.event_busy_outlined,
                        'Dieser Tag fällt aus',
                      ),
                    ),
                  PopupMenuItem(
                    key: const Key('event-drop'),
                    value: () => _drop(context, item),
                    child: const MenuLine(Icons.delete_outline, 'Entfernen'),
                  ),
                ],
              ),
          ],
        ),
        body: PageList(
          children: [
            SelectableText(
              occasion.titleOn(day),
              style: TextStyle(
                color: skin.text,
                fontSize: 23,
                height: 1.3,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            Panel(
              child: Details([
                ('Tag', showDay(day)),
                ('Zeit', occasion.timeText(day)),
                (
                  'Wiederholung',
                  occasion.repeat == Repeat.none
                      ? null
                      : [
                          occasion.repeat.label,
                          if (occasion.until case final until?)
                            'bis ${showDay(until)}',
                        ].join(' '),
                ),
                ('Ort', occasion.place),
                (words.groupsTitle, words.groupText(store, occasion)),
                ('Eingetragen von', shortName(item.by)),
              ]),
            ),
            if (occasion.note.isNotEmpty)
              SelectableText(
                occasion.note,
                style: TextStyle(color: skin.text, fontSize: 16, height: 1.5),
              ),
            if (occasion.asks)
              _Replies(store: store, words: words, item: item, day: day),
          ],
        ),
      );
    },
  );
}

/// Eigene Antwort und die der anderen, mit Namen.
class _Replies extends StatelessWidget {
  const _Replies({
    required this.store,
    required this.words,
    required this.item,
    required this.day,
  });

  final CircleStore store;
  final CalendarWords words;
  final Shared<Occasion> item;
  final DateTime day;

  Future<void> _set(
    BuildContext context,
    Reply reply, {
    int? guests,
    String? note,
  }) {
    final old = store.myAnswer(item.key, day)?.value;
    return attempt(
      context,
      () => store.answer(
        item.value,
        Answer(
          to: item.key,
          day: day,
          reply: reply,
          guests: reply == Reply.no ? 0 : guests ?? old?.guests ?? 0,
          note: note ?? old?.note ?? '',
        ),
      ),
    );
  }

  static String _name(Entry<Answer> answer) => [
    answer.isOwn ? 'Du' : shortName(answer.sender),
    if (answer.value.guests > 0) '+${answer.value.guests}',
    if (answer.value.note.isNotEmpty) '(${answer.value.note})',
  ].join(' ');

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final all = store.answers(item.key, day);
    final mine = all.where((a) => a.isOwn).firstOrNull?.value;
    final open = item.value.endOn(day).isAfter(store.now);
    final answered = {for (final answer in all) answer.sender.id};
    final waiting = [
      for (final member in store.members)
        if (!member.invited && !answered.contains(member.user.id))
          member.isOwn ? 'Du' : shortName(member.user),
    ];
    List<Entry<Answer>> of(Reply reply) => [
      for (final answer in all)
        if (answer.value.reply == reply) answer,
    ];
    final coming = of(Reply.yes)
        .fold(0, (sum, answer) => sum + 1 + answer.value.guests);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (open) ...[
          const Heading('Bist du dabei?'),
          Choices(
            values: Reply.values,
            selected: (reply) => reply == mine?.reply,
            label: (reply) => reply.label,
            keyOf: (reply) => Key('reply-${reply.name}'),
            onTap: (reply) => _set(context, reply),
          ),
          if (mine != null) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                if (mine.reply != Reply.no)
                  TextButton(
                    key: const Key('reply-guest'),
                    onPressed: () => _set(
                      context,
                      mine.reply,
                      guests: (mine.guests + 1) % 6,
                    ),
                    child: Text(
                      mine.guests == 0
                          ? 'Ich bringe jemanden mit'
                          : 'Mit ${mine.guests} weiteren',
                    ),
                  ),
                TextButton(
                  key: const Key('reply-note'),
                  onPressed: () async {
                    final note = await askText(
                      context,
                      title: 'Hinweis zu deiner Antwort',
                      action: 'Speichern',
                      hint: 'Komme später',
                      initial: mine.note,
                      maxLength: 200,
                      lines: 2,
                      required: false,
                    );
                    if (note != null && context.mounted) {
                      await _set(context, mine.reply, note: note);
                    }
                  },
                  child: Text(
                    mine.note.isEmpty ? 'Hinweis ergänzen' : 'Hinweis ändern',
                  ),
                ),
              ],
            ),
          ],
        ],
        Heading(
          'Antworten',
          trailing: all.isEmpty
              ? null
              : IconButton(
                  key: const Key('reply-copy'),
                  tooltip: 'Liste kopieren',
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: _asText(of, waiting)),
                    );
                    if (context.mounted) showNote(context, 'Kopiert');
                  },
                  icon: const Icon(Icons.copy_outlined, size: 20),
                ),
        ),
        Panel(
          child: all.isEmpty
              ? Text(
                  'Noch hat niemand geantwortet.',
                  style: TextStyle(color: skin.textMuted),
                )
              : Details([
                  (
                    'Dabei${coming > 0 ? ' ($coming)' : ''}',
                    of(Reply.yes).map(_name).join(', '),
                  ),
                  ('Vielleicht', of(Reply.maybe).map(_name).join(', ')),
                  ('Nicht dabei', of(Reply.no).map(_name).join(', ')),
                  if (open) ('Offen', waiting.join(', ')),
                ]),
        ),
      ],
    );
  }

  String _asText(
    List<Entry<Answer>> Function(Reply reply) of,
    List<String> waiting,
  ) => [
    '${item.value.title}, ${showDay(day)}, ${item.value.timeText(day)}',
    for (final reply in Reply.values)
      if (of(reply) case final some when some.isNotEmpty)
        '${reply.label}: ${some.map((a) => [shortName(a.sender), if (a.value.guests > 0) '+${a.value.guests}', if (a.value.note.isNotEmpty) '(${a.value.note})'].join(' ')).join(', ')}',
    if (waiting.isNotEmpty)
      'Offen: ${waiting.map((n) => n == 'Du' ? shortName(store.host.me) : n).join(', ')}',
  ].join('\n');
}
