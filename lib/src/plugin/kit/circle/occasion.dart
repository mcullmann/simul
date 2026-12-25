import '../../api.dart';
import '../data.dart';
import '../when.dart';

const occasionKind = 'event';
const answerKind = 'answer';

enum Repeat {
  none('Einmalig'),
  weekly('Jede Woche'),
  biweekly('Alle zwei Wochen'),
  monthly('Jeden Monat'),
  yearly('Jedes Jahr');

  const Repeat(this.label);

  final String label;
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
    this.until,
    this.skipped = const {},
    this.place = '',
    this.note = '',
    this.groups = const [],
    this.asks = false,
    this.born,
  });

  static const maxTitle = 80;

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

  /// Danach wiederholt es sich nicht mehr.
  final DateTime? until;

  /// Tage, an denen es ausfällt, als [dayCode].
  final Set<String> skipped;
  final String place;
  final String note;

  /// Für wen: Personen oder Gruppen. Leer: für alle.
  final List<String> groups;

  /// Ob um Zu- oder Absage gebeten wird.
  final bool asks;

  /// Geburtsjahr bei Geburtstagen.
  final int? born;

  int get _span => last == null ? 0 : daysBetween(day, last!).clamp(0, 366);

  static Occasion? of(Map<dynamic, dynamic> data) {
    final title = data.text('title', maxTitle);
    final day = dayFromCode(data.text('day', 8));
    if (title.isEmpty || day == null) return null;
    final last = dayFromCode(data.text('last', 8));
    return Occasion(
      title: title,
      type: data.text('type', 30),
      day: day,
      minutes: data.whole('minutes', max: 24 * 60 - 1),
      length: data.whole('length', min: 5, max: 24 * 60) ?? 60,
      last: last != null && last.isAfter(day) ? last : null,
      repeat: data.pick('repeat', Repeat.values) ?? Repeat.none,
      until: dayFromCode(data.text('until', 8)),
      skipped: data.texts('skipped', max: 200, length: 8).toSet(),
      place: data.text('place', 160),
      note: data.text('note', 2000),
      groups: data.texts('groups', max: 50, length: 255),
      asks: data.flag('asks'),
      born: data.whole('born', min: 1850, max: 2200),
    );
  }

  Map<String, dynamic> toData() => {
    'title': title,
    if (type.isNotEmpty) 'type': type,
    'day': dayCode(day),
    if (minutes != null) ...{'minutes': minutes, 'length': length},
    if (last != null) 'last': dayCode(last!),
    if (repeat != Repeat.none) 'repeat': repeat.name,
    if (until != null) 'until': dayCode(until!),
    if (skipped.isNotEmpty) 'skipped': skipped.toList(),
    if (place.isNotEmpty) 'place': place,
    if (note.isNotEmpty) 'note': note,
    if (groups.isNotEmpty) 'groups': groups,
    if (asks) 'asks': true,
    if (born != null) 'born': born,
  };

  Occasion copyWith({Set<String>? skipped}) => Occasion(
    title: title,
    type: type,
    day: day,
    minutes: minutes,
    length: length,
    last: last,
    repeat: repeat,
    until: until,
    skipped: skipped ?? this.skipped,
    place: place,
    note: note,
    groups: groups,
    asks: asks,
    born: born,
  );

  DateTime _nth(int n) {
    // Den 31. gibt es nicht jeden Monat, dann gilt der letzte Tag.
    DateTime inMonth(int year, int month) {
      final end = DateTime(year, month + 1, 0).day;
      return DateTime(year, month, day.day > end ? end : day.day);
    }

    return switch (repeat) {
      Repeat.none => day,
      Repeat.weekly => addDays(day, 7 * n),
      Repeat.biweekly => addDays(day, 14 * n),
      Repeat.monthly => inMonth(day.year, day.month + n),
      Repeat.yearly => inMonth(day.year + n, day.month),
    };
  }

  /// Alle Tage, an denen es zwischen [from] und [to] beginnt oder noch andauert.
  Iterable<DateTime> days(DateTime from, DateTime to) sync* {
    final first = addDays(dayOf(from), -_span);
    final passed = daysBetween(day, first);
    // Kurz vor dem gesuchten Zeitraum anfangen statt beim ersten Mal.
    var n = passed <= 0
        ? 0
        : switch (repeat) {
            Repeat.none => 0,
            Repeat.weekly => passed ~/ 7,
            Repeat.biweekly => passed ~/ 14,
            Repeat.monthly => passed ~/ 31,
            Repeat.yearly => passed ~/ 366,
          };
    while (true) {
      final next = _nth(n++);
      if (next.isAfter(to) || until != null && next.isAfter(until!)) return;
      if (!next.isBefore(first) && !skipped.contains(dayCode(next))) yield next;
      if (repeat == Repeat.none) return;
    }
  }

  DateTime startOn(DateTime day) => timeOn(day, minutes ?? 0);

  DateTime endOn(DateTime day) => minutes == null || last != null
      ? addDays(dayOf(day), _span + 1)
      : startOn(day).add(Duration(minutes: length));

  /// „19:00 bis 20:30“, „ganztägig“ oder „bis So 3.1.“.
  String timeText(DateTime day) {
    if (_span > 0) {
      final end = 'bis ${showDay(addDays(day, _span))}';
      return minutes == null ? end : '${showMinutes(minutes!)}, $end';
    }
    if (minutes == null) return 'ganztägig';
    return '${showMinutes(minutes!)} bis ${showTime(endOn(day))}';
  }

  /// Der Titel, bei Geburtstagen mit dem Alter.
  String titleOn(DateTime day) => switch (born) {
    final born? when day.year > born => '$title wird ${day.year - born}',
    _ => title,
  };

  String get asText => [
    title,
    '${showDay(day)}, ${timeText(day)}',
    if (repeat != Repeat.none) repeat.label,
    if (place.isNotEmpty) place,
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
    this.guests = 0,
    this.note = '',
  });

  /// Kennung des Termins.
  final String to;
  final DateTime day;
  final Reply reply;

  /// Wen jemand mitbringt.
  final int guests;
  final String note;

  static String keyOf(String to, DateTime day) => '$to-${dayCode(day)}';

  static Answer? of(PluginCard card) {
    final data = card.data;
    final to = data.text('to', 40);
    final day = dayFromCode(data.text('day', 8));
    final reply = data.pick('reply', Reply.values);
    if (to.isEmpty || day == null || reply == null) return null;
    return Answer(
      to: to,
      day: day,
      reply: reply,
      guests: data.whole('guests', max: 20) ?? 0,
      note: data.text('note', 200),
    );
  }

  Map<String, dynamic> toData() => {
    'to': to,
    'day': dayCode(day),
    'reply': reply.name,
    if (guests > 0) 'guests': guests,
    if (note.isNotEmpty) 'note': note,
  };
}
