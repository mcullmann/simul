import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import '../kit.dart';
import 'edit_occasion.dart';
import 'occasion.dart';
import 'occasion_page.dart';
import 'store.dart';
import 'unsent_mark.dart';
import 'week.dart';

/// Name und Farbe einer Person oder Gruppe im Kalender.
typedef Mark = (String name, Color color);

/// Wie ein Kreis über seine Termine spricht.
class CalendarWords {
  const CalendarWords({
    required this.types,
    required this.groupsTitle,
    required this.groups,
    this.marks,
    this.menu,
    this.asks = false,
    this.birthdays = false,
    this.mayEdit = _always,
    this.mayImport,
    this.ownGroups,
    this.details = false,
    this.more,
  });

  static bool _always(CircleStore store) => true;

  /// Kennung, Name und Symbol der Arten.
  final Map<String, (String, IconData)> types;

  /// „Für wen“ oder „Gruppen“, dazu Kennung und Name.
  final String groupsTitle;
  final Map<String, String> Function(CircleStore store) groups;

  /// Kennzeichen zu den Kennungen aus [groups].
  final Map<String, Mark> Function(CircleStore store)? marks;

  /// Weiteres über dem Kalender, etwa das Einlesen einer Datei.
  final List<PopupMenuEntry<VoidCallback>> Function(
    BuildContext context,
    CircleStore store,
  )?
  menu;

  /// Ob neue Termine um Zu- oder Absage bitten.
  final bool asks;

  /// Ob es die Art `birthday` mit Geburtsjahr gibt.
  final bool birthdays;

  /// Ob jemand neue Termine eintragen darf.
  final bool Function(CircleStore store) mayEdit;

  /// Ob jemand mehrere Termine auf einmal übernehmen darf. Sonst wie [mayEdit].
  final bool Function(CircleStore store)? mayImport;

  /// Die einzigen Gruppen, für die jemand Termine eintragen darf. `null`: für
  /// alle.
  final Map<String, String>? Function(CircleStore store)? ownGroups;

  /// Ob es Frist, Plätze, Treffzeit, Aufgaben und Fahrten gibt.
  final bool details;

  /// Weiteres auf der Seite eines Termins.
  final List<Widget> Function(
    BuildContext context,
    CircleStore store,
    Happening next,
  )?
  more;

  bool imports(CircleStore store) => (mayImport ?? mayEdit)(store);

  IconData icon(String type) => types[type]?.$2 ?? Icons.event_outlined;

  /// Für wen, in Worten. Leer: für alle.
  String groupText(CircleStore store, Occasion occasion) {
    final names = groups(store);
    return [for (final id in occasion.groups) ?names[id]].join(', ');
  }

  List<Mark> marksOf(CircleStore store, Occasion occasion) {
    if (occasion.groups.isEmpty) return const [];
    final all = marks?.call(store) ?? const {};
    return [for (final id in occasion.groups) ?all[id]];
  }
}

/// Der Anfangsbuchstabe in einer Farbe. Der Buchstabe unterscheidet auch dort,
/// wo die Farbe es nicht tut.
class Initial extends StatelessWidget {
  const Initial(this.mark, {super.key, this.size = 24});

