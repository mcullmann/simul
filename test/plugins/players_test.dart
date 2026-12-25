import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/kit/rounds/rounds.dart';
import 'package:messenger/src/plugins/players/game.dart';
import 'package:messenger/src/plugins/players/players_plugin.dart';

import '../support/people.dart';
import '../support/rounds.dart';
import '../support/shots.dart';

const _plugin = PlayersPlugin();

Round _round(
  String name, {
  String topic = 'board',
  Set<Level> levels = const {},
}) => testRound(
  title: name,
  topic: topic,
  more: Game(name: name, levels: levels).toData(),
);

Wish _wish(
  List<String> topics, {
  List<String> games = const [],
  Level? level,
}) => Wish(
  topics: topics,
  until: soon(20),
  more: {'games': games, 'level': ?level?.name},
);

void main() {
  setUpAll(loadShotFonts);

  test('Spiel und Können entscheiden, ob etwas passt', () {
    final catan = _round('Catan', levels: {Level.fresh, Level.casual});
    expect(gameFits(catan, _wish(['board'])), isTrue);
    expect(gameFits(catan, _wish(['sport'])), isFalse);
    expect(gameFits(catan, _wish(['board'], games: ['catan '])), isTrue);
    expect(gameFits(catan, _wish(['board'], games: ['Skat'])), isFalse);
    expect(gameFits(catan, _wish(['board'], level: Level.fresh)), isTrue);
    expect(gameFits(catan, _wish(['board'], level: Level.strong)), isFalse);
  });

  testWidgets('Runden zeigen und nach Können eingrenzen', (tester) async {
    final host = roundHost(board: testBoard(name: 'Spiele in Hameln'))
      ..cardsIn[boardId] = [
        roundCardOf(_round('Catan', levels: {Level.fresh})),
        roundCardOf(
          testRound(
            title: 'Badminton nach der Arbeit',
            topic: 'sport',
            days: {2, 4},
            more: const Game(
              name: 'Badminton',
              levels: {Level.strong},
            ).toData(),
          ),
          sender: cem,
          key: 'r2',
        ),
        roundCardOf(
          testRound(
            title: 'Factorio, neue Karte',
            topic: 'computer',
            place: null,
            more: const Game(
              name: 'Factorio',
              online: true,
              platform: 'PC',
              voice: true,
            ).toData(),
          ),
          sender: cem,
          key: 'r3',
        ),
      ];
    await showPlugin(tester, _plugin, host);
    expect(find.text('Regelmäßig'), findsOneWidget);
    await takeShot(tester, 'mitspieler');
    await tapKey(tester, 'round-filter');
    await tapKey(tester, 'filter-fresh');
    await tapKey(tester, 'filter-ok');
    expect(find.text('Badminton nach der Arbeit'), findsNothing);
    expect(find.text('Catan'), findsOneWidget);
    await tapKey(tester, 'round-@cem:matrix.test r3');
    await takeShot(tester, 'mitspieler-seite');
    _plugin.stop(host);
  });

  testWidgets('regelmäßig und online anbieten', (tester) async {
    final host = roundHost();
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'round-new');
    await tapKey(tester, 'round-computer');
    await tapKey(tester, 'game-Factorio');
    await tapKey(tester, 'regular-true');
    await tapKey(tester, 'weekday-3');
    await tapKey(tester, 'when-time');
    await tapKey(tester, 'time-20');
    await tapKey(tester, 'play-online');
    await takeShot(tester, 'mitspieler-anbieten');
    await tapKey(tester, 'form-save');
    final round = Round.of(host.cardsIn[boardId]!.single)!;
    expect((round.title, round.place), ('Factorio', null));
    expect(round.days, {3});
    expect(Game.of(round).online, isTrue);
    _plugin.stop(host);
  });

  testWidgets('Gesuch mit Spielen und Können', (tester) async {
    final host = roundHost();
    await showPlugin(tester, _plugin, host, section: 'wishes');
    await tapKey(tester, 'wish-new');
    await tapKey(tester, 'wish-board');
    await tapKey(tester, 'game-Doppelkopf');
    await typeInto(tester, 'games-text', 'Hanabi');
    await tapKey(tester, 'games-add');
    await tapKey(tester, 'level-solid');
    await takeShot(tester, 'mitspieler-gesuch');
    await tapKey(tester, 'form-save');
    final wish = Wish.of(host.cardsIn[boardId]!.single)!;
    expect(gamesOf(wish), ['Doppelkopf', 'Hanabi']);
    expect(levelOf(wish), Level.solid);
    expect(find.text('Doppelkopf, Hanabi'), findsOneWidget);
    _plugin.stop(host);
  });
}
