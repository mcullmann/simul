import 'dart:math';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';

/// Straßen sind länger als die Luftlinie, im Mittel etwa um diesen Faktor. Alle
/// Angaben daraus sind Schätzungen und stehen auch so da.
const roadFactor = 1.3;

/// Länger ist eine Straße kaum. Mehr glaubt Simul keiner Angabe, sonst ließe
/// sich mit ihr die Grenze für die Beteiligung beliebig anheben.
double longestRoad(double air) => air * 2 + 30;

/// Mehr darf eine private Fahrt je Kilometer insgesamt nicht einbringen, sonst
/// braucht sie eine Genehmigung (§ 1 Abs. 2 Nr. 1 PBefG mit § 5 Abs. 2 Satz 1
/// BRKG, Stand Dezember 2026).
const centsPerKm = 30;

enum Luggage {
  small('Nur Handgepäck'),
  medium('Eine Tasche je Person'),
  large('Viel Platz');

  const Luggage(this.label);

  final String label;
}

/// Worauf man sich bei einer Fahrt einstellen kann.
enum RideExtra {
  smokeFree('Rauchfrei'),
  quiet('Ruhige Fahrt'),
  twoInBack('Höchstens zwei hinten'),
  childSeat('Kindersitz vorhanden'),
  bike('Fahrrad geht mit'),
  wheelchair('Platz für Rollstuhl');

  const RideExtra(this.label);

  final String label;
}

/// Was eine Fahrt über Zeit, Start und Plätze hinaus sagt.
class Ride {
  const Ride({
    required this.to,
    this.via = const [],
    this.detour = 10,
    this.luggage = Luggage.medium,
    this.cents = 0,
    this.pets = false,
    this.back,
    this.extras = const {},
    this.km,
    this.minutes,
  });

  final PluginPlace to;
  final List<PluginPlace> via;

  /// So viele Kilometer Umweg sind in Ordnung.
  final int detour;
  final Luggage luggage;

  /// Beteiligung je Person.
  final int cents;
  final bool pets;

  /// Uhrzeit der Rückfahrt in Minuten. Liegt sie vor der Hinfahrt, ist der Tag
  /// danach gemeint.
  final int? back;
  final Set<RideExtra> extras;

  /// Länge und Dauer einer Richtung, wie der Fahrer sie angibt.
  final int? km;
  final int? minutes;

  static Ride? of(Round round) {
    final more = round.more;
    final to = placeFrom(more['to']);
    if (to == null || round.place == null) return null;
    final via = [for (final stop in more.maps('via', max: 3)) ?placeFrom(stop)];
    final km = more.whole('km', min: 1, max: 5000);
    final isLikely =
        km != null && km <= longestRoad(airOf([round.place!, ...via, to]));
    return Ride(
      to: to,
      via: via,
      detour: more.whole('detour', max: 200) ?? 10,
      luggage: more.pick('luggage', Luggage.values) ?? Luggage.medium,
      cents: more.whole('cents', max: 50000) ?? 0,
      pets: more.flag('pets'),
      back: more.whole('back', max: 24 * 60 - 1),
      extras: more.picks('extras', RideExtra.values),
      km: isLikely ? km : null,
      minutes: isLikely ? more.whole('minutes', min: 1, max: 3000) : null,
    );
  }

  Map<String, dynamic> toData() => {
    'to': placeToData(to),
    if (via.isNotEmpty) 'via': [for (final stop in via) placeToData(stop)],
    'detour': detour,
    'luggage': luggage.name,
    if (cents > 0) 'cents': cents,
    if (pets) 'pets': true,
    if (back != null) 'back': back,
    if (extras.isNotEmpty) 'extras': [for (final extra in extras) extra.name],
    if (km != null) 'km': km,
    if (minutes != null) 'minutes': minutes,
  };

  /// Was auf der Tafel steht, so wie Simul es zeigt: Der Titel nennt immer
  /// Start und Ziel, das Ende folgt aus der Strecke. Was jemand dort selbst
  /// hineinschreibt, zählt nicht. `null`: Das ist keine Fahrt.
  static Round? read(Round round) {
    final ride = Ride.of(round);
    if (ride == null) return null;
    final title = '${round.place!.name} nach ${ride.to.name}';
    final last = ride.legs(round).last;
    return round.copyWith(
      title: title.length > Round.maxTitle
          ? title.substring(0, Round.maxTitle)
          : title,
      // Auf fünf Minuten, genauer ist die Schätzung nicht.
      lasts:
          ((last.arrival - round.start.hour * 60 - round.start.minute) / 5)
              .round()
              .clamp(1, Scheduled.maxLasts ~/ 5) *
          5,
      isRough: true,
    );
  }

