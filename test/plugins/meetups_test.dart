import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/rounds/rounds.dart';
import 'package:messenger/src/plugins/meetups/area.dart';
import 'package:messenger/src/plugins/meetups/meetups_plugin.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/rounds.dart';
import '../support/shots.dart';

const _plugin = MeetupsPlugin();

/// Kurz vor Mitternacht, noch heute.
DateTime _tonight() => soon(0, 23).add(const Duration(minutes: 59));

FakePluginHost _host() => roundHost()
  ..cardsIn[boardId] = [
    roundCardOf(
      testRound(
        text: 'Wir kochen drei Gänge aus Ligurien. Bringt ein Messer mit.',
        taken: 2,
        more: const MeetupInfo(cost: Cost.shared, private: true).toData(),
      ),
      images: const [PluginImage('kochen')],
    ),
    roundCardOf(
      testRound(
        title: 'Runde um den Süntel',
        topic: 'walk',
        start: soon(4, 10),
        more: const MeetupInfo(cost: Cost.free).toData(),
      ),
      sender: cem,
      key: 'r2',
    ),
    testCard(
      wishKind,
      Wish(
        topics: const ['walk', 'culture'],
        until: soon(20),
        text: 'Neu in Hameln, freue mich auf alles draußen.',
        times: const {DayPart.weekend},
        place: hameln,
      ).toData(),
      sender: cem,
      key: 'w1',
    ),
  ];

