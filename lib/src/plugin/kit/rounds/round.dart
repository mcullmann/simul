import 'dart:math';

import 'package:flutter/foundation.dart' show setEquals;

import '../../api.dart';
import '../data.dart';
import '../place.dart';
import '../when.dart';

/// Kartenarten auf der Tafel.
const roundKind = 'round';
const wishKind = 'wish';

/// Kartenarten in der Gruppe einer Runde.
const meetKind = 'meet';
const stayKind = 'stay';

/// Wann etwas stattfindet: einmal, jede Woche oder an bestimmten Wochen des
/// Monats.
mixin Scheduled {
  /// Bei Regelmäßigem zählt nur die Uhrzeit.
  DateTime get start;

  /// Wochentage von 1 bis 7. Leer: einmalig.
  Set<int> get days;

  /// Im wievielten Mal im Monat der Wochentag zählt, 1 bis 4, [lastWeek] für das
  /// letzte. Leer: jede Woche.
  Set<int> get weeks;

  /// Dauer in Minuten. `null`: offen.
  int? get lasts;

  /// Die Dauer ist nur geschätzt, etwa bei einer Fahrt.
  bool get isRough => false;

  /// Tage, an denen etwas Regelmäßiges ausfällt.
  Set<DateTime> get off => const {};

  static const lastWeek = 5;
  static const maxOff = 60;

  /// Höchstens zwei Tage.
  static const maxLasts = 2 * 24 * 60;

  /// Ohne Angabe gilt etwas so lange als im Gange.
  static const _usual = 6 * 60;

  /// Eine geschätzte Dauer darf sich so weit verspäten.
  static const _slack = 2 * 60;

  int get _runs => (lasts ?? _usual) + (isRough ? _slack : 0);

  bool get isRegular => days.isNotEmpty;

  /// Das Ende nach der Uhr an der Wand, auch über die Zeitumstellung hinweg.
  DateTime? endOf(DateTime begin) =>
      lasts == null ? null : _after(begin, lasts!);

  static DateTime _after(DateTime begin, int minutes) => DateTime(
    begin.year,
    begin.month,
    begin.day,
    begin.hour,
    begin.minute + minutes,
  );

  /// Ob etwas Regelmäßiges an [day] stattfindet.
  bool isOn(DateTime day) => plans(day) && !off.contains(dayOf(day));

  /// Ob es an [day] vorgesehen ist, auch wenn es dann ausfällt.
  bool plans(DateTime day) {
    if (!days.contains(day.weekday)) return false;
    if (weeks.isEmpty) return true;
    final count = (day.day - 1) ~/ 7 + 1;
    return count < lastWeek && weeks.contains(count) ||
        weeks.contains(lastWeek) && addDays(day, 7).month != day.month;
  }

  /// Der nächste Beginn ab [now], bei Einmaligem immer derselbe.
  DateTime next(DateTime now) {
    if (!isRegular) return start;
    // Spätestens nach zwei Monaten ist jeder Tag wieder an der Reihe.
    for (var i = 0; i < 63; i++) {
      final day = addDays(dayOf(now), i);
      final time = timeOn(day, start.hour * 60 + start.minute);
      if (isOn(day) && !time.isBefore(now)) return time;
    }
    return start;
  }

  /// Der Beginn dessen, was gerade läuft, sonst der nächste.
  DateTime current(DateTime now) =>
      next(now.subtract(Duration(minutes: _runs)));

  /// Wann das, was um [begin] beginnt, vorbei ist.
  DateTime overAt(DateTime begin) => _after(begin, _runs);

  /// „morgen, 19:00 bis 22:00“ oder „Mo, Mi, Fr um 7:15“.
  String when(DateTime now) => showStart(
    start,
    days,
    now,
    weeks: weeks,
    end: endOf(start),
    isRough: isRough,
  );

  /// Mit dem Datum statt „morgen“, für Texte, die später noch stimmen sollen.
  String plainWhen(DateTime now) =>
      isRegular ? when(now) : '${showDay(start, now: now)}, $hours';

  /// „19:00 bis 22:00“.
  String get hours => _span(start, endOf(start), isRough);

  /// „Fällt aus: Mo 28.12.“ oder `null`.
  String? skips(DateTime now) {
    final next = [
      for (final day in off)
        if (isRegular && !day.isBefore(dayOf(now))) day,
    ]..sort();
    return next.isEmpty
        ? null
        : 'Fällt aus: ${next.map((d) => showDay(d, now: now)).join(', ')}';
  }

  /// Ob der Beginn auf dieselbe Zeit fällt. Bei Regelmäßigem zählt nur die
  /// Uhrzeit.
  bool startsLike(Scheduled other) => isRegular && other.isRegular
      ? setEquals(days, other.days) &&
            setEquals(weeks, other.weeks) &&
            start.hour == other.start.hour &&
            start.minute == other.start.minute
      : isRegular == other.isRegular && start.isAtSameMomentAs(other.start);

  /// Ob um [time] eines davon beginnt.
  bool hits(DateTime time) =>
      between(time, time.add(const Duration(minutes: 1))).isNotEmpty;

  /// Alle Anfänge von [from] bis [to].
  Iterable<DateTime> between(DateTime from, DateTime to) sync* {
    if (!isRegular) {
      if (!start.isBefore(from) && start.isBefore(to)) yield start;
      return;
    }
    for (var at = next(from); at.isBefore(to);) {
      yield at;
      final after = next(at.add(const Duration(minutes: 1)));
      // Kein weiterer Tag passt.
      if (!after.isAfter(at)) return;
      at = after;
    }
  }
}

