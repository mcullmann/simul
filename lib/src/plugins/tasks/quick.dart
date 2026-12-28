import 'dart:math';

import '../../plugin/kit/kit.dart';
import 'rule.dart';

enum PartKind { day, time, rule, list, tag, who, priority }

/// Was in der Eingabe erkannt wurde, mit seiner Stelle im Text.
class Part {
  const Part(this.kind, this.start, this.end, this.text);

  final PartKind kind;
  final int start;
  final int end;

  /// So, wie es dasteht. Wer es abwählt, meint diesen Text.
  final String text;
}

/// Eine Zeile wie „Müll morgen 18 Uhr +Haus !hoch“, zerlegt. Alles läuft auf dem
/// Gerät.
class Quick {
  const Quick({
    required this.title,
    this.day,
    this.minutes,
    this.rule,
    this.list,
    this.tags = const [],
    this.who,
    this.priority = 0,
    this.parts = const [],
  });

  final String title;
  final DateTime? day;
  final int? minutes;
  final Rule? rule;

  /// Name der Liste, wie er dort steht.
  final String? list;
  final List<String> tags;

  /// Name der Person, wie er in der Liste steht.
  final String? who;
  final int priority;
  final List<Part> parts;
}

const _weekdays = {
  'montag': 1,
  'dienstag': 2,
  'mittwoch': 3,
  'donnerstag': 4,
  'freitag': 5,
  'samstag': 6,
  'sonnabend': 6,
  'sonntag': 7,
};
final _months = {
  for (final (i, name) in monthNames.indexed) name.toLowerCase(): i + 1,
};
const _numbers = {
  'ein': 1,
  'einem': 1,
  'einer': 1,
  'eine': 1,
  'zwei': 2,
  'drei': 3,
  'vier': 4,
  'fünf': 5,
  'sechs': 6,
  'sieben': 7,
  'acht': 8,
  'neun': 9,
  'zehn': 10,
  'zwölf': 12,
};
const _ordinals = {
  'ersten': 1,
  'zweiten': 2,
  'dritten': 3,
  'vierten': 4,
  'letzten': -1,
};
const _priorities = {
  'niedrig': 1,
  'mittel': 2,
  'hoch': 3,
  'dringend': 4,
  'sofort': 5,
  '1': 1,
  '2': 2,
  '3': 3,
  '4': 4,
  '5': 5,
};

const _day =
    '(?:montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonnabend|sonntag)';
const _number =
    r'(?:\d{1,3}|einem|einer|eine|ein|zwei|drei|vier|fünf|sechs|sieben|acht|neun|zehn|zwölf)';
const _units = '(?:tage?n?|wochen?|monate?n?|jahre?n?)';
const _monthsPattern =
    '(?:januar|februar|märz|april|mai|juni|juli|august|september|oktober|'
    'november|dezember)';

// Nur ganze Wörter: davor Anfang oder Leerraum, danach Ende, Leerraum oder ein
// Satzzeichen.
RegExp _words(String pattern) => RegExp(
  '(?<=^|\\s)(?:$pattern)(?=\$|[\\s,;!?]|\\.(?:\\s|\$))',
  caseSensitive: false,
  unicode: true,
);

