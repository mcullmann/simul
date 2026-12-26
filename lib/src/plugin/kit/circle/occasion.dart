import '../../api.dart';
import '../data.dart';
import '../when.dart';

const occasionKind = 'event';
const answerKind = 'answer';

enum Repeat {
  none('Einmalig'),
  daily('Jeden Tag'),
  weekly('Jede Woche'),
  biweekly('Alle zwei Wochen'),
  monthly('Jeden Monat'),
  monthlyWeekday('Jeden Monat am selben Wochentag'),
  yearly('Jedes Jahr');

  const Repeat(this.label);

  final String label;

  /// Ob sich mehrere Wochentage wählen lassen.
  bool get inWeeks => this == weekly || this == biweekly;
}

/// „20261224“, unabhängig von Zeitzonen.
String dayCode(DateTime day) =>
    '${day.year}'.padLeft(4, '0') +
    '${day.month}'.padLeft(2, '0') +
    '${day.day}'.padLeft(2, '0');

DateTime? dayFromCode(String code) {
  if (!RegExp(r'^\d{8}$').hasMatch(code)) return null;
  final day = DateTime(
    int.parse(code.substring(0, 4)),
    int.parse(code.substring(4, 6)),
    int.parse(code.substring(6)),
  );
  return dayCode(day) == code ? day : null;
}

/// „10 Minuten“, „2 Stunden“, „1 Tag“, „1 Woche“.
String showSpan(int minutes) {
  String of(int n, String one, String many) => '$n ${n == 1 ? one : many}';
  if (minutes % (7 * 1440) == 0) return of(minutes ~/ 10080, 'Woche', 'Wochen');
  if (minutes % 1440 == 0) return of(minutes ~/ 1440, 'Tag', 'Tage');
  if (minutes % 60 == 0) return of(minutes ~/ 60, 'Stunde', 'Stunden');
  return of(minutes, 'Minute', 'Minuten');
}

/// Ein Termin im gemeinsamen Kalender. Tag und Uhrzeit gelten so, wie sie an der
/// Wand hängen würden: 19 Uhr bleibt auch nach der Zeitumstellung 19 Uhr.
class Occasion {
  const Occasion({
    required this.title,
    required this.day,
    this.type = '',
    this.minutes,
    this.length = 60,
    this.last,
    this.repeat = Repeat.none,
    this.weekdays = const {},
    this.until,
    this.skipped = const {},
    this.off = const {},
    this.place = '',
    this.note = '',
    this.groups = const [],
    this.asks = false,
    this.answerBy,
    this.places,
    this.meet,
    this.tasks = const [],
    this.rides = false,
    this.remind,
    this.born,
    this.moved = false,
  });

  static const maxTitle = 80;
  static const maxTasks = 20;
  static const maxTask = 60;

  final String title;

  /// Kennung der Art, siehe `CalendarWords.types`.
  final String type;

  /// Der erste Tag.
  final DateTime day;

  /// Beginn seit Mitternacht. `null`: ganztägig.
  final int? minutes;

  /// Dauer in Minuten, wenn es eine Uhrzeit gibt.
  final int length;

  /// Bei mehreren Tagen der letzte.
  final DateTime? last;
  final Repeat repeat;

  /// An welchen Wochentagen (Montag = 1), nur bei [Repeat.inWeeks]. Leer: am
  /// Wochentag von [day].
  final Set<int> weekdays;

  /// Danach wiederholt es sich nicht mehr.
  final DateTime? until;

  /// Tage, die es in dieser Reihe nicht gibt, als [dayCode].
  final Set<String> skipped;

  /// Tage, die ausfallen, als [dayCode], mit dem Grund. Anders als [skipped]
  /// bleiben sie im Kalender stehen, damit niemand vor verschlossener Tür steht.
  final Map<String, String> off;
  final String place;
  final String note;

  /// Für wen: Personen oder Gruppen. Leer: für alle.
  final List<String> groups;

  /// Ob um Zu- oder Absage gebeten wird.
  final bool asks;

  /// Antworten bis so viele Minuten vor dem Beginn.
  final int? answerBy;

  /// Mehr können nicht dabei sein, alle weiteren stehen auf der Warteliste.
  final int? places;

  /// So viele Minuten vor dem Beginn trifft man sich.
  final int? meet;

  /// Was zu übernehmen ist, etwa „Trikots waschen“.
  final List<String> tasks;

  /// Ob Mitfahrten vermittelt werden.
  final bool rides;

