/// Wer wem gezeigt wird, und warum. Alles wird auf dem eigenen Gerät gerechnet.
///
/// Simul verspricht nicht, dass zwei Menschen zusammenpassen: Das lässt sich
/// nicht berechnen. Es schließt aus, was einer von beiden ausschließt, und nennt
/// für den Rest nachprüfbare Gründe.
library;

import 'dart:math';

import 'catalog.dart';
import 'model.dart';

/// Ein gemeinsames Interesse.
class Common {
  const Common(this.mine, this.theirs, this.weight);

  final Interest mine;
  final Interest theirs;
  final double weight;

  /// Einer möchte lernen, was der andere gern zeigt.
  bool get teaches =>
      {mine.wish, theirs.wish}.containsAll({Wish.learn, Wish.teach});
}

/// Das Ergebnis eines Vergleichs, bei dem niemand ausgeschlossen ist.
class Fit {
  const Fit({
    required this.score,
    required this.km,
    this.agreed = const [],
    this.differing = const [],
    this.common = const [],
    this.sharedTimes = const {},
    this.sharedIntents = const [],
    this.unknown = const [],
    this.availableNow = false,
  });

  /// Nur zum Sortieren. Wird nie angezeigt.
  final double score;
  final double km;

  /// Fragen, bei denen die Antworten in beide Richtungen passen.
  final List<Question> agreed;

  /// Beantwortete Fragen, bei denen das nicht so ist: Stoff zum Reden.
  final List<Question> differing;

  /// Das Gewichtigste zuerst.
  final List<Common> common;
  final Set<int> sharedTimes;
  final List<String> sharedIntents;

  /// Bedingungen, zu denen der andere nichts angibt.
  final List<Fact> unknown;
  final bool availableNow;
}

/// Vergleicht zwei Profile derselben Art. `null` heißt: Mindestens eine Seite
/// schließt die andere aus. [rarity] sagt, wie selten ein Interesse ist.
Fit? compare(
  Profile me,
  Profile other, {
  required DateTime now,
  DateTime? seen,
  double Function(String interest)? rarity,
}) {
  if (me.mode != other.mode) return null;
  if (!_acceptsPerson(me, other) || !_acceptsPerson(other, me)) return null;
  final (from, to) = (me.area, other.area);
  if (from == null || to == null) return null;
  final km = from.kmTo(to);
  if (km > min(me.maxKm, other.maxKm)) return null;
  if (!_acceptsFacts(me, other) || !_acceptsFacts(other, me)) return null;

  final agreed = <Question>[];
  final differing = <Question>[];
  for (final question in questions) {
    final (a, b) = (me.answers[question.id], other.answers[question.id]);
    if (a == null || b == null) continue;
    final iLike = a.accepted.contains(b.own);
    final theyLike = b.accepted.contains(a.own);
    // Bedingungen gelten in beide Richtungen.
    if ((!iLike && a.weight == 3) || (!theyLike && b.weight == 3)) return null;
    (iLike && theyLike ? agreed : differing).add(question);
  }

  final common = commonInterests(me, other, rarity: rarity);
  final sharedTimes = me.times.intersection(other.times);
  final theirIntents = {for (final i in other.intents) i.toLowerCase()};
  final sharedIntents = [
    for (final i in me.intents)
      if (theirIntents.contains(i.toLowerCase())) i,
  ];
  final availableNow = other.isAvailableNow(now);
  final near = 1 / (1 + km / 30);
  final fresh = seen == null
      ? 1.0
      : 1 / (1 + max(0, now.difference(seen).inHours) / 24 / 14);
  final interest = common.fold(0.0, (sum, c) => sum + c.weight);

  final score = switch (me.mode) {
    Mode.serious =>
      (_satisfaction(me, other) * 3 +
              min(interest, 6) / 6 +
              min(sharedIntents.length, 2) / 2 +
              near * 0.5) *
          fresh,
    Mode.tonight =>
      (near * 2 +
              min(sharedIntents.length, 4) / 2 +
              (availableNow ? 2 : 0) +
              (availableNow && me.isAvailableNow(now) ? 1 : 0)) *
          fresh,
    Mode.friends =>
      (interest * 2 +
              min(sharedTimes.length, 6) / 3 +
              min(sharedIntents.length, 3) / 3 +
              near) *
          fresh,
  };
  return Fit(
    score: score,
    km: km,
    agreed: agreed,
    differing: differing,
    common: common,
    sharedTimes: sharedTimes,
    sharedIntents: sharedIntents,
    unknown: [
      for (final id in me.wants.keys)
        if (!other.facts.containsKey(id)) ?factById(id),
    ],
    availableNow: availableNow,
  );
}