final _ruleWeekdays = _words(
  '(?:jeden|immer)\\s+($_day(?:\\s*,\\s*$_day)*(?:\\s+und\\s+$_day)?)',
);
final _ruleNth = _words(
  '(?:jeden|am)\\s+(?:([1-4])\\.|(ersten|zweiten|dritten|vierten|letzten))'
  '\\s+($_day)\\s+(?:im|des|jeden)\\s+monats?',
);
final _ruleMonthDay = _words(
  'jeden\\s+(\\d{1,2})\\.(?:\\s+(?:im|des)\\s+monats?)?',
);
final _ruleUnit = _words(
  'jeden\\s+(tag|werktag|monat)|(täglich|werktags|wöchentlich|monatlich|'
  'jährlich)|jede\\s+(woche)|jedes\\s+(jahr)',
);
final _ruleEvery = _words(
  'alle\\s+($_number)\\s+($_units)'
  '(\\s+(?:nach\\s+(?:dem\\s+)?erledig(?:en|ung)|ab\\s+erledigung))?',
);
final _dayWord = _words('heute|übermorgen|morgen');
final _dayWeekend = _words('(?:(?:am|dieses|bis\\s+zum)\\s+)?wochenende');
final _dayMonthEnd = _words(
  '(?:(?:am|bis|zum|bis\\s+zum)\\s+)?(?:ende\\s+des\\s+monats|monatsende)',
);
// Kurz geschrieben zählt ein Wochentag nur vor Uhrzeit oder Datum: „So“ und „Do“
// sind sonst Wörter.
final _dayShort = RegExp(
  r'(?<=^|\s)(?:am\s+)?(Mo|Di|Mi|Do|Fr|Sa|So)\.?,?'
  r'(?=\s+(?:(?:um|ab|bis|gegen|von)\s+)?\d{1,2}(?:[:.]\d{2})?'
  r'(?:\s*(?:-|–|bis)\s*\d{1,2}(?:[:.]\d{2})?)?\s*[Uu]hr'
  r'|\s+(?:um\s+)?\d{1,2}:\d{2})',
);
const _shortDays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
final _dayIn = _words('in\\s+($_number)\\s+($_units)');
final _dayNextWeek = _words('nächste\\s+woche');
final _dayWeekday = _words('(?:(?:am|bis)\\s+|(nächsten)\\s+)?($_day)');
final _dayDate = _words(
  '(?:(?:am|bis|bis\\s+zum|zum)\\s+)?(?:(?:$_day|mo|di|mi|do|fr|sa|so)\\.?,?'
  '\\s+(?:den\\s+)?)?(\\d{1,2})\\.\\s?(?:(\\d{1,2})\\.'
  '(\\d{4}|\\d{2})?|($_monthsPattern)(?:\\s+(\\d{4}))?)',
);
const _hour = '(\\d{1,2})(?:[:.](\\d{2}))?';
// Von einer Spanne gilt der Beginn.
final _timeSpan = _words(
  '(?:von\\s+)?$_hour(?:\\s*uhr)?\\s*(?:-|–|bis)\\s*$_hour\\s*uhr',
);
final _timeClock = _words('(?:(?:um|ab|bis|gegen)\\s+)?$_hour\\s*uhr');
final _timeColon = _words('(?:(?:um|ab|bis|gegen)\\s+)?(\\d{1,2}):(\\d{2})');
final _timeUm = _words('um\\s+(\\d{1,2})(?:\\.(\\d{2}))?');
final _partOfDay = _words('früh|vormittag|mittag|nachmittag|abend');
const _partTimes = {
  'früh': 8 * 60,
  'vormittag': 10 * 60,
  'mittag': 12 * 60,
  'nachmittag': 15 * 60,
  'abend': 19 * 60,
};
// Ein neuer Anfang beendet die Suche, sonst dauert sie bei vielen zu lange.
final _quoted = RegExp('„[^„“”"]*[“”"]|"[^"]*"|“[^“”]*”|»[^«»]*«');
final _links = RegExp(r'https?://\S+');

int _count(String text) => _numbers[text.toLowerCase()] ?? int.parse(text);

Unit _unit(String text) => switch (text.toLowerCase()[0]) {
  't' => Unit.day,
  'w' => Unit.week,
  'm' => Unit.month,
  _ => Unit.year,
};