  List<PluginPlace> route(Round round) => [round.place!, ...via, to];

  /// Geschätzte Länge einer Richtung, wenn der Fahrer keine nennt.
  double length(Round round) => km?.toDouble() ?? lengthOf(route(round));

  /// Hinfahrt und, wenn es sie gibt, Rückfahrt.
  List<Leg> legs(Round round) {
    final route = this.route(round);
    final start = round.start.hour * 60 + round.start.minute;
    final usual = minutesFor(lengthOf(route));
    final pace = usual == 0
        ? 1.0
        : (minutes ?? minutesFor(length(round))) / usual;
    return [
      Leg(route, start, pace: pace),
      if (back case final back?)
        Leg(
          route.reversed.toList(),
          back + (back <= start ? _day : 0),
          isBack: true,
          pace: pace,
        ),
    ];
  }

  /// „am selben Tag“, „in der Nacht danach“ oder „am Tag danach“.
  static String backDay(int start, int back) => back > start
      ? 'am selben Tag'
      : back < 6 * 60
      ? 'in der Nacht danach'
      : 'am Tag danach';

  /// Die höchste Beteiligung je Person und Richtung, die ohne Genehmigung geht.
  /// Sie zählt je gefahrenem Kilometer. Nennt der Fahrer keine Länge, ist nur die
  /// Luftlinie sicher.
  int limit(Round round) =>
      maxCents(km?.toDouble() ?? airOf(route(round)), round.seats);

  bool isTooDear(Round round) => cents > limit(round);

  /// Die nächsten Tage, an denen eine regelmäßige Fahrt vorgesehen ist, auch
  /// die ausfallenden.
  static List<DateTime> days(Round round, DateTime now, {int count = 5}) {
    final days = <DateTime>[];
    for (var i = 0; i < 7 * count && days.length < count; i++) {
      final day = addDays(dayOf(now), i);
      if (!round.days.contains(day.weekday)) continue;
      if (timeOn(
        day,
        round.start.hour * 60 + round.start.minute,
      ).isBefore(now)) {
        continue;
      }
      if (round.until?.isBefore(day) ?? false) break;
      days.add(day);
    }
    return days;
  }

  static bool _starts(Round round, DateTime day) => round.isRegular
      ? round.days.contains(day.weekday) && !round.off.contains(dayOf(day))
      : dayOf(round.start) == dayOf(day);

  /// Welche Teile jemand belegt: Richtungen, bei Regelmäßigem je Wochentag.
  /// [days] leer: an allen.
  Set<String> parts(Round round, Way way, [Set<int> days = const {}]) {
    final on = days.intersection(round.days);
    return {
      for (final part in [
        if (way != Way.back || back == null) 'out',
        if (way != Way.out && back != null) 'back',
      ])
        if (round.isRegular)
          for (final day in on.isEmpty ? round.days : on) '$part$day'
        else
          part,
    };
  }

  /// Freie Plätze auf [leg] am Tag [day], ohne ihn am leersten Tag.
  int freeOn(Round round, Leg leg, {DateTime? day}) {
    final way = leg.isBack ? Way.back : Way.out;
    if (!round.isRegular) return round.freeIn(parts(round, way));
    final from = day == null
        ? null
        : _starts(round, day)
        ? day
        : addDays(day, -1);
    return [
      for (final weekday in from == null ? round.days : {from.weekday})
        round.freeIn(parts(round, way, {weekday})),
    ].reduce(max);
  }

  /// „2 Plätze frei“ oder „hin 2, zurück voll“, wenn es sich unterscheidet.
  String seats(Round round) {
    final all = {
      for (final part in parts(round, Way.both)) round.freeIn({part}),
    };
    if (all.length == 1) return _free(all.single);
    if (!round.isRegular) {
      String way(Way way) => switch (round.freeIn(parts(round, way))) {
        0 => 'voll',
        final free => '$free frei',
      };
      return 'hin ${way(Way.out)}, zurück ${way(Way.back)}';
    }
    return '${all.reduce(min)} bis ${all.reduce(max)} Plätze frei, je nach Tag';
  }
}

const _day = 24 * 60;

String _free(int seats) => switch (seats) {
  0 => 'voll',
  1 => '1 Platz frei',
  _ => '$seats Plätze frei',
};

/// Eine Richtung einer Fahrt.
class Leg {
  const Leg(this.route, this.start, {this.isBack = false, this.pace = 1});

  final List<PluginPlace> route;

