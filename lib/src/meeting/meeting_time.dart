import '../core/messenger_core.dart';

const _weekdays = [
  'Montag',
  'Dienstag',
  'Mittwoch',
  'Donnerstag',
  'Freitag',
  'Samstag',
  'Sonntag',
];
const _months = [
  'Januar',
  'Februar',
  'März',
  'April',
  'Mai',
  'Juni',
  'Juli',
  'August',
  'September',
  'Oktober',
  'November',
  'Dezember',
];

/// So lange vorher erinnert Simul und lässt sich die Besprechung betreten.
const meetingLead = Duration(minutes: 10);

String _two(int n) => n.toString().padLeft(2, '0');

String timeOf(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

/// Zum Beispiel „Dienstag, 29. Dezember“, in einem anderen Jahr mit Jahr.
String longDay(DateTime t, DateTime now) {
  final year = t.year == now.year ? '' : ' ${t.year}';
  return '${_weekdays[t.weekday - 1]}, ${t.day}. ${_months[t.month - 1]}$year';
}

String repeatLabel(Repeat repeat) => switch (repeat) {
  Repeat.never => 'Einmal',
  Repeat.daily => 'Jeden Tag',
  Repeat.weekly => 'Jede Woche',
};

String minutesLabel(int minutes) => switch (minutes) {
  < 60 => '$minutes Minuten',
  60 => '1 Stunde',
  _ when minutes % 60 == 0 => '${minutes ~/ 60} Stunden',
  _ => '${minutes ~/ 60}:${_two(minutes % 60)} Stunden',
};

/// Beginn des laufenden oder nächsten Termins, `null` nach dem letzten.
/// Wiederholungen behalten ihre Uhrzeit, auch über die Zeitumstellung.
DateTime? nextStart(MeetingInfo meeting, DateTime now) {
  final first = DateTime.fromMillisecondsSinceEpoch(meeting.startMs.toInt());
  final length = Duration(minutes: meeting.minutes);
  if (first.add(length).isAfter(now)) return first;
  final step = switch (meeting.repeat) {
    Repeat.never => 0,
    Repeat.daily => 1,
    Repeat.weekly => 7,
  };
  if (step == 0) return null;
  // Einen Schritt zu früh anfangen: Der Termin davor kann noch laufen.
  var count = now.difference(first).inDays ~/ step - 1;
  while (true) {
    final start = DateTime(
      first.year,
      first.month,
      first.day + count * step,
      first.hour,
      first.minute,
    );
    if (start.add(length).isAfter(now)) return start;
    count++;
  }
}

/// Ob man jetzt beitreten kann: kurz vor Beginn bis zum Ende.
bool isMeetingOpen(MeetingInfo meeting, DateTime now) {
  final start = nextStart(meeting, now);
  return start != null && !now.isBefore(start.subtract(meetingLead));
}

/// Die Zeit für Clients, die Besprechungen nicht kennen. Sie nennt die
/// Zeitzone, denn wer sie liest, kann woanders sein.
String fallbackWhen(MeetingInfo meeting) {
  final start = DateTime.fromMillisecondsSinceEpoch(meeting.startMs.toInt());
  final offset = start.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final zone =
      'UTC$sign${_two(offset.inHours.abs())}:'
      '${_two(offset.inMinutes.abs() % 60)}';
  // Ein fremdes Jahr erzwingt die Angabe des Jahres.
  final day = longDay(start, DateTime(0));
  final repeat = meeting.repeat == Repeat.never
      ? ''
      : ', ${repeatLabel(meeting.repeat).toLowerCase()}';
  return '$day, ${timeOf(start)} Uhr ($zone), '
      '${minutesLabel(meeting.minutes)}$repeat';
}

/// Liest „9“, „9:30“, „09.30“ oder „930“. `null`: keine Uhrzeit.
({int hour, int minute})? parseTime(String text) {
  final match = RegExp(r'^\s*(\d{1,2})(?:[:.]?(\d{2}))?\s*(?:Uhr)?\s*$')
      .firstMatch(text);
  if (match == null) return null;
  final hour = int.parse(match[1]!);
  final minute = int.parse(match[2] ?? '0');
  return hour < 24 && minute < 60 ? (hour: hour, minute: minute) : null;
}
