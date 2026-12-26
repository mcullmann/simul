import '../../plugin/kit/circle/occasion.dart' show dayCode, dayFromCode;
import '../../plugin/kit/kit.dart';

export '../../plugin/kit/circle/occasion.dart' show dayCode, dayFromCode;

/// Wie oft sich eine Gruppe trifft. Der Monat zählt nach Wochentag, denn Gruppen
/// treffen sich am zweiten Dienstag und nicht am Vierzehnten.
enum Rhythm {
  once('Einmalig'),
  weekly('Jede Woche'),
  biweekly('Alle zwei Wochen'),
  monthly('Jeden Monat');

  const Rhythm(this.label);

  final String label;
}

/// Ein Treffen der Gruppe. Tag und Uhrzeit gelten am Ort, 18 Uhr bleibt auch
/// nach der Zeitumstellung 18 Uhr.
class Meet {
  const Meet({
    required this.title,
    required this.day,
    required this.minutes,
    this.length = 90,
    this.rhythm = Rhythm.once,
    this.place = '',
    this.note = '',
    this.off = const {},
  });

  static Meet? of(Map<dynamic, dynamic> data) {
    final (title, day) = (
      data.text('title', 80),
      dayFromCode(data.text('day', 8)),
    );
    final minutes = data.whole('minutes', max: 24 * 60 - 1);
    if (title.isEmpty || day == null || minutes == null) return null;
    return Meet(
      title: title,
      day: day,
      minutes: minutes,
      length: data.whole('length', min: 5, max: 24 * 60) ?? 90,
      rhythm: data.pick('rhythm', Rhythm.values) ?? Rhythm.once,
      place: data.text('place', 300),
      note: data.text('note', 1000),
      off: data.texts('off', max: 100, length: 8).toSet(),
    );
  }

  final String title;

  /// Das erste Mal.
  final DateTime day;

  /// Beginn seit Mitternacht.
  final int minutes;
  final int length;
  final Rhythm rhythm;

  /// Adresse oder Adresse einer Videorunde.
  final String place;
  final String note;

  /// Tage, an denen es ausfällt, als [dayCode].
  final Set<String> off;

  Map<String, dynamic> toData() => {
    'title': title,
    'day': dayCode(day),
    'minutes': minutes,
    'length': length,
    if (rhythm != Rhythm.once) 'rhythm': rhythm.name,
    if (place.isNotEmpty) 'place': place,
    if (note.isNotEmpty) 'note': note,
    if (off.isNotEmpty) 'off': off.toList(),
  };

  Meet without(DateTime day) => Meet(
    title: title,
    day: this.day,
    minutes: minutes,
    length: length,
    rhythm: rhythm,
    place: place,
    note: note,
    off: {...off, dayCode(day)},
  );

  /// Der wievielte Wochentag im Monat, 5 heißt der letzte.
  int get _week => (day.day - 1) ~/ 7 + 1;

  DateTime _inMonth(int offset) {
    final first = DateTime(day.year, day.month + offset);
    final start = 1 + (day.weekday - first.weekday) % 7;
    final end = DateTime(first.year, first.month + 1, 0).day;
    final wanted = start + 7 * (_week - 1);
    return DateTime(
      first.year,
      first.month,
      wanted > end ? wanted - 7 : wanted,
    );
  }

  /// Die Tage von [from] bis [to], auch ausfallende.
  Iterable<DateTime> days(DateTime from, DateTime to) sync* {
    final start = dayOf(from);
    final passed = daysBetween(day, start).clamp(0, 1 << 20);
    var n = switch (rhythm) {
      Rhythm.once => 0,
      Rhythm.weekly => passed ~/ 7,
      Rhythm.biweekly => passed ~/ 14,
      Rhythm.monthly => passed ~/ 32,
    };
    while (true) {
      final next = switch (rhythm) {
        Rhythm.once => day,
        Rhythm.weekly => addDays(day, 7 * n),
        Rhythm.biweekly => addDays(day, 14 * n),
        Rhythm.monthly => _inMonth(n),
      };
      if (next.isAfter(to)) return;
      if (!next.isBefore(start)) yield next;
      if (rhythm == Rhythm.once) return;
      n++;
    }
  }

  bool isOff(DateTime day) => off.contains(dayCode(day));

  DateTime startOn(DateTime day) => timeOn(day, minutes);
  DateTime endOn(DateTime day) => startOn(day).add(Duration(minutes: length));

  /// Ob es noch einmal stattfindet.
  bool isAhead(DateTime now) =>
      rhythm != Rhythm.once || endOn(day).isAfter(now);

  /// Für den Kalender des Geräts, [from] ist der erste Tag darin. Den lesen auch
  /// andere Apps und oft eine Cloud, deshalb steht nur „Termin“ mit der Zeit
  /// darin: kein Titel, kein Ort, keine Gruppe.
  IcsDraft toIcs(
    DateTime from, {
    required String uid,
    int sequence = 0,
  }) => IcsDraft(
    uid: uid,
    sequence: sequence,
    title: 'Termin',
    start: startOn(from),
    end: endOn(from),
    rule: switch (rhythm) {
      Rhythm.once => null,
      Rhythm.weekly => 'FREQ=WEEKLY',
      Rhythm.biweekly => 'FREQ=WEEKLY;INTERVAL=2',
      Rhythm.monthly =>
        'FREQ=MONTHLY;BYDAY=${_week > 4 ? -1 : _week}'
            '${const ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'][day.weekday - 1]}',
    },
    without: [
      if (rhythm != Rhythm.once)
        for (final day in off.map(dayFromCode).nonNulls)
          if (!day.isBefore(from)) startOn(day),
    ],
  );

  /// „Jeden Monat, am zweiten Dienstag“.
  String get rhythmText {
    const weekdays = [
      'Montag',
      'Dienstag',
      'Mittwoch',
      'Donnerstag',
      'Freitag',
      'Samstag',
      'Sonntag',
    ];
    const order = ['ersten', 'zweiten', 'dritten', 'vierten', 'letzten'];
    return rhythm == Rhythm.monthly
        ? 'Jeden Monat am ${order[_week - 1]} ${weekdays[day.weekday - 1]}'
        : rhythm.label;
  }
}