  /// Abfahrt in Minuten seit Mitternacht am Tag der Hinfahrt.
  final int start;
  final bool isBack;

  /// So viel länger als geschätzt dauert es laut Fahrer.
  final double pace;

  /// Wann das Auto nach [km] geschätzten Kilometern da ist.
  int after(double km) => start + (minutesFor(km) * pace).round();
  int get arrival => after(lengthOf(route));

  /// Ob [round] in dieser Richtung an [day] fährt. Eine Rückfahrt nach
  /// Mitternacht gehört zu beiden Tagen.
  bool runsOn(Round round, DateTime day) =>
      Ride._starts(round, day) ||
      start >= _day && Ride._starts(round, addDays(day, -1));
}

/// Wie jemand auf einer [leg] mitfahren kann.
class Fit {
  const Fit(this.leg, this.detour, this.pickup, this.dropoff, this.share);

  final Leg leg;

  /// Umweg für den Fahrer in geschätzten Kilometern.
  final double detour;

  /// Geschätzte Zeiten in Minuten seit Mitternacht, nach Mitternacht über 1440.
  final int pickup;
  final int dropoff;

  /// Anteil der Strecke, den man mitfährt.
  final double share;

  bool get onTheWay => detour < 3;
}

/// Der beste Weg, jemanden auf [leg] von [from] nach [to] mitzunehmen.
Fit fitOn(Leg leg, PluginPlace from, PluginPlace to) {
  final route = leg.route;
  final direct = lengthOf(route);
  var best = double.infinity;
  var stops = (before: 0.0, along: 0.0);
  // Start und Ziel des Fahrers bleiben, dazwischen ist jede Stelle möglich.
  for (var i = 1; i < route.length; i++) {
    for (var j = i; j < route.length; j++) {
      final before = lengthOf([...route.take(i), from]);
      final along = lengthOf([from, ...route.sublist(i, j), to]);
      final all = before + along + lengthOf([to, ...route.skip(j)]);
      if (all < best) {
        best = all;
        stops = (before: before, along: along);
      }
    }
  }
  return Fit(
    leg,
    max(0, best - direct),
    leg.after(stops.before),
    leg.after(stops.before + stops.along),
    direct == 0 ? 1 : (stops.along / direct).clamp(0, 1),
  );
}

/// Geschätzte Fahrzeit: erst Ort, dann Landstraße, dann Autobahn. Die
/// Geschwindigkeiten sind Annahmen.
int minutesFor(double km) =>
    ((min(km, 20) / 40 + (km - 20).clamp(0, 60) / 70 + max(0, km - 80) / 100) *
            60)
        .round();

/// Eine geschätzte Uhrzeit, auf fünf Minuten: „etwa 19:55“.
String showAbout(int minutes) {
  final about = (minutes / 5).round() * 5;
  return 'etwa ${showMinutes(about % _day)}'
      '${about < _day ? '' : ' am Tag danach'}';
}

/// „45 Min.“ oder „5 Std. 30 Min.“, auf fünf Minuten.
String showDuration(int minutes) {
  final rounded = max(5, (minutes / 5).round() * 5);
  final (hours, rest) = (rounded ~/ 60, rounded % 60);
  return [if (hours > 0) '$hours Std.', if (rest > 0) '$rest Min.'].join(' ');
}

/// Was ein Teil der Strecke kosten würde, auf zehn Cent abgerundet.
int partOf(int cents, double share) =>
    share > .9 ? cents : min(cents, max(10, (cents * share / 10).floor() * 10));

/// Kilometer Luftlinie entlang [stops].
double airOf(List<PluginPlace> stops) {
  var km = 0.0;
  for (var i = 1; i < stops.length; i++) {
    km += stops[i - 1].distanceTo(stops[i]);
  }
  return km;
}

/// Geschätzte Straßenkilometer entlang [stops].
double lengthOf(List<PluginPlace> stops) => airOf(stops) * roadFactor;

/// Die höchste Beteiligung je Person bei [km] gefahrenen Kilometern.
int maxCents(double km, int seats) => km * centsPerKm ~/ seats;

String showCents(int cents) => cents % 100 == 0
    ? '${cents ~/ 100} €'
    : '${cents ~/ 100},${'${cents % 100}'.padLeft(2, '0')} €';

/// Wohin und wann jemand mitfahren möchte. Dieselben Angaben trägt eine Suche,
/// ein Gesuch und eine gemerkte Suche.
class RideWish {
  const RideWish({
    required this.to,
    this.day,
    this.days = const {},
    this.after,
    this.seats = 1,
  });

