import '../ical.dart';
import '../when.dart';
import 'occasion.dart';
import 'store.dart';

/// Ein Vorkommen aus einer Kalenderdatei als einzelner Termin.
Occasion occasionOf(IcsHit hit, {String type = '', bool note = true}) {
  final (:event, :start, :end) = (
    event: hit.event,
    start: hit.start,
    end: hit.end,
  );
  final day = DateTime(start.year, start.month, start.day);
  // Das Ende gehört nicht mehr dazu: Um Mitternacht ist der Tag davor gemeint.
  final before = end.isAfter(start)
      ? end.subtract(const Duration(minutes: 1))
      : start;
  final last = DateTime(before.year, before.month, before.day);
  final length = end.difference(start).inMinutes;
  final isLong = event.allDay || length > 24 * 60;
  return Occasion.of({
    'title': event.title,
    'type': type,
    'day': dayCode(day),
    if (!event.allDay) ...{
      'minutes': start.hour * 60 + start.minute,
      'length': length.clamp(15, 24 * 60),
    },
    if (isLong && last.isAfter(day)) 'last': dayCode(last),
    'place': event.place,
    if (note) 'note': event.note,
  })!;
}

/// Eine Kennung, die bei jedem Einlesen dieselbe ist. Sie erkennt nur wieder und
/// schützt nichts.
String icsKey(String text) {
  // FNV-1a mit 64 Bit, in zwei Hälften, damit keine Zahl zu groß wird.
  var (high, low) = (0xcbf29ce4, 0x84222325);
  for (final unit in text.codeUnits) {
    low ^= unit;
    final product = low * 0x1b3;
    final carry = product ~/ 0x100000000;
    high = (high * 0x1b3 + (low << 8) + carry) & 0xffffffff;
    low = product & 0xffffffff;
  }
  String hex(int n) => n.toRadixString(16).padLeft(8, '0');
  return 'ics-${hex(high)}${hex(low)}';
}

/// Ein Termin aus einer Datei, der sich übernehmen lässt.
class IcsOffer {
  const IcsOffer(this.key, this.occasion);

  final String key;
  final Occasion occasion;
}

/// Alles ab [now] aus [file], als Reihe, wo sie sich hier genau so abbilden
/// lässt, sonst als einzelne Termine des nächsten Jahres.
List<IcsOffer> offersOf(IcsFile file, DateTime now, {int max = 500}) {
  final today = DateTime(now.year, now.month, now.day);
  final offers = <String, IcsOffer>{};
  void add(String id, Occasion occasion) {
    final key = icsKey(id);
    offers[key] = IcsOffer(key, occasion);
  }

  for (final event in file.events) {
    if (offers.length >= max) break;
    final id = event.uid.isEmpty
        ? '${event.title} ${event.start.toIso8601String()}'
        : event.uid;
    if (_seriesOf(event, today) case final series?) {
      add(id, series);
      // Einzelne geänderte Tage stehen in der Reihe als ausgelassen.
      for (final other in event.changed.values) {
        if (other.cancelled || !other.end.isAfter(today)) continue;
        add(
          '$id ${other.start.toIso8601String()}',
          occasionOf(IcsHit(other, other.start, other.end)),
        );
      }
      continue;
    }
    final hits = event.hits(today, addDays(today, 400)).take(120);
    for (final hit in hits) {
      add(
        event.repeats ? '$id ${hit.start.toIso8601String()}' : id,
        occasionOf(hit),
      );
    }
  }
  return offers.values.take(max).toList()
    ..sort((a, b) => _next(a, today).compareTo(_next(b, today)));
}

DateTime _next(IcsOffer offer, DateTime today) =>
    offer.occasion.next(today) ?? offer.occasion.day;

