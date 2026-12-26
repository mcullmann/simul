import 'dart:math';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'game.dart';
import 'shelf.dart';

/// Kartenarten in der Gruppe einer Runde. Die Gruppe ist Ende-zu-Ende
/// verschlüsselt, auf der Tafel steht davon nichts.
const pickKind = 'play-pick';
const drawKind = 'play-draw';
const resultKind = 'play-result';

/// Was jemand mitbringt und was er spielen möchte. Je Person gilt die jüngste
/// Karte.
class Pick {
  const Pick({this.brings = const [], this.likes = const []});

  static const maxGames = 20;

  final List<OwnGame> brings;

  /// Namen, wie sie auf dem Tisch stehen.
  final List<String> likes;

  bool likesGame(String name) =>
      likes.any((like) => plainName(like) == plainName(name));

  Pick toggle(String name) => Pick(
    brings: brings,
    likes: likesGame(name)
        ? [
            for (final like in likes)
              if (plainName(like) != plainName(name)) like,
          ]
        : [...likes, name],
  );

  static Pick of(PluginCard card) => Pick(
    brings: Shelf.sorted(
      card.data.maps('brings', max: maxGames).map(OwnGame.of).nonNulls,
    ),
    likes: card.data.texts('likes', max: 60, length: Game.maxName),
  );

  /// [readers] sind alle, die bei Erstellung in der Gruppe waren. Wer später
  /// kommt, kann die Karte nicht lesen, daran ist es zu erkennen.
  CardDraft toDraft(Set<String> readers) => CardDraft(
    kind: pickKind,
    data: {
      'v': 1,
      if (brings.isNotEmpty) 'brings': [for (final g in brings) g.toData()],
      if (likes.isNotEmpty) 'likes': likes,
      'readers': readers.toList(),
    },
    text: [
      if (brings.isNotEmpty)
        'Ich bringe mit: ${brings.map((g) => g.name).join(', ')}',
      if (likes.isNotEmpty) 'Ich möchte spielen: ${likes.join(', ')}',
      if (brings.isEmpty && likes.isEmpty) 'Ich habe noch nichts gewählt',
    ].join('\n'),
  );
}

/// Ein Spiel auf dem Tisch.
class TableGame {
  TableGame(this.game);

  final OwnGame game;
  final bringers = <String>[];
  final fans = <String>[];
}

/// Die gültige Auswahl je Mitglied.
Map<String, (PluginCard, Pick)> picksIn(
  List<PluginCard> cards,
  Set<String> members,
) => {
  for (final card in cards)
    if (card.kind == pickKind && members.contains(card.sender.id))
      card.sender.id: (card, Pick.of(card)),
};

/// Was auf dem Tisch liegt: zuerst, was zur Personenzahl passt, darin das
/// Gewünschteste, sonst nach dem Alphabet.
List<TableGame> tableOf(Map<String, (PluginCard, Pick)> picks, int players) {
  final games = <String, TableGame>{};
  for (final MapEntry(key: user, value: (_, pick)) in picks.entries) {
    for (final game in pick.brings) {
      games
          .putIfAbsent(plainName(game.name), () => TableGame(game))
          .bringers
          .add(user);
    }
  }
  for (final MapEntry(key: user, value: (_, pick)) in picks.entries) {
    for (final name in pick.likes.map(plainName).toSet()) {
      games[name]?.fans.add(user);
    }
  }
  int fit(TableGame g) => g.game.suits(players) ? 0 : 1;
  return games.values.toList()..sort((a, b) {
    final byFit = fit(a).compareTo(fit(b));
    if (byFit != 0) return byFit;
    final byFans = b.fans.length.compareTo(a.fans.length);
    return byFans != 0
        ? byFans
        : plainName(a.game.name).compareTo(plainName(b.game.name));
  });
}

/// Eine Auslosung: gleich große Teams, oder die Reihenfolge.
class Draw {
  const Draw(this.teams, {this.isOrder = false});

  /// Matrix-IDs je Team. Bei einer Reihenfolge ein einziges.
  final List<List<String>> teams;
  final bool isOrder;