  final PluginPlace to;

  /// Einmalig an diesem Tag, sonst regelmäßig an [days].
  final DateTime? day;
  final Set<int> days;

  /// Einsteigen frühestens dann, in Minuten seit Mitternacht.
  final int? after;
  final int seats;

  static RideWish? of(Wish wish) {
    final to = placeFrom(wish.more['to']);
    if (to == null || wish.place == null) return null;
    return RideWish(
      to: to,
      day: wish.more.time('day'),
      days: weekdaysFrom(wish.more),
      after: wish.more.whole('after', max: 24 * 60 - 1),
      seats: wish.more.whole('seats', min: 1, max: 8) ?? 1,
    );
  }

  Map<String, dynamic> toData() => {
    'to': placeToData(to),
    if (day != null) 'day': day!.millisecondsSinceEpoch,
    if (days.isNotEmpty) 'days': [for (final day in days) '$day'],
    if (after != null) 'after': after,
    if (seats > 1) 'seats': seats,
  };

  String get when => [
    switch (day) {
      final day? => showDay(day),
      null when days.isNotEmpty => showWeekdays(days),
      null => 'Zeit offen',
    },
    if (after case final after?) 'ab ${showMinutes(after)}',
  ].join(' ');

  bool _sameDay(Round round, Leg leg) {
    if (day case final day?) return leg.runsOn(round, day);
    return days.isEmpty ||
        (round.isRegular
            ? days.intersection(round.days).isNotEmpty
            : days.contains(round.start.weekday));
  }

  /// Wie die Fahrt von [from] aus passt. `null`: gar nicht, mit [needsRoom] auch
  /// dann, wenn für [seats] kein Platz ist.
  Fit? fit(Round round, PluginPlace from, {bool needsRoom = false}) {
    final ride = Ride.of(round);
    if (ride == null) return null;
    Fit? best;
    for (final leg in ride.legs(round)) {
      if (!_sameDay(round, leg)) continue;
      if (needsRoom && ride.freeOn(round, leg, day: day) < seats) continue;
      final fit = fitOn(leg, from, to);
      if (fit.detour > ride.detour) continue;
      if (after case final after?
          when !isLater(leg, round, day, fit.pickup, after)) {
        continue;
      }
      if (best == null || fit.detour < best.detour) best = fit;
    }
    return best;
  }
}

/// Ob [time] auf [leg] nicht vor [after] am gesuchten [day] liegt.
bool isLater(Leg leg, Round round, DateTime? day, int time, int after) {
  final isNextDay =
      day != null && leg.start >= _day && !Ride._starts(round, day);
  return (isNextDay ? time - _day : time) >= after;
}

Set<int> weekdaysFrom(Map<dynamic, dynamic> data) => {
  for (final day in data.texts('days', max: 7))
    if (int.tryParse(day) case final day? when day >= 1 && day <= 7) day,
};

bool rideFits(Round round, Wish wish) {
  final wanted = RideWish.of(wish);
  return wanted != null &&
      wanted.seats <= round.seats &&
      wanted.fit(round, wish.place!) != null;
}

enum Way {
  out('Hinfahrt'),
  back('Rückfahrt'),
  both('Hin und zurück');

  const Way(this.label);

  final String label;
}

/// Was in einer Anfrage steht. Einstieg und Ausstieg sind Gebiete, bei beiden
/// Richtungen in der Richtung der Hinfahrt.
class RideAsk {
  const RideAsk({
    required this.from,
    required this.to,
    this.way = Way.out,
    this.days = const {},
  });

  final PluginPlace from;
  final PluginPlace to;
  final Way way;

  /// Bei Regelmäßigem: an welchen Wochentagen. Leer: an allen.
  final Set<int> days;

  static RideAsk? of(Map<dynamic, dynamic> more) {
    final (from, to) = (placeFrom(more['from']), placeFrom(more['to']));
    if (from == null || to == null) return null;
    return RideAsk(
      from: from,
      to: to,
      way: more.pick('way', Way.values) ?? Way.out,
      days: weekdaysFrom(more),
    );
  }

  Map<String, dynamic> toData() => {
    'from': placeToData(from),
    'to': placeToData(to),
    'way': way.name,
    if (days.isNotEmpty) 'days': [for (final day in days) '$day'],
  };

  /// Wie es auf jeder angefragten Richtung passt.
  List<Fit> fits(Round round) => [
    for (final leg in Ride.of(round)?.legs(round) ?? const <Leg>[])
      if (way == Way.both || leg.isBack == (way == Way.back))
        way == Way.both && leg.isBack
            ? fitOn(leg, to, from)
            : fitOn(leg, from, to),
  ];

