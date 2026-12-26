import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Key, Size;
import 'package:messenger/src/plugin/api.dart' show PluginCard, PluginMember;
import 'package:messenger/src/plugin/kit/rounds/rounds.dart';
import 'package:messenger/src/plugins/players/area.dart';
import 'package:messenger/src/plugins/players/game.dart';
import 'package:messenger/src/plugins/players/players_plugin.dart';

import '../support/fake_plugin_host.dart';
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

/// Wie ein echter Server: Die neue Gruppe steht erst etwas später.
class _SlowHost extends FakePluginHost {
  @override
  Future<String> createGroup(
    String name, {
    Map<String, dynamic> about = const {},
    List<String> invite = const [],
    bool membersInvite = false,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return super.createGroup(
      name,
      about: about,
      invite: invite,
      membersInvite: membersInvite,
    );
  }
}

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
    await typeInto(tester, 'games-text', 'Skat 0151 23456789');
    await tapKey(tester, 'games-add');
    await tapKey(tester, 'form-save');
    expect(find.text('Wirklich so veröffentlichen?'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'game-Skat 0151 23456789');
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

  testWidgets('Rollenspiel bei jemandem zu Hause', (tester) async {
    final host = roundHost();
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'round-new');
    await tapKey(tester, 'round-role');
    await typeInto(tester, 'round-game', 'DSA');
    await tapKey(tester, 'soon-60');
    await typeInto(tester, 'kit-place', '31785');
    await tester.tap(find.text('31785 Hameln').last);
    await tester.pumpAndSettle();
    // Ohne Angabe zum Ort geht nichts an die Tafel.
    await tapKey(tester, 'form-save');
    expect(host.cardsIn[boardId] ?? const <PluginCard>[], isEmpty);
    await tapKey(tester, 'play-private');
    await takeShot(tester, 'mitspieler-ort');
    await tapKey(tester, 'play-adults');
    await tapKey(tester, 'form-more');
    await tapKey(tester, 'play-teaches');
    await tapKey(tester, 'play-lead');
    await tapKey(tester, 'length-campaign');
    await typeInto(tester, 'play-limits', 'Spinnen');
    // Eine Adresse gehört nicht an die Tafel, auch nicht unter Kosten.
    await typeInto(tester, 'play-cost', 'Lindenstraße 5, klingeln');
    await tapKey(tester, 'form-save');
    expect(find.text('Wirklich so veröffentlichen?'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    await typeInto(tester, 'play-cost', '');
    await tapKey(tester, 'form-save');
    final round = Round.of(host.cardsIn[boardId]!.single)!;
    final game = Game.of(round);
    expect((game.private, game.adults, game.needsLead), (true, true, true));
    expect((game.length, game.limits), (Length.campaign, 'Spinnen'));
    final wait = round.start.difference(DateTime.now()).inMinutes;
    expect(wait, inInclusiveRange(58, 65));
    _plugin.stop(host);
  });

  testWidgets('Vor der Anfrage steht, dass es eine Wohnung ist', (
    tester,
  ) async {
    final host = roundHost()
      ..cardsIn[boardId] = [
        roundCardOf(
          testRound(
            title: 'Spieleabend',
            topic: 'board',
            more: const Game(
              name: 'Catan',
              private: true,
              adults: true,
            ).toData(),
          ),
        ),
      ];
    await showPlugin(tester, _plugin, host, size: const Size(390, 1300));
    await tapKey(tester, 'round-@bert:matrix.test r1');
    expect(find.byKey(const Key('advice-private')), findsOneWidget);
    expect(find.byKey(const Key('advice-adults')), findsOneWidget);
    await takeShot(tester, 'mitspieler-wohnung');
    _plugin.stop(host);
  });

  testWidgets('Fehlt die Angabe zum Ort, steht das da', (tester) async {
    final host = roundHost()
      ..cardsIn[boardId] = [
        roundCardOf(testRound(topic: 'board', more: {'game': 'Catan'})),
      ];
    await showPlugin(tester, _plugin, host, size: const Size(390, 1300));
    await tapKey(tester, 'round-@bert:matrix.test r1');
    expect(find.text('Öffentlich'), findsNothing);
    expect(find.text('Nicht angegeben'), findsOneWidget);
    expect(find.byKey(const Key('advice-unknown')), findsOneWidget);
    _plugin.stop(host);
  });

  testWidgets('In der Liste steht das Wichtige ungekürzt vorn', (tester) async {
    final host = roundHost()
      ..cardsIn[boardId] = [
        roundCardOf(
          testRound(
            title: 'Lange Runde',
            topic: 'role',
            more: const Game(
              name: 'Das Schwarze Auge, fünfte Ausgabe',
              levels: {Level.fresh, Level.casual, Level.solid},
              private: true,
              adults: true,
              teaches: true,
              needsLead: true,
              cost: '6 € Raummiete je Person und Abend',
            ).toData(),
          ),
        ),
      ];
    await showPlugin(tester, _plugin, host);
    expect(
      find.textContaining('Rollenspiel · nur Erwachsene · zu Hause'),
      findsOneWidget,
    );
    await takeShot(tester, 'mitspieler-liste');
    expect(find.text('Bert · 1 dabei, 4 frei'), findsOneWidget);
    expect(find.textContaining('Raummiete'), findsNothing);
    _plugin.stop(host);
  });

  test('Zwei Zusagen zugleich ergeben eine Gruppe', () async {
    final host = _SlowHost()
      ..clock = DateTime.now
      ..joined = [testBoard()]
      ..membersIn[boardId] = const [
        PluginMember(user: anna, isOwn: true),
        PluginMember(user: bert),
        PluginMember(user: cem),
      ];
    final store = const PlayArea().storeOf(host);
    await settle();
    final round = (await store.offer(
      boardId,
      testRound(seats: 1),
      text: 'Runde',
    ))!;
    await settle();
    await store.invite(round, bert.id);
    await store.invite(round, cem.id);
    host
      ..signalList = [
        testSignal('ask', {'round': round.key}),
        testSignal('ask', {'round': round.key}, from: cem),
      ]
      ..changed();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(host.chatList.where((c) => c.isGroup), hasLength(1));
    expect(store.mine.single.value.taken, 1);
    _plugin.stop(host);
  });

  test('Suche und Filter: Wo, Können, Gerät', () {
    const area = PlayArea();
    final now = DateTime.now();
    final online = testRound(
      title: 'Neue Karte',
      topic: 'computer',
      place: null,
      more: const Game(
        name: 'Factorio',
        online: true,
        platform: 'PC, Steam Deck',
        levels: {Level.fresh},
      ).toData(),
    );
    final here = _round('Fußball', topic: 'sport');
    bool passes(RoundFilter filter, Round round) =>
        filter.passes(area, round, now);
    expect(passes(const RoundFilter(text: 'fussball'), here), isTrue);
    expect(passes(const RoundFilter(text: 'fussball'), online), isFalse);
    expect(passes(const RoundFilter(own: {'online'}), online), isTrue);
    expect(passes(const RoundFilter(own: {'online'}), here), isFalse);
    expect(passes(const RoundFilter(own: {'online', 'pc'}), online), isTrue);
    expect(passes(const RoundFilter(own: {'here', 'pc'}), online), isFalse);
    expect(passes(const RoundFilter(own: {'pc', 'strong'}), online), isFalse);
    expect(Device.pc.isIn('PCell'), isFalse);
    expect(area.spotLabelFor(online), 'Zugang');
    expect(area.spotLabelFor(here), 'Treffpunkt');
  });

  testWidgets('Der Server liest den Titel nicht', (tester) async {
    final host = roundHost()
      ..cardsIn[boardId] = [
        roundCardOf(_round('Skat bei Anna'), sender: anna, key: 'mine'),
      ]
      ..membersIn[boardId] = const [
        PluginMember(user: anna, isOwn: true),
        PluginMember(user: bert),
      ]
      ..signalList = [
        testSignal('ask', {'round': 'mine', 'seats': 30}),
      ];
    await showPlugin(tester, _plugin, host, section: 'mine');
    await tapKey(tester, 'accept-${bert.id}');
    expect(host.chatList.single.name, 'Spielrunde');
    expect(Round.of(host.cardsIn[boardId]!.single)!.taken, 1);
    _plugin.stop(host);
  });
}