/// Nur die Zeit, etwa die vor einer Verlegung.
class Slot with Scheduled {
  const Slot(
    this.start, {
    this.days = const {},
    this.weeks = const {},
    this.lasts,
    this.isRough = false,
    this.off = const {},
  });

  Slot.of(Scheduled it)
    : this(
        it.start,
        days: it.days,
        weeks: it.weeks,
        lasts: it.lasts,
        isRough: it.isRough,
        off: it.off,
      );

  @override
  final DateTime start;
  @override
  final Set<int> days;
  @override
  final Set<int> weeks;
  @override
  final int? lasts;
  @override
  final bool isRough;
  @override
  final Set<DateTime> off;

  static Slot? read(Map<dynamic, dynamic> data) => switch (data.time('start')) {
    final start? => Slot(
      start,
      days: _days(data),
      weeks: _weeks(data),
      lasts: _lasts(data),
      isRough: data.flag('rough'),
      off: _off(data),
    ),
    null => null,
  };

  Map<String, dynamic> toData() => {
    'start': start.millisecondsSinceEpoch,
    ..._schedule(this),
  };
}

/// Zwei Vorhaben, die sich überschneiden könnten. Ohne Ende zählen zwei Stunden.
bool overlap(Scheduled a, Scheduled b, DateTime now) {
  int length(Scheduled it) => it.lasts ?? 120;
  // Zwei Monate zeigen jeden Wochentag und jede Woche des Monats.
  final to = now.add(const Duration(days: 63));
  final (first, second) = a.isRegular ? (b, a) : (a, b);
  for (final start in first.between(
    now.subtract(Duration(minutes: length(first))),
    first.isRegular ? to : DateTime(9999),
  )) {
    final end = start.add(Duration(minutes: length(first)));
    final from = start.subtract(Duration(minutes: length(second) - 1));
    if (second.between(from, end).isNotEmpty) return true;
  }
  return false;
}

/// Ein Angebot: jemand hat etwas vor und noch Plätze frei. Es steht auf der
/// Tafel, bis es begonnen hat.
class Round with Scheduled {
  const Round({
    required this.title,
    required this.start,
    required this.seats,
    this.topic = '',
    this.text = '',
    this.taken = 0,
    this.days = const {},
    this.weeks = const {},
    this.lasts,
    this.isRough = false,
    this.off = const {},
    this.least,
    this.used = const {},
    this.until,
    this.place,
    this.closed = false,
    this.cancelled = false,
    this.more = const {},
  });

  static const maxTitle = 80;
  static const maxText = 1000;
  static const maxSeats = 30;