  /// Erinnerung so viele Minuten vorher. `null`: am Vorabend, [noReminder]:
  /// keine. Ganztägiges zählt ab 8 Uhr.
  final int? remind;

  static const noReminder = -1;

  /// Geburtsjahr bei Geburtstagen.
  final int? born;

  /// Der Termin ist an die Stelle eines Tages einer Reihe getreten.
  final bool moved;

  int get _span => last == null ? 0 : daysBetween(day, last!).clamp(0, 366);

  static Occasion? of(Map<dynamic, dynamic> data) {
    final title = data.text('title', maxTitle);
    final day = dayFromCode(data.text('day', 8));
    if (title.isEmpty || day == null) return null;
    final last = dayFromCode(data.text('last', 8));
    final off = data.child('off');
    return Occasion(
      title: title,
      type: data.text('type', 30),
      day: day,
      minutes: data.whole('minutes', max: 24 * 60 - 1),
      length: data.whole('length', min: 5, max: 24 * 60) ?? 60,
      last: last != null && last.isAfter(day) ? last : null,
      repeat: data.pick('repeat', Repeat.values) ?? Repeat.none,
      weekdays: {
        for (final day in data.texts('weekdays', max: 7, length: 1))
          if (int.tryParse(day) case final n? when n >= 1 && n <= 7) n,
      },
      until: dayFromCode(data.text('until', 8)),
      skipped: data.texts('skipped', max: 200, length: 8).toSet(),
      off: {
        for (final code in off.keys.whereType<String>().take(200))
          if (dayFromCode(code) != null) code: off.text(code, 100),
      },
      place: data.text('place', 160),
      note: data.text('note', 2000),
      groups: data.texts('groups', max: 50, length: 255),
      asks: data.flag('asks'),
      answerBy: data.whole('answerBy', max: 60 * 24 * 60),
      places: data.whole('places', min: 1, max: 10000),
      meet: data.whole('meet', min: 1, max: 24 * 60),
      tasks: data.texts('tasks', max: maxTasks, length: maxTask),
      rides: data.flag('rides'),
      remind: data.whole('remind', min: noReminder, max: 14 * 24 * 60),
      born: data.whole('born', min: 1850, max: 2200),
      moved: data.flag('moved'),
    );
  }

  Map<String, dynamic> toData() => {
    'title': title,
    if (type.isNotEmpty) 'type': type,
    'day': dayCode(day),
    if (minutes != null) ...{'minutes': minutes, 'length': length},
    if (last != null) 'last': dayCode(last!),
    if (repeat != Repeat.none) 'repeat': repeat.name,
    if (repeat.inWeeks && weekdays.isNotEmpty)
      'weekdays': [for (final day in weekdays) '$day'],
    if (until != null) 'until': dayCode(until!),
    if (skipped.isNotEmpty) 'skipped': skipped.toList(),
    if (off.isNotEmpty) 'off': off,
    if (place.isNotEmpty) 'place': place,
    if (note.isNotEmpty) 'note': note,
    if (groups.isNotEmpty) 'groups': groups,
    if (asks) 'asks': true,
    if (answerBy != null) 'answerBy': answerBy,
    if (places != null) 'places': places,
    if (meet != null) 'meet': meet,
    if (tasks.isNotEmpty) 'tasks': tasks,
    if (rides) 'rides': true,
    if (remind != null) 'remind': remind,
    if (born != null) 'born': born,
    if (moved) 'moved': true,
  };

  Occasion copyWith({Set<String>? skipped, Map<String, String>? off}) =>
      Occasion.of({
        ...toData(),
        if (skipped != null) 'skipped': skipped.toList(),
        'off': ?off,
      })!;

  static const _nthNames = ['ersten', 'zweiten', 'dritten', 'vierten'];
  static const _dayNames = [
    'Montag',
    'Dienstag',
    'Mittwoch',
    'Donnerstag',
    'Freitag',
    'Samstag',
    'Sonntag',
  ];

  /// Der wievielte Wochentag des Monats, 5 heißt: der letzte.
  int get _nthWeekday => (day.day - 1) ~/ 7 + 1;

  /// „Jede Woche am Mo, Mi“, „Jeden zweiten Dienstag im Monat“.
  String get repeatText => switch (repeat) {
    Repeat.monthlyWeekday =>
      'Jeden ${_nthWeekday > 4 ? 'letzten' : _nthNames[_nthWeekday - 1]} '
          '${_dayNames[day.weekday - 1]} im Monat',
    _ when repeat.inWeeks && weekdays.length > 1 =>
      '${repeat.label} am '
          '${[for (final n in weekdays.toList()..sort()) _dayNames[n - 1].substring(0, 2)].join(', ')}',
    _ => repeat.label,
  };

