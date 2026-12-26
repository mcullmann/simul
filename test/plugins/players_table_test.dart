import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/rounds/rounds.dart';
import 'package:messenger/src/plugins/players/collection.dart';
import 'package:messenger/src/plugins/players/game.dart';
import 'package:messenger/src/plugins/players/lichess.dart';
import 'package:messenger/src/plugins/players/players_plugin.dart';
import 'package:messenger/src/plugins/players/shelf.dart';
import 'package:messenger/src/plugins/players/table.dart';
import 'package:messenger/src/plugins/players/table_page.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/rounds.dart';
import '../support/shots.dart';

const _plugin = PlayersPlugin();
const _group = '!g:matrix.test';

const _chat = PluginChat(
  id: _group,
  name: 'Spieleabend',
  about: {'about': 'r1', 'owner': '@bert:matrix.test'},
  isGroup: true,
  members: 3,
);

PluginCard _pick(Pick pick, {PluginUser sender = bert, Set<String>? readers}) =>
    testCard(
      pickKind,
      pick.toDraft(readers ?? {anna.id, bert.id, cem.id}).data,
      sender: sender,
      room: _group,
    );

FakePluginHost _host([List<PluginCard> cards = const []]) => roundHost()
  ..chatList = [_chat]
  ..cardsIn[_group] = [...cards]
  ..membersIn[_group] = const [
    PluginMember(user: anna, isOwn: true),
    PluginMember(user: bert, moderates: true),
    PluginMember(user: cem),
  ];

Future<void> _show(
  WidgetTester tester,
  FakePluginHost host, {
  String topic = 'board',
}) => showPlugin(
  tester,
  _plugin,
  host,
  body: TablePage(host: host, chatId: _group, topic: topic),
);

/// Älteres kommt erst, wenn [older] es sagt.
class _LateHost extends FakePluginHost {
  final older = Completer<bool>();

  @override
  Future<bool> loadOlder(String roomId) => older.future;
}

