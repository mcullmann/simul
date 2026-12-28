import 'dart:convert';

/// Liest und schreibt Kalenderdateien im Format iCalendar (RFC 5545), ohne Netz.
///
/// Der Inhalt stammt von Fremden: Was nicht zu verstehen ist, wird übergangen
/// und in [IcsFile.hints] genannt, nie falsch geraten. Größe und Anzahl sind
/// begrenzt. Adressen aus der Datei werden nicht abgerufen und nicht übernommen.
class IcsFile {
  const IcsFile({
    required this.name,
    required this.events,
    required this.hints,
  });

  /// Mehr als das wird nicht gelesen.
  static const maxLength = 5 * 1024 * 1024;
  static const maxEvents = 5000;

  /// Name des Kalenders, oft leer.
  final String name;
  final List<IcsEvent> events;

  /// Was beim Lesen offen blieb, in Worten für die Anzeige.
  final List<String> hints;

  /// Wirft eine [FormatException] mit anzeigbarem Text, wenn es keine
  /// Kalenderdatei ist.
  static IcsFile parse(String text) {
    if (text.length > maxLength) {
      throw const FormatException('Die Kalenderdatei ist zu groß.');
    }
    return _Reader().read(text);
  }

  /// Liest UTF-8 und übergeht, was sich nicht entschlüsseln lässt.
  static IcsFile parseBytes(List<int> bytes) {
    if (bytes.length > maxLength) {
      throw const FormatException('Die Kalenderdatei ist zu groß.');
    }
    return parse(utf8.decode(bytes, allowMalformed: true));
  }

  /// Alles, was zwischen zwei Tagen beginnt oder andauert, das Früheste zuerst.
  /// [to] zählt mit. Höchstens [max] Einträge.
  List<IcsHit> between(DateTime from, DateTime to, {int max = 2000}) {
    final start = DateTime(from.year, from.month, from.day);
    var end = DateTime(to.year, to.month, to.day + 1);
    final hits = <IcsHit>[];
    void sort() => hits.sort((a, b) => a.start.compareTo(b.start));
    for (final event in events) {
      hits.addAll(event.hits(start, end));
      if (hits.length <= max * 4) continue;
      // Tausende tägliche Reihen ergäben Millionen Einträge. Was nach dem
      // letzten behaltenen beginnt, kommt ohnehin nicht mehr hinein.
      sort();
      hits.length = max;
      final last = hits.last.start.add(const Duration(milliseconds: 1));
      if (last.isAfter(start) && last.isBefore(end)) end = last;
    }
    sort();
    return hits.length > max ? hits.sublist(0, max) : hits;
  }
}

/// Ein Vorkommen eines Eintrags, in der Zeit dieses Geräts.
class IcsHit {
  const IcsHit(this.event, this.start, this.end);

  final IcsEvent event;
  final DateTime start;

  /// Gehört nicht mehr dazu, bei ganztägigen also der Tag danach.
  final DateTime end;
}

class IcsEvent {
  IcsEvent._({
    required this.uid,
    required this.title,
    required this.place,
    required this.note,
    required this.allDay,
    required this.cancelled,
    required this.begin,
    required this.length,
    this.rule,
    this.replaces,
  });

  final String uid;
  final String title;
  final String place;
  final String note;
  final bool allDay;
  final bool cancelled;

  /// Bei ganztägigen in vollen Tagen.
  final Duration length;
  final IcsRule? rule;

  /// Wie es in der Datei steht.
  final IcsTime begin;

  /// Welches Vorkommen einer Reihe dieser Eintrag ersetzt.
  final IcsTime? replaces;
  final _without = <DateTime>{};
  final _withoutDays = <DateTime>{};
  final _extra = <DateTime>{};

  /// Einzelne Vorkommen, die anders sind als der Rest der Reihe.
  final Map<DateTime, IcsEvent> changed = {};

  DateTime get start => begin.local;
  DateTime get end => _end(start);

  /// Vorkommen, die ausfallen.
  Set<DateTime> get without => {..._without, ..._withoutDays};
  bool get repeats => rule != null || _extra.isNotEmpty;

  DateTime _end(DateTime start) => allDay
      ? DateTime(start.year, start.month, start.day + length.inDays)
      : start.add(length);

  bool _skips(DateTime start) =>
      _without.contains(start) ||
      _withoutDays.contains(DateTime(start.year, start.month, start.day));

