import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugin/kit/rounds/rounds.dart';
import 'package:messenger/src/plugins/rides/area.dart';
import 'package:messenger/src/plugins/rides/parts.dart';
import 'package:messenger/src/plugins/rides/ride.dart';
import 'package:messenger/src/plugins/rides/rides_plugin.dart';
import 'package:messenger/src/plugins/rides/routing.dart';
import 'package:messenger/src/plugins/rides/store.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/rounds.dart';
import '../support/shots.dart';

const _plugin = RidesPlugin();

/// Liegt etwa auf halbem Weg zwischen Hameln und Hannover.
const _springe = PluginPlace(
  postcode: '31832',
  name: 'Springe',
  country: 'DE',
  lat: 52.21,
  lon: 9.55,
);

Round _ride({
  PluginPlace from = hameln,
  PluginPlace to = hannover,
  int cents = 390,
  Set<int> days = const {},
  DateTime? start,
  int? back = 23 * 60,
  List<PluginPlace> via = const [],
  int seats = 3,
  int taken = 0,
  int detour = 10,
  Set<RideExtra> extras = const {},
  Set<DateTime> off = const {},
  int? km,
}) => Ride.read(
  testRound(
    title: '${from.name} nach ${to.name}',
    topic: days.isEmpty ? 'event' : 'commute',
    start: start,
    seats: seats,
    taken: taken,
    days: days,
    place: from,
    more: Ride(
      to: to,
      via: via,
      cents: cents,
      back: back,
      detour: detour,
      extras: extras,
      km: km,
    ).toData(),
  ),
)!.copyWith(off: off);

Wish _wish(PluginPlace from, PluginPlace to, {DateTime? day, Set<int>? days}) =>
    Wish(
      topics: const ['event'],
      until: soon(10),
      place: from,
      radius: 1000,
      more: RideWish(to: to, day: day, days: days ?? const {}).toData(),
    );