void main() {
  setUpAll(loadShotFonts);

  test('Schreibweisen eines Namens treffen sich', () {
    for (final (a, b) in const [
      ('Fußball', 'fussball'),
      ('D&D', 'Dungeons & Dragons'),
      ('DSA', 'Das Schwarze Auge'),
      ('Flügelschlag', 'Fluegelschlag'),
      ('Flügelschlag', 'Flu\u0308gelschlag'),
      ('Die Siedler von Catan', 'Catan'),
    ]) {
      expect(plainName(a), plainName(b), reason: '$a und $b');
    }
    expect(plainName('囲碁'), isNot(plainName('将棋')));
    expect(plainName('🎲'), isNot(plainName('♟')));
  });

  test('Können je Spiel geht vor', () {
    final wish = Wish(
      topics: const ['board'],
      until: soon(20),
      more: const {
        'games': ['Schach', 'Skat'],
        'level': 'fresh',
        'levels': {'Schach': 'strong', 'Go': 'solid'},
      },
    );
    expect(levelsOf(wish), {'Schach': Level.strong});
    expect(levelIn(wish, 'chess'), Level.strong);
    expect(levelIn(wish, 'Skat'), Level.fresh);
  });

  test('Auf dem Tisch steht Passendes und Gewünschtes oben', () {
    final picks = picksIn(
      [
        _pick(
          const Pick(
            brings: [OwnGame('Schach', min: 2, max: 2), OwnGame('Azul')],
            likes: ['Schach'],
          ),
        ),
        _pick(
          const Pick(
            brings: [OwnGame('Catan', min: 3, max: 4)],
            likes: ['catan'],
          ),
          sender: cem,
        ),
        // Dora ist nicht in der Gruppe.
        _pick(
          const Pick(brings: [OwnGame('Risiko')]),
          sender: const PluginUser(id: '@dora:matrix.test', name: 'Dora'),
        ),
      ],
      {anna.id, bert.id, cem.id},
    );
    expect(
      [for (final game in tableOf(picks, 3)) game.game.name],
      ['Catan', 'Azul', 'Schach'],
    );
  });

  test('Auslosen verteilt alle einmal und gleichmäßig', () {
    final people = [for (var i = 0; i < 7; i++) '@p$i:x'];
    final draw = Draw.make(people, 3, random: Random(1));
    expect(draw.teams.expand((t) => t).toSet(), people.toSet());
    expect(draw.teams.map((t) => t.length).toList()..sort(), [2, 2, 3]);
    final order = Draw.make(people, 1, random: Random(1));
    expect((order.isOrder, order.teams.single.length), (true, 7));
  });

  test('Fremde Karten werden geprüft', () {
    PluginCard card(String kind, Map<String, dynamic> data) =>
        testCard(kind, data, room: _group);
    expect(Draw.of(card(drawKind, const {'teams': 'x'})), isNull);
    expect(
      Draw.of(
        card(drawKind, const {
          'teams': [
            {
              'ids': ['@a:x'],
            },
            {
              'ids': ['@a:x'],
            },
          ],
        }),
      ),
      isNull,
      reason: 'Niemand steht in zwei Teams',
    );
    expect(Result.of(card(resultKind, const {'game': 'Go'})), isNull);
    final result = Result.of(
      card(resultKind, const {
        'game': 'Go',
        'players': ['@a:x', '@b:x'],
        'winners': ['@c:x', '@b:x'],
        'points': {'@a:x': 'viel', '@b:x': 7, '@c:x': 9},
      }),
    )!;
    expect(result.winners, {'@b:x'});
    expect(result.points, {'@b:x': 7});
    expect(
      OwnGame.of(const {'name': 'Go', 'min': 5, 'max': 2, 'minutes': -1})!
          .facts,
      ['2 bis 5 Personen'],
    );
  });

  testWidgets('Regal füllen und nach Personen eingrenzen', (tester) async {
    final host = roundHost();
    await showPlugin(tester, _plugin, host, section: 'shelf');
    for (final name in ['Catan', 'Schach']) {
      await tapKey(tester, 'shelf-new');
      await typeInto(tester, 'shelf-name', name);
      await tapKey(tester, 'shelf-save');
    }
    expect(find.text('3 bis 4 Personen · etwa 75 Min.'), findsOneWidget);
    await takeShot(tester, 'mitspieler-regal');
    await tapKey(tester, 'shelf-players-4');
    expect(find.text('Schach'), findsNothing);
    expect(await Shelf.load(host), hasLength(2));
    expect(host.cardsIn, isEmpty, reason: 'Das Regal verlässt das Gerät nicht');
    await tapKey(tester, 'shelf-Catan');
    await tapKey(tester, 'shelf-remove');
    expect((await Shelf.load(host)).single.name, 'Schach');
    _plugin.stop(host);
  });

  testWidgets('Regal in den Einstellungen kopieren und leeren', (tester) async {
    final host = roundHost();
    await Shelf.save(host, const [OwnGame('Go'), OwnGame('Catan', min: 3)]);
    await showPlugin(
      tester,
      _plugin,
      host,
      body: SingleChildScrollView(
        child: Builder(builder: (c) => _plugin.buildSettings(c, host)!),
      ),
    );
    expect(find.text('2 Spiele, nur auf diesem Gerät.'), findsOneWidget);
    await tapKey(tester, 'shelf-clear');
    await tester.tap(find.text('Leeren'));
    await tester.pumpAndSettle();
    expect(await Shelf.load(host), isEmpty);
    expect(find.text('Im Regal steht nichts.'), findsOneWidget);
    _plugin.stop(host);
  });

  testWidgets('mitbringen, wünschen, losen, Ergebnis', (tester) async {
    final host = _host([
      _pick(
        const Pick(
          brings: [
            OwnGame('Catan', min: 3, max: 4, minutes: 75),
            OwnGame('Schach', min: 2, max: 2),
          ],
          likes: ['Catan'],
        ),
      ),
    ]);
    await Shelf.save(host, const [OwnGame('Azul', min: 2, max: 4)]);
    await _show(tester, host);
    expect(find.text('Dafür: Bert'), findsOneWidget);
    expect(find.text('Passt nicht zu 3 Personen'), findsOneWidget);

    await tapKey(tester, 'like-Catan');
    expect(find.text('Dafür: Bert, Du'), findsOneWidget);
    await tapKey(tester, 'table-bring');
    await tapKey(tester, 'bring-azul');
    await typeInto(tester, 'bring-text', 'Hanabi');
    await tapKey(tester, 'bring-save');
    final own = host.cardsIn[_group]!.where((c) => c.isOwn).toList();
    expect(own, hasLength(1), reason: 'Eine Auswahl je Person');
    expect(Pick.of(own.single).brings.map((g) => g.name), ['Azul', 'Hanabi']);
    expect(Pick.of(own.single).likes, ['Catan']);

    await tapKey(tester, 'table-draw');
    await tapKey(tester, 'draw-teams-2');
    await tapKey(tester, 'draw-go');
    final draw = Draw.of(host.cardsIn[_group]!.last)!;
    expect(draw.teams.expand((t) => t).toSet(), {anna.id, bert.id, cem.id});

    await tapKey(tester, 'table-result');
    await tapKey(tester, 'result-game-Catan');
    await tapKey(tester, 'result-winner-${cem.id}');
    await typeInto(tester, 'result-points-${cem.id}', 'zehn');
    await tapKey(tester, 'form-save');
    expect(find.text('Punkte sind ganze Zahlen.'), findsWidgets);
    await typeInto(tester, 'result-points-${cem.id}', '10');
    await typeInto(tester, 'result-points-${anna.id}', '7');
    await takeShot(tester, 'mitspieler-ergebnis');
    await tapKey(tester, 'form-save');
    final result = Result.of(host.cardsIn[_group]!.last)!;
    expect(result.points, {cem.id: 10, anna.id: 7});
    expect(host.cardsIn[_group]!.last.text, isNot(contains('Du')));
    expect(find.text('Gewonnen: Cem'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
    await takeShot(tester, 'mitspieler-tisch');
  });

  testWidgets('Erst laden, dann wählen: Mitgebrachtes geht nicht verloren', (
    tester,
  ) async {
    final host = _LateHost()
      ..clock = DateTime.now
      ..chatList = [_chat]
      ..cardsIn[_group] = [
        _pick(const Pick(brings: [OwnGame('Azul')])),
      ]
      ..membersIn[_group] = const [
        PluginMember(user: anna, isOwn: true),
        PluginMember(user: bert),
      ];
    await _show(tester, host);
    final like = find.byKey(const Key('like-Azul'));
    expect(like, findsOneWidget);
    await tester.tap(like);
    await tester.pumpAndSettle();
    expect(host.cardsIn[_group], hasLength(1));
    // Jetzt kommt die eigene, ältere Auswahl nach.
    host.cardsIn[_group]!.insert(
      0,
      _pick(const Pick(brings: [OwnGame('Go')]), sender: anna),
    );
    host.older.complete(true);
    host.changed();
    await tester.pumpAndSettle();
    await tapKey(tester, 'like-Azul');
    final own = host.cardsIn[_group]!.where((c) => c.sender.id == anna.id);
    final pick = Pick.of(own.single);
    expect(pick.brings.single.name, 'Go');
    expect(pick.likes, hasLength(1));
    _plugin.stop(host);
  });

  testWidgets('Wer dazukommt, bekommt die Auswahl neu', (tester) async {
    final host = _host([
      _pick(
        const Pick(brings: [OwnGame('Azul')]),
        sender: anna,
        readers: {anna.id, bert.id},
      ),
    ]);
    final old = host.cardsIn[_group]!.single.id;
    await showPlugin(
      tester,
      _plugin,
      host,
      body: Builder(
        builder: (context) => _plugin.buildChatHeader(context, host, _chat)!,
      ),
    );
    await tester.pumpAndSettle();
    final card = host.cardsIn[_group]!.single;
    expect(card.id, isNot(old));
    expect(Pick.of(card).brings.single.name, 'Azul');
    _plugin.stop(host);
  });

  testWidgets('Karten im Gespräch', (tester) async {
    String name(String id) => id;
    final cards = [
      _pick(const Pick(brings: [OwnGame('Catan')], likes: ['Azul'])),
      for (var i = 0; i < 2; i++)
        testCard(
          drawKind,
          Draw([
            [anna.id, '@fremd:matrix.test'],
            [bert.id],
          ]).toDraft(name).data,
          id: '\$los$i',
          room: _group,
        ),
      testCard(
        resultKind,
        Result(
          game: 'Pandemie',
          players: [anna.id, bert.id],
          winners: {anna.id, bert.id},
        ).toDraft(name).data,
        room: _group,
      ),
    ];
    final host = _host(cards);
    await showPlugin(
      tester,
      _plugin,
      host,
      body: Builder(
        builder: (context) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final card in cards)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _plugin.buildCard(context, host, card),
              ),
          ],
        ),
      ),
    );
    expect(find.text('Team 1: Du, Nicht mehr dabei'), findsNWidgets(2));
    expect(find.text('Gelost von Bert · 2. Auslosung'), findsOneWidget);
    expect(find.text('Gemeinsam geschafft'), findsOneWidget);
    await takeShot(tester, 'mitspieler-karten');
  });

  testWidgets('Beim Sport ohne Spieletisch', (tester) async {
    await _show(tester, _host(), topic: 'sport');
    expect(find.text('Was spielen wir?'), findsNothing);
    expect(find.byKey(const Key('table-draw')), findsOneWidget);
  });

  for (final (name, size, brightness, scale) in const [
    ('dunkel', Size(390, 844), Brightness.dark, 1.0),
    ('breit', Size(1100, 800), Brightness.light, 1.0),
    ('gross', Size(360, 1400), Brightness.light, 2.0),
  ]) {
    testWidgets('Alles passt hinein: $name', (tester) async {
      final host = _host([
        _pick(
          const Pick(
            brings: [
              OwnGame('Terraforming Mars', min: 1, max: 5, minutes: 120),
              OwnGame('Schach', min: 2, max: 2),
            ],
            likes: ['Schach'],
          ),
        ),
      ]);
      host.cardsIn[boardId] = [
        roundCardOf(
          testRound(
            title: 'Das Schwarze Auge, neue Runde',
            topic: 'role',
            more: const Game(
              name: 'Das Schwarze Auge',
              adults: true,
              private: true,
              needsLead: true,
              length: Length.campaign,
            ).toData(),
          ),
        ),
      ];
      await Shelf.save(host, const [
        OwnGame('Terraforming Mars', min: 1, max: 5, minutes: 120),
      ]);
      Future<void> look(String what, {String? section, Widget? body}) async {
        await tester.pumpWidget(const SizedBox());
        await showPlugin(
          tester,
          _plugin,
          host,
          section: section,
          body: body,
          size: size,
          brightness: brightness,
          textScale: scale,
        );
        expect(tester.takeException(), isNull, reason: what);
        await takeShot(tester, 'mitspieler-$what-$name');
      }

      await look('liste');
      // Was vor einer Anfrage zählt, steht auch bei großer Schrift ganz da.
      final facts = find.textContaining('nur Erwachsene · zu Hause');
      await tester.dragUntilVisible(
        facts,
        find.byType(Scrollable).first,
        const Offset(0, -200),
      );
      final text = tester.renderObject<RenderParagraph>(
        find.descendant(of: facts, matching: find.byType(RichText)),
      );
      expect(text.maxLines, scale > 1.3 ? 4 : 2);
      // Die Testschrift ist viel breiter als eine echte.
      if (shotFolder != null) {
        final end = text.text.toPlainText().indexOf('zu Hause') + 8;
        final last = text.getPositionForOffset(
          text.size.bottomRight(const Offset(-1, -1)),
        );
        expect(last.offset, greaterThanOrEqualTo(end));
      }
      await tapKey(tester, 'round-@bert:matrix.test r1');
      await takeShot(tester, 'mitspieler-seite-$name');
      await look('regal', section: 'shelf');
      await look(
        'tisch',
        body: TablePage(host: host, chatId: _group, topic: 'board'),
      );
      await look('formular');
      await tapKey(tester, 'round-new');
      await takeShot(tester, 'mitspieler-formular-$name');
      _plugin.stop(host);
    });
  }

  test('Sammlung aus BoardGameGeek', () {
    final games = readCollection(
      utf8.encode(
        '\uFEFFobjectname,own,minplayers,maxplayers,playingtime,comment\r\n'
        '"Tikal, Neuauflage",1,2,4,90,"geheim, mit ""Zitat""\nzweite Zeile"\r\n'
        'Risiko,0,2,6,120,\r\n'
        'Go,1,2,2,0,\r\n',
      ),
    );
    expect(games.map((g) => g.name), ['Go', 'Tikal, Neuauflage']);
    expect(games.last.facts, ['2 bis 4 Personen', 'etwa 90 Min.']);
    expect(games.first.minutes, isNull);
    expect(
      () => readCollection(utf8.encode('a,b\n1,2')),
      throwsA(isA<PluginException>()),
    );
  });

  testWidgets('Datei einlesen lässt Vorhandenes stehen', (tester) async {
    final host = roundHost()
      ..file = PluginFile(
        'collection.csv',
        utf8.encode('objectname,own,maxplayers\nCatan,1,6\nAzul,1,4\n'),
      );
    await Shelf.save(host, const [OwnGame('Catan', max: 4)]);
    await showPlugin(tester, _plugin, host, section: 'shelf');
    await tapKey(tester, 'shelf-import');
    expect((await Shelf.load(host)).map((g) => (g.name, g.max)), [
      ('Azul', 4),
      ('Catan', 4),
    ]);
    _plugin.stop(host);
  });

  test('Nur Adressen, die zur Partie führen', () {
    String? link(String url) => gameLink({'id': 'abcdEF12', 'url': url});
    expect(
      link('https://lichess.org/abcdEF12'),
      'https://lichess.org/abcdEF12',
    );
    for (final url in [
      'http://lichess.org/abcdEF12',
      'https://lichess.org@boese.example/abcdEF12',
      'https://boese.example/abcdEF12',
      'https://lichess.org.boese.example/abcdEF12',
      'https://lichess.org:8443/abcdEF12',
      'https://lichess.org/anderes',
      'https://lichess.org/abcdEF12?weiter=boese.example',
      'https:/abcdEF12',
      'javascript:alert(1)',
    ]) {
      expect(link(url), isNull, reason: url);
    }
    expect(gameLink(const ['x']), isNull);
  });

  testWidgets('Schachpartie auf Lichess', (tester) async {
    final host =
        _host([
            _pick(const Pick(brings: [OwnGame('Schach', min: 2, max: 2)])),
          ])
          ..connects = const PluginService(
            id: 's1',
            kind: ServiceKind.lichess,
            name: 'Lichess',
            canWrite: true,
          )
          ..answer = (_) async => ServiceAnswer(
            200,
            Uint8List.fromList(
              utf8.encode(
                '{"id":"abcdEF12","url":"https://lichess.org/abcdEF12"}',
              ),
            ),
          );
    await _show(tester, host);
    await tapKey(tester, 'table-chess');
    await takeScreen(tester, 'mitspieler-schach');
    expect(host.requests, isEmpty, reason: 'Nichts ohne Tippen');
    await tapKey(tester, 'connect-lichess');
    expect(host.requests, isEmpty);
    await tapKey(tester, 'clock-days');
    await tapKey(tester, 'chess-go');
    final request = host.requests.single.$2;
    expect(utf8.decode(request.body!), 'rated=false&days=3');
    expect(host.sentTexts.single.$1, _group);
    expect(host.sentTexts.single.$2, endsWith('https://lichess.org/abcdEF12'));
  });
}
