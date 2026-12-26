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

/// So viele Wohnungen einer Person kommen für einen Tausch in Frage. Niemand hat
/// mehr, und niemand soll die Suche damit aufhalten.
const maxSwapsEach = 3;

/// Alle Tauschmöglichkeiten für [mine], direkte zuerst, danach Ringe zu dritt.
/// Je Person zählt in einem Ring nur eine Wohnung, und dieselben Leute kommen
/// nur einmal vor.
List<SwapRing> swapRings(
  Entry<Home> mine,
  Iterable<Entry<Home>> all, {
  int limit = 30,
}) {
  if (mine.value.reserved) return const [];
  bool wants(Entry<Home> a, Entry<Home> b) => a.value.wish.accepts(b.value);
  final counts = <String, int>{};
  final others = <Entry<Home>>[];
  for (final home in all) {
    final who = home.sender.id;
    if (home.value.type != HomeType.swap ||
        home.value.reserved ||
        who == mine.sender.id) {
      continue;
    }
    final count = counts[who] = (counts[who] ?? 0) + 1;
    if (count <= maxSwapsEach) others.add(home);
  }
  final goals = [
    for (final home in others)
      if (wants(mine, home)) home,
  ];
  final takers = [
    for (final home in others)
      if (wants(home, mine)) home,
  ];
  final rings = <SwapRing>[];
  final direct = <String>{};
  for (final goal in goals) {
    if (rings.length >= limit) return rings;
    if (wants(goal, mine) && direct.add(goal.sender.id)) {
      rings.add(SwapRing([mine, goal]));
    }
  }
  // Zu dritt lohnt es sich nur, wo es nicht schon zu zweit geht.
  final pairs = <(String, String)>{};
  for (final goal in goals) {
    final a = goal.sender.id;
    if (direct.contains(a)) continue;
    for (final taker in takers) {
      if (rings.length >= limit) return rings;
      final b = taker.sender.id;
      if (a == b || direct.contains(b) || pairs.contains((a, b))) continue;
      if (!wants(goal, taker)) continue;
      pairs.add((a, b));
      rings.add(SwapRing([mine, goal, taker]));
    }
  }
  return rings;
}