  List<String> lines(Round round) {
    final ride = Ride.of(round);
    if (ride == null) return const [];
    return [
      '${showPlace(from)} nach ${showPlace(to)}'
          '${way == Way.both ? ' und zurück' : ''}',
      for (final fit in fits(round))
        '${ride.back == null
                ? ''
                : fit.leg.isBack
                ? 'Rückfahrt: '
                : 'Hinfahrt: '}'
            'Einstieg ${showAbout(fit.pickup)}, ${showDetour(fit, ride)}',
      if (round.isRegular && days.isNotEmpty) showWeekdays(days),
    ];
  }
}

/// „liegt auf dem Weg“ oder „etwa 6 km Umweg“, mit Hinweis, wenn das mehr ist,
/// als der Fahrer anbietet.
String showDetour(Fit fit, Ride ride) => fit.onTheWay
    ? 'liegt auf dem Weg'
    : 'etwa ${fit.detour.round()} km Umweg'
          '${fit.detour > ride.detour ? ' statt höchstens ${ride.detour}' : ''}';

/// Ob das dasselbe Postleitzahlgebiet ist.
bool samePlace(PluginPlace a, PluginPlace b) =>
    a.postcode == b.postcode && a.name == b.name && a.distanceTo(b) < 2;

/// Eine Suche. Sie bleibt auf dem Gerät.
class RideSearch {
  const RideSearch({this.from, this.to, this.day, this.after, this.seats = 1});

  final PluginPlace? from;
  final PluginPlace? to;
  final DateTime? day;
  final int? after;
  final int seats;

  bool get hasRoute => from != null && to != null;
  bool get isEmpty =>
      from == null && to == null && day == null && after == null && seats == 1;

  RideWish? get wish => to == null
      ? null
      : RideWish(to: to!, day: day, after: after, seats: seats);

  RideSearch get swapped =>
      RideSearch(from: to, to: from, day: day, after: after, seats: seats);

  /// Dieselbe Strecke an jedem Tag.
  RideSearch get anyDay =>
      RideSearch(from: from, to: to, after: after, seats: seats);

  /// Ob die Fahrt passt, und wenn die Strecke feststeht, auch wie.
  ({bool shown, Fit? fit}) match(Round round, DateTime now) {
    final ride = Ride.of(round);
    const no = (shown: false, fit: null);
    if (ride == null) return no;
    if (hasRoute) {
      final fit = wish!.fit(round, from!, needsRoom: true);
      return (shown: fit != null, fit: fit);
    }
    return (
      shown: ride.legs(round).any((leg) => _passes(ride, round, leg)),
      fit: null,
    );
  }

  /// Ohne vollständige Strecke: ob [leg] zu allem passt, was angegeben ist.
  bool _passes(Ride ride, Round round, Leg leg) {
    if (day case final day? when !leg.runsOn(round, day)) return false;
    if (ride.freeOn(round, leg, day: day) < seats) return false;
    final (first, last) = (leg.route.first, leg.route.last);
    // Am Ziel steigt niemand ein und am Start niemand aus.
    if ((from ?? to) case final place?) {
      if (samePlace(place, from == null ? first : last)) return false;
    }
    final fit = fitOn(leg, from ?? first, to ?? last);
    return fit.detour <= ride.detour &&
        (after == null || isLater(leg, round, day, fit.pickup, after!));
  }

  static RideSearch? of(Map<dynamic, dynamic> json) {
    final (from, to) = (placeFrom(json['from']), placeFrom(json['to']));
    if (from == null || to == null) return null;
    return RideSearch(
      from: from,
      to: to,
      day: json.time('day'),
      after: json.whole('after', max: 24 * 60 - 1),
      seats: json.whole('seats', min: 1, max: 8) ?? 1,
    );
  }

  Map<String, dynamic> toData() => {
    'from': placeToData(from!),
    'to': placeToData(to!),
    if (day != null) 'day': day!.millisecondsSinceEpoch,
    if (after != null) 'after': after,
    if (seats > 1) 'seats': seats,
  };

  String get route => '${from!.name} nach ${to!.name}';
  String get facts => [
    day == null ? 'an jedem Tag' : showDay(day!),
    if (after case final after?) 'ab ${showMinutes(after)}',
    if (seats > 1) '$seats Personen',
  ].join(', ');
}

/// Reihenfolge der Treffer.
enum RideSort {
  time('Abfahrt'),
  detour('Umweg'),
  price('Preis');

  const RideSort(this.label);

  final String label;
}