  /// Vorkommen, die [from] bis ausschließlich [to] berühren.
  Iterable<IcsHit> hits(DateTime from, DateTime to) sync* {
    bool touches(DateTime start, DateTime end) =>
        start.isBefore(to) &&
        (end.isAfter(from) || start == end && !start.isBefore(from));
    final early = from.subtract(length + const Duration(days: 2));
    final starts = {
      if (rule == null)
        start
      else
        for (final wall in rule!.days(
          begin.wall,
          DateTime.utc(early.year, early.month, early.day),
          DateTime.utc(to.year, to.month, to.day + 2),
        ))
          begin.at(wall).local,
      ..._extra,
    };
    for (final start in starts) {
      if (_skips(start) || changed.containsKey(start)) continue;
      final until = rule?.until;
      if (until != null && start.isAfter(until.latest(begin))) continue;
      if (cancelled) continue;
      if (touches(start, _end(start))) yield IcsHit(this, start, _end(start));
    }
    for (final other in changed.values) {
      if (other.cancelled) continue;
      if (touches(other.start, other.end)) {
        yield IcsHit(other, other.start, other.end);
      }
    }
  }
}

/// Eine Zeit, wie sie in der Datei steht, mit der Zone, in der sie gilt.
class IcsTime {
  const IcsTime._(this.wall, this._zone, {this.isDay = false});

  /// Tag und Uhrzeit der Datei, als UTC nur, damit das Rechnen einfach bleibt.
  final DateTime wall;
  final _Zone? _zone;
  final bool isDay;

  IcsTime at(DateTime wall) => IcsTime._(wall, _zone, isDay: isDay);

  /// In der Zeit dieses Geräts. Ohne Zone gilt sie, wie sie dasteht.
  DateTime get local {
    final zone = _zone;
    if (isDay || zone == null) {
      return DateTime(wall.year, wall.month, wall.day, wall.hour, wall.minute);
    }
    final time = wall.subtract(Duration(minutes: zone.offset(wall))).toLocal();
    return DateTime(time.year, time.month, time.day, time.hour, time.minute);
  }
}

class IcsUntil {
  const IcsUntil(this.time);

  final IcsTime time;

  /// Der letzte Beginn, der noch zählt.
  DateTime latest(IcsTime start) {
    if (!time.isDay) return time.local;
    final wall = time.wall;
    return start
        .at(DateTime.utc(wall.year, wall.month, wall.day, 23, 59))
        .local;
  }
}

enum IcsEvery { daily, weekly, monthly, yearly }

/// Eine Wiederholung. Was sie nicht abbildet, nennt der Leser als Hinweis.
class IcsRule {
  const IcsRule({
    required this.every,
    this.interval = 1,
    this.count,
    this.until,
    this.last,
    this.weekdays = const [],
    this.monthDays = const [],
    this.months = const [],
    this.positions = const [],
    this.weekStart = 1,
  });

  final IcsEvery every;
  final int interval;
  final int? count;
  final IcsUntil? until;

  /// Das letzte Mal bei [count], beim Lesen einmal ausgezählt. Dann muss die
  /// Suche nicht jedes Mal vorn beginnen.
  final DateTime? last;

  /// Der wievielte im Monat (0: jeder) und der Wochentag ab Montag = 1.
  final List<(int, int)> weekdays;
  final List<int> monthDays;
  final List<int> months;
  final List<int> positions;
  final int weekStart;

  static const _maxSteps = 40000;

  /// Was später liegt, zählt niemand mehr aus.
  static const _maxYear = 2200;

  /// Dieselbe Regel mit [last]. [spend] zieht den Aufwand ab und liefert
  /// `false`, wenn die Datei zu viel davon verlangt; dann `null`.
  IcsRule? counted(DateTime start, bool Function(int cost) spend) {
    final wanted = count;
    if (wanted == null) return this;
    final base = DateTime.utc(start.year, start.month, start.day);
    final cost = switch (every) {
      IcsEvery.daily => monthDays.isEmpty ? 1 : 31,
      IcsEvery.weekly => 7,
      IcsEvery.monthly => 31,
      IcsEvery.yearly => 31 * (months.isEmpty ? 1 : months.length),
    };
    var found = 0;
    DateTime? last;
    for (var step = 0; found < wanted; step++) {
      if (!spend(cost)) return null;
      final (first, some) = _period(base, step);
      // So weit in der Zukunft ist es wie ohne Ende.
      if (first.year > _maxYear) {
        last = DateTime.utc(_maxYear + 1);
        break;
      }
      for (final day in some) {
        if (day.isBefore(base)) continue;
        last = day;
        if (++found == wanted) break;
      }
    }
    return IcsRule(
      every: every,
      interval: interval,
      count: wanted,
      until: until,
      last: last,
      weekdays: weekdays,
      monthDays: monthDays,
      months: months,
      positions: positions,
      weekStart: weekStart,
    );
  }

