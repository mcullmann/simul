import '../../plugin/kit/kit.dart';

enum Unit {
  day('Tag', 'Tage'),
  week('Woche', 'Wochen'),
  month('Monat', 'Monate'),
  year('Jahr', 'Jahre');

  const Unit(this.one, this.many);

  final String one;
  final String many;
}

const _weekdayNames = [
  'Montag',
  'Dienstag',
  'Mittwoch',
  'Donnerstag',
  'Freitag',
  'Samstag',
  'Sonntag',
];

/// Wann eine Aufgabe wiederkommt.
class Rule {
  const Rule(
    this.unit, {
    this.every = 1,
    this.weekdays = const {},
    this.nth,
    this.monthDay,
    this.month,
    this.afterDone = false,
  });

  final Unit unit;
  final int every;

  /// 1 = Montag. Bei [Unit.week] die Tage der Woche, bei [Unit.month] mit [nth]
  /// der eine Wochentag.
  final Set<int> weekdays;

  /// „Der zweite Dienstag im Monat“: 1 bis 4, -1 ist der letzte.
  final int? nth;

  /// Der gewünschte Tag im Monat. Fehlt er in einem kurzen Monat, gilt dessen
  /// letzter Tag, im nächsten aber wieder dieser.
  final int? monthDay;

  /// Bei [Unit.year] der Monat zu [monthDay], sonst rückte der 29. Februar.
  final int? month;

  /// Zählt ab dem Erledigen statt nach Plan.
  final bool afterDone;

  static Rule? of(Object? json) {
    if (json is! Map<dynamic, dynamic>) return null;
    final unit = json.pick('unit', Unit.values);
    if (unit == null) return null;
    final nth = json.whole('nth', min: -1, max: 4);
    final weekdays = switch (json['weekdays']) {
      final List<dynamic> all => {
        for (final day in all.whereType<int>())
          if (day >= 1 && day <= 7) day,
      },
      _ => <int>{},
    };
    return Rule(
      unit,
      every: json.whole('every', min: 1, max: 999) ?? 1,
      weekdays: weekdays,
      nth: nth == 0 || weekdays.length != 1 ? null : nth,
      monthDay: json.whole('monthDay', min: 1, max: 31),
      month: json.whole('month', min: 1, max: 12),
      afterDone: json.flag('afterDone'),
    );
  }

  Map<String, dynamic> toJson() => {
    'unit': unit.name,
    if (every != 1) 'every': every,
    if (weekdays.isNotEmpty) 'weekdays': weekdays.toList()..sort(),
    if (nth != null) 'nth': nth,
    if (monthDay != null) 'monthDay': monthDay,
    if (month != null) 'month': month,
    if (afterDone) 'afterDone': true,
  };

  /// Merkt sich den gewünschten Tag des Monats von [day].
  Rule anchored(DateTime day) => Rule(
    unit,
    every: every,
    weekdays: weekdays,
    nth: nth,
    monthDay: switch (unit) {
      Unit.month when nth == null => monthDay ?? day.day,
      Unit.year => monthDay ?? day.day,
      _ => null,
    },
    month: unit == Unit.year ? month ?? day.month : null,
    afterDone: afterDone,
  );

  static DateTime _inMonth(int year, int month, int day) {
    final end = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, day > end ? end : day);
  }

  static DateTime _nthIn(int year, int month, int nth, int weekday) {
    if (nth < 0) {
      final end = DateTime(year, month + 1, 0);
      return DateTime(year, month, end.day - (end.weekday - weekday) % 7);
    }
    final start = DateTime(year, month);
    return DateTime(
      year,
      month,
      1 + (weekday - start.weekday) % 7 + 7 * (nth - 1),
    );
  }

  /// Der erste passende Tag ab [from], [from] eingeschlossen.
  DateTime first(DateTime from) {
    final day = dayOf(from);
    switch (unit) {
      case Unit.day:
        return day;
      case Unit.week:
        if (weekdays.isEmpty) return day;
        return [for (var i = 0; i < 7; i++) addDays(day, i)]
            .firstWhere((d) => weekdays.contains(d.weekday));
      case Unit.month || Unit.year:
        final wanted = unit == Unit.year && month != null ? month! : day.month;
        for (var i = 0; ; i++) {
          final next = unit == Unit.year
              ? _inMonth(day.year + i, wanted, monthDay ?? day.day)
              : _on(day.year, wanted + i, day.day);
          if (!next.isBefore(day)) return next;
        }
    }
  }

  DateTime _on(int year, int month, int fallback) => nth == null
      ? _inMonth(year, month, monthDay ?? fallback)
      : _nthIn(year, month, nth!, weekdays.single);

  DateTime _after(DateTime day) {
    switch (unit) {
      case Unit.day:
        return addDays(day, every);
      case Unit.week:
        if (weekdays.isEmpty) return addDays(day, 7 * every);
        for (var i = day.weekday + 1; i <= 7; i++) {
          if (weekdays.contains(i)) return addDays(day, i - day.weekday);
        }
        final monday = addDays(day, 1 - day.weekday + 7 * every);
        final least = weekdays.reduce((a, b) => a < b ? a : b);
        return addDays(monday, least - 1);
      case Unit.month:
        return _on(day.year, day.month + every, day.day);
      case Unit.year:
        return _inMonth(
          day.year + every,
          month ?? day.month,
          monthDay ?? day.day,
        );
    }
  }

  /// Der nächste Tag, nachdem die Aufgabe für [due] heute erledigt wurde. Er
  /// liegt immer nach heute.
  DateTime next(DateTime? due, DateTime now) {
    final today = dayOf(now);
    if (afterDone) return _after(today);
    var day = _after(dayOf(due ?? today));
    // Lange Überfälliges Schritt für Schritt nachzuholen dauert nicht: höchstens
    // ein Schritt je Tag.
    for (var i = 0; i < 40000 && !day.isAfter(today); i++) {
      day = _after(day);
    }
    return day;
  }

  String get label {
    final names = [
      for (final day in weekdays.toList()..sort()) _weekdayNames[day - 1],
    ];
    if (nth case final nth?) {
      final which = nth < 0 ? 'letzten' : '$nth.';
      final span = every == 1 ? 'im Monat' : 'alle $every Monate';
      return 'Jeden $which ${names.single} $span';
    }
    if (unit == Unit.week && weekdays.length == 7 && every == 1) {
      return 'Jeden Tag';
    }
    if (unit == Unit.week && every == 1 && _isWorkweek) return 'Jeden Werktag';
    final base = switch ((unit, every)) {
      (Unit.day, 1) => 'Jeden Tag',
      (Unit.week, 1) => names.isEmpty ? 'Jede Woche' : 'Jeden',
      (Unit.month, 1) =>
        monthDay == null ? 'Jeden Monat' : 'Jeden Monat am $monthDay.',
      (Unit.year, 1) => 'Jedes Jahr',
      _ => 'Alle $every ${unit.many}',
    };
    final days = names.isEmpty
        ? ''
        : every == 1
        ? ' ${_join(names)}'
        : ' am ${_join(names)}';
    return '$base$days${afterDone ? ' nach dem Erledigen' : ''}';
  }

  bool get _isWorkweek =>
      weekdays.length == 5 && !weekdays.contains(6) && !weekdays.contains(7);

  static String _join(List<String> all) => all.length < 2
      ? all.join()
      : '${all.take(all.length - 1).join(', ')} und ${all.last}';

  @override
  bool operator ==(Object other) =>
      other is Rule && '${toJson()}' == '${other.toJson()}';
  @override
  int get hashCode => '${toJson()}'.hashCode;
}
