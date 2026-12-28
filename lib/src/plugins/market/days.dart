/// Tage ohne Uhrzeit. Gerechnet wird in UTC, damit die Zeitumstellung keinen Tag
/// verschluckt.
DateTime dayOf(DateTime time) => DateTime.utc(time.year, time.month, time.day);

String dayKey(DateTime day) => day.toIso8601String().substring(0, 10);

/// Liest `2026-12-24`. `null` bei allem anderen.
DateTime? parseDay(Object? value) {
  if (value is! String || !RegExp(r'^\d{4}-\d\d-\d\d$').hasMatch(value)) {
    return null;
  }
  final day = DateTime.tryParse('${value}T00:00:00Z');
  // `2026-02-31` rechnet Dart sonst stillschweigend um.
  return day != null && dayKey(day) == value ? day : null;
}

String showDay(DateTime day) => '${day.day}.${day.month}.${day.year}';

const weekdays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
const monthNames = [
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

/// Ein Zeitraum, beide Tage eingeschlossen.
class DaySpan {
  DaySpan(DateTime a, DateTime b)
    : from = a.isAfter(b) ? dayOf(b) : dayOf(a),
      to = a.isAfter(b) ? dayOf(a) : dayOf(b);

  final DateTime from;
  final DateTime to;

  static DaySpan? parse(Object? value) {
    if (value is! List || value.length != 2) return null;
    final from = parseDay(value[0]), to = parseDay(value[1]);
    if (from == null || to == null || to.isBefore(from)) return null;
    final span = DaySpan(from, to);
    return span.days <= 366 ? span : null;
  }

  int get days => to.difference(from).inDays + 1;

  bool contains(DateTime day) => !day.isBefore(from) && !day.isAfter(to);

  bool overlaps(DaySpan other) =>
      !other.to.isBefore(from) && !other.from.isAfter(to);

  List<String> toJson() => [dayKey(from), dayKey(to)];

  String get label => from == to
      ? showDay(from)
      : '${from.day}.${from.month}. bis ${showDay(to)}';

  @override
  bool operator ==(Object other) =>
      other is DaySpan && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}

/// `vor 3 Stunden`, `gestern`, sonst das Datum.
String ago(DateTime time, DateTime now) {
  final gap = now.difference(time);
  if (gap.inMinutes < 1) return 'gerade eben';
  if (gap.inHours < 1) return 'vor ${gap.inMinutes} Min.';
  final days = dayOf(now).difference(dayOf(time)).inDays;
  if (days == 0) return 'vor ${gap.inHours} Std.';
  if (days == 1) return 'gestern';
  if (days < 7) return 'vor $days Tagen';
  return showDay(time);
}