/// Zerlegt [text]. [lists] und [people] sind die bekannten Namen, Unbekanntes
/// bleibt im Titel. [ignored] sind Texte, die jemand abgewählt hat.
Quick parseQuick(
  String text, {
  required DateTime now,
  Iterable<String> lists = const [],
  Iterable<String> people = const [],
  Set<String> ignored = const {},
}) {
  final parts = <Part>[];
  // Was in Anführungszeichen oder in einem Link steht, ist nie gemeint.
  final closed = <(int, int)>[
    for (final pattern in [_quoted, _links])
      for (final match in pattern.allMatches(text)) (match.start, match.end),
  ];

  bool free(int start, int end) =>
      !closed.any((c) => start < c.$2 && end > c.$1);

  /// Nimmt die erste freie Stelle, an der [read] etwas liest.
  T? take<T>(PartKind kind, RegExp pattern, T? Function(RegExpMatch m) read) {
    for (final match in pattern.allMatches(text)) {
      if (!free(match.start, match.end)) continue;
      if (ignored.contains(match[0])) continue;
      final value = read(match);
      if (value == null) continue;
      parts.add(Part(kind, match.start, match.end, match[0]!));
      closed.add((match.start, match.end));
      return value;
    }
    return null;
  }

  // Namen zuerst: Sie dürfen Leerzeichen und Zahlen enthalten.
  String? named(PartKind kind, String sign, Iterable<String> names) {
    final sorted = names.where((n) => n.isNotEmpty).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final name in sorted) {
      final found = take(
        kind,
        _words('${RegExp.escape(sign)}${RegExp.escape(name)}'),
        (_) => name,
      );
      if (found != null) return found;
    }
    return null;
  }

  final list = named(PartKind.list, '+', lists);
  final who = named(PartKind.who, '@', people);
  final tags = <String>[];
  // Auch Wiederholtes zählt mit, sonst hielte ein langer Text hier auf.
  for (var i = 0; i < 20; i++) {
    final tag = take(
      PartKind.tag,
      RegExp(r'(?<=^|\s)#([\p{L}][\p{L}\p{N}_-]{0,39})', unicode: true),
      (m) => m[1],
    );
    if (tag == null) break;
    if (!tags.any((t) => t.toLowerCase() == tag.toLowerCase())) tags.add(tag);
  }
  final priority =
      take(
        PartKind.priority,
        _words('!(niedrig|mittel|hoch|dringend|sofort|[1-5])'),
        (m) => _priorities[m[1]!.toLowerCase()],
      ) ??
      0;

  final rule =
      take(PartKind.rule, _ruleNth, (m) {
        final nth = _ordinals[m[2]?.toLowerCase()] ?? int.tryParse(m[1] ?? '');
        return Rule(
          Unit.month,
          nth: nth,
          weekdays: {_weekdays[m[3]!.toLowerCase()]!},
        );
      }) ??
      take(PartKind.rule, _ruleWeekdays, (m) {
        final days = RegExp(_day, caseSensitive: false).allMatches(m[1]!);
        return Rule(
          Unit.week,
          weekdays: {for (final d in days) _weekdays[d[0]!.toLowerCase()]!},
        );
      }) ??
      take(PartKind.rule, _ruleMonthDay, (m) {
        final day = int.parse(m[1]!);
        return day < 1 || day > 31 ? null : Rule(Unit.month, monthDay: day);
      }) ??
      take(
        PartKind.rule,
        _ruleUnit,
        (m) => switch ((m[1] ?? m[2] ?? m[3] ?? m[4])!.toLowerCase()) {
          'tag' || 'täglich' => const Rule(Unit.day),
          'werktag' ||
          'werktags' => const Rule(Unit.week, weekdays: {1, 2, 3, 4, 5}),
          'woche' || 'wöchentlich' => const Rule(Unit.week),
          'monat' || 'monatlich' => const Rule(Unit.month),
          _ => const Rule(Unit.year),
        },
      ) ??
      take(PartKind.rule, _ruleEvery, (m) {
        final every = _count(m[1]!);
        return every == 0
            ? null
            : Rule(_unit(m[2]!), every: every, afterDone: m[3] != null);
      });

  final today = dayOf(now);
  DateTime? date(int day, int month, int? year) {
    DateTime? valid(int year) {
      final date = DateTime(year, month, day);
      return date.month == month && date.day == day ? date : null;
    }

    if (month < 1 || month > 12) return null;
    if (year != null) return valid(year < 100 ? 2000 + year : year);
    // Ohne Jahr ist der nächste gemeint, auch beim 29. Februar.
    for (var i = 0; i < 9; i++) {
      final next = valid(today.year + i);
      if (next != null && !next.isBefore(today)) return next;
    }
    return null;
  }

  var day =
      take(
        PartKind.day,
        _dayDate,
        (m) => date(
          int.parse(m[1]!),
          m[2] == null ? _months[m[4]!.toLowerCase()]! : int.parse(m[2]!),
          int.tryParse(m[3] ?? m[5] ?? ''),
        ),
      ) ??
      take(PartKind.day, _dayIn, (m) {
        final count = _count(m[1]!);
        return switch (_unit(m[2]!)) {
          Unit.day => addDays(today, count),
          Unit.week => addDays(today, 7 * count),
          Unit.month => Rule(Unit.month, every: count).next(today, today),
          Unit.year => Rule(Unit.year, every: count).next(today, today),
        };
      }) ??
      take(
        PartKind.day,
        _dayWord,
        (m) => switch (m[0]!.toLowerCase()) {
          'heute' => today,
          'morgen' => addDays(today, 1),
          _ => addDays(today, 2),
        },
      ) ??
      take(
        PartKind.day,
        _dayNextWeek,
        (_) => addDays(today, 8 - today.weekday),
      ) ??
      take(PartKind.day, _dayWeekend, (_) {
        final ahead = 6 - today.weekday;
        return addDays(today, max(0, ahead));
      }) ??
      take(
        PartKind.day,
        _dayMonthEnd,
        (_) => DateTime(today.year, today.month + 1, 0),
      ) ??
      (rule != null
          ? null
          : take(PartKind.day, _dayShort, (m) {
              final ahead = (_shortDays.indexOf(m[1]!) + 1 - today.weekday) % 7;
              return addDays(today, ahead == 0 ? 7 : ahead);
            })) ??
      (rule != null
          ? null
          : take(PartKind.day, _dayWeekday, (m) {
              final ahead =
                  (_weekdays[m[2]!.toLowerCase()]! - today.weekday) % 7;
              return addDays(today, ahead == 0 ? 7 : ahead);
            }));

  int? clock(RegExpMatch m) {
    final (hour, minute) = (int.parse(m[1]!), int.parse(m[2] ?? '0'));
    return hour < 24 && minute < 60 ? hour * 60 + minute : null;
  }

  /// Ob gleich vor [m] ein Tag steht.
  bool afterDay(RegExpMatch m) => parts.any(
    (p) =>
        (p.kind == PartKind.day || p.kind == PartKind.rule) &&
        p.end <= m.start &&
        text.substring(p.end, m.start).trim().isEmpty,
  );

  /// Ob „um 3“ eine Uhrzeit ist. In „Kümmern um 3 Kinder“ geht der Satz weiter.
  bool standsAlone(RegExpMatch m) {
    final rest = text.substring(m.end);
    final next = m.end + rest.length - rest.trimLeft().length;
    return rest.trim().isEmpty ||
        rest.startsWith(RegExp('[,;.!?]')) ||
        parts.any((p) => p.start == next) ||
        afterDay(m);
  }

  // „Abend“ zählt nur gleich hinter einem Tag, sonst gehört es zum Titel.
  final part = take(
    PartKind.time,
    _partOfDay,
    (m) => afterDay(m) ? _partTimes[m[0]!.toLowerCase()] : null,
  );
  var minutes =
      take(PartKind.time, _timeSpan, clock) ??
      take(PartKind.time, _timeClock, clock) ??
      take(PartKind.time, _timeColon, clock) ??
      take(PartKind.time, _timeUm, (m) => standsAlone(m) ? clock(m) : null);
  if (minutes == null) {
    minutes = part;
  } else if (part != null && part >= 15 * 60 && minutes < 12 * 60) {
    // „Heute Abend um 8“
    minutes += 12 * 60;
  }

  if (rule != null) {
    var start = rule.first(day ?? today);
    // Heute um diese Zeit ist es schon vorbei.
    if (day == null &&
        start == today &&
        minutes != null &&
        minutes <= now.hour * 60 + now.minute) {
      start = rule.first(addDays(today, 1));
    }
    // „Jeden Montag“, am Montag gesagt, meint den nächsten.
    if (day == null && start == today && rule.weekdays.length == 1) {
      start = rule.first(addDays(today, 1));
    }
    day = start;
  } else if (minutes != null && day == null) {
    final passed = minutes <= now.hour * 60 + now.minute;
    day = passed ? addDays(today, 1) : today;
  }

  parts.sort((a, b) => a.start.compareTo(b.start));
  final title = StringBuffer();
  var at = 0;
  for (final part in parts) {
    title.write(text.substring(at, part.start));
    at = part.end;
  }
  title.write(text.substring(at));
  return Quick(
    title: title
        .toString()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'\s+(?=[,;])'), '')
        .trim()
        .replaceAll(RegExp(r'^[,;]\s*|[,;]$'), '')
        .trim(),
    day: day,
    minutes: minutes,
    rule: rule != null && day != null ? rule.anchored(day) : rule,
    list: list,
    tags: tags,
    who: who,
    priority: priority,
    parts: parts,
  );
}