  /// So lange steht etwas Regelmäßiges, ohne dass man es verlängert.
  static const regularLife = Duration(days: 60);

  final String title;

  /// Kennung des Themas, siehe `RoundArea.topics`.
  final String topic;
  final String text;

  @override
  final DateTime start;
  @override
  final Set<int> days;
  @override
  final Set<int> weeks;
  @override
  final int? lasts;
  @override
  final bool isRough;
  @override
  final Set<DateTime> off;

  /// So viele müssen es mindestens sein, wer anbietet zählt mit.
  final int? least;

  /// Wann etwas Regelmäßiges von der Tafel verschwindet.
  final DateTime? until;

  /// Plätze außer dem eigenen.
  final int seats;
  final int taken;

  /// Belegte Plätze je Teil, wenn nicht jeder alles mitmacht, etwa nur die
  /// Hinfahrt. Dann ist [taken], was im leersten Teil belegt ist. Siehe
  /// `RoundStore.partsOf`.
  final Map<String, int> used;

  /// Nur das Postleitzahlgebiet. Den Treffpunkt sehen die Zugesagten.
  final PluginPlace? place;

  /// Von Hand geschlossen, etwa weil genug dabei sind.
  final bool closed;
  final bool cancelled;

  /// Eigene Angaben des Plugins.
  final Map<dynamic, dynamic> more;

  int get free => (seats - taken).clamp(0, seats);
  bool get isFull => free == 0;

  /// Was in allen [parts] zugleich frei ist, ohne Teile alles.
  int freeIn(Iterable<String> parts) => parts.isEmpty || used.isEmpty
      ? free
      : (seats - parts.map((part) => used[part] ?? 0).reduce(max)).clamp(
          0,
          seats,
        );

  /// Wie viele dabei sind, wer anbietet zählt mit.
  int get people => taken + 1;

  /// Wie viele bis zur Mindestzahl noch fehlen.
  int get lacking => least == null ? 0 : max(0, least! - 1 - taken);

  /// Ob es noch auf der Tafel stehen soll.
  bool isOpen(DateTime now) =>
      !closed &&
      !cancelled &&
      (isRegular ? until!.isAfter(now) : start.isAfter(now));

  static Round? of(PluginCard card) {
    final data = card.data;
    final title = data.text('title', maxTitle);
    final start = data.time('start');
    final seats = data.whole('seats', min: 1, max: maxSeats);
    if (title.isEmpty || start == null || seats == null) return null;
    final days = _days(data);
    final latest = card.at.add(regularLife);
    final until = data.time('until');
    return Round(
      title: title,
      topic: data.text('topic', 30),
      text: data.text('text', maxText),
      start: start,
      days: days,
      weeks: _weeks(data),
      lasts: _lasts(data),
      isRough: data.flag('rough'),
      off: _off(data),
      least: data.whole('least', min: 2, max: seats + 1),
      used: {
        for (final part in data.child('used').keys.take(20))
          if (part is String && part.length <= 12)
            part: data.child('used').whole(part, max: maxSeats) ?? 0,
      },
      until: days.isEmpty
          ? null
          : until == null || until.isAfter(latest)
          ? latest
          : until,
      seats: seats,
      taken: data.whole('taken', max: maxSeats) ?? 0,
      place: placeFrom(data['place']),
      closed: data.flag('closed'),
      cancelled: data.flag('cancelled'),
      more: data.child('more'),
    );
  }

  Map<String, dynamic> toData() => {
    'title': title,
    if (topic.isNotEmpty) 'topic': topic,
    if (text.isNotEmpty) 'text': text,
    'start': start.millisecondsSinceEpoch,
    ..._schedule(this),
    if (least != null) 'least': least,
    if (until != null) 'until': until!.millisecondsSinceEpoch,
    'seats': seats,
    if (taken > 0) 'taken': taken,
    if (used.values.any((count) => count > 0))
      'used': {
        for (final MapEntry(:key, :value) in used.entries)
          if (value > 0) key: value,
      },
    if (place != null) 'place': placeToData(place!),
    if (closed) 'closed': true,
    if (cancelled) 'cancelled': true,
    if (more.isNotEmpty) 'more': more,
  };

