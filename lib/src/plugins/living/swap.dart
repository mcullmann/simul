import '../../plugin/kit/kit.dart';
import 'home.dart';

/// Ein Tausch unter zwei oder drei Haushalten. Jeder zieht in die Wohnung des
/// Nächsten, der Letzte in die des Ersten.
class SwapRing {
  const SwapRing(this.homes);

  /// Beginnt mit der eigenen Wohnung.
  final List<Entry<Home>> homes;

  Entry<Home> get mine => homes.first;

  /// Wohin man selbst zieht.
  Entry<Home> get goal => homes[1];
  bool get isDirect => homes.length == 2;
}

/// Alle Tauschmöglichkeiten für [mine], direkte zuerst, danach Ringe zu dritt.
/// Je Person zählt in einem Ring nur eine Wohnung.
List<SwapRing> swapRings(
  Entry<Home> mine,
  Iterable<Entry<Home>> all, {
  int limit = 30,
}) {
  bool wants(Entry<Home> a, Entry<Home> b) => a.value.wish.accepts(b.value);
  final others = [
    for (final home in all)
      if (home.value.type == HomeType.swap &&
          !home.value.reserved &&
          home.sender.id != mine.sender.id)
        home,
  ];
  final goals = [
    for (final home in others)
      if (wants(mine, home)) home,
  ];
  final takers = [
    for (final home in others)
      if (wants(home, mine)) home,
  ];
  return [
    for (final goal in goals)
      if (wants(goal, mine)) SwapRing([mine, goal]),
    // Lohnt sich nur, wo es nicht schon zu zweit geht.
    for (final goal in goals)
      if (!wants(goal, mine))
        for (final taker in takers)
          if (taker.sender.id != goal.sender.id &&
              !wants(mine, taker) &&
              wants(goal, taker))
            SwapRing([mine, goal, taker]),
  ].take(limit).toList();
}
