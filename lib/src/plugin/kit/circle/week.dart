import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import '../kit.dart';
import 'calendar.dart';
import 'store.dart';

/// Eine Woche ab Montag: schmal untereinander, breit nebeneinander.
class WeekView extends StatelessWidget {
  const WeekView({
    super.key,
    required this.store,
    required this.words,
    required this.day,
    required this.wide,
    required this.between,
    required this.onDay,
    required this.onOpen,
  });

  final CircleStore store;
  final CalendarWords words;

  /// Irgendein Tag der Woche.
  final DateTime day;
  final bool wide;
  final List<Happening> Function(DateTime from, DateTime to) between;
  final ValueChanged<DateTime> onDay;
  final ValueChanged<Happening> onOpen;

  @override
  Widget build(BuildContext context) {
    final first = addDays(dayOf(day), 1 - day.weekday);
    final last = addDays(first, 6);
    final byDay = perDay(between(first, last), first, last);
    final days = [for (var i = 0; i < 7; i++) addDays(first, i)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              key: const Key('week-back'),
              tooltip: 'Woche zurück',
              onPressed: () => onDay(addDays(day, -7)),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                '${showDay(first, now: store.now)} bis '
                '${showDay(last, now: store.now)}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.skin.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              key: const Key('week-next'),
              tooltip: 'Woche vor',
              onPressed: () => onDay(addDays(day, 7)),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (wide)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                for (final day in days)
                  Expanded(child: _day(context, day, byDay[day] ?? const [])),
              ],
            ),
          )
        else
          for (final day in days) _day(context, day, byDay[day] ?? const []),
      ],
    );
  }

  Widget _day(BuildContext context, DateTime day, List<Happening> list) {
    final skin = context.skin;
    final today = day == dayOf(store.now);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          today ? '${showDay(day, now: store.now)}, heute' : showDay(day),
          style: TextStyle(
            color: today ? skin.accent : skin.textMuted,
            fontWeight: today ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
        for (final next in list)
          _Line(
            store: store,
            words: words,
            next: next,
            day: day,
            onTap: () => onOpen(next),
          ),
      ],
    );
    return Panel(
      key: Key('week-${day.year}-${day.month}-${day.day}'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: content,
    );
  }
}

/// Ein Termin in einer Zeile, für Woche und Monat.
class _Line extends StatelessWidget {
  const _Line({
    required this.store,
    required this.words,
    required this.next,
    required this.day,
    required this.onTap,
  });

  final CircleStore store;
  final CalendarWords words;
  final Happening next;
  final DateTime day;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final off = next.off != null;
    final marks = words.marksOf(store, next.occasion);
    final time = next.occasion.minutes == null || day != dayOf(next.day)
        ? null
        : showTime(next.start);
    return InkWell(
      key: Key('line-${next.key}-${day.day}'),
      borderRadius: BorderRadius.circular(skin.controlRadius),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          spacing: 6,
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    if (time != null)
                      TextSpan(
                        text: '$time  ',
                        style: TextStyle(color: skin.textMuted),
                      ),
                    TextSpan(
                      text: next.title,
                      style: TextStyle(
                        color: off ? skin.textMuted : skin.text,
                        decoration: off ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ],
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            for (final mark in marks.take(2)) Initial(mark, size: 20),
          ],
        ),
      ),
    );
  }
}

/// Die Titel eines Tages im breiten Monat. Was nicht passt, steht als Zahl.
class DayPreview extends StatelessWidget {
  const DayPreview({
    super.key,
    required this.store,
    required this.words,
    required this.list,
  });

  final CircleStore store;
  final CalendarWords words;
  final List<Happening> list;

  static const _lines = 3;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final some = list.length > _lines ? list.take(_lines - 1) : list;
    Widget line(String text, {Color? color, bool off = false}) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: color ?? skin.text,
        fontSize: 13,
        decoration: off ? TextDecoration.lineThrough : null,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final next in some)
          Row(
            spacing: 4,
            children: [
              if (words.marksOf(store, next.occasion).firstOrNull
                  case final mark?)
                Initial(mark, size: 14),
              Expanded(
                child: line(
                  next.title,
                  color: next.off != null || next.item == null
                      ? skin.textMuted
                      : null,
                  off: next.off != null,
                ),
              ),
            ],
          ),
        if (some.length < list.length)
          line('${list.length - some.length} weitere', color: skin.textMuted),
      ],
    );
  }
}