  final Mark mark;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: mark.$1,
    excludeSemantics: true,
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: mark.$2, shape: BoxShape.circle),
      child: Text(
        mark.$1.isEmpty ? '?' : mark.$1.characters.first.toUpperCase(),
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * .54,
          height: 1,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

enum CalendarView {
  month('Monat'),
  week('Woche');

  const CalendarView(this.label);

  final String label;
}

/// Monat oder Woche. Unter dem Monat steht eine Liste ab dem gewählten Tag. Sie
/// endet nach zwei Monaten, mehr gibt es auf Wunsch.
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
  CalendarView _view = CalendarView.month;
  int _span = 60;
  String? _group;

  /// Ab hier passt eine Woche oder ein Monat mit Titeln nebeneinander.
  static const _wide = 760.0;

  @override
  void initState() {
    super.initState();
    scheduleMicrotask(widget.store.opened);
  }

  void _choose(DateTime day) => setState(() {
    _from = day;
    _month = day;
    _span = 60;
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) => LayoutBuilder(
      builder: (context, box) => _page(context, box.maxWidth >= _wide),
    ),
  );

  Widget _page(BuildContext context, bool wide) {
    final (store, words) = (widget.store, widget.words);
    final groups = words.groups(store);
    final group = groups.containsKey(_group) ? _group : null;
    List<Happening> shown(DateTime from, DateTime to) => [
      for (final next in store.between(from, to))
        if (group == null ||
            !next.occasion.groups.any(groups.containsKey) ||
            next.occasion.groups.contains(group))
          next,
    ];
    void open(Happening next) => openHappening(context, store, words, next);
    final tools = words.menu?.call(context, store) ?? const [];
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
        width: wide ? 1100 : 680,
        children: [
          Row(
            spacing: 4,
            children: [
              Expanded(
                child: Segments(
                  values: CalendarView.values,
                  selected: _view,
                  label: (view) => view.label,
                  keyOf: (view) => Key('view-${view.name}'),
                  onSelected: (view) => setState(() => _view = view),
                ),
              ),
              if (tools.isNotEmpty)
                PopupMenuButton<VoidCallback>(
                  key: const Key('calendar-menu'),
                  tooltip: 'Mehr',
                  onSelected: (action) => action(),
                  itemBuilder: (_) => tools,
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (groups.length > 1) ...[
            Choices(
              values: groups.keys,
              selected: (id) => id == group,
              label: (id) => groups[id]!,
              keyOf: (id) => Key('calendar-group-$id'),
              onTap: (id) => setState(() => _group = id == group ? null : id),
            ),
            const SizedBox(height: 12),
          ],
          if (_view == CalendarView.week)
            WeekView(
              store: store,
              words: words,
              day: _from,
              wide: wide,
              between: shown,
              onDay: _choose,
              onOpen: open,
            )
          else
            ..._monthly(context, wide, shown, open),
        ],
      ),
    );
  }

  List<Widget> _monthly(
    BuildContext context,
    bool wide,
    List<Happening> Function(DateTime from, DateTime to) shown,
    void Function(Happening next) open,
  ) {
    final (store, words) = (widget.store, widget.words);
    final list = shown(_from, addDays(_from, _span));
    final start = DateTime(_month.year, _month.month);
    final end = DateTime(_month.year, _month.month + 1, 0);
    final byDay = perDay(shown(start, end), start, end);
    void turn(DateTime month) => setState(() => _month = month);
    return [
      Panel(
        padding: const EdgeInsets.all(10),
        child: MonthGrid(
          month: _month,
          now: store.now,
          selected: _from,
          marked: byDay.keys.toSet(),
          tints: {
            for (final MapEntry(key: day, value: all) in byDay.entries)
              day: {
                for (final next in all)
                  for (final (_, color) in words.marksOf(store, next.occasion))
                    color,
              }.toList(),
          },
          preview: !wide
              ? null
              : (day) => DayPreview(
                  store: store,
                  words: words,
                  list: byDay[day] ?? const [],
                ),
          onMonth: turn,
          onDay: _choose,
        ),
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
    ];
  }
}

/// Was an jedem Tag steht. Mehrtägiges steht an allen seinen Tagen.
Map<DateTime, List<Happening>> perDay(
  List<Happening> list,
  DateTime from,
  DateTime to,
) {
  final days = <DateTime, List<Happening>>{};
  for (final next in list) {
    final last = next.occasion.lastOn(next.day);
    var day = next.day.isBefore(from) ? from : dayOf(next.day);
    while (!day.isAfter(last) && !day.isAfter(to)) {
      (days[day] ??= []).add(next);
      day = addDays(day, 1);
    }
  }
  return days;
}

void openHappening(
  BuildContext context,
  CircleStore store,
  CalendarWords words,
  Happening next,
) => openPage<void>(
  context,
  next.item == null
      ? ForeignPage(store: store, words: words, next: next)
      : OccasionPage(
          store: store,
          words: words,
          eventKey: next.key,
          day: next.day,
        ),
);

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
        Heading(sentence(showDayNear(day = shown, store.now))),
      OccasionTile(store: store, words: words, next: next),
    ],
  ];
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

  /// Wie die eigene Antwort lautet, bei mehreren Personen mit Namen.
  String? _answered() {
    final mine = store.mine(next.occasion);
    final answers = [
      for (final askee in mine)
        if (store.myAnswer(next.key, next.day, askee.who) case final answer?)
          [
            if (mine.length > 1) '${askee.name}: ',
            store.waitingAt(next, store.askeeId(askee)) == null
                ? answer.value.reply.label
                : 'Warteliste',
          ].join(),
    ];
    return answers.isEmpty ? null : answers.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final occasion = next.occasion;
    final off = next.off;
    final marks = words.marksOf(store, occasion);
    final open = store.missing(next).firstOrNull;
    return Panel(
      key: Key('event-${Answer.keyOf(next.key, next.day)}'),
      onTap: () => openHappening(context, store, words, next),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            next.item == null
                ? Icons.event_repeat_outlined
                : words.icon(occasion.type),
            color: next.item == null ? skin.textMuted : skin.accent,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(
                  next.title,
                  style: TextStyle(
                    color: off == null ? skin.text : skin.textMuted,
                    decoration: off == null ? null : TextDecoration.lineThrough,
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
                    if (occasion.meetText(next.day) case final meet?)
                      'Treffen $meet',
                  ].join(', '),
                  style: TextStyle(color: skin.text),
                ),
                const SizedBox(height: 4),
                Facts([
                  words.groupText(store, occasion),
                  occasion.place,
                  if (next.source case final source?) 'nur für dich, $source',
                ]),
                if (off != null) ...[
                  const SizedBox(height: 8),
                  Tag(off.isEmpty ? 'Fällt aus' : 'Fällt aus: $off'),
                ] else if (open != null) ...[
                  const SizedBox(height: 8),
                  if (occasion.deadlineOn(next.day) case final deadline?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        deadline.isBefore(store.now)
                            ? 'Die Antwortfrist ist vorbei'
                            : 'Antwort bis ${showWhen(deadline, store.now)}',
                        style: TextStyle(color: skin.textMuted),
                      ),
                    ),
                  if (open.who.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        'Ist ${open.name} dabei?',
                        style: TextStyle(color: skin.textMuted),
                      ),
                    ),
                  Choices(
                    values: Reply.values,
                    selected: (_) => false,
                    label: (reply) => reply.label,
                    keyOf: (reply) => Key(
                      'quick-${reply.name}-'
                      '${Answer.keyOf(next.key, next.day)}',
                    ),
                    onTap: (reply) => attempt(
                      context,
                      () => store.answer(
                        occasion,
                        Answer(
                          to: next.key,
                          day: next.day,
                          reply: reply,
                          who: open.who,
                        ),
                      ),
                    ),
                  ),
                ] else if (occasion.asks)
                  if (_answered() case final answer?) ...[
                    const SizedBox(height: 8),
                    Tag(answer),
                  ],
              ],
            ),
          ),
          UnsentMark([
            next.item?.card,
            for (final askee in store.mine(occasion))
              store.myAnswer(next.key, next.day, askee.who)?.card,
          ]),
          if (marks.isNotEmpty) ...[
            const SizedBox(width: 8),
            Column(
              spacing: 4,
              children: [for (final mark in marks.take(3)) Initial(mark)],
            ),
          ],
        ],
      ),
    );
  }
}