Future<void> _pick(
  WidgetTester tester,
  String field,
  String query,
  String place,
) async {
  await typeInto(tester, field, query);
  await tester.tap(find.text(place).last);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadShotFonts);

  test('Umweg, Einstieg und Anteil', () {
    const leg = Leg([hameln, hannover], 19 * 60);
    expect(lengthOf(leg.route), closeTo(51, 6));
    expect(fitOn(leg, hameln, hannover).detour, closeTo(0, .1));
    expect(fitOn(leg, hameln, hannover).share, 1);
    final half = fitOn(leg, _springe, hannover);
    expect(half.detour, lessThan(3));
    expect(half.pickup, inInclusiveRange(19 * 60 + 20, 19 * 60 + 45));
    expect(half.dropoff, greaterThan(half.pickup));
    expect(half.share, closeTo(.5, .12));
    // Entgegen der Fahrtrichtung muss der Fahrer zurück.
    expect(fitOn(leg, hannover, hameln).detour, greaterThan(90));
    expect(fitOn(leg, munich, hannover).detour, greaterThan(500));
  });

  test('Geschätzte Zeiten und Beträge', () {
    expect(minutesFor(51), closeTo(57, 3));
    expect(showDuration(57), '55 Min.');
    expect(showDuration(418), '7 Std.');
    expect(showAbout(19 * 60 + 57), 'etwa 19:55');
    expect(showAbout(24 * 60 + 11), 'etwa 0:10 am Tag danach');
    expect(partOf(400, .52), 200);
    expect(partOf(400, .95), 400);
  });

  test('Eine Rückfahrt zählt in Gegenrichtung', () {
    RideSearch search({int? after}) =>
        RideSearch(from: hannover, to: hameln, after: after);
    final now = DateTime.now();
    final fit = search().match(_ride(), now).fit!;
    expect(fit.leg.isBack, isTrue);
    expect(fit.pickup, 23 * 60);
    expect(search().match(_ride(back: null), now).shown, isFalse);
    expect(search(after: 23 * 60 + 5).match(_ride(), now).shown, isFalse);
  });

  test('Die Suche achtet auf Uhrzeit, Plätze und ausfallende Tage', () {
    final now = DateTime.now();
    bool shown(RideSearch search, Round round) =>
        search.match(round, now).shown;
    const route = RideSearch(from: hameln, to: hannover);
    expect(shown(route, _ride()), isTrue);
    expect(shown(const RideSearch(seats: 3), _ride(taken: 1)), isFalse);
    expect(shown(RideSearch(day: soon(3)), _ride()), isFalse);
    expect(shown(const RideSearch(after: 20 * 60), _ride(back: null)), isFalse);
    final day = soon(3);
    final work = _ride(days: {day.weekday});
    expect(shown(RideSearch(day: day), work), isTrue);
    final skips = _ride(days: {day.weekday}, off: {dayOf(day)});
    expect(shown(RideSearch(day: day), skips), isFalse);
    expect(
      shown(RideSearch(from: hameln, to: hannover, day: day), skips),
      isFalse,
    );
  });

  test('Fremde Angaben werden geprüft', () {
    final data = _ride().toData();
    Ride? read(Map<String, dynamic> more) =>
        Ride.of(Round.of(testCard(roundKind, {...data, 'more': more}))!);
    final to = placeToData(hannover);
    expect(read({}), isNull);
    final ride = read({
      'to': to,
      'extras': ['smokeFree', 'x', 7],
      'cents': -5,
      'back': 99999,
      'detour': 'viel',
    })!;
    expect(ride.extras, {RideExtra.smokeFree});
    final off = Round.of(
      testCard(roundKind, {
        ..._ride(days: {1}).toData(),
        'off': ['2027-01-04', '../../etc', '2027-1-4', '2027-02-31', 9],
      }),
    )!.off;
    expect(off, {DateTime(2027, 1, 4)});
    expect((ride.cents, ride.back, ride.detour), (0, null, 10));
    expect(RideAsk.of(const {'from': 'x', 'to': 3}), isNull);
    expect(
      RideAsk.of({
        'from': to,
        'to': to,
        'way': 'weg',
        'days': ['1', '9', 'x'],
      })!.days,
      {1},
    );
  });

  test('Tag und Strecke entscheiden, ob ein Gesuch passt', () {
    final once = _ride();
    expect(rideFits(once, _wish(_springe, hannover, day: soon())), isTrue);
    expect(rideFits(once, _wish(_springe, hannover, day: soon(3))), isFalse);
    expect(rideFits(once, _wish(munich, hannover, day: soon())), isFalse);
    final work = _ride(days: {1, 2});
    expect(rideFits(work, _wish(hameln, hannover, days: {2, 5})), isTrue);
    expect(rideFits(work, _wish(hameln, hannover, days: {6})), isFalse);
  });

  test('Beteiligung bleibt unter der Grenze für private Fahrten', () {
    expect(maxCents(50, 3), 500);
    expect(showCents(450), '4,50 €');
    expect(showCents(500), '5 €');
  });

  test('Die Grenze zählt nach Luftlinie oder nach der Angabe des Fahrers', () {
    final air = airOf(const [hameln, hannover]);
    Ride ride({int? km, int cents = 0}) =>
        Ride.of(_ride(km: km, cents: cents))!;
    int limit(int? km) => ride(km: km).limit(_ride(km: km));
    expect(limit(null) * 3, lessThanOrEqualTo(air * centsPerKm));
    expect(limit(48), 480);
    // Eine erfundene Länge hebt die Grenze nicht an.
    expect(limit(900), limit(null));
    expect(ride(km: 900).km, isNull);
    expect(Ride.of(_ride(cents: 390))!.isTooDear(_ride()), isFalse);
    expect(Ride.of(_ride(cents: 50000))!.isTooDear(_ride()), isTrue);
  });

  test('Titel und Ende folgen aus der Strecke', () {
    Round read(Round round) => Ride.read(round)!;
    final lie = read(_ride(to: munich).copyWith(title: 'Hameln nach Hannover'));
    expect(lie.title, 'Hameln nach München');
    final start = soon(2, 8);
    final meet = Meet.of(
      testCard(
        meetKind,
        Meet.from('r1', _ride(start: start, back: 23 * 60)).toDraft(start).data,
      ),
    )!;
    DateTime at(int hours) => start.add(Duration(hours: hours));
    expect(meet.isOver(at(15)), isFalse);
    expect(meet.isOver(at(19)), isTrue);
    expect(meet.when(start), startsWith('heute, 8:00 bis etwa'));
  });

  test('Eine Rückfahrt nach Mitternacht gehört zu beiden Tagen', () {
    final round = _ride(back: 60);
    final leg = Ride.of(round)!.legs(round).last;
    expect(leg.start, 25 * 60);
    expect(Ride.backDay(19 * 60, 60), 'in der Nacht danach');
    expect(Ride.backDay(19 * 60, 15 * 60), 'am Tag danach');
    bool shown(int day, {int? after}) => RideSearch(
      from: hannover,
      to: hameln,
      day: dayOf(soon(day)),
      after: after,
    ).match(round, DateTime.now()).shown;
    expect(shown(2), isTrue);
    expect(shown(2, after: 23 * 60), isTrue);
    expect(shown(3), isTrue);
    expect(shown(3, after: 2 * 60), isFalse);
    expect(shown(4), isFalse);
  });

  test('Nur an bestimmten Wochen des Monats', () {
    final all = _ride(days: {1}).toData()..['weeks'] = [1];
    final round = Ride.read(Round.of(testCard(roundKind, all))!)!;
    final now = DateTime.now();
    final day = dayOf(round.next(now));
    expect(day.day, lessThanOrEqualTo(7));
    expect(Ride.days(round, now).first, day);
    bool shown(DateTime day) => RideSearch(day: day).match(round, now).shown;
    expect(shown(day), isTrue);
    expect(shown(addDays(day, 7)), isFalse);
  });

  test('Plätze zählen je Richtung und Wochentag', () {
    final once = _ride().copyWith(used: {'out': 3, 'back': 1});
    final ride = Ride.of(once)!;
    expect(ride.seats(once), 'hin voll, zurück 2 frei');
    bool found(PluginPlace from, PluginPlace to) =>
        RideSearch(from: from, to: to).match(once, DateTime.now()).shown;
    expect(found(hameln, hannover), isFalse);
    expect(found(hannover, hameln), isTrue);
    final work = _ride(days: {1, 2}, back: null).copyWith(used: {'out1': 3});
    expect(Ride.of(work)!.seats(work), '0 bis 3 Plätze frei, je nach Tag');
    final leg = Ride.of(work)!.legs(work).single;
    DateTime next(int weekday) => Ride.days(
      work,
      DateTime.now(),
    ).firstWhere((day) => day.weekday == weekday);
    expect(Ride.of(work)!.freeOn(work, leg, day: next(1)), 0);
    expect(Ride.of(work)!.freeOn(work, leg, day: next(2)), 3);
  });

  test('Antworten eines Routendienstes', () {
    expect(
      readRoad({
        'routes': [
          {'distance': 47890.4, 'duration': 2705},
        ],
      }),
      (km: 47, minutes: 46),
    );
    expect(
      readRoad({
        'trip': {
          'summary': {'length': 48.2, 'time': 2700.5},
        },
      }),
      (km: 48, minutes: 46),
    );
    for (final json in [
      null,
      'x',
      {'routes': <Object>[]},
      {
        'routes': [
          {'distance': -5, 'duration': 10},
        ],
      },
      {
        'trip': {
          'summary': {'length': 1e12, 'time': 5},
        },
      },
    ]) {
      expect(readRoad(json), isNull, reason: '$json');
    }
  });

  FakePluginHost fair() => roundHost(board: testBoard(name: 'Sommerfest 2027'))
    ..cardsIn[boardId] = [
      roundCardOf(
        _ride(via: const [_springe], extras: const {RideExtra.smokeFree}),
      ),
      roundCardOf(
        _ride(from: hannover, to: munich, cents: 0, back: null),
        sender: cem,
        key: 'r2',
      ),
      roundCardOf(
        _ride(days: {1, 2, 3, 4, 5}, cents: 200, start: soon(1, 7), back: 1020),
        sender: cem,
        key: 'r3',
      ),
    ];

  testWidgets('suchen nach Strecke, anfragen mit Ein- und Ausstieg', (
    tester,
  ) async {
    final host = fair();
    host.knownPlaces = [...host.knownPlaces, _springe];
    await showPlugin(tester, _plugin, host);
    await takeShot(tester, 'mitfahren');
    expect(find.text('München'), findsOneWidget);
    await _pick(tester, 'ride-from', '31832', '31832 Springe');
    await _pick(tester, 'ride-to', '30159', '30159 Hannover');
    expect(find.text('München'), findsNothing);
    expect(find.text('2 passende Fahrten'), findsOneWidget);
    expect(find.textContaining('liegt auf dem Weg'), findsWidgets);
    expect(find.text('anteilig'), findsWidgets);
    await takeShot(tester, 'mitfahren-treffer');
    await tapKey(tester, 'round-@bert:matrix.test r1');
    expect(find.text('Rückfahrt am selben Tag'), findsOneWidget);
    await takeShot(tester, 'mitfahren-seite');
    await tester.dragUntilVisible(
      find.text('Rauchfrei'),
      find.byType(ListView).last,
      const Offset(0, -200),
    );
    await tapKey(tester, 'round-ask');
    await tapKey(tester, 'way-both');
    await takeScreen(tester, 'mitfahren-anfragen');
    await tapKey(tester, 'ask-seats-2');
    await tapKey(tester, 'ask-send');
    final (_, _, sent) = host.sentSignals.single;
    expect(sent['seats'], 2);
    final ask = RideAsk.of(sent['more'] as Map)!;
    expect(
      (ask.from.name, ask.to.name, ask.way),
      ('Springe', 'Hannover', Way.both),
    );
    _plugin.stop(host);
  });

  testWidgets('schmal, große Schrift und dunkel', (tester) async {
    final host = fair();
    await showPlugin(
      tester,
      _plugin,
      host,
      size: const Size(340, 900),
      brightness: Brightness.dark,
      textScale: 2,
    );
    await _pick(tester, 'ride-from', '31785', '31785 Hameln');
    await _pick(tester, 'ride-to', '30159', '30159 Hannover');
    await tapKey(tester, 'round-@bert:matrix.test r1');
    await takeShot(tester, 'mitfahren-gross');
    await tapKey(tester, 'round-ask');
    await takeScreen(tester, 'mitfahren-gross-anfragen');
    expect(tester.takeException(), isNull);
    _plugin.stop(host);
  });

  testWidgets('breites Fenster', (tester) async {
    final host = fair();
    await showPlugin(tester, _plugin, host, size: const Size(1200, 860));
    await _pick(tester, 'ride-from', '31785', '31785 Hameln');
    await _pick(tester, 'ride-to', '30159', '30159 Hannover');
    await takeShot(tester, 'mitfahren-breit');
    _plugin.stop(host);
  });

  testWidgets('tauschen findet die Rückfahrt', (tester) async {
    final host = fair();
    await showPlugin(tester, _plugin, host);
    await _pick(tester, 'ride-from', '30159', '30159 Hannover');
    await _pick(tester, 'ride-to', '31785', '31785 Hameln');
    await tapKey(tester, 'sort-price');
    final prices = tester
        .widgetList<RidePrice>(find.byType(RidePrice))
        .map((p) => p.ride.cents);
    expect(prices, [200, 390]);
    await tapKey(tester, 'ride-swap');
    expect(const RideArea().ridesOf(host).search.from!.name, 'Hameln');
    await tapKey(tester, 'ride-swap');
    await tapKey(tester, 'round-@bert:matrix.test r1');
    await tapKey(tester, 'round-ask');
    await tapKey(tester, 'ask-send');
    final ask = RideAsk.of(host.sentSignals.single.$3['more'] as Map)!;
    expect((ask.from.name, ask.way), ('Hannover', Way.back));
    _plugin.stop(host);
  });

  testWidgets('gemerkte Suche meldet nur Neues und bleibt auf dem Gerät', (
    tester,
  ) async {
    final host = fair();
    await showPlugin(tester, _plugin, host);
    await _pick(tester, 'ride-from', '31785', '31785 Hameln');
    await _pick(tester, 'ride-to', '30159', '30159 Hannover');
    await tapKey(tester, 'alert-add');
    expect(host.notes, isEmpty);
    expect(host.sentSignals, isEmpty);
    expect(host.cardsIn[boardId], hasLength(3));
    host.addCard(roundCardOf(_ride(), sender: cem, key: 'r9'));
    await tester.pumpAndSettle();
    host.changed();
    await tester.pumpAndSettle();
    expect(host.notes, hasLength(1));
    expect(host.notes.single, startsWith('Neue Fahrt: Hameln nach Hannover'));
    _plugin.stop(host);
    // Nach einem Neustart ist sie noch da und meldet nichts doppelt.
    final again = RideStore(host);
    await tester.pumpAndSettle();
    expect(again.alerts.single.search.route, 'Hameln nach Hannover');
    expect(host.notes, hasLength(1));
    again.dispose();
  });

  testWidgets('Pendeltag fällt aus und steht in der Gruppe', (tester) async {
    final host = roundHost()
      ..cardsIn[boardId] = [
        roundCardOf(
          _ride(days: {1, 2, 3, 4, 5}, start: soon(1, 7), back: 1020),
          sender: anna,
        ),
      ]
      ..signalList = [
        testSignal('ask', {
          'round': 'r1',
          'note': 'Ich stehe an der Bushaltestelle.',
          'seats': 2,
          'more': const RideAsk(
            from: _springe,
            to: hannover,
            way: Way.both,
            days: {1, 3},
          ).toData(),
        }),
      ];
    final store = const RideArea().ridesOf(host);
    await showPlugin(tester, _plugin, host, section: 'mine');
    expect(find.textContaining('31832 Springe nach'), findsOneWidget);
    expect(find.textContaining('Mo, Mi'), findsOneWidget);
    await takeShot(tester, 'mitfahren-anfrage');
    await tapKey(tester, 'accept-@bert:matrix.test');
    // Der Server liest den Namen der Gruppe, deshalb keine Orte darin.
    final group = host.chatList.single;
    expect(group.name, 'Fahrt');
    host
      ..membersIn[group.id] = const [
        PluginMember(user: anna, isOwn: true),
        PluginMember(user: bert),
      ]
      ..changed();
    await tester.pumpAndSettle();
    await tapKey(tester, 'round-@anna:matrix.test r1');
    final day = Ride.days(store.mine.single.value, store.now).first;
    await tester.dragUntilVisible(
      find.byKey(Key('off-${day.month}-${day.day}')),
      find.byType(ListView).last,
      const Offset(0, -200),
    );
    await tapKey(tester, 'off-${day.month}-${day.day}');
    await tapKey(tester, 'kit-confirm');
    expect(store.mine.single.value.off, {day});
    expect(host.cardsIn[group.id]!.single.text, contains('Fällt aus: '));
    await takeShot(tester, 'mitfahren-eigene');
    expect(find.textContaining('Bert, 2 Personen'), findsOneWidget);
    expect(find.textContaining('Bushaltestelle'), findsOneWidget);
    await tapKey(tester, 'off-${day.month}-${day.day}');
    expect(store.mine.single.value.off, isEmpty);
    _plugin.stop(host);
  });

  testWidgets('Angaben für Vertraute', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    final host = roundHost();
    const chat = PluginChat(
      id: '!g:matrix.test',
      name: 'Fahrt mit Bert',
      about: {'about': 'r1', 'owner': '@bert:matrix.test'},
      isGroup: true,
    );
    Map<String, dynamic> meet(String spot) => Meet.from(
      'r1',
      _ride(),
      spot: spot,
      note: 'Blauer Kombi, HM AB 123',
    ).toDraft(DateTime.now()).data;
    host.cardsIn[chat.id] = [
      testCard(meetKind, meet('Bahnhof'), room: chat.id),
      // Nur was der Fahrer selbst schreibt, zählt.
      testCard(meetKind, meet('Waldweg'), room: chat.id, sender: cem),
    ];
    late BuildContext inside;
    await showPlugin(
      tester,
      _plugin,
      host,
      body: Builder(
        builder: (context) {
          inside = context;
          return const SizedBox();
        },
      ),
    );
    final actions = _plugin.chatActions(host, chat);
    expect(actions.map((a) => a.id), ['share', 'costs']);
    unawaited(actions.first.run(inside));
    await tester.pumpAndSettle();
    // Erst ansehen, dann kopieren.
    expect(copied, isNull);
    expect(find.textContaining('HM AB 123'), findsOneWidget);
    await tapKey(tester, 'kit-confirm');
    expect(copied, contains('HM AB 123'));
    expect(copied, contains('Bahnhof'));
    expect(copied, contains('@bert:matrix.test'));
    expect(copied, isNot(contains('Waldweg')));
    _plugin.stop(host);
  });

  testWidgets('anbieten, mit Grenze für die Beteiligung', (tester) async {
    final host = roundHost();
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'round-new');
    await _pick(tester, 'ride-from', '31785', '31785 Hameln');
    await _pick(tester, 'ride-to', '30159', '30159 Hannover');
    await tapKey(tester, 'regular-true');
    await tapKey(tester, 'weekday-1');
    await tapKey(tester, 'when-time');
    await tapKey(tester, 'time-9');
    await typeInto(tester, 'ride-cost', '20');
    expect(find.textContaining(RegExp(r'^Höchstens \d')), findsOneWidget);
    await takeShot(tester, 'mitfahren-anbieten');
    await tapKey(tester, 'form-save');
    expect(host.cardsIn[boardId], isNull);
    await typeInto(tester, 'ride-cost', '3,50');
    await tapKey(tester, 'extra-smokeFree');
    await typeInto(tester, 'ride-car', 'Blauer Kombi, HM AB 123');
    await tapKey(tester, 'form-save');
    final round = Round.of(host.cardsIn[boardId]!.single)!;
    expect(round.title, 'Hameln nach Hannover');
    expect(Ride.of(round)!.cents, 350);
    expect(Ride.of(round)!.extras, {RideExtra.smokeFree});
    // Das Kennzeichen steht nicht auf der Tafel, nur in der Ablage.
    expect('${host.cardsIn[boardId]!.single.data}', isNot(contains('HM AB')));
    expect(host.cardsIn[boardId]!.single.text, isNot(contains('HM AB')));
    expect(host.stored['rides.car'], contains('HM AB 123'));
    _plugin.stop(host);
  });

  testWidgets('Platz suchen', (tester) async {
    final host = roundHost()..cardsIn[boardId] = [roundCardOf(_ride())];
    await showPlugin(tester, _plugin, host, section: 'wishes');
    await tapKey(tester, 'wish-new');
    await _pick(tester, 'ride-from', '31785', '31785 Hameln');
    await _pick(tester, 'ride-to', '30159', '30159 Hannover');
    await tapKey(tester, 'regular-true');
    await tapKey(tester, 'weekday-${soon().weekday}');
    await tapKey(tester, 'form-save');
    expect(find.byKey(const Key('round-@bert:matrix.test r1')), findsOneWidget);
    await takeShot(tester, 'mitfahren-gesuch');
    _plugin.stop(host);
  });

  /// Eine eigene Fahrt mit Anfragen.
  FakePluginHost driving(Round round, List<PluginSignal> asks) => roundHost()
    ..cardsIn[boardId] = [roundCardOf(round, sender: anna, key: 'r1')]
    ..signalList = asks;

  PluginSignal ask(PluginUser from, Way way, {Set<int> days = const {}}) =>
      testSignal('ask', {
        'round': 'r1',
        'note': 'Musterweg 5',
        'more': RideAsk(
          from: _springe,
          to: hannover,
          way: way,
          days: days,
        ).toData(),
      }, from: from);

  testWidgets('wer nur hinfährt, belegt zurück keinen Platz', (tester) async {
    final host = driving(_ride().copyWith(taken: 0), [
      ask(bert, Way.out),
      ask(cem, Way.back),
    ]);
    final store = const RideArea().ridesOf(host);
    await tester.pumpAndSettle();
    for (final request in [...store.requests]) {
      await store.accept(request);
      await tester.pumpAndSettle();
    }
    final value = store.mine.single.value;
    expect(value.used, {'out': 1, 'back': 1});
    expect(value.taken, 1);
    // Ohne Rückfahrt bleibt nur, was hin belegt ist.
    final ride = Ride.of(value)!;
    await store.change(
      store.mine.single,
      value.copyWith(
        more: Ride(to: ride.to, cents: ride.cents).toData(),
      ),
      text: 'x',
    );
    await tester.pumpAndSettle();
    expect(store.mine.single.value.used.keys, isNot(contains('back')));
    _plugin.stop(host);
  });

  testWidgets('belegt je Richtung nur einmal, solange es unterwegs ist', (
    tester,
  ) async {
    final host = driving(_ride(seats: 1).copyWith(taken: 0), [
      ask(bert, Way.out),
      ask(cem, Way.out),
    ]);
    final store = const RideArea().ridesOf(host);
    await tester.pumpAndSettle();
    final sent = host.underway = [];
    final [first, second] = [...store.requests];
    await store.accept(first);
    await tester.pumpAndSettle();
    expect(sent.map((draft) => draft.data['used']), [
      {'out': 1},
    ]);
    // Die Tafel zeigt noch die alte Fassung, der Platz ist trotzdem weg.
    expect(store.mine.single.value.used, isEmpty);
    expect(store.hasRoom(second), isFalse);
    await expectLater(store.accept(second), throwsA(isA<PluginException>()));
    expect(sent, hasLength(1));
    _plugin.stop(host);
  });

  testWidgets('voll ist nur der Tag, der belegt ist', (tester) async {
    final host = driving(
      _ride(days: {1, 2}, back: null).copyWith(used: const {}),
      [
        ask(bert, Way.out, days: {1}),
      ],
    );
    final store = const RideArea().ridesOf(host);
    await tester.pumpAndSettle();
    final round = store.mine.single.value;
    Request on(Set<int> days) => Request(
      store.requests.single.signal,
      Entry(
        store.mine.single.card,
        'r1',
        round.copyWith(used: {'out1': 3}),
        DateTime.now(),
      ),
      '',
      1,
      more: RideAsk(from: hameln, to: hannover, days: days).toData(),
    );
    expect(store.hasRoom(on({1})), isFalse);
    expect(store.hasRoom(on({1, 2})), isFalse);
    expect(store.hasRoom(on({2})), isTrue);
    _plugin.stop(host);
  });

  testWidgets('das Kennzeichen gelangt nicht in eine fremde Gruppe', (
    tester,
  ) async {
    final host = driving(_ride(), [])
      ..stored['rounds.own'] = '{"r1":{"spot":"P+R","note":"HM AB 123"}}'
      // Cem hat sie angelegt, nennt aber Anna als Anbieterin.
      ..chatList = const [
        PluginChat(
          id: '!falsch:matrix.test',
          name: 'Fahrt',
          about: {'about': 'r1', 'owner': '@anna:matrix.test'},
          founder: '@cem:matrix.test',
          isGroup: true,
        ),
      ];
    final store = const RideArea().ridesOf(host);
    await tester.pumpAndSettle();
    await store.change(
      store.mine.single,
      store.mine.single.value,
      text: 'x',
      note: 'HM AB 456',
    );
    await tester.pumpAndSettle();
    expect(host.cardsIn['!falsch:matrix.test'] ?? const [], isEmpty);
    expect(
      '${host.cardsIn[boardId]!.map((c) => c.data)}',
      isNot(contains('HM AB')),
    );
    _plugin.stop(host);
  });

  testWidgets('nach der Fahrt verschwinden Kennzeichen und Einstieg', (
    tester,
  ) async {
    const group = '!g:matrix.test';
    final past = _ride(start: soon(-5));
    final host = driving(past, [])
      ..stored['rounds.own'] =
          '{"r1":{"spot":"P+R","note":"HM AB 123","group":"$group",'
          '"seats":{"@bert:matrix.test":1},'
          '"asks":{"@bert:matrix.test":{"note":"Musterweg 5"}}}}'
      ..chatList = const [
        PluginChat(
          id: group,
          name: 'Fahrt',
          about: {'about': 'r1', 'owner': '@anna:matrix.test'},
          founder: '@anna:matrix.test',
          isGroup: true,
        ),
      ]
      ..cardsIn[group] = [
        testCard(
          meetKind,
          Meet.from(
            'r1',
            past,
            spot: 'P+R',
            note: 'HM AB 123',
          ).toDraft(DateTime.now()).data,
          room: group,
          sender: anna,
        ),
      ];
    const RideArea().ridesOf(host);
    await tester.pumpAndSettle();
    final left = host.cardsIn[group]!.single;
    expect('${left.data} ${left.text}', isNot(contains('HM AB')));
    expect('${left.data} ${left.text}', isNot(contains('P+R')));
    expect(host.stored['rounds.own'], '{}');
    _plugin.stop(host);
  });

  testWidgets('nach einer Absage bleibt vom Einstieg nichts', (tester) async {
    final host = driving(_ride(), [ask(bert, Way.out)])
      ..stored['rounds.own'] = '{"r1":{"spot":"P+R","note":"HM AB 123"}}';
    final store = const RideArea().ridesOf(host);
    await tester.pumpAndSettle();
    await store.accept(store.requests.single);
    await tester.pumpAndSettle();
    final group = host.chatList.single.id;
    String inGroup() =>
        '${host.cardsIn[group]!.map((c) => '${c.data} ${c.text}')}';
    expect(host.stored['rounds.own'], contains('Musterweg'));
    expect(inGroup(), allOf(contains('P+R'), contains('HM AB 123')));
    await store.cancel(store.mine.single, text: 'Abgesagt');
    await tester.pumpAndSettle();
    for (final gone in ['Musterweg', 'P+R', 'HM AB 123']) {
      expect(host.stored['rounds.own'], isNot(contains(gone)));
      expect(inGroup(), isNot(contains(gone)));
    }
    expect(Meet.of(host.cardsIn[group]!.single)!.cancelled, isTrue);
    _plugin.stop(host);
  });

  testWidgets('wer geht, hinterlässt beim Fahrer nichts', (tester) async {
    final host = driving(_ride(), [ask(bert, Way.out)]);
    final store = const RideArea().ridesOf(host);
    await tester.pumpAndSettle();
    await store.accept(store.requests.single);
    final group = host.chatList.single.id;
    void members(List<PluginMember> all) => host
      ..membersIn[group] = all
      ..changed();
    members(const [
      PluginMember(user: anna, isOwn: true),
      PluginMember(user: bert),
    ]);
    await tester.pumpAndSettle();
    expect(store.guestsOf(store.mine.single).single.name, 'Bert');
    members(const [PluginMember(user: anna, isOwn: true)]);
    await tester.pumpAndSettle();
    expect(host.stored['rounds.own'], isNot(contains('Musterweg')));
    expect(host.stored['rounds.own'], contains('"asks":{}'));
    expect(store.mine.single.value.used.values.where((n) => n > 0), isEmpty);
    _plugin.stop(host);
  });

  testWidgets('eine Karte über der Grenze trägt eine Warnung', (tester) async {
    final host = roundHost()
      ..cardsIn[boardId] = [roundCardOf(_ride(cents: 50000))];
    await showPlugin(tester, _plugin, host);
    expect(find.text('zu hoch'), findsOneWidget);
    await tapKey(tester, 'round-@bert:matrix.test r1');
    expect(find.byKey(const Key('ride-too-dear')), findsOneWidget);
    await takeShot(tester, 'mitfahren-zu-teuer');
    await tapKey(tester, 'round-ask');
    expect(find.byKey(const Key('ride-too-dear')), findsNWidgets(2));
    _plugin.stop(host);
  });

  testWidgets('Länge vom eigenen Routendienst, Hinweis zu festen Zeiten', (
    tester,
  ) async {
    const osrm = PluginService(
      id: 'o1',
      kind: ServiceKind.osrm,
      name: 'Mein OSRM',
    );
    final host = roundHost(board: testBoard(access: BoardAccess.sealed))
      ..connects = osrm
      ..answer = (_) async => ServiceAnswer(
        200,
        utf8.encode('{"routes":[{"distance":47890,"duration":2700}]}'),
      );
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'round-new');
    await _pick(tester, 'ride-from', '31785', '31785 Hameln');
    await _pick(tester, 'ride-to', '30159', '30159 Hannover');
    await tapKey(tester, 'road-connect');
    await tapKey(tester, 'road-osrm');
    expect(host.requests, isEmpty);
    await tapKey(tester, 'road-ask');
    // Nur Gebietsmitten, keine Namen.
    expect(
      host.requests.single.$2.path,
      'route/v1/driving/9.36,52.1;9.74,52.37',
    );
    await tapKey(tester, 'regular-true');
    expect(find.byKey(const Key('ride-habit')), findsOneWidget);
    await tapKey(tester, 'weekday-1');
    await tapKey(tester, 'when-time');
    await tapKey(tester, 'time-9');
    await typeInto(tester, 'ride-cost', '4,70');
    await tapKey(tester, 'form-save');
    final round = Round.of(host.cardsIn[boardId]!.single)!;
    final ride = Ride.of(round)!;
    expect((ride.km, ride.minutes, ride.cents), (47, 45, 470));
    expect(ride.isTooDear(round), isFalse);
    // Eine andere Strecke hat eine andere Länge.
    _plugin.stop(host);
  });

  testWidgets('mehrere Gesuche, Ändern ersetzt nur das eine', (tester) async {
    final host = roundHost();
    final store = const RideArea().ridesOf(host);
    await tester.pumpAndSettle();
    await store.seek(boardId, _wish(hameln, hannover), text: 'hin');
    await store.seek(boardId, _wish(hannover, hameln), text: 'zurück');
    await tester.pumpAndSettle();
    expect(store.myWishes, hasLength(2));
    await store.seek(
      boardId,
      _wish(hannover, munich),
      text: 'anders',
      entry: store.myWishes.last,
    );
    await tester.pumpAndSettle();
    expect(store.myWishes, hasLength(2));
    _plugin.stop(host);
  });

  testWidgets('gemerkte Suchen verfallen und lassen sich löschen', (
    tester,
  ) async {
    String alert(String id, DateTime at) => jsonEncode({
      'id': id,
      'search': const RideSearch(from: hameln, to: hannover).toData(),
      'at': at.millisecondsSinceEpoch,
    });
    final now = DateTime.now();
    final host = roundHost()
      ..stored['rides.car'] = '"HM AB 123"'
      ..stored['rides.alerts'] =
          '[${alert('alt', addDays(now, -61))},${alert('neu', now)}]';
    final store = const RideArea().ridesOf(host);
    await showPlugin(
      tester,
      _plugin,
      host,
      body: SingleChildScrollView(
        child: Builder(
          builder: (context) => _plugin.buildSettings(context, host)!,
        ),
      ),
    );
    expect(store.alerts.single.id, 'neu');
    await tapKey(tester, 'forget-alerts');
    await tapKey(tester, 'forget-car');
    expect(store.alerts, isEmpty);
    expect(store.car, isEmpty);
    expect(host.stored['rides.alerts'], '[]');
    expect('${host.stored['rides.car']}', isNot(contains('HM AB')));
    _plugin.stop(host);
  });
}
