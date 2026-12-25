import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/rounds/rounds.dart';
import 'package:messenger/src/plugins/rides/ride.dart';
import 'package:messenger/src/plugins/rides/rides_plugin.dart';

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
}) => testRound(
  title: '${from.name} nach ${to.name}',
  topic: days.isEmpty ? 'event' : 'commute',
  start: start,
  seats: 3,
  days: days,
  place: from,
  more: Ride(to: to, cents: cents, back: 23 * 60).toData(),
);

Wish _wish(PluginPlace from, PluginPlace to, {DateTime? day, Set<int>? days}) =>
    Wish(
      topics: const ['event'],
      until: soon(10),
      place: from,
      radius: 1000,
      more: RideWish(to: to, day: day, days: days ?? const {}).toData(),
    );

void main() {
  setUpAll(loadShotFonts);

  test('Umweg', () {
    const route = [hameln, hannover];
    expect(lengthOf(route), closeTo(51, 6));
    expect(detourFor(route, hameln, hannover), closeTo(0, .1));
    expect(detourFor(route, _springe, hannover), lessThan(3));
    // Entgegen der Fahrtrichtung muss der Fahrer zurück.
    expect(detourFor(route, hannover, hameln), greaterThan(90));
    expect(detourFor(route, munich, hannover), greaterThan(500));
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

  testWidgets('suchen nach Strecke', (tester) async {
    final host = roundHost(board: testBoard(name: 'Sommerfest 2027'))
      ..cardsIn[boardId] = [
        roundCardOf(_ride()),
        roundCardOf(
          _ride(from: hannover, to: munich, cents: 0),
          sender: cem,
          key: 'r2',
        ),
        roundCardOf(
          _ride(days: {1, 2, 3, 4, 5}, cents: 200, start: soon(1, 7)),
          sender: cem,
          key: 'r3',
        ),
      ];
    await showPlugin(tester, _plugin, host);
    await takeShot(tester, 'mitfahren');
    expect(find.text('Hannover nach München'), findsOneWidget);
    await typeInto(tester, 'ride-from', '31785');
    await tester.tap(find.text('31785 Hameln').last);
    await tester.pumpAndSettle();
    await typeInto(tester, 'ride-to', 'Hannover');
    await tester.tap(find.text('30159 Hannover').last);
    await tester.pumpAndSettle();
    expect(find.text('Hannover nach München'), findsNothing);
    expect(find.textContaining('liegt auf dem Weg'), findsWidgets);
    await tapKey(tester, 'round-@bert:matrix.test r1');
    expect(find.textContaining('4 € je Person'), findsOneWidget);
    await takeShot(tester, 'mitfahren-seite');
    await tapKey(tester, 'round-ask');
    await tapKey(tester, 'ask-seats-2');
    await tapKey(tester, 'ask-send');
    expect(host.sentSignals.single.$3['seats'], 2);
    _plugin.stop(host);
  });

  testWidgets('anbieten, mit Grenze für die Beteiligung', (tester) async {
    final host = roundHost();
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'round-new');
    await typeInto(tester, 'ride-from', '31785');
    await tester.tap(find.text('31785 Hameln').last);
    await tester.pumpAndSettle();
    await typeInto(tester, 'ride-to', '30159');
    await tester.tap(find.text('30159 Hannover').last);
    await tester.pumpAndSettle();
    await tapKey(tester, 'regular-true');
    await tapKey(tester, 'weekday-1');
    await tapKey(tester, 'when-time');
    await tapKey(tester, 'time-9');
    await typeInto(tester, 'ride-cost', '20');
    expect(find.textContaining('Höchstens'), findsOneWidget);
    await takeShot(tester, 'mitfahren-anbieten');
    await tapKey(tester, 'form-save');
    expect(host.cardsIn[boardId], isNull);
    await typeInto(tester, 'ride-cost', '3,50');
    await tapKey(tester, 'form-save');
    final round = Round.of(host.cardsIn[boardId]!.single)!;
    expect(round.title, 'Hameln nach Hannover');
    expect(Ride.of(round)!.cents, 350);
    _plugin.stop(host);
  });

  testWidgets('Platz suchen', (tester) async {
    final host = roundHost()..cardsIn[boardId] = [roundCardOf(_ride())];
    await showPlugin(tester, _plugin, host, section: 'wishes');
    await tapKey(tester, 'wish-new');
    await typeInto(tester, 'ride-from', '31785');
    await tester.tap(find.text('31785 Hameln').last);
    await tester.pumpAndSettle();
    await typeInto(tester, 'ride-to', '30159');
    await tester.tap(find.text('30159 Hannover').last);
    await tester.pumpAndSettle();
    await tapKey(tester, 'regular-true');
    await tapKey(tester, 'weekday-${soon().weekday}');
    await tapKey(tester, 'form-save');
    expect(find.byKey(const Key('round-@bert:matrix.test r1')), findsOneWidget);
    await takeShot(tester, 'mitfahren-gesuch');
    _plugin.stop(host);
  });
}