  /// Beginn aller Vorkommen von [from] bis [to], beide zählen mit.
  Iterable<DateTime> days(DateTime start, DateTime from, DateTime to) sync* {
    DateTime on(DateTime day) => DateTime.utc(
      day.year,
      day.month,
      day.day,
      start.hour,
      start.minute,
      start.second,
    );
    final base = DateTime.utc(start.year, start.month, start.day);
    // Die Suche beginnt kurz vor dem Zeitraum statt beim ersten Mal.
    var step = 0;
    if (from.isAfter(base)) {
      final passed = from.difference(base).inDays;
      step = switch (every) {
        IcsEvery.daily => passed ~/ interval,
        IcsEvery.weekly => passed ~/ (7 * interval),
        IcsEvery.monthly => passed ~/ (31 * interval),
        IcsEvery.yearly => passed ~/ (366 * interval),
      };
      step = step > 1 ? step - 1 : 0;
    }
    for (var i = 0; i < _maxSteps; i++, step++) {
      final (first, some) = _period(base, step);
      if (first.isAfter(to)) return;
      for (final day in some) {
        if (day.isBefore(base)) continue;
        if (last != null && day.isAfter(last!)) return;
        if (!day.isBefore(from) && !day.isAfter(to)) yield on(day);
      }
    }
  }

  /// Beginn des Abschnitts und die Tage darin.
  (DateTime, List<DateTime>) _period(DateTime base, int step) {
    switch (every) {
      case IcsEvery.daily:
        final day = base.add(Duration(days: step * interval));
        final fits =
            (months.isEmpty || months.contains(day.month)) &&
            (monthDays.isEmpty ||
                _inMonth(day.year, day.month).contains(day)) &&
            (weekdays.isEmpty || weekdays.any((w) => w.$2 == day.weekday));
        return (day, [if (fits) day]);
      case IcsEvery.weekly:
        final lead = (base.weekday - weekStart + 7) % 7;
        final week = base.add(Duration(days: step * interval * 7 - lead));
        final wanted = weekdays.isEmpty
            ? {base.weekday}
            : {for (final w in weekdays) w.$2};
        return (
          week,
          _pick([
            for (var i = 0; i < 7; i++)
              if (week.add(Duration(days: i)) case final day
                  when wanted.contains(day.weekday) &&
                      (months.isEmpty || months.contains(day.month)))
                day,
          ]),
        );
      case IcsEvery.monthly:
        final month = DateTime.utc(base.year, base.month + step * interval);
        return (
          month,
          months.isNotEmpty && !months.contains(month.month)
              ? const []
              : _pick(_inMonth(month.year, month.month, base.day)),
        );
      case IcsEvery.yearly:
        final year = base.year + step * interval;
        final wanted = months.isEmpty ? [base.month] : ([...months]..sort());
        return (
          DateTime.utc(year),
          _pick([
            for (final month in wanted) ..._inMonth(year, month, base.day),
          ]),
        );
    }
  }

  List<DateTime> _inMonth(int year, int month, [int? standard]) {
    final last = DateTime.utc(year, month + 1, 0).day;
    final numbers = {
      for (final n
          in monthDays.isEmpty && weekdays.isEmpty && standard != null
              ? [standard]
              : monthDays)
        n < 0 ? last + n + 1 : n,
    };
    bool fits(DateTime day) {
      if ((monthDays.isNotEmpty || weekdays.isEmpty) &&
          !numbers.contains(day.day)) {
        return false;
      }
      if (weekdays.isEmpty || every == IcsEvery.daily) return true;
      final nth = (day.day - 1) ~/ 7 + 1;
      final fromEnd = -((last - day.day) ~/ 7 + 1);
      return weekdays.any(
        (w) =>
            w.$2 == day.weekday &&
            (w.$1 == 0 || w.$1 == nth || w.$1 == fromEnd),
      );
    }

    return [
      for (var n = 1; n <= last; n++)
        if (DateTime.utc(year, month, n) case final day when fits(day)) day,
    ];
  }

  List<DateTime> _pick(List<DateTime> days) => positions.isEmpty
      ? days
      : [
          for (final (i, day) in days.indexed)
            if (positions.contains(i + 1) ||
                positions.contains(i - days.length))
              day,
        ];
}

// Zeitzonen.

abstract class _Zone {
  const _Zone();

  /// Minuten vor UTC zu dieser Ortszeit.
  int offset(DateTime wall);
}

class _Utc extends _Zone {
  const _Utc();

  @override
  int offset(DateTime wall) => 0;
}

