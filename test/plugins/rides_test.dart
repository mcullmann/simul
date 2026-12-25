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
  int cents = 400,
  Set<int> days = const {},
  DateTime? start,
  int? back = 23 * 60,
  List<PluginPlace> via = const [],
  int taken = 0,
  int detour = 10,
  Set<RideExtra> extras = const {},
  Set<DateTime> off = const {},
}) => testRound(
  title: '${from.name} nach ${to.name}',
  topic: days.isEmpty ? 'event' : 'commute',
  start: start,
  seats: 3,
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
    off: off,
  ).toData(),
);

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
    expect(showAbout(24 * 60 + 11), 'etwa 0:10');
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
      'off': ['2027-01-04', '../../etc', '2027-1-4', 9],
      'cents': -5,
      'back': 99999,
      'detour': 'viel',
    })!;
    expect(ride.extras, {RideExtra.smokeFree});
    expect(ride.off, {DateTime(2027, 1, 4)});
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
    expect(find.text('Rückfahrt'), findsOneWidget);
    expect(find.text('Rauchfrei'), findsOneWidget);
    await takeShot(tester, 'mitfahren-seite');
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
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final host = fair();
    await showPlugin(
      tester,
      _plugin,
      host,
      size: const Size(340, 900),
      brightness: Brightness.dark,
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
    expect(prices, [200, 400]);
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
    expect(group.name, 'Fahrt mit Anna');
    host
      ..membersIn[group.id] = const [
        PluginMember(user: anna, isOwn: true),
        PluginMember(user: bert),
      ]
      ..changed();
    await tester.pumpAndSettle();
    await tapKey(tester, 'round-@anna:matrix.test r1');
    final day = Ride.days(store.mine.single.value, store.now).first;
    await tapKey(tester, 'off-${day.month}-${day.day}');
    await tapKey(tester, 'kit-confirm');
    expect(Ride.of(store.mine.single.value)!.off, {day});
    expect(host.sentTexts.single.$2, contains('fällt die Fahrt aus'));
    await takeShot(tester, 'mitfahren-eigene');
    expect(find.textContaining('Bert, 2 Personen'), findsOneWidget);
    expect(find.textContaining('Bushaltestelle'), findsOneWidget);
    await tapKey(tester, 'off-${day.month}-${day.day}');
    expect(Ride.of(store.mine.single.value)!.off, isEmpty);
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
    await actions.first.run(inside);
    await tester.pumpAndSettle();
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
}