  DateTime _nth(DateTime day, int n) {
    // Den 31. gibt es nicht jeden Monat, dann gilt der letzte Tag.
    DateTime inMonth(int year, int month) {
      final end = DateTime(year, month + 1, 0).day;
      return DateTime(year, month, day.day > end ? end : day.day);
    }

    return switch (repeat) {
      Repeat.none => day,
      Repeat.daily => addDays(day, n),
      Repeat.weekly => addDays(day, 7 * n),
      Repeat.biweekly => addDays(day, 14 * n),
      Repeat.monthly => inMonth(day.year, day.month + n),
      Repeat.monthlyWeekday => _weekdayIn(day.year, day.month + n),
      Repeat.yearly => inMonth(day.year + n, day.month),
    };
  }

  DateTime _weekdayIn(int year, int month) {
    if (_nthWeekday > 4) {
      final end = DateTime(year, month + 1, 0);
      return addDays(end, -((end.weekday - day.weekday + 7) % 7));
    }
    final first = DateTime(year, month);
    return addDays(
      first,
      (day.weekday - first.weekday + 7) % 7 + 7 * (_nthWeekday - 1),
    );
  }

  /// Alle Tage, an denen es zwischen [from] und [to] beginnt oder noch andauert,
  /// auch die, die ausfallen.
  Iterable<DateTime> days(DateTime from, DateTime to) {
    if (!repeat.inWeeks || weekdays.isEmpty) return _days(day, from, to);
    final monday = addDays(day, 1 - day.weekday);
    final step = repeat == Repeat.weekly ? 7 : 14;
    final all = {
      for (final weekday in weekdays)
        if (addDays(monday, weekday - 1) case final first)
          ..._days(
            first.isBefore(day) ? addDays(first, step) : first,
            from,
            to,
          ),
    };
    return all.toList()..sort();
  }

  Iterable<DateTime> _days(DateTime day, DateTime from, DateTime to) sync* {
    final first = addDays(dayOf(from), -_span);
    final passed = daysBetween(day, first);
    // Kurz vor dem gesuchten Zeitraum anfangen statt beim ersten Mal.
    var n = passed <= 0
        ? 0
        : switch (repeat) {
            Repeat.none => 0,
            Repeat.daily => passed,
            Repeat.weekly => passed ~/ 7,
            Repeat.biweekly => passed ~/ 14,
            Repeat.monthly => passed ~/ 31,
            Repeat.monthlyWeekday => (passed ~/ 31 - 1).clamp(0, passed),
            Repeat.yearly => passed ~/ 366,
          };
    while (true) {
      final next = _nth(day, n++);
      if (next.isAfter(to) || until != null && next.isAfter(until!)) return;
      if (!next.isBefore(first) && !skipped.contains(dayCode(next))) yield next;
      if (repeat == Repeat.none) return;
    }
  }

  /// Der nächste Tag ab [from], an dem es stattfindet oder andauert.
  DateTime? next(DateTime from) {
    if (repeat == Repeat.none) return days(from, day).firstOrNull;
    for (var i = 0; i < 6; i++) {
      final start = addDays(from, 70 * i);
      for (final day in days(start, addDays(start, 70))) {
        if (!off.containsKey(dayCode(day))) return day;
      }
    }
    return null;
  }

  DateTime startOn(DateTime day) => timeOn(day, minutes ?? 0);

  DateTime endOn(DateTime day) => minutes == null || last != null
      ? addDays(dayOf(day), _span + 1)
      : startOn(day).add(Duration(minutes: length));

  /// Der letzte Tag, auf den ein Vorkommen fällt, das an [day] beginnt.
  DateTime lastOn(DateTime day) => addDays(dayOf(day), _span);

  /// Bis wann geantwortet werden soll. `null`: keine Frist.
  DateTime? deadlineOn(DateTime day) => answerBy == null || !asks
      ? null
      : startOn(day).subtract(Duration(minutes: answerBy!));

  /// Wann an den Tag [day] zu erinnern ist. `null`: gar nicht.
  DateTime? remindAt(DateTime day) => switch (remind) {
    noReminder => null,
    null => timeOn(addDays(dayOf(day), -1), 17 * 60),
    final before => timeOn(
      day,
      minutes ?? 8 * 60,
    ).subtract(Duration(minutes: before)),
  };