  Round copyWith({
    String? title,
    int? taken,
    Map<String, int>? used,
    bool? closed,
    bool? cancelled,
    DateTime? until,
    int? lasts,
    bool? isRough,
    Set<DateTime>? off,
    Map<dynamic, dynamic>? more,
  }) => Round(
    title: title ?? this.title,
    topic: topic,
    text: text,
    start: start,
    days: days,
    weeks: weeks,
    lasts: lasts ?? this.lasts,
    isRough: isRough ?? this.isRough,
    off: off ?? this.off,
    least: least,
    used: used ?? this.used,
    until: until ?? this.until,
    seats: seats,
    taken: taken ?? this.taken,
    place: place,
    closed: closed ?? this.closed,
    cancelled: cancelled ?? this.cancelled,
    more: more ?? this.more,
  );
}

/// „3 dabei, 2 frei“. Wer anbietet, zählt mit.
String showSeats(Round round) =>
    '${round.people} dabei, ${round.isFull ? 'voll' : '${round.free} frei'}';

Map<String, dynamic> _schedule(Scheduled it) => {
  if (it.isRegular) 'days': it.days.toList()..sort(),
  if (it.isRegular && it.weeks.isNotEmpty) 'weeks': it.weeks.toList()..sort(),
  if (it.lasts != null) 'lasts': it.lasts,
  if (it.isRough) 'rough': true,
  if (it.isRegular && it.off.isNotEmpty)
    'off': [for (final day in it.off.toList()..sort()) _dayTo(day)],
};

/// Tage ohne Zeitzone, damit sie überall dieselben bleiben.
String _dayTo(DateTime day) =>
    '${day.year}-${'${day.month}'.padLeft(2, '0')}-'
    '${'${day.day}'.padLeft(2, '0')}';

Set<DateTime> _off(Map<dynamic, dynamic> data) => {
  for (final text in data.texts('off', max: Scheduled.maxOff, length: 10))
    if (RegExp(r'^(20\d\d)-(\d\d)-(\d\d)$').firstMatch(text) case final match?)
      if (DateTime(
            int.parse(match[1]!),
            int.parse(match[2]!),
            int.parse(match[3]!),
          )
          case final day when _dayTo(day) == text)
        day,
};

int? _lasts(Map<dynamic, dynamic> data) =>
    data.whole('lasts', min: 5, max: Scheduled.maxLasts);

Set<int> _weeks(Map<dynamic, dynamic> data) => switch (data['weeks']) {
  final List<dynamic> all => {
    for (final week in all)
      if (week is int && week >= 1 && week <= Scheduled.lastWeek) week,
  },
  _ => const {},
};

Set<int> _days(Map<dynamic, dynamic> data) => switch (data['days']) {
  final List<dynamic> all => {
    for (final day in all)
      if (day is int && day >= 1 && day <= 7) day,
  },
  _ => const {},
};

String showStart(
  DateTime start,
  Set<int> days,
  DateTime now, {
  Set<int> weeks = const {},
  DateTime? end,
  bool isRough = false,
}) => switch ((days.isEmpty, weeks.isEmpty)) {
  (true, _) => '${showDayNear(start, now)}, ${_span(start, end, isRough)}',
  (_, true) => '${showWeekdays(days)} um ${_span(start, end, isRough)}',
  _ =>
    'jeden ${showWeeks(weeks)} ${showWeekdays(days)} im Monat, '
        '${_span(start, end, isRough)}',
};

/// Endet es an einem späteren Tag, steht der dabei.
String _span(DateTime start, DateTime? end, bool isRough) {
  final to = isRough ? 'bis etwa' : 'bis';
  return switch (end) {
    null => showTime(start),
    _ when end.difference(start) < const Duration(hours: 24) =>
      '${showTime(start)} $to ${showTime(end)}',
    _ => '${showTime(start)} $to ${showDay(end, now: start)}, ${showTime(end)}',
  };
}

/// „1. und 3.“, „letzten“.
String showWeeks(Set<int> weeks) => [
  for (final week in weeks.toList()..sort())
    week == Scheduled.lastWeek ? 'letzten' : '$week.',
].join(' und ');