/// Übersetzt eine Reihe und vergleicht dann die Tage zweier Jahre. Stimmt einer
/// nicht, ist die Übersetzung falsch: `null`.
Occasion? _seriesOf(IcsEvent event, DateTime today) {
  final rule = event.rule;
  if (rule == null || event.cancelled || event.length.inDays > 366) return null;
  final days = {for (final w in rule.weekdays) w.$2};
  final repeat = switch ((rule.every, rule.interval)) {
    (IcsEvery.daily, 1) when days.isEmpty => Repeat.daily,
    (IcsEvery.daily, 1) || (IcsEvery.weekly, 1) => Repeat.weekly,
    (IcsEvery.weekly, 2) => Repeat.biweekly,
    (IcsEvery.monthly, 1) when days.isNotEmpty => Repeat.monthlyWeekday,
    (IcsEvery.monthly, 1) => Repeat.monthly,
    (IcsEvery.yearly, 1) when days.isEmpty => Repeat.yearly,
    _ => null,
  };
  if (repeat == null) return null;
  final until = [
    ?rule.until?.latest(event.begin),
    ?rule.last,
  ].fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
  final first = occasionOf(IcsHit(event, event.start, event.end));
  Occasion series(Set<String> skipped) => Occasion.of({
    ...first.toData(),
    'repeat': repeat.name,
    if (repeat.inWeeks && days.length > 1)
      'weekdays': [for (final day in days) '$day'],
    if (until != null && until.year < 2100) 'until': dayCode(until),
    'skipped': skipped.toList(),
  })!;
  final end = addDays(today, 730);
  final changed = {
    for (final MapEntry(:key, :value) in event.changed.entries)
      if (!value.cancelled) dayCode(value.start): dayCode(key),
  };
  final wanted = {
    for (final hit in event.hits(today, end))
      if (identical(hit.event, event)) dayCode(hit.start),
  };
  final mine = {
    for (final day in series(const {}).days(today, addDays(end, -1)))
      dayCode(day),
  };
  final skipped = {...mine.difference(wanted), ...changed.values};
  if (wanted.isEmpty ||
      wanted.difference(mine).isNotEmpty ||
      skipped.length > 60) {
    return null;
  }
  return series(skipped);
}

/// Als Kalenderdatei, ohne Namen, Notizen und Antworten anderer.
List<IcsDraft> draftsOf(Iterable<Shared<Occasion>> items) => [
  for (final item in items)
    if (item.value case final o)
      IcsDraft(
        uid: '${icsKey(item.key)}@simul',
        title: o.title,
        start: o.startOn(o.day),
        end: o.endOn(o.day),
        allDay: o.minutes == null,
        place: o.place,
        rule: _ruleOf(o),
        without: [
          for (final code in {...o.skipped, ...o.off.keys})
            if (dayFromCode(code) case final day?) o.startOn(day),
        ],
      ),
];

String? _ruleOf(Occasion o) {
  const names = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
  final weekday = names[o.day.weekday - 1];
  // Den 31. gibt es nicht jeden Monat. Gemeint ist dann der letzte Tag.
  String monthDay() => o.day.day <= 28
      ? 'BYMONTHDAY=${o.day.day}'
      : 'BYMONTHDAY=${[for (var n = 28; n <= o.day.day; n++) n].join(',')};'
            'BYSETPOS=-1';
  final nth = (o.day.day - 1) ~/ 7 + 1;
  final rule = switch (o.repeat) {
    Repeat.none => null,
    Repeat.daily => 'FREQ=DAILY',
    Repeat.weekly || Repeat.biweekly =>
      'FREQ=WEEKLY;INTERVAL=${o.repeat == Repeat.weekly ? 1 : 2};WKST=MO;'
          'BYDAY=${o.weekdays.isEmpty ? weekday : [for (final n in o.weekdays.toList()..sort()) names[n - 1]].join(',')}',
    Repeat.monthly => 'FREQ=MONTHLY;${monthDay()}',
    Repeat.monthlyWeekday => 'FREQ=MONTHLY;BYDAY=${nth > 4 ? -1 : nth}$weekday',
    Repeat.yearly => 'FREQ=YEARLY;BYMONTH=${o.day.month};${monthDay()}',
  };
  if (rule == null || o.until == null) return rule;
  final until = icsDay(o.until!);
  return '$rule;UNTIL=$until${o.minutes == null ? '' : 'T235959'}';
}
