import 'dart:math';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';

/// Straßen sind länger als die Luftlinie, im Mittel etwa um diesen Faktor. Alle
/// Angaben daraus sind Schätzungen und stehen auch so da.
const roadFactor = 1.3;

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
  });

  final PluginPlace to;
  final List<PluginPlace> via;

  /// So viele Kilometer Umweg sind in Ordnung.
  final int detour;
  final Luggage luggage;

  /// Beteiligung je Person.
  final int cents;
  final bool pets;

  /// Uhrzeit der Rückfahrt am selben Tag, in Minuten.
  final int? back;

  static Ride? of(Round round) {
    final more = round.more;
    final to = placeFrom(more['to']);
    if (to == null || round.place == null) return null;
    return Ride(
      to: to,
      via: [for (final stop in more.maps('via', max: 3)) ?placeFrom(stop)],
      detour: more.whole('detour', max: 200) ?? 10,
      luggage: more.pick('luggage', Luggage.values) ?? Luggage.medium,
      cents: more.whole('cents', max: 50000) ?? 0,
      pets: more.flag('pets'),
      back: more.whole('back', max: 24 * 60 - 1),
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
  };

  List<PluginPlace> route(Round round) => [round.place!, ...via, to];
}

/// Geschätzte Straßenkilometer entlang [stops].
double lengthOf(List<PluginPlace> stops) {
  var km = 0.0;
  for (var i = 1; i < stops.length; i++) {
    km += stops[i - 1].distanceTo(stops[i]);
  }
  return km * roadFactor;
}

/// Der kleinste Umweg, um jemanden von [from] nach [to] mitzunehmen, in
/// geschätzten Kilometern.
double detourFor(List<PluginPlace> route, PluginPlace from, PluginPlace to) {
  final direct = lengthOf(route);
  var best = double.infinity;
  // Start und Ziel des Fahrers bleiben, dazwischen ist jede Stelle möglich.
  for (var i = 1; i < route.length; i++) {
    for (var j = i; j < route.length; j++) {
      best = min(
        best,
        lengthOf([
          ...route.take(i),
          from,
          ...route.sublist(i, j),
          to,
          ...route.skip(j),
        ]),
      );
    }
  }
  return max(0, best - direct);
}

/// Die höchste Beteiligung je Person, die ohne Genehmigung geht.
int maxCents(double km, int seats) => km * centsPerKm ~/ seats;

String showCents(int cents) => cents % 100 == 0
    ? '${cents ~/ 100} €'
    : '${cents ~/ 100},${'${cents % 100}'.padLeft(2, '0')} €';

/// Wohin und wann jemand mitfahren möchte.
class RideWish {
  const RideWish({required this.to, this.day, this.days = const {}});

  final PluginPlace to;

  /// Einmalig an diesem Tag, sonst regelmäßig an [days].
  final DateTime? day;
  final Set<int> days;

  static RideWish? of(Wish wish) {
    final to = placeFrom(wish.more['to']);
    if (to == null || wish.place == null) return null;
    return RideWish(
      to: to,
      day: wish.more.time('day'),
      days: {
        for (final day in wish.more.texts('days', max: 7)) ?int.tryParse(day),
      },
    );
  }

  Map<String, dynamic> toData() => {
    'to': placeToData(to),
    if (day != null) 'day': day!.millisecondsSinceEpoch,
    if (days.isNotEmpty) 'days': [for (final day in days) '$day'],
  };

  String get when => switch (day) {
    final day? => showDay(day),
    null when days.isNotEmpty => showWeekdays(days),
    null => 'Zeit offen',
  };

  bool sameDay(Round round) => round.isRegular
      ? days.isEmpty && day == null ||
            days.intersection(round.days).isNotEmpty ||
            day != null && round.days.contains(day!.weekday)
      : day != null
      ? dayOf(day!) == dayOf(round.start)
      : days.isEmpty || days.contains(round.start.weekday);
}

bool rideFits(Round round, Wish wish) {
  final (ride, wanted) = (Ride.of(round), RideWish.of(wish));
  if (ride == null || wanted == null || !wanted.sameDay(round)) return false;
  return detourFor(ride.route(round), wish.place!, wanted.to) <= ride.detour;
}