/// Zonen mit der gemeinsamen europäischen Sommerzeit: Sie wechseln am letzten
/// Sonntag im März und im Oktober um 1 Uhr UTC.
class _Europe extends _Zone {
  const _Europe(this.base);

  final int base;

  static DateTime _sunday(int year, int month) {
    final last = DateTime.utc(year, month + 1, 0);
    return last.subtract(Duration(days: last.weekday % 7));
  }

  @override
  int offset(DateTime wall) {
    final start = _sunday(wall.year, 3).add(Duration(minutes: 60 + base));
    final end = _sunday(wall.year, 10).add(Duration(minutes: 120 + base));
    return wall.isBefore(start) || !wall.isBefore(end) ? base : base + 60;
  }
}

/// Eine Zone, die die Datei selbst beschreibt. Die Umstellungen rechnet sie je
/// Jahr nur einmal aus.
class _Described extends _Zone {
  _Described(this.parts);

  final List<
    ({DateTime start, int from, int to, IcsRule? rule, List<DateTime> more})
  >
  parts;

  // Außerhalb davon gilt die Regel des nächsten Jahres darin. Das begrenzt,
  // wie viele Jahre eine Datei ausrechnen lassen kann.
  static const _firstYear = 1970;
  static const _lastYear = 2100;

  /// Einmalige Umstellungen und die neue Abweichung, die früheste zuerst.
  late final List<(DateTime, int)> _single = [
    for (final part in parts)
      for (final time in [part.start, ...part.more]) (time, part.to),
  ]..sort((a, b) => a.$1.compareTo(b.$1));

  /// Je Jahr die wiederkehrenden Umstellungen darin und im Jahr davor.
  final _yearly = <int, List<(DateTime, int)>>{};

  late final int _before = parts
      .reduce((a, b) => b.start.isBefore(a.start) ? b : a)
      .from;

  List<(DateTime, int)> _ruled(int year) => _yearly[year] ??= [
    for (final part in parts)
      if (part.rule case final rule?)
        for (final day in rule.days(
          part.start,
          DateTime.utc(year - 1),
          DateTime.utc(year, 12, 31, 23, 59),
        ))
          if (switch (rule.until?.time.wall) {
            null => true,
            final until =>
              !day.subtract(Duration(minutes: part.from)).isAfter(until),
          })
            (day, part.to),
  ]..sort((a, b) => a.$1.compareTo(b.$1));

  @override
  int offset(DateTime wall) {
    final year = wall.year.clamp(_firstYear, _lastYear);
    final time = year == wall.year
        ? wall
        : DateTime.utc(year, wall.month, wall.day, wall.hour, wall.minute);
    final found = [_last(_single, time), _last(_ruled(year), time)].nonNulls;
    return found.isEmpty
        ? _before
        : found.reduce((a, b) => b.$1.isAfter(a.$1) ? b : a).$2;
  }

  static (DateTime, int)? _last(List<(DateTime, int)> all, DateTime time) {
    var (low, high) = (0, all.length);
    while (low < high) {
      final middle = (low + high) ~/ 2;
      all[middle].$1.isAfter(time) ? high = middle : low = middle + 1;
    }
    return low == 0 ? null : all[low - 1];
  }
}

const _europe = {
  0: ['London', 'Dublin', 'Lisbon', 'Belfast', 'Jersey', 'Guernsey'],
  60: [
    'Berlin',
    'Busingen',
    'Vienna',
    'Zurich',
    'Vaduz',
    'Amsterdam',
    'Andorra',
    'Belgrade',
    'Bratislava',
    'Brussels',
    'Budapest',
    'Copenhagen',
    'Gibraltar',
    'Ljubljana',
    'Luxembourg',
    'Madrid',
    'Malta',
    'Monaco',
    'Oslo',
    'Paris',
    'Podgorica',
    'Prague',
    'Rome',
    'San_Marino',
    'Sarajevo',
    'Skopje',
    'Stockholm',
    'Tirane',
    'Vatican',
    'Warsaw',
    'Zagreb',
  ],
  120: [
    'Athens',
    'Bucharest',
    'Helsinki',
    'Kiev',
    'Kyiv',
    'Mariehamn',
    'Riga',
    'Sofia',
    'Tallinn',
    'Vilnius',
  ],
};

_Zone? _known(String id) {
  final name = id.split('/').last;
  if (const {'UTC', 'GMT', 'Z'}.contains(name.toUpperCase())) {
    return const _Utc();
  }
  if (const {
    'W. Europe Standard Time',
    'Central Europe Standard Time',
    'Romance Standard Time',
    'Central European Standard Time',
  }.contains(id)) {
    return const _Europe(60);
  }
  if (!id.contains('Europe/')) return null;
  for (final MapEntry(:key, :value) in _europe.entries) {
    if (value.contains(name)) return _Europe(key);
  }
  return null;
}