void main() {
  setUpAll(loadShotFonts);

  testWidgets('finden, ansehen, anfragen', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host);
    expect(find.text('Zusammen kochen'), findsOneWidget);
    expect(find.text('Bert · 3 dabei, 2 frei'), findsOneWidget);
    await takeShot(tester, 'treffen');
    await tapKey(tester, 'round-@bert:matrix.test r1');
    await takeShot(tester, 'treffen-seite');
    await tapKey(tester, 'round-ask');
    expect(find.byKey(const Key('advice-private')), findsOneWidget);
    await typeInto(tester, 'ask-note', 'Ich koche gern');
    await tapKey(tester, 'ask-send');
    expect(host.sentSignals.single.$2, 'ask');
    expect(find.text('Anfrage zurückziehen'), findsOneWidget);
    _plugin.stop(host);
  });

  testWidgets('Tage und Themen stehen über der Liste', (tester) async {
    final host = _host();
    host.cardsIn[boardId]!.add(
      roundCardOf(testRound(title: 'Tee', topic: 'talk', start: _tonight())),
    );
    await showPlugin(tester, _plugin, host);
    expect(find.byKey(const Key('quick-culture')), findsNothing);
    await tapKey(tester, 'quick-today');
    expect(find.text('Tee'), findsOneWidget);
    expect(find.text('Runde um den Süntel'), findsNothing);
    await tapKey(tester, 'quick-walk');
    expect(find.text('Alles zeigen'), findsOneWidget);
    await tester.tap(find.text('Alles zeigen'));
    await tester.pumpAndSettle();
    expect(find.text('Runde um den Süntel'), findsOneWidget);
    _plugin.stop(host);
  });

  testWidgets('voll: auf die Warteliste', (tester) async {
    final host = roundHost()
      ..cardsIn[boardId] = [roundCardOf(testRound(seats: 2, taken: 2))];
    await showPlugin(tester, _plugin, host);
    expect(find.text('Bert · 3 dabei, voll'), findsOneWidget);
    await tapKey(tester, 'round-@bert:matrix.test r1');
    expect(find.text('Auf die Warteliste'), findsOneWidget);
    await tapKey(tester, 'round-ask');
    await tapKey(tester, 'ask-send');
    expect(find.text('Auf der Warteliste'), findsOneWidget);
    _plugin.stop(host);
  });

  testWidgets('weist auf Überschneidungen hin', (tester) async {
    final host = _host();
    host.cardsIn[boardId]!.add(
      roundCardOf(
        testRound(title: 'Museumsnacht', start: soon(2, 20)),
        sender: anna,
        key: 'mine',
      ),
    );
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'round-@bert:matrix.test r1');
    expect(find.byKey(const Key('round-clash')), findsOneWidget);
    expect(find.textContaining('Museumsnacht'), findsOneWidget);
    _plugin.stop(host);
  });

  testWidgets('eingrenzen', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'round-filter');
    await takeShot(tester, 'treffen-eingrenzen');
    await tapKey(tester, 'filter-walk');
    await tapKey(tester, 'filter-ok');
    expect(find.text('Zusammen kochen'), findsNothing);
    expect(find.text('Runde um den Süntel'), findsOneWidget);
    _plugin.stop(host);
  });

  testWidgets('anbieten', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'round-new');
    await tapKey(tester, 'form-save');
    expect(host.cardsIn[boardId], hasLength(3), reason: 'Es fehlt noch etwas');
    await typeInto(tester, 'round-title', 'Lesekreis');
    await tapKey(tester, 'round-learn');
    await tapKey(tester, 'when-day');
    final day = soon(1);
    if (find
        .byKey(Key('day-${day.year}-${day.month}-${day.day}'))
        .evaluate()
        .isEmpty) {
      await tapKey(tester, 'month-next');
    }
    await tapKey(tester, 'day-${day.year}-${day.month}-${day.day}');
    await tapKey(tester, 'when-time');
    await tapKey(tester, 'time-19');
    await typeInto(tester, 'kit-place', '31785');
    await tester.tap(find.text('31785 Hameln').last);
    await tester.pumpAndSettle();
    await typeInto(tester, 'round-spot', 'Café am Markt');
    await takeShot(tester, 'treffen-anbieten');
    await tapKey(tester, 'form-more');
    await tapKey(tester, 'when-end');
    await tapKey(tester, 'time-20');
    await tapKey(tester, 'round-least');
    await takeShot(tester, 'treffen-mehr');
    await tapKey(tester, 'form-save');
    final round = Round.of(host.cardsIn[boardId]!.last)!;
    expect(round.title, 'Lesekreis');
    expect(round.start, soon(1));
    expect((round.lasts, round.least), (60, 3));
    expect('${host.cardsIn[boardId]!.last.data}', isNot(contains('Café')));
    _plugin.stop(host);
  });

  testWidgets('Anfragen entscheiden und einladen', (tester) async {
    final host = _host();
    host.cardsIn[boardId]!.add(
      roundCardOf(
        testRound(title: 'Museumsnacht', topic: 'culture', start: soon(3, 12)),
        sender: anna,
        key: 'mine',
      ),
    );
    host.signalList = [
      testSignal('ask', {'round': 'mine', 'note': 'Darf ich mit?'}),
    ];
    await showPlugin(tester, _plugin, host, section: 'mine');
    expect(find.text('Darf ich mit?'), findsOneWidget);
    await takeShot(tester, 'treffen-meine');
    await tapKey(tester, 'accept-${bert.id}');
    expect(host.chatList.single.name, 'Treffen');
    await tapKey(tester, 'round-${anna.id} mine');
    await takeShot(tester, 'treffen-eigenes');
    _plugin.stop(host);
  });

  testWidgets('Gesuche', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host, section: 'wishes');
    await takeShot(tester, 'treffen-gesuche');
    await tapKey(tester, 'wish-new');
    await tapKey(tester, 'wish-food');
    await tapKey(tester, 'form-save');
    expect(Wish.of(host.cardsIn[boardId]!.last)!.topics, ['food']);
    // Das passende Treffen steht darunter.
    expect(find.text('Zusammen kochen'), findsOneWidget);
    _plugin.stop(host);
  });

  group('In der Gruppe', () {
    const chat = PluginChat(
      id: '!g:matrix.test',
      name: 'Zusammen kochen',
      about: {'about': 'r1', 'owner': '@bert:matrix.test'},
      founder: '@bert:matrix.test',
      isGroup: true,
      members: 3,
    );

    Future<FakePluginHost> show(
      WidgetTester tester,
      DateTime start, {
      DateTime? was,
    }) async {
      final round = testRound(start: start);
      final draft = Meet.from(
        'r1',
        round,
        spot: 'Lindenstraße 5, bei Bert klingeln',
        was: was == null ? null : Slot(was),
        ask: {if (was != null) anna.id},
        isMove: was != null,
      ).toDraft(DateTime.now());
      final host = roundHost()
        ..chatList = [chat]
        ..cardsIn[boardId] = [roundCardOf(round)]
        ..membersIn[chat.id] = const [
          PluginMember(user: anna, isOwn: true),
          PluginMember(user: bert, moderates: true),
          PluginMember(user: cem),
        ];
      host.cardsIn[chat.id] = [
        testCard(meetKind, draft.data, key: 'r1', room: chat.id),
        testCard(stayKind, const {}, sender: cem, room: chat.id),
      ];
      await showPlugin(
        tester,
        _plugin,
        host,
        body: Builder(
          builder: (context) => Column(
            children: [
              _plugin.buildChatHeader(context, host, chat)!,
              for (final card in host.cardsIn[chat.id]!)
                _plugin.buildCard(context, host, card)!,
            ],
          ),
        ),
      );
      return host;
    }

    testWidgets('steht oben, wann und wo', (tester) async {
      final host = await show(tester, soon());
      expect(find.text('Lindenstraße 5, bei Bert klingeln'), findsWidgets);
      expect(find.byKey(const Key('stay-ask')), findsNothing);
      await takeShot(tester, 'treffen-gruppe');
      _plugin.stop(host);
    });

    testWidgets('fragt am Vortag, ob man kommt', (tester) async {
      final host = await show(tester, soon(1));
      expect(find.text('Dabei: Bert · Offen: du, Cem'), findsOneWidget);
      await takeShot(tester, 'treffen-vortag');
      await tapKey(tester, 'coming-yes');
      expect(find.text('Dabei: du, Bert · Offen: Cem'), findsOneWidget);
      expect(find.byKey(const Key('coming-yes')), findsNothing);
      await tapKey(tester, 'round-header');
      expect(find.byKey(Key('coming-${cem.id}')), findsOneWidget);
      expect(find.byKey(Key('exclude-${cem.id}')), findsNothing);
      await takeShot(tester, 'treffen-dabei');
      _plugin.stop(host);
    });

    testWidgets('verlegt: fragt sofort, nennt alt und neu', (tester) async {
      final host = await show(tester, soon(9), was: soon(8));
      expect(find.text('Verlegt'), findsOneWidget);
      expect(find.byKey(const Key('coming-moved')), findsOneWidget);
      await takeShot(tester, 'treffen-verlegt');
      await tapKey(tester, 'coming-yes');
      expect(find.byKey(const Key('coming-moved')), findsNothing);
      final card = host.cardsIn[chat.id]!.last;
      expect(Arrival.of(card)!.start, soon(9));
      _plugin.stop(host);
    });

    testWidgets('Kalender: der Treffpunkt nur auf Wunsch', (tester) async {
      final host = await show(tester, soon());
      await tapKey(tester, 'round-header');
      await takeShot(tester, 'treffen-dabei-seite');
      await tapKey(tester, 'round-calendar');
      await takeScreen(tester, 'treffen-kalender');
      await tapKey(tester, 'calendar-save');
      String file(int i) => utf8.decode(host.savedFiles[i].$2);
      expect(host.savedFiles.single.$1, 'Treffen.ics');
      expect(file(0), isNot(contains('Linden')));
      await tapKey(tester, 'round-calendar');
      await tapKey(tester, 'calendar-spot');
      await tapKey(tester, 'calendar-save');
      expect(file(1), contains('Lindenstraße 5'));
      host.canSaveFile = false;
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapKey(tester, 'round-header');
      expect(find.byKey(const Key('round-calendar')), findsNothing);
      _plugin.stop(host);
    });

    testWidgets('Karte: vorher ist zu sehen, was hingeht', (tester) async {
      final host = await show(tester, soon());
      await tapKey(tester, 'round-header');
      await tapKey(tester, 'round-map');
      expect(host.openedMaps, isEmpty);
      await tester.enterText(
        find.byType(TextField).last,
        'Lindenstraße 5, 31785 Hameln',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Karte öffnen'));
      await tester.pumpAndSettle();
      expect(host.openedMaps, ['Lindenstraße 5, 31785 Hameln']);
      _plugin.stop(host);
    });

    testWidgets('absagen gibt den Platz frei', (tester) async {
      final host = await show(tester, soon(1));
      await tapKey(tester, 'coming-no');
      await tapKey(tester, 'kit-confirm');
      expect(host.chatList, isEmpty);
      expect(host.sentSignals.single.$2, 'out');
      _plugin.stop(host);
    });

    testWidgets('kurz vorher: bin da oder komme später', (tester) async {
      final host = await show(
        tester,
        DateTime.now().add(const Duration(minutes: 30)),
      );
      await takeShot(tester, 'treffen-gleich');
      await tapKey(tester, 'coming-late');
      await tapKey(tester, 'late-20');
      expect(find.textContaining('Später: du'), findsOneWidget);
      await tapKey(tester, 'coming-here');
      expect(find.textContaining('Da: du'), findsOneWidget);
      expect(find.byKey(const Key('coming-late')), findsNothing);
      _plugin.stop(host);
    });

    testWidgets('fragt danach, ob sie bestehen bleibt', (tester) async {
      // Gestern um 19 Uhr wäre kurz nach Mitternacht noch nicht vorbei.
      final host = await show(tester, soon(-2));
      expect(find.byKey(const Key('stay-ask')), findsOneWidget);
      await takeShot(tester, 'treffen-danach');
      await tapKey(tester, 'stay-yes');
      expect(find.textContaining('Offen: Bert'), findsOneWidget);
      host.addCard(testCard(stayKind, const {}, room: chat.id));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stay-open')), findsNothing);
      _plugin.stop(host);
    });
  });

  // Ein Überlauf ließe diese Tests scheitern.
  for (final (name, size, brightness, scale) in const [
    ('dunkel', Size(390, 844), Brightness.dark, 1.0),
    ('breit', Size(1100, 800), Brightness.light, 1.0),
    ('schmal', Size(340, 700), Brightness.light, 1.0),
    ('gross', Size(390, 844), Brightness.light, 2.0),
  ]) {
    testWidgets('Aussehen: $name', (tester) async {
      final host = _host();
      host.cardsIn[boardId]!.add(
        roundCardOf(
          testRound(title: 'Museumsnacht', topic: 'culture', taken: 1),
          sender: anna,
          key: 'mine',
        ),
      );
      host.signalList = [
        testSignal('ask', {'round': 'mine', 'note': 'Darf ich mit?'}),
      ];
      Future<void> show([String? section]) => showPlugin(
        tester,
        _plugin,
        host,
        section: section,
        size: size,
        brightness: brightness,
        textScale: scale,
      );
      await show();
      await takeShot(tester, 'treffen-$name');
      await tapKey(tester, 'round-@bert:matrix.test r1');
      await takeShot(tester, 'treffen-seite-$name');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapKey(tester, 'round-new');
      await takeShot(tester, 'treffen-anbieten-$name');
      await tapKey(tester, 'form-more');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapKey(tester, 'round-${anna.id} mine');
      await takeShot(tester, 'treffen-eigenes-$name');
      _plugin.stop(host);
    });
  }
}