/// Geschlecht und Alter, aus der Sicht von [me].
bool _acceptsPerson(Profile me, Profile other) {
  if (other.age < max(minAge, me.ageFrom) || other.age > me.ageTo) return false;
  // Wer etwas Bestimmtes sucht, bekommt niemanden ohne Angabe gezeigt.
  return me.seeks.isEmpty || me.seeks.contains(other.gender);
}

bool _acceptsFacts(Profile me, Profile other) => me.wants.entries.every((want) {
  final theirs = other.facts[want.key];
  return theirs == null || want.value.contains(theirs);
});

/// Wie gut die Antworten zueinander passen, von 0 bis 1: das geometrische Mittel
/// beider Seiten. Bei wenigen gemeinsamen Fragen bleibt der Wert vorsichtig.
double _satisfaction(Profile me, Profile other) {
  double side(Profile a, Profile b) {
    var reached = 0.0;
    var possible = 0.0;
    for (final MapEntry(:key, :value) in a.answers.entries) {
      final theirs = b.answers[key];
      if (theirs == null) continue;
      final weight = const [0, 1, 4, 10][value.weight].toDouble();
      possible += weight;
      if (value.accepted.contains(theirs.own)) reached += weight;
    }
    return possible == 0 ? 0 : reached / possible;
  }

  final shared = me.answers.keys.where(other.answers.containsKey).length;
  if (shared == 0) return 0.3;
  final value = sqrt(side(me, other) * side(other, me));
  return max(0, value - 1 / (shared + 1));
}

/// Gemeinsame Interessen, das Gewichtigste zuerst. Mehr zählt, was beide mit
/// Herzblut tun, was selten ist und wo einer dem anderen etwas zeigen kann.
List<Common> commonInterests(
  Profile me,
  Profile other, {
  double Function(String interest)? rarity,
}) {
  final theirs = {for (final i in other.interests) i.key: i};
  final common = <Common>[];
  for (final mine in me.interests) {
    final match = theirs[mine.key];
    if (match == null) continue;
    final level = (mine.level + match.level + 2) / 8;
    final both = mine.wish == Wish.company && match.wish == Wish.company
        ? 0.4
        : 0.0;
    final found = Common(mine, match, 0);
    common.add(
      Common(
        mine,
        match,
        (level + both + (found.teaches ? 0.6 : 0)) *
            (rarity?.call(mine.key) ?? 1),
      ),
    );
  }
  return common..sort((a, b) => b.weight.compareTo(a.weight));
}

/// Wie selten jedes Interesse unter [people] ist: 1 für etwas, das alle haben,
/// bis etwa 2,5 für etwas, das kaum jemand hat.
double Function(String) rarityAmong(Iterable<Profile> people) {
  final counts = <String, int>{};
  var total = 0;
  for (final person in people) {
    total++;
    for (final i in person.interests) {
      counts[i.key] = (counts[i.key] ?? 0) + 1;
    }
  }
  return (interest) {
    if (total == 0) return 1;
    final share = (counts[interest.toLowerCase()] ?? 0) / total;
    return 1 + 1.5 * (1 - share.clamp(0, 1));
  };
}

/// Die Vorschläge eines Tages: die besten und dazu einer aus dem Rest, damit
/// auch Unerwartetes vorkommt. [day] hält die Auswahl über den Tag stabil.
({List<T> picks, T? surprise}) dailyPicks<T>(
  List<T> ranked, {
  required int count,
  required int day,
}) {
  if (ranked.length <= count) return (picks: [...ranked], surprise: null);
  final best = ranked.take(count - 1).toList();
  final surprise =
      ranked[count - 1 + Random(day).nextInt(ranked.length - count + 1)];
  return (picks: [...best, surprise], surprise: surprise);
}

/// Worte, die in Betrugsversuchen beim Kennenlernen typisch sind.
final _scam = RegExp(
  r'gutschein|guthabenkarte|überweis|western union|moneygram|krypto|bitcoin|'
  r'paysafe|geschenkkarte|gift ?card|schick mir geld|geld schicken|telegram|'
  r'whatsapp|trading|investier',
  caseSensitive: false,
);

bool looksLikeScam(String? text) => text != null && _scam.hasMatch(text);