  /// Der Grund, wenn es an [day] ausfällt, notfalls leer. `null`: findet statt.
  String? offOn(DateTime day) => off[dayCode(day)];

  /// „19:00 bis 20:30“, „ganztägig“ oder „bis So 3.1.“.
  String timeText(DateTime day) {
    if (_span > 0) {
      final end = 'bis ${showDay(addDays(day, _span))}';
      return minutes == null ? end : '${showMinutes(minutes!)}, $end';
    }
    if (minutes == null) return 'ganztägig';
    return '${showMinutes(minutes!)} bis ${showTime(endOn(day))}';
  }

  /// „18:45“, wenn man sich vorher trifft.
  String? meetText(DateTime day) => meet == null || minutes == null
      ? null
      : showTime(startOn(day).subtract(Duration(minutes: meet!)));

  /// Der Titel, bei Geburtstagen mit dem Alter.
  String titleOn(DateTime day) => switch (born) {
    final born? when day.year > born => '$title wird ${day.year - born}',
    _ => title,
  };

  String get asText => [
    title,
    '${showDay(day)}, ${timeText(day)}',
    if (repeat != Repeat.none) repeatText,
    for (final MapEntry(:key, :value) in off.entries)
      if (dayFromCode(key) case final day?)
        'Fällt aus am ${showDay(day)}${value.isEmpty ? '' : ': $value'}',
    if (place.isNotEmpty) place,
    if (tasks.isNotEmpty) 'Zu übernehmen: ${tasks.join(', ')}',
    if (note.isNotEmpty) note,
  ].join('\n');
}

enum Reply {
  yes('Dabei'),
  maybe('Vielleicht'),
  no('Nicht dabei');

  const Reply(this.label);

  final String label;
}

/// Eine Zu- oder Absage für einen Tag eines Termins.
class Answer {
  const Answer({
    required this.to,
    required this.day,
    required this.reply,
    this.who = '',
    this.guests = 0,
    this.note = '',
    this.tasks = const [],
    this.seats = 0,
    this.ride = false,
  });

  /// Kennung des Termins.
  final String to;
  final DateTime day;
  final Reply reply;

  /// Für wen jemand antwortet, etwa für ein Kind ohne eigenes Konto. Leer: für
  /// sich selbst.
  final String who;

  /// Wen jemand mitbringt.
  final int guests;
  final String note;

  /// Was jemand übernimmt, aus [Occasion.tasks].
  final List<String> tasks;

  /// So viele können mitfahren.
  final int seats;

  /// Sucht eine Mitfahrt.
  final bool ride;

  static String keyOf(String to, DateTime day, [String who = '']) =>
      '$to-${dayCode(day)}${who.isEmpty ? '' : '-$who'}';

  static Answer? of(PluginCard card) {
    final data = card.data;
    final to = data.text('to', keyLength);
    final day = dayFromCode(data.text('day', 8));
    final reply = data.pick('reply', Reply.values);
    if (to.isEmpty || day == null || reply == null) return null;
    return Answer(
      to: to,
      day: day,
      reply: reply,
      who: data.text('who', 40),
      guests: data.whole('guests', max: 20) ?? 0,
      note: data.text('note', 200),
      tasks: data.texts(
        'tasks',
        max: Occasion.maxTasks,
        length: Occasion.maxTask,
      ),
      seats: data.whole('seats', max: 50) ?? 0,
      ride: data.flag('ride'),
    );
  }

  /// Eine Änderung. Wer absagt, bringt niemanden mit und übernimmt nichts.
  Answer copyWith({
    Reply? reply,
    int? guests,
    String? note,
    List<String>? tasks,
    int? seats,
    bool? ride,
  }) {
    final next = reply ?? this.reply;
    final comes = next != Reply.no;
    return Answer(
      to: to,
      day: day,
      who: who,
      reply: next,
      guests: comes ? guests ?? this.guests : 0,
      note: note ?? this.note,
      tasks: comes ? tasks ?? this.tasks : const [],
      seats: comes ? seats ?? this.seats : 0,
      ride: comes && (ride ?? this.ride),
    );
  }

  Map<String, dynamic> toData() => {
    'to': to,
    'day': dayCode(day),
    'reply': reply.name,
    if (who.isNotEmpty) 'who': who,
    if (guests > 0) 'guests': guests,
    if (note.isNotEmpty) 'note': note,
    if (tasks.isNotEmpty) 'tasks': tasks,
    if (seats > 0) 'seats': seats,
    if (ride) 'ride': true,
  };
}