const weekdayNames = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

/// „Mo bis Fr“, „täglich“ oder „Mo, Mi“.
String showWeekdays(Set<int> days) {
  final sorted = days.toList()..sort();
  if (sorted.length == 7) return 'täglich';
  if (sorted.length > 2 && sorted.last - sorted.first == sorted.length - 1) {
    return '${weekdayNames[sorted.first - 1]} bis '
        '${weekdayNames[sorted.last - 1]}';
  }
  return sorted.map((d) => weekdayNames[d - 1]).join(', ');
}

/// Grobe Zeiten, zu denen jemand kann.
enum DayPart {
  weekday('Werktags tagsüber'),
  evening('Werktags abends'),
  weekend('Wochenende tagsüber'),
  weekendEvening('Wochenende abends');

  const DayPart(this.label);

  final String label;

  static DayPart of(DateTime time) =>
      switch ((time.weekday >= 6, time.hour >= 17)) {
        (false, false) => weekday,
        (false, true) => evening,
        (true, false) => weekend,
        (true, true) => weekendEvening,
      };
}

/// Ein Gesuch: worauf jemand Lust hat, ohne schon etwas anzubieten.
class Wish {
  const Wish({
    required this.topics,
    required this.until,
    this.text = '',
    this.times = const {},
    this.place,
    this.radius = 25,
    this.more = const {},
  });

  static const maxText = 400;
  static const life = Duration(days: 60);

  final List<String> topics;
  final String text;

  /// Leer: egal.
  final Set<DayPart> times;
  final PluginPlace? place;

  /// So weit fährt jemand, in Kilometern.
  final int radius;
  final DateTime until;
  final Map<dynamic, dynamic> more;

  bool isOpen(DateTime now) => until.isAfter(now);

  static Wish? of(PluginCard card) {
    final data = card.data;
    final latest = card.at.add(life);
    final until = data.time('until') ?? latest;
    final topics = data.texts('topics', max: 20, length: 30);
    if (topics.isEmpty) return null;
    return Wish(
      topics: topics,
      text: data.text('text', maxText),
      times: data.picks('times', DayPart.values),
      place: placeFrom(data['place']),
      radius: data.whole('radius', min: 1, max: 1000) ?? 25,
      until: until.isAfter(latest) ? latest : until,
      more: data.child('more'),
    );
  }

  Map<String, dynamic> toData() => {
    'topics': topics,
    if (text.isNotEmpty) 'text': text,
    if (times.isNotEmpty) 'times': [for (final t in times) t.name],
    if (place != null) 'place': placeToData(place!),
    'radius': radius,
    'until': until.millisecondsSinceEpoch,
    if (more.isNotEmpty) 'more': more,
  };

  /// Ob Zeit und Entfernung passen. Fehlende Angaben schließen nichts aus.
  bool suits(Round round, DateTime now) {
    if (times.isNotEmpty) {
      final parts = round.isRegular
          ? {
              for (final day in round.days)
                DayPart.of(DateTime(2024, 1, day, round.start.hour)),
            }
          : {DayPart.of(round.start)};
      if (parts.intersection(times).isEmpty) return false;
    }
    final (a, b) = (place, round.place);
    return a == null || b == null || a.distanceTo(b) <= radius;
  }
}

/// Was in der Gruppe zur Runde steht. Es bleibt auch, wenn das Angebot von der
/// Tafel verschwunden ist.
class Meet with Scheduled {
  const Meet({
    required this.key,
    required this.title,
    required this.start,
    this.days = const {},
    this.weeks = const {},
    this.lasts,
    this.isRough = false,
    this.off = const {},
    this.spot = '',
    this.note = '',
    this.cancelled = false,
    this.was,
    this.ask = const {},
    this.isMove = false,
  });

  static const maxSpot = 160;

  /// Kennung der Runde.
  final String key;
  final String title;
  @override
  final DateTime start;
  @override
  final Set<int> days;
  @override
  final Set<int> weeks;
  @override
  final int? lasts;
  @override
  final bool isRough;
  @override
  final Set<DateTime> off;

  /// Der genaue Treffpunkt.
  final String spot;
  final String note;
  final bool cancelled;