  /// Lost mit dem Zufall des Systems. Die Teams unterscheiden sich höchstens um
  /// eine Person.
  static Draw make(List<String> people, int teams, {Random? random}) {
    final order = [...people]..shuffle(random ?? Random.secure());
    if (teams < 2) return Draw([order], isOrder: true);
    return Draw([
      for (var team = 0; team < teams; team++)
        [for (var i = team; i < order.length; i += teams) order[i]],
    ]);
  }

  static Draw? of(PluginCard card) {
    final order = card.data.flag('order');
    final seen = <String>{};
    final teams = [
      for (final team in card.data.maps('teams', max: 15))
        [
          for (final id in team.texts('ids', max: 40, length: 255))
            if (seen.add(id)) id,
        ],
    ]..removeWhere((team) => team.isEmpty);
    if (teams.isEmpty || (order ? teams.length != 1 : teams.length < 2)) {
      return null;
    }
    return Draw(teams, isOrder: order);
  }

  CardDraft toDraft(String Function(String id) name) => CardDraft(
    kind: drawKind,
    data: {
      'v': 1,
      if (isOrder) 'order': true,
      'teams': [
        for (final team in teams) {'ids': team},
      ],
    },
    text: isOrder
        ? 'Reihenfolge: ${teams.single.map(name).join(', ')}'
        : [
            for (final (i, team) in teams.indexed)
              'Team ${i + 1}: ${team.map(name).join(', ')}',
          ].join('\n'),
  );
}

/// Wie viele Auslosungen es bis zu [card] gab. So sieht jeder, wenn jemand
/// mehrmals lost.
int drawNumber(List<PluginCard> cards, PluginCard card) {
  var number = 0;
  for (final other in cards) {
    if (other.kind != drawKind) continue;
    number++;
    if (other.id == card.id) return number;
  }
  return number + 1;
}

/// Wie ein Spiel ausging. Es steht nur in der Gruppe.
class Result {
  const Result({
    required this.game,
    required this.players,
    this.winners = const {},
    this.points = const {},
    this.note = '',
  });

  static const maxPoints = 1000000;

  final String game;
  final List<String> players;

  /// Leer: unentschieden oder ohne Sieger. Alle: gemeinsam geschafft.
  final Set<String> winners;
  final Map<String, int> points;
  final String note;

  bool get isTogether => players.length > 1 && winners.length == players.length;

  static Result? of(PluginCard card) {
    final data = card.data;
    final game = data.text('game', Game.maxName);
    final players = data.texts('players', max: 40, length: 255);
    if (game.isEmpty || players.isEmpty) return null;
    final points = data.child('points');
    return Result(
      game: game,
      players: players,
      winners: data
          .texts('winners', max: 40, length: 255)
          .toSet()
          .intersection(players.toSet()),
      points: {
        for (final player in players)
          player: ?points.whole(player, min: -maxPoints, max: maxPoints),
      },
      note: data.text('note', 200),
    );
  }

  /// Wer oben steht zuerst: Sieger, dann nach Punkten.
  List<String> get ranked => [...players]
    ..sort((a, b) {
      final byWin = (winners.contains(a) ? 0 : 1).compareTo(
        winners.contains(b) ? 0 : 1,
      );
      if (byWin != 0) return byWin;
      return (points[b] ?? -maxPoints).compareTo(points[a] ?? -maxPoints);
    });

  String outcome(String Function(String id) name) => isTogether
      ? 'Gemeinsam geschafft'
      : winners.isEmpty
      ? 'Ohne Sieger'
      : 'Gewonnen: ${ranked.where(winners.contains).map(name).join(', ')}';

  CardDraft toDraft(String Function(String id) name) => CardDraft(
    kind: resultKind,
    data: {
      'v': 1,
      'game': game,
      'players': players,
      if (winners.isNotEmpty) 'winners': winners.toList(),
      if (points.isNotEmpty) 'points': points,
      if (note.isNotEmpty) 'note': note,
    },
    text: [
      game,
      outcome(name),
      if (points.isNotEmpty)
        ranked
            .where(points.containsKey)
            .map((id) => '${name(id)} ${points[id]}')
            .join(', '),
      if (note.isNotEmpty) note,
    ].join('\n'),
  );
}