// Lesen.

class _Line {
  const _Line(this.name, this.params, this.value);

  final String name;
  final Map<String, String> params;
  final String value;
}

class _Block {
  _Block(this.name);

  final String name;
  final lines = <_Line>[];
  final blocks = <_Block>[];

  _Line? line(String name) => lines.where((l) => l.name == name).firstOrNull;
  Iterable<_Line> all(String name) => lines.where((l) => l.name == name);
}

class _Reader {
  final _zones = <String, _Zone>{};
  final _hints = <String>{};
  int _zoneRules = 0;

  /// So viele Tage darf das Auszählen aller Wiederholungen ansehen.
  int _budget = 3000000;

  bool _spend(int cost) => (_budget -= cost) >= 0;

  static final _controls = RegExp(
    r'[\u0000-\u0008\u000b-\u001f\u007f\u200e\u200f\u202a-\u202e\u2066-\u2069]',
  );

  IcsFile read(String text) {
    final root = _blocks(text);
    final calendars = [
      for (final block in root.blocks)
        if (block.name == 'VCALENDAR') block,
    ];
    if (calendars.isEmpty) {
      throw const FormatException('Das ist keine Kalenderdatei.');
    }
    for (final calendar in calendars) {
      for (final zone in calendar.blocks) {
        if (zone.name == 'VTIMEZONE') _readZone(zone);
      }
    }
    final events = <IcsEvent>[];
    var broken = 0;
    outer:
    for (final calendar in calendars) {
      for (final block in calendar.blocks) {
        if (block.name != 'VEVENT') continue;
        if (events.length >= IcsFile.maxEvents) {
          _hints.add(
            'Die Datei hat mehr als ${IcsFile.maxEvents} Einträge, der Rest '
            'fehlt.',
          );
          break outer;
        }
        final event = _event(block);
        event == null ? broken++ : events.add(event);
      }
    }
    if (broken > 0) _hints.add('$broken Einträge waren nicht lesbar.');
    return IcsFile(
      name: _text(calendars.first.line('X-WR-CALNAME')?.value, 100),
      events: _join(events),
      hints: _hints.toList(),
    );
  }

  /// Hängt geänderte Einzeltermine an ihre Reihe.
  static List<IcsEvent> _join(List<IcsEvent> events) {
    final series = {
      for (final event in events)
        if (event.replaces == null && event.uid.isNotEmpty) event.uid: event,
    };
    return [
      for (final event in events)
        if (event.replaces case final replaced?
            when series.containsKey(event.uid))
          ...() {
            series[event.uid]!.changed[replaced.local] = event;
            return const <IcsEvent>[];
          }()
        else
          event,
    ];
  }

  static _Block _blocks(String text) {
    // Fortgesetzte Zeilen beginnen mit einem Leerzeichen.
    final whole = text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(RegExp(r'\n[ \t]'), '');
    final open = [_Block('')];
    for (final raw in whole.split('\n')) {
      final line = _line(raw);
      if (line == null) continue;
      if (line.name == 'BEGIN') {
        // So tief verschachtelt keine echte Datei.
        if (open.length > 8) {
          throw const FormatException('Die Kalenderdatei ist beschädigt.');
        }
        final block = _Block(line.value.trim().toUpperCase());
        open.last.blocks.add(block);
        open.add(block);
      } else if (line.name == 'END') {
        if (open.length > 1) open.removeLast();
      } else {
        open.last.lines.add(line);
      }
    }
    return open.first;
  }

  static _Line? _line(String raw) {
    var quoted = false;
    final cuts = <int>[];
    var end = -1;
    for (var i = 0; i < raw.length; i++) {
      final c = raw[i];
      if (c == '"') quoted = !quoted;
      if (quoted) continue;
      if (c == ';') cuts.add(i);
      if (c == ':') {
        end = i;
        break;
      }
    }
    if (end <= 0) return null;
    final marks = [...cuts, end];
    final params = <String, String>{};
    for (var i = 0; i + 1 < marks.length; i++) {
      final part = raw.substring(marks[i] + 1, marks[i + 1]);
      final at = part.indexOf('=');
      if (at <= 0) continue;
      params[part.substring(0, at).toUpperCase()] = part
          .substring(at + 1)
          .replaceAll('"', '');
    }
    return _Line(
      raw.substring(0, marks.first).toUpperCase(),
      params,
      raw.substring(end + 1),
    );
  }