  /// Wann es vor der letzten Verlegung sein sollte.
  final Slot? was;

  /// Wer damals schon dabei war, nach Matrix-ID. Nur sie müssen neu zusagen.
  final Set<String> ask;

  /// Diese Fassung meldet die Verlegung. Spätere, etwa mit einem neuen
  /// Treffpunkt, tun es nicht mehr.
  final bool isMove;

  /// Die alte Zeit, wenn [userId] seither noch zusagen muss. [last] ist die
  /// letzte Meldung dieser Person.
  Slot? movedFor(String userId, DateTime? last) =>
      ask.contains(userId) && (last == null || !hits(last)) ? was : null;

  /// Ob alles vorbei ist. Ohne Ende gilt reichlich Zeit für den Abend selbst.
  bool isOver(DateTime now) => !isRegular && overAt(start).isBefore(now);

  static Meet? of(PluginCard card) => read(card.data);

  static Meet? read(Map<dynamic, dynamic> data) {
    final (title, start) = (
      data.text('title', Round.maxTitle),
      data.time('start'),
    );
    if (title.isEmpty || start == null) return null;
    return Meet(
      key: data.text('key', 40),
      title: title,
      start: start,
      days: _days(data),
      weeks: _weeks(data),
      lasts: _lasts(data),
      isRough: data.flag('rough'),
      off: _off(data),
      spot: data.text('spot', maxSpot),
      note: data.text('note', 500),
      cancelled: data.flag('cancelled'),
      was: Slot.read(data.child('was')),
      ask: data.texts('ask', max: Round.maxSeats * 2, length: 255).toSet(),
      isMove: data.flag('move'),
    );
  }

  static Meet from(
    String key,
    Round round, {
    String spot = '',
    String note = '',
    Slot? was,
    Set<String> ask = const {},
    bool isMove = false,
  }) => Meet(
    key: key,
    title: round.title,
    start: round.start,
    days: round.days,
    weeks: round.weeks,
    lasts: round.lasts,
    isRough: round.isRough,
    off: round.off,
    spot: spot,
    note: note,
    cancelled: round.cancelled,
    was: was,
    ask: ask,
    isMove: isMove,
  );

  /// Ohne Treffpunkt und Hinweis.
  Meet get bare => Meet(
    key: key,
    title: title,
    start: start,
    days: days,
    weeks: weeks,
    lasts: lasts,
    isRough: isRough,
    cancelled: cancelled,
  );

  CardDraft toDraft(DateTime now) => CardDraft(
    kind: meetKind,
    data: {
      'v': 1,
      'key': key,
      'title': title,
      'start': start.millisecondsSinceEpoch,
      ..._schedule(this),
      if (spot.isNotEmpty) 'spot': spot,
      if (note.isNotEmpty) 'note': note,
      if (cancelled) 'cancelled': true,
      if (was != null) 'was': was!.toData(),
      if (ask.isNotEmpty) 'ask': ask.toList(),
      if (isMove) 'move': true,
    },
    text: [
      cancelled
          ? 'Abgesagt: $title'
          : isMove
          ? 'Verlegt: $title'
          : title,
      if (!cancelled) ...[
        if (was case final was? when isMove) 'bisher ${was.plainWhen(now)}',
        isMove ? 'jetzt ${plainWhen(now)}' : plainWhen(now),
        ?skips(now),
        if (spot.isNotEmpty) spot,
        if (note.isNotEmpty) note,
      ],
    ].join('\n'),
  );

  /// Die gültige Fassung in einer Gruppe: die jüngste dessen, dem sie gehört.
  static (PluginCard, Meet)? latest(List<PluginCard> cards, String? owner) {
    for (final card in cards.reversed) {
      if (card.kind != meetKind) continue;
      if (owner != null && card.sender.id != owner) continue;
      if (of(card) case final meet?) return (card, meet);
    }
    return null;
  }
}

/// Wer nach der Runde dabei bleiben möchte.
Set<String> stayersIn(List<PluginCard> cards) => {
  for (final card in cards)
    if (card.kind == stayKind) card.sender.id,
};
