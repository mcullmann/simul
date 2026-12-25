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

/// Ein Angebot: jemand hat etwas vor und noch Plätze frei. Es steht auf der
/// Tafel, bis es begonnen hat.
class Round {
  const Round({
    required this.title,
    required this.start,
    required this.seats,
    this.topic = '',
    this.text = '',
    this.taken = 0,
    this.days = const {},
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

  /// Bei Regelmäßigem nur die Uhrzeit.
  final DateTime start;

  /// Wochentage von 1 bis 7. Leer: einmalig.
  final Set<int> days;

  /// Wann etwas Regelmäßiges von der Tafel verschwindet.
  final DateTime? until;

  /// Plätze außer dem eigenen.
  final int seats;
  final int taken;

  /// Nur das Postleitzahlgebiet. Den Treffpunkt sehen die Zugesagten.
  final PluginPlace? place;

  /// Von Hand geschlossen, etwa weil genug dabei sind.
  final bool closed;
  final bool cancelled;

  /// Eigene Angaben des Plugins.
  final Map<dynamic, dynamic> more;

  bool get isRegular => days.isNotEmpty;
  int get free => (seats - taken).clamp(0, seats);
  bool get isFull => free == 0;

  /// Der nächste Beginn ab [now], bei Einmaligem immer derselbe.
  DateTime next(DateTime now) {
    if (!isRegular) return start;
    for (var i = 0; i < 8; i++) {
      final day = addDays(dayOf(now), i);
      final time = timeOn(day, start.hour * 60 + start.minute);
      if (days.contains(day.weekday) && !time.isBefore(now)) return time;
    }
    return start;
  }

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
    if (isRegular) 'days': days.toList()..sort(),
    if (until != null) 'until': until!.millisecondsSinceEpoch,
    'seats': seats,
    if (taken > 0) 'taken': taken,
    if (place != null) 'place': placeToData(place!),
    if (closed) 'closed': true,
    if (cancelled) 'cancelled': true,
    if (more.isNotEmpty) 'more': more,
  };

  Round copyWith({
    int? taken,
    bool? closed,
    bool? cancelled,
    Map<dynamic, dynamic>? more,
  }) => Round(
    title: title,
    topic: topic,
    text: text,
    start: start,
    days: days,
    until: until,
    seats: seats,
    taken: taken ?? this.taken,
    place: place,
    closed: closed ?? this.closed,
    cancelled: cancelled ?? this.cancelled,
    more: more ?? this.more,
  );

  /// „morgen, 19:00“ oder „Mo, Mi, Fr um 7:15“.
  String when(DateTime now) => showStart(start, days, now);
}

Set<int> _days(Map<dynamic, dynamic> data) => switch (data['days']) {
  final List<dynamic> all => {
    for (final day in all)
      if (day is int && day >= 1 && day <= 7) day,
  },
  _ => const {},
};

String showStart(DateTime start, Set<int> days, DateTime now) => days.isEmpty
    ? showWhen(start, now)
    : '${showWeekdays(days)} um ${showTime(start)}';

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
class Meet {
  const Meet({
    required this.key,
    required this.title,
    required this.start,
    this.days = const {},
    this.spot = '',
    this.note = '',
    this.cancelled = false,
  });

  static const maxSpot = 160;

  /// Kennung der Runde.
  final String key;
  final String title;
  final DateTime start;
  final Set<int> days;

  /// Der genaue Treffpunkt.
  final String spot;
  final String note;
  final bool cancelled;

  bool get isRegular => days.isNotEmpty;

  /// Ob alles vorbei ist, mit reichlich Zeit für den Abend selbst.
  bool isOver(DateTime now) =>
      !isRegular && start.add(const Duration(hours: 6)).isBefore(now);

  static Meet? of(PluginCard card) {
    final data = card.data;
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
      spot: data.text('spot', maxSpot),
      note: data.text('note', 500),
      cancelled: data.flag('cancelled'),
    );
  }

  static Meet from(
    String key,
    Round round, {
    String spot = '',
    String note = '',
  }) => Meet(
    key: key,
    title: round.title,
    start: round.start,
    days: round.days,
    spot: spot,
    note: note,
    cancelled: round.cancelled,
  );

  CardDraft toDraft(DateTime now) => CardDraft(
    kind: meetKind,
    data: {
      'v': 1,
      'key': key,
      'title': title,
      'start': start.millisecondsSinceEpoch,
      if (isRegular) 'days': days.toList()..sort(),
      if (spot.isNotEmpty) 'spot': spot,
      if (note.isNotEmpty) 'note': note,
      if (cancelled) 'cancelled': true,
    },
    text: [
      cancelled ? 'Abgesagt: $title' : title,
      if (!cancelled) ...[
        isRegular
            ? showStart(start, days, now)
            : '${showDay(start, now: now)}, ${showTime(start)}',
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