  static String _text(String? raw, int max) {
    if (raw == null) return '';
    final text = raw
        .replaceAllMapped(
          RegExp(r'\\(.)'),
          (m) => switch (m[1]) {
            'n' || 'N' => '\n',
            final other => other!,
          },
        )
        .replaceAll(_controls, '')
        .trim();
    return String.fromCharCodes(text.runes.take(max)).trim();
  }

  static DateTime? _wall(String text) {
    final match = RegExp(
      r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?Z?)?$',
    ).firstMatch(text.trim());
    if (match == null) return null;
    int part(int i) => int.parse(match[i] ?? '0');
    final (year, month, day) = (part(1), part(2), part(3));
    final (hour, minute) = (part(4), part(5));
    final wall = DateTime.utc(year, month, day, hour, minute);
    return year >= 1601 &&
            wall.month == month &&
            wall.day == day &&
            hour < 24 &&
            minute < 60
        ? wall
        : null;
  }

  IcsTime? _time(String value, Map<String, String> params) {
    final wall = _wall(value);
    if (wall == null) return null;
    if (!value.contains('T')) return IcsTime._(wall, null, isDay: true);
    if (value.trim().endsWith('Z')) return IcsTime._(wall, const _Utc());
    final id = params['TZID'];
    if (id == null || id.isEmpty) return IcsTime._(wall, null);
    final zone = _zones[id] ?? _known(id);
    if (zone == null) {
      _hints.add(
        'Die Zeitzone „${_text(id, 60)}“ ist unbekannt. Ihre Uhrzeiten stehen '
        'so da wie in der Datei.',
      );
    }
    return IcsTime._(wall, zone);
  }

  static int? _offset(String? text) {
    final match = RegExp(r'^([+-])(\d{2})(\d{2})(?:\d{2})?$')
        .firstMatch(text?.trim() ?? '');
    if (match == null) return null;
    final minutes = int.parse(match[2]!) * 60 + int.parse(match[3]!);
    if (minutes > 18 * 60) return null;
    return match[1] == '-' ? -minutes : minutes;
  }

  /// Uhren werden einmal im Jahr umgestellt. Anderes lehnt der Leser ab, weil
  /// es jede Zeitangabe der Datei verlangsamt.
  IcsRule? _zoneRule(String? text, String zone) {
    if (text == null) return null;
    final rule = _rule(text)?.$1;
    if (rule?.every == IcsEvery.yearly &&
        rule!.count == null &&
        _zoneRules++ < 200) {
      return rule;
    }
    _hints.add(
      'Die Zeitumstellung in „${_text(zone, 60)}“ ist ungewöhnlich. Uhrzeiten '
      'können abweichen.',
    );
    return null;
  }

  void _readZone(_Block block) {
    final id = block.line('TZID')?.value.trim() ?? '';
    if (id.isEmpty || _zones.length >= 100) return;
    final parts = [
      for (final part in block.blocks.take(200))
        if ((
              _wall(part.line('DTSTART')?.value ?? ''),
              _offset(part.line('TZOFFSETFROM')?.value),
              _offset(part.line('TZOFFSETTO')?.value),
            )
            case (final start?, final from?, final to?))
          (
            start: start,
            from: from,
            to: to,
            rule: _zoneRule(part.line('RRULE')?.value, id),
            more: [
              for (final line in part.all('RDATE').take(200))
                for (final date in line.value.split(',').take(200))
                  ?_wall(date),
            ],
          ),
    ];
    if (parts.isNotEmpty) _zones[id] = _Described(parts);
  }

  static const _weekdays = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

  /// Die Regel und ob sie vollständig verstanden wurde.
  (IcsRule, bool)? _rule(String text, [Map<String, String> params = const {}]) {
    final parts = <String, String>{
      for (final part in text.toUpperCase().split(';'))
        if (part.indexOf('=') case final at when at > 0)
          part.substring(0, at).trim(): part.substring(at + 1).trim(),
    };
    final every = switch (parts['FREQ']) {
      'DAILY' => IcsEvery.daily,
      'WEEKLY' => IcsEvery.weekly,
      'MONTHLY' => IcsEvery.monthly,
      'YEARLY' => IcsEvery.yearly,
      _ => null,
    };
    if (every == null) return null;
    var clear = true;
    List<int> numbers(String key, int max) {
      final all = [
        for (final n in (parts[key] ?? '').split(','))
          if (n.isNotEmpty) int.tryParse(n),
      ];
      final good = [
        for (final n in all.nonNulls)
          if (n != 0 && n.abs() <= max) n,
      ];
      if (good.length != all.length) clear = false;
      return good;
    }

    final weekdays = <(int, int)>[];
    for (final day in (parts['BYDAY'] ?? '').split(',')) {
      if (day.isEmpty) continue;
      final match = RegExp(r'^([+-]?\d{1,2})?([A-Z]{2})$').firstMatch(day);
      final index = _weekdays.indexOf(match?[2] ?? '');
      if (index < 0) {
        clear = false;
        continue;
      }
      weekdays.add((int.tryParse(match![1] ?? '0') ?? 0, index + 1));
    }
    final months = numbers('BYMONTH', 12);
    if (const {
      'BYWEEKNO',
      'BYYEARDAY',
      'BYHOUR',
      'BYMINUTE',
      'BYSECOND',
    }.any(parts.containsKey)) {
      clear = false;
    }
    // Im Jahr zählt „der erste Montag“ ohne Monat anders.
    if (every == IcsEvery.yearly && weekdays.isNotEmpty && months.isEmpty) {
      clear = false;
    }
    final interval = int.tryParse(parts['INTERVAL'] ?? '1') ?? 0;
    if (interval < 1 || interval > 1000) return null;
    final count = int.tryParse(parts['COUNT'] ?? '');
    final until = parts['UNTIL'] == null
        ? null
        : _time(parts['UNTIL']!, params);
    if (parts.containsKey('COUNT') && (count == null || count < 1) ||
        parts.containsKey('UNTIL') && until == null) {
      return null;
    }
    return (
      IcsRule(
        every: every,
        interval: interval,
        count: count,
        until: until == null ? null : IcsUntil(until),
        weekdays: weekdays,
        monthDays: numbers('BYMONTHDAY', 31),
        months: months,
        positions: numbers('BYSETPOS', 366),
        weekStart: switch (_weekdays.indexOf(parts['WKST'] ?? 'MO')) {
          -1 => 1,
          final i => i + 1,
        },
      ),
      clear,
    );
  }

  static Duration? _duration(String? text) {
    final match = RegExp(
      r'^\+?P(?:(\d{1,3})W)?(?:(\d{1,4})D)?'
      r'(?:T(?:(\d{1,4})H)?(?:(\d{1,5})M)?(?:(\d{1,6})S)?)?$',
    ).firstMatch(text?.trim() ?? '');
    if (match == null) return null;
    int part(int i) => int.parse(match[i] ?? '0');
    return Duration(
      days: part(1) * 7 + part(2),
      hours: part(3),
      minutes: part(4),
      seconds: part(5),
    );
  }

  IcsEvent? _event(_Block block) {
    final from = block.line('DTSTART');
    final start = from == null ? null : _time(from.value, from.params);
    if (start == null) return null;
    final to = block.line('DTEND');
    final end = to == null ? null : _time(to.value, to.params);
    var length =
        _duration(block.line('DURATION')?.value) ??
        switch (end) {
          null => start.isDay ? const Duration(days: 1) : Duration.zero,
          final end when start.isDay => end.wall.difference(start.wall),
          final end => end.local.difference(start.local),
        };
    if (start.isDay && length.inDays < 1) length = const Duration(days: 1);
    if (length.isNegative || length > const Duration(days: 3660)) return null;
    final title = _text(block.line('SUMMARY')?.value, 200);
    IcsRule? rule;
    if (block.line('RRULE') case final line?) {
      switch (_rule(line.value, from!.params)) {
        case (final read, true):
          rule = read.counted(start.wall, _spend);
          if (rule == null) {
            _hints.add(
              'Die Datei enthält zu viele lange Wiederholungen. Bei einigen '
              'ist nur der erste Termin dabei.',
            );
          }
        default:
          _hints.add(
            'Die Wiederholung von „${title.isEmpty ? 'Ohne Titel' : title}“ '
            'lässt sich nicht abbilden. Nur der erste Termin ist dabei.',
          );
      }
    }
    final replaced = block.line('RECURRENCE-ID');
    final event = IcsEvent._(
      uid: _text(block.line('UID')?.value, 255),
      title: title.isEmpty ? 'Ohne Titel' : title,
      place: _text(block.line('LOCATION')?.value, 200),
      note: _text(block.line('DESCRIPTION')?.value, 2000),
      allDay: start.isDay,
      cancelled:
          block.line('STATUS')?.value.trim().toUpperCase() == 'CANCELLED',
      begin: start,
      length: length,
      rule: rule,
      replaces: replaced == null
          ? null
          : _time(replaced.value, replaced.params),
    );
    Iterable<IcsTime> times(String name) => [
      for (final line in block.all(name).take(1000))
        for (final value in line.value.split(',').take(1000))
          ?_time(value, line.params),
    ];
    for (final time in times('EXDATE')) {
      (time.isDay ? event._withoutDays : event._without).add(time.local);
    }
    event._extra.addAll([for (final time in times('RDATE')) time.local]);
    if (event._extra.isNotEmpty && rule == null) {
      event._extra.add(event.start);
    }
    return event;
  }
}

// Schreiben.

/// Ein Eintrag zum Schreiben. Uhrzeiten gelten ohne Zeitzone, so wie sie an der
/// Wand hängen würden: Der Kalender, der sie liest, nimmt seine eigene. Mit
/// [utc] stehen sie als Weltzeit darin und meinen überall denselben Moment.
class IcsDraft {
  const IcsDraft({
    required this.uid,
    required this.title,
    required this.start,
    this.end,
    this.allDay = false,
    this.place = '',
    this.note = '',
    this.rule,
    this.without = const [],
    this.replaces,
    this.cancelled = false,
    this.utc = false,
    this.sequence = 0,
  });

  final String uid;
  final String title;
  final DateTime start;

  /// Bei ganztägigen der Tag danach.
  final DateTime? end;
  final bool allDay;
  final String place;
  final String note;

  /// Als RRULE, etwa `FREQ=WEEKLY;INTERVAL=2`.
  final String? rule;

  /// Beginn der Vorkommen, die es nicht gibt.
  final List<DateTime> without;

  /// Dieser Eintrag ersetzt das Vorkommen einer Reihe mit derselben [uid].
  final DateTime? replaces;
  final bool cancelled;
  final bool utc;

  /// Steigt mit jeder Fassung, die unter derselben [uid] hinausgeht.
  final int sequence;
}

String icsDay(DateTime day) =>
    '${'${day.year}'.padLeft(4, '0')}${'${day.month}'.padLeft(2, '0')}'
    '${'${day.day}'.padLeft(2, '0')}';

String icsTime(DateTime time) =>
    '${icsDay(time)}T${'${time.hour}'.padLeft(2, '0')}'
    '${'${time.minute}'.padLeft(2, '0')}00';

/// Eine ganze Kalenderdatei. [now] steht als Zeitpunkt des Schreibens darin.
String writeIcs(String name, List<IcsDraft> events, {required DateTime now}) {
  final lines = StringBuffer();
  void add(String line) => lines.write(_fold(line));
  add('BEGIN:VCALENDAR');
  add('VERSION:2.0');
  add('PRODID:-//Simul//Kalender//DE');
  add('CALSCALE:GREGORIAN');
  if (name.isNotEmpty) add('X-WR-CALNAME:${_escape(name)}');
  for (final event in events) {
    String time(String name, DateTime time) => event.allDay
        ? '$name;VALUE=DATE:${icsDay(time)}'
        : event.utc
        ? '$name:${icsTime(time.toUtc())}Z'
        : '$name:${icsTime(time)}';
    add('BEGIN:VEVENT');
    add('UID:${_escape(event.uid)}');
    add('DTSTAMP:${icsTime(now.toUtc())}Z');
    if (event.replaces case final replaces?) {
      add(time('RECURRENCE-ID', replaces));
    }
    add(time('DTSTART', event.start));
    if (event.end case final end?) add(time('DTEND', end));
    if (event.rule case final rule?) add('RRULE:$rule');
    for (final day in event.without) {
      add(time('EXDATE', day));
    }
    add('SUMMARY:${_escape(event.title)}');
    if (event.place.isNotEmpty) add('LOCATION:${_escape(event.place)}');
    if (event.note.isNotEmpty) add('DESCRIPTION:${_escape(event.note)}');
    if (event.sequence > 0) add('SEQUENCE:${event.sequence}');
    if (event.cancelled) add('STATUS:CANCELLED');
    add('END:VEVENT');
  }
  add('END:VCALENDAR');
  return '$lines';
}

String _escape(String text) => text
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .replaceAll(_Reader._controls, '')
    .replaceAll('\\', r'\\')
    .replaceAll('\n', r'\n')
    .replaceAll(',', r'\,')
    .replaceAll(';', r'\;');

/// Zeilen enden nach höchstens 75 Bytes, ohne ein Zeichen zu zerteilen.
String _fold(String line) {
  final out = StringBuffer();
  var used = 0;
  for (final rune in line.runes) {
    final char = String.fromCharCode(rune);
    final size = utf8.encode(char).length;
    if (used + size > 75) {
      out.write('\r\n ');
      used = 1;
    }
    out.write(char);
    used += size;
  }
  return '$out\r\n';
}
