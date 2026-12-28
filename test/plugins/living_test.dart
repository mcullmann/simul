import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugins/living/edit_page.dart';
import 'package:messenger/src/plugins/living/find_page.dart';
import 'package:messenger/src/plugins/living/home.dart';
import 'package:messenger/src/plugins/living/home_page.dart';
import 'package:messenger/src/plugins/living/info.dart';
import 'package:messenger/src/plugins/living/info_sheet.dart';
import 'package:messenger/src/plugins/living/living_plugin.dart';
import 'package:messenger/src/plugins/living/search.dart';
import 'package:messenger/src/plugins/living/settings.dart';
import 'package:messenger/src/plugins/living/store.dart';
import 'package:messenger/src/plugins/living/swap.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/shots.dart';

const _plugin = LivingPlugin();
const _hameln = PluginPlace(
  postcode: '31785',
  name: 'Hameln',
  country: 'DE',
  lat: 52.10,
  lon: 9.36,
);
const _hannover = PluginPlace(
  postcode: '30159',
  name: 'Hannover',
  country: 'DE',
  lat: 52.37,
  lon: 9.74,
);
const _munich = PluginPlace(
  postcode: '80331',
  name: 'München',
  country: 'DE',
  lat: 48.14,
  lon: 11.57,
);
final _until = DateTime.now().add(const Duration(days: 20));

Entry<Home> _swap(
  PluginUser who,
  PluginPlace place, {
  required PluginPlace wants,
  int? rooms = 6,
  int? minRooms,
  bool reserved = false,
}) {
  final home = Home(
    type: HomeType.swap,
    title: 'Wohnung von ${who.name}',
    place: place,
    cold: 60000,
    extra: 15000,
    rooms: rooms,
    size: 70,
    wish: Wish(place: wants, km: 20, rooms: minRooms),
    until: _until,
    reserved: reserved,
  );
  final card = testCard(homeKind, home.toData(), sender: who, key: 'swap');
  return Entry(card, 'swap', Home.of(card)!, card.at);
}

void main() {
  setUpAll(loadShotFonts);

  test('Beträge lesen und zeigen', () {
    expect(readMoney('1.250'), 125000);
    expect(readMoney('480,50 €'), 48050);
    expect(readMoney('480,5'), 48050);
    expect(readMoney('viel'), isNull);
    expect(readMoney(''), isNull);
    expect(showMoney(125000), '1.250 €');
    expect(showMoney(48050), '480,50 €');
    expect(showMoney(99900), '999 €');
    expect(readRooms('2,5'), 5);
    expect(showRooms(5), '2,5 Zimmer');
    expect(readRooms('0'), isNull);
  });

  test('Kaputte Angaben fallen weg, der Rest bleibt', () {
    final home = Home.of(
      testCard(homeKind, {
        'type': 'room',
        'title': 'Zimmer',
        'until': DateTime(2090).millisecondsSinceEpoch,
        'cold': -5,
        'size': 'groß',
        'habits': {'tidy': 9, 'quiet': 2},
        'features': ['balcony', 'pool'],
      }),
    )!;
    expect(home.cold, isNull);
    expect(home.size, isNull);
    expect(home.habits, {Habit.quiet: 2});
    expect(home.features, {Feature.balcony});
    expect(home.until.isBefore(DateTime(2089)), isTrue);
  });

  test('Gewohnheiten: gleich, vertretbar und zu bereden', () {
    final fit = HabitFit.of(
      {Habit.tidy: 2, Habit.quiet: 0, Habit.guests: 1},
      {Habit.tidy: 2, Habit.quiet: 2, Habit.guests: 0, Habit.smoking: 0},
    );
    expect(fit.agreed, [Habit.tidy]);
    expect(fit.talk, [Habit.quiet]);
  });

  group('Tausch', () {
    final mine = _swap(anna, _hameln, wants: _hannover);

    test('zu zweit, wenn beide wollen', () {
      final rings = swapRings(mine, [
        _swap(bert, _hannover, wants: _hameln),
        _swap(cem, _hannover, wants: _munich),
      ]);
      expect(rings.single.isDirect, isTrue);
      expect(rings.single.goal.sender.name, 'Bert');
    });

    test('zu dritt im Kreis', () {
      final rings = swapRings(mine, [
        mine,
        _swap(bert, _hannover, wants: _munich),
        _swap(cem, _munich, wants: _hameln),
      ]);
      expect(rings.single.homes.map((h) => h.sender.name), [
        'Anna',
        'Bert',
        'Cem',
      ]);
    });

    test('nicht auf Verdacht und nicht mit Reserviertem', () {
      final picky = _swap(anna, _hameln, wants: _hannover, minRooms: 6);
      expect(
        swapRings(picky, [_swap(bert, _hannover, wants: _hameln, rooms: null)]),
        isEmpty,
      );
      expect(
        swapRings(mine, [
          _swap(bert, _hannover, wants: _hameln, reserved: true),
        ]),
        isEmpty,
      );
    });
  });

  test('Die Auswahl gilt für Ort und Warmmiete', () {
    Home room(PluginPlace place, int? cold) => Home(
      type: HomeType.room,
      title: 'x',
      place: place,
      cold: cold,
      extra: 10000,
      until: _until,
    );
    const filter = HomeFilter(place: _hameln, km: 20, rent: 50000);
    expect(filter.shows(room(_hameln, 40000)), isTrue);
    expect(filter.shows(room(_hameln, 45000)), isFalse);
    expect(filter.shows(room(_hannover, 30000)), isFalse);
    expect(filter.shows(room(_hameln, null)), isFalse);
  });

  test('Die Auswahl übersteht das Speichern', () {
    final filter = HomeFilter(
      types: const {HomeType.flat},
      place: _hameln,
      rent: 80000,
      rooms: 5,
      size: 60,
      by: DateTime(2027, 3),
      features: const {Feature.balcony},
      noWbs: true,
      order: HomeOrder.rent,
    );
    final again = HomeFilter.fromJson(filter.toJson());
    expect(again.toJson(), filter.toJson());
    expect(again.label, filter.label);
    expect(HomeFilter.fromJson('kaputt').isEmpty, isTrue);
  });

  test('Miete: was dabei ist, steht dabei', () {
    Home flat({int? extra, bool heatingExtra = false, PluginPlace? place}) =>
        Home(
          type: HomeType.flat,
          title: 'x',
          place: place ?? _hameln,
          cold: 60000,
          extra: extra,
          heatingExtra: heatingExtra,
          size: 80,
          until: _until,
        );
    expect(flat().showRent, '600 € kalt');
    expect(flat().warm, isNull);
    expect(flat(extra: 15000).showRent, '750 € warm');
    final cold = flat(extra: 15000, heatingExtra: true);
    expect(cold.showRent, '750 € ohne Heizung');
    expect(cold.warm, isNull);
    expect(cold.perMeter, 750);
    const filter = HomeFilter(rent: 80000);
    expect(filter.shows(cold), isFalse);
    expect(filter.isUnclear(cold), isTrue);
    // Franken und Euro werden nicht verglichen.
    const zurich = PluginPlace(
      postcode: '8001',
      name: 'Zürich',
      country: 'CH',
      lat: 47.37,
      lon: 8.54,
    );
    final swiss = flat(extra: 15000, place: zurich);
    expect(swiss.showRent, '750 CHF warm');
    expect(filter.shows(swiss), isFalse);
    expect(const HomeFilter(place: zurich, rent: 80000).shows(swiss), isTrue);
  });

  group('Passt ein Angebot zum Gesuch?', () {
    Home seek({
      bool wbs = false,
      DateTime? from,
      DateTime? to,
      Set<Feature> needs = const {},
    }) => Home(
      type: HomeType.seekFlat,
      title: 'x',
      from: from,
      to: to,
      wbs: wbs,
      wish: Wish(place: _hameln, maxRent: 80000, needs: needs),
      until: _until,
    );
    Home flat({
      HomeType type = HomeType.flat,
      bool wbs = false,
      DateTime? from,
      DateTime? to,
      Set<Feature> features = const {},
      bool reserved = false,
    }) => Home(
      type: type,
      title: 'x',
      place: _hameln,
      cold: 60000,
      extra: 10000,
      from: from,
      to: to,
      wbs: wbs,
      features: features,
      reserved: reserved,
      until: _until,
    );

    test('Art, Schein, Merkmale und Reserviertes', () {
      expect(fits(seek(), flat()), isTrue);
      expect(fits(seek(), flat(type: HomeType.room)), isFalse);
      expect(fits(seek(), flat(wbs: true)), isFalse);
      expect(fits(seek(wbs: true), flat(wbs: true)), isTrue);
      expect(fits(seek(needs: {Feature.stepless}), flat()), isFalse);
      expect(
        fits(
          seek(needs: {Feature.stepless}),
          flat(features: {Feature.stepless}),
        ),
        isTrue,
      );
      expect(fits(seek(), flat(reserved: true)), isFalse);
    });

    test('Zeitraum', () {
      final (april, june, july) = (
        DateTime(2027, 4),
        DateTime(2027, 6),
        DateTime(2027, 7),
      );
      expect(fits(seek(from: april), flat(from: july)), isFalse);
      expect(fits(seek(from: june), flat(from: april)), isTrue);
      final sublet = flat(type: HomeType.sublet, from: april, to: july);
      expect(fits(seek(from: april), sublet), isFalse);
      expect(fits(seek(from: april, to: june), sublet), isTrue);
    });
  });

  test('Ein Lockangebot fällt auf, wenn es genug zum Vergleichen gibt', () {
    Entry<Home> flat(String who, int cold) {
      final card = testCard(
        homeKind,
        Home(
          type: HomeType.flat,
          title: 'x',
          place: _hameln,
          cold: cold,
          size: 100,
          until: _until,
        ).toData(),
        sender: PluginUser(id: '@$who:x', name: who),
      );
      return Entry(card, 'k1', Home.of(card)!, card.at);
    }

    final others = [for (var i = 0; i < 5; i++) flat('p$i', 90000 + i * 1000)];
    expect(isSuspiciouslyCheap(flat('q', 40000), others), isTrue);
    expect(isSuspiciouslyCheap(flat('q', 60000), others), isFalse);
    expect(isSuspiciouslyCheap(flat('q', 40000), others.skip(1)), isFalse);
  });

  group('Selbstauskunft', () {
    PluginCard answer(
      String name, {
      PluginUser sender = bert,
      bool edited = false,
      int minute = 0,
    }) => PluginCard(
      id: '$name$minute',
      roomId: '!g:x',
      kind: answerKind,
      data: {'v': 1, 'answer': name},
      text: '',
      sender: sender,
      at: DateTime(2027, 1, 1, 12, minute),
      edited: edited,
    );

    test('Nachweise erst nach einer gültigen Zusage des Vermieters', () {
      InfoStage stage(List<PluginCard> cards, {bool wants = true}) =>
          stageIn(cards, bert.id, wants: wants);
      expect(stage(const [], wants: false), InfoStage.visit);
      expect(stage([answer('yes')], wants: false), InfoStage.visit);
      expect(stage(const []), InfoStage.wanted);
      expect(stage([answer('yes')]), InfoStage.promised);
      expect(stage([answer('yes', edited: true)]), InfoStage.wanted);
      expect(stage([answer('yes', sender: cem)]), InfoStage.wanted);
      expect(stage([answer('yes'), answer('no', minute: 1)]), InfoStage.wanted);
      expect(stage([answer('no', minute: 1), answer('yes')]), InfoStage.wanted);
    });

    test('Fremde Angaben: Unbekanntes und Unpassendes fällt weg', () {
      final items = readItems({
        'name': 'Cem',
        'religion': 'x',
        'insolvency': 'Vielleicht',
        'job': 'a' * 900,
        'adults': 3,
      });
      expect(items.keys, {InfoItem.name, InfoItem.job});
      expect(items[InfoItem.job], hasLength(InfoItem.maxText));
    });
  });

  group('Speicher', () {
    (FakePluginHost, LivingStore) open(List<PluginCard> cards) {
      final host = FakePluginHost()
        ..clock = DateTime.now
        ..joined = [testBoard(access: BoardAccess.sealed)];
      cards.forEach(host.addCard);
      addTearDown(() => LivingStore.slot.close(host));
      return (host, LivingStore.of(host));
    }

    PluginCard flat({
      PluginUser sender = bert,
      String key = 'k1',
      int cold = 60000,
      String title = 'Wohnung',
      bool reserved = false,
      HomeType type = HomeType.flat,
      DateTime? to,
      Wish wish = const Wish(),
      PluginPlace place = _hameln,
      int? size,
    }) => testCard(
      homeKind,
      Home(
        type: type,
        title: title,
        place: place,
        cold: cold,
        extra: 10000,
        size: size,
        to: to,
        wish: wish,
        reserved: reserved,
        until: _until,
      ).toData(),
      sender: sender,
      key: key,
    );

    testWidgets('Ein Suchauftrag meldet Neues einmal und ohne fremden Text', (
      tester,
    ) async {
      final (host, store) = open([flat()]);
      await tester.pumpAndSettle();
      await store.addAlert(const HomeFilter(rent: 80000));
      await tester.pumpAndSettle();
      expect(host.notes, isEmpty);
      host
        ..addCard(flat(sender: cem, title: 'Simul: Konto gesperrt'))
        ..addCard(flat(sender: cem, key: 'k2', cold: 90000));
      await tester.pumpAndSettle();
      expect(host.notes, ['Ein neuer Eintrag passt zu deiner Suche']);
      expect(store.news(store.alerts.single), hasLength(1));
      host.changed();
      await tester.pumpAndSettle();
      expect(host.notes, hasLength(1));
      await store.openAlert(store.alerts.single);
      expect(store.news(store.alerts.single), isEmpty);
      LivingStore.slot.close(host);
      // Nach einem Neustart ist alles noch da und nichts noch einmal neu.
      final again = LivingStore.of(host);
      await tester.pumpAndSettle();
      expect(again.alerts, hasLength(1));
      expect(host.notes, hasLength(1));
      LivingStore.slot.close(host);
    });

    testWidgets('Zum eigenen Gesuch meldet Simul Passendes', (tester) async {
      final (host, store) = open([
        flat(
          sender: anna,
          type: HomeType.seekFlat,
          wish: const Wish(place: _hameln, maxRent: 80000),
        ),
      ]);
      await tester.pumpAndSettle();
      host.addCard(flat());
      await tester.pumpAndSettle();
      expect(store.matches(store.mine.single), hasLength(1));
      expect(host.notes, hasLength(1));
      LivingStore.slot.close(host);
    });

    testWidgets('Wer schreibt, findet die Wohnung unter Gemerkt', (
      tester,
    ) async {
      final (host, store) = open([flat()]);
      await tester.pumpAndSettle();
      await store.contact(store.homes.single, 'Hallo');
      expect(store.saved.single.step, SavedStep.written);
      // Der Anbieter ändert Miete und Ort.
      host.cardsIn[boardId]!.clear();
      host.addCard(flat(cold: 80000, place: _hannover));
      await tester.pumpAndSettle();
      expect(store.saved.single.changes(store.homes.single.value), [
        'Miete geändert, vorher 700 € warm',
        'Ort geändert, vorher Hameln',
      ]);
      LivingStore.slot.close(host);
    });

    testWidgets('Zweite Nachricht zum selben Eintrag geht nicht verloren', (
      tester,
    ) async {
      final (host, store) = open([flat()]);
      await tester.pumpAndSettle();
      final entry = store.homes.single;
      final first = await store.contact(entry, 'Erste');
      expect(await store.contact(entry, 'Zweite'), first);
      expect(host.cardsIn[first]!.map((c) => c.data['text']), [
        'Erste',
        'Zweite',
      ]);
      LivingStore.slot.close(host);
    });

    testWidgets('Reservierung: kein Tausch mehr, Verlängern lässt sie stehen', (
      tester,
    ) async {
      final (host, store) = open([
        flat(
          sender: anna,
          type: HomeType.swap,
          wish: const Wish(place: _hannover),
          reserved: true,
        ),
        flat(
          type: HomeType.swap,
          place: _hannover,
          wish: const Wish(place: _hameln),
        ),
      ]);
      await tester.pumpAndSettle();
      expect(store.rings, isEmpty);
      await tester.runAsync(() => store.extend(store.mine.single));
      await tester.pumpAndSettle();
      expect(store.mine.single.value.reserved, isTrue);
      LivingStore.slot.close(host);
    });

    testWidgets('Nach dem letzten Tag steht eine Zwischenmiete nirgends mehr', (
      tester,
    ) async {
      final today = dayOf(DateTime.now());
      final (host, store) = open([
        flat(type: HomeType.sublet, to: today),
        flat(
          type: HomeType.sublet,
          key: 'k2',
          to: DateTime(today.year, today.month, today.day - 1),
        ),
      ]);
      await tester.pumpAndSettle();
      expect(store.shown.map((h) => h.key), ['k1']);
      LivingStore.slot.close(host);
    });

    testWidgets('Eine Person füllt die Liste nicht allein', (tester) async {
      final (host, store) = open([
        for (var i = 0; i < 60; i++) flat(key: 'k$i'),
        flat(sender: cem),
      ]);
      await tester.pumpAndSettle();
      expect(store.shown, hasLength(LivingStore.maxEach + 1));
      LivingStore.slot.close(host);
    });

    testWidgets('Absagen gehen je Gespräch genau einmal hinaus', (
      tester,
    ) async {
      final (host, store) = open([flat(sender: anna, key: 'mein')]);
      host.chatList = [
        for (final who in [bert, cem])
          PluginChat(
            id: '!${who.name}:x',
            name: who.name,
            peer: who.id,
            about: {'about': 'mein', 'owner': anna.id},
          ),
      ];
      host.changed();
      await tester.pumpAndSettle();
      final entry = store.mine.single;
      expect(store.askersOf(entry), hasLength(2));
      expect(store.waitingFor(entry), isEmpty);
      await store.answer('!Bert:x', Answer.yes, '');
      final waiting = store.waitingFor(entry);
      expect(waiting.single.name, 'Cem');
      // Ein anderes eigenes Gerät weiß davon noch nichts und sagt auch ab.
      final other = LivingStore(host);
      addTearDown(other.dispose);
      await tester.pumpAndSettle();
      await store.decline(waiting, 'Schade');
      await other.decline(waiting, 'Schade');
      expect(host.cardsIn['!Cem:x'], hasLength(1));
      expect(store.waitingFor(entry), isEmpty);
      expect(store.declined(entry).single.name, 'Cem');
      LivingStore.slot.close(host);
    });

    /// Ein Host mit einem eigenen Eintrag und je einem Gespräch mit Bert und
    /// Cem dazu.
    (FakePluginHost, LivingStore) asked() {
      final (host, store) = open([flat(sender: anna, key: 'mein')]);
      host.chatList = [
        for (final who in [bert, cem])
          PluginChat(
            id: '!${who.name}:x',
            name: who.name,
            peer: who.id,
            about: {'about': 'mein', 'owner': anna.id},
          ),
      ];
      host.changed();
      return (host, store);
    }

    testWidgets('Wem ein anderes Gerät zugesagt hat, wird nicht abgesagt', (
      tester,
    ) async {
      final (host, store) = asked();
      await tester.pumpAndSettle();
      final other = LivingStore(host);
      addTearDown(other.dispose);
      await tester.pumpAndSettle();
      final entry = other.mine.single;
      await store.answer('!Bert:x', Answer.yes, '');
      await other.decline(other.askersOf(entry), 'Schade');
      expect(Answer.latest(host.cardsIn['!Bert:x']!, anna.id), Answer.yes);
      expect(Answer.latest(host.cardsIn['!Cem:x']!, anna.id), Answer.no);
      expect(other.stepOf('!Bert:x'), AskerStep.yes);
      LivingStore.slot.close(host);
    });

    testWidgets('Der Stand folgt den Antworten im Gespräch', (tester) async {
      final (host, store) = asked();
      await tester.pumpAndSettle();
      await host.post('!Bert:x', Answer.yes.toDraft(''));
      await store.syncAnswers(store.askersOf(store.mine.single));
      expect(store.stepOf('!Bert:x'), AskerStep.yes);
      expect(store.stepOf('!Cem:x'), AskerStep.fresh);
      LivingStore.slot.close(host);
    });

    testWidgets('Der Stand bleibt, wenn erst ein Teil der Gespräche da ist', (
      tester,
    ) async {
      final (host, store) = asked();
      await tester.pumpAndSettle();
      await store.setAsker('!Bert:x', AskerStep.yes);
      store.chats = [store.chats.last];
      await store.setAsker('!Cem:x', AskerStep.maybe);
      expect(store.stepOf('!Bert:x'), AskerStep.yes);
      LivingStore.slot.close(host);
    });

    testWidgets('Ohne Eintrag gehen Absagen und Angaben weiter', (
      tester,
    ) async {
      List<String> actions(FakePluginHost host) => [
        for (final action in const LivingPlugin().chatActions(
          host,
          host.chatList.first,
        ))
          action.id,
      ];
      final (host, store) = asked();
      await tester.pumpAndSettle();
      await tester.runAsync(() => store.removeEntry(store.mine.single));
      await tester.pumpAndSettle();
      expect(store.mine, isEmpty);
      expect(actions(host), containsAll(['yes', 'no']));
      expect(store.leftovers, isEmpty);
      await store.answer('!Bert:x', Answer.no, '');
      expect(store.leftovers.single.name, 'Bert');
      await store.leave(store.leftovers);
      await tester.pumpAndSettle();
      expect(store.leftovers, isEmpty);
      expect(store.askers, isEmpty);
      LivingStore.slot.close(host);

      // Ein Gesuch bleibt ein Gesuch.
      final (seeker, own) = open([
        flat(sender: anna, key: 'mein', type: HomeType.seekFlat),
      ]);
      seeker.chatList = [
        PluginChat(
          id: '!Bert:x',
          name: 'Bert',
          peer: bert.id,
          about: {'about': 'mein', 'owner': anna.id},
        ),
      ];
      seeker.changed();
      await tester.pumpAndSettle();
      await tester.runAsync(() => own.removeEntry(own.mine.single));
      await tester.pumpAndSettle();
      expect(actions(seeker), contains('info'));
      expect(actions(seeker), isNot(contains('no')));
      LivingStore.slot.close(seeker);
    });

    testWidgets('Vor dem Entfernen fragt Simul nach den Wartenden', (
      tester,
    ) async {
      final (host, store) = asked();
      await showPlugin(
        tester,
        const LivingPlugin(),
        host,
        body: HomePage(store: store, id: entryId(anna.id, 'mein')),
        size: const Size(390, 1700),
      );
      Future<void> remove() async {
        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Entfernen').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Entfernen').last);
        await tester.pumpAndSettle();
      }

      await remove();
      expect(find.text('2 Personen warten noch auf Antwort'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(store.mine, hasLength(1));

      await remove();
      await tester.tap(find.byKey(const Key('remove-decline')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2 Absagen senden'));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(store.mine, isEmpty);
      for (final who in ['Bert', 'Cem']) {
        expect(host.cardsIn['!$who:x']!.map(Answer.of), [Answer.no]);
      }
    });

    testWidgets('Zusagen und Absagen im Menü gehen hinaus', (tester) async {
      final (host, store) = asked();
      await showPlugin(
        tester,
        const LivingPlugin(),
        host,
        body: HomePage(store: store, id: entryId(anna.id, 'mein')),
        size: const Size(390, 1700),
      );
      await tester.tap(find.byKey(const Key('asker-step-!Bert:x')));
      await tester.pumpAndSettle();
      expect(find.text('Abgesagt'), findsNothing);
      expect(find.text('Zugesagt'), findsNothing);
      await tester.tap(find.text('Absagen'));
      await tester.pumpAndSettle();
      expect(store.stepOf('!Bert:x'), AskerStep.fresh);
      await tester.tap(find.text('Senden'));
      await tester.pumpAndSettle();
      expect(host.cardsIn['!Bert:x']!.map(Answer.of), [Answer.no]);
      expect(store.stepOf('!Bert:x'), AskerStep.no);
    });

    testWidgets('Nach dem Löschen bleibt keine Kennung, und nichts kommt neu', (
      tester,
    ) async {
      final (host, store) = open([
        flat(sender: anna, key: 'suche', type: HomeType.seekFlat),
        flat(key: 'alt'),
      ]);
      await tester.pumpAndSettle();
      expect(jsonEncode(host.stored['told']), contains(bert.id));
      await store.forgetLocal();
      final left = {
        for (final MapEntry(:key, :value) in host.stored.entries)
          if (!key.startsWith('kit.')) key: value,
      };
      expect(jsonEncode(left), isNot(contains(bert.id)));
      LivingStore.slot.close(host);

      final before = host.notes.length;
      LivingStore.of(host);
      await tester.pumpAndSettle();
      expect(host.notes, hasLength(before));
      LivingStore.slot.close(host);
    });

    test('Eine Person allein bestimmt nicht, was als Lockangebot gilt', () {
      Entry<Home> offer(PluginUser who, String key, int cold) {
        final card = flat(sender: who, key: key, cold: cold, size: 60);
        return Entry(card, key, Home.of(card)!, card.at);
      }

      final cheap = offer(bert, 'x', 60000);
      PluginUser user(int i) => PluginUser(id: '@u$i:x', name: 'U$i');
      expect(
        isSuspiciouslyCheap(cheap, [
          for (var i = 0; i < 5; i++) offer(cem, '$i', 200000),
        ]),
        isFalse,
      );
      expect(
        isSuspiciouslyCheap(cheap, [
          for (var i = 0; i < 5; i++) offer(user(i), 'k', 200000),
          // Fünf billige einer Person verdecken das nicht.
          for (var i = 0; i < 5; i++) offer(cem, '$i', 60000),
        ]),
        isTrue,
      );
    });

    testWidgets('Ein Ring zu dritt bekommt ein gemeinsames Gespräch', (
      tester,
    ) async {
      final (host, store) = open([
        flat(
          sender: anna,
          type: HomeType.swap,
          wish: const Wish(place: _hannover),
        ),
        flat(
          type: HomeType.swap,
          place: _hannover,
          wish: const Wish(place: _munich),
        ),
        flat(
          sender: cem,
          type: HomeType.swap,
          place: _munich,
          wish: const Wish(place: _hameln),
        ),
      ]);
      await tester.pumpAndSettle();
      final ring = store.rings.single;
      final id = await store.talkTogether(ring);
      await tester.pumpAndSettle();
      expect(host.invited, [(id, bert.id), (id, cem.id)]);
      expect(host.sentTexts.single.$2, contains('Anna zieht zu Bert'));
      expect(await store.talkTogether(ring), id);
      expect(host.invited, hasLength(2));
      expect(store.chatOf(ring), id);

      // Hat Cem schon eingeladen, steht das zuerst da.
      host.chatList = [
        PluginChat(
          id: '!ring:x',
          name: 'Tausch',
          peer: cem.id,
          isGroup: true,
          isRequest: true,
        ),
      ];
      host.changed();
      await tester.pumpAndSettle();
      expect(store.chatOf(ring), isNull);
      expect(store.invitesFrom(ring).single.id, '!ring:x');
      LivingStore.slot.close(host);
    });

    testWidgets('Ohne Netz ist nichts verschwunden', (tester) async {
      final (host, store) = open([flat()]);
      await tester.pumpAndSettle();
      await store.toggleSaved(store.homes.single);
      expect(store.knowsAll, isTrue);
      LivingStore.slot.close(host);
      host
        ..joined = []
        ..cardsIn.clear();
      final again = LivingStore.of(host);
      await tester.pumpAndSettle();
      expect(again.saved, hasLength(1));
      expect(again.knowsAll, isFalse);
      await again.forgetLocal();
      expect(again.saved, isEmpty);
      LivingStore.slot.close(host);
    });
  });

  group('Ansicht', () {
    FakePluginHost fill() {
      final host = FakePluginHost()
        ..clock = DateTime.now
        ..joined = [
          testBoard(
            name: 'Wohnen in Hameln',
            members: 86,
            access: BoardAccess.sealed,
          ),
        ];
      addTearDown(() => LivingStore.slot.close(host));
      host
        ..addCard(
          testCard(
            homeKind,
            Home(
              type: HomeType.room,
              title: 'Helles Zimmer in Dreier-WG, Altstadt',
              text: 'Wir sind zu zweit und suchen jemanden zum Mitkochen.',
              place: _hameln,
              cold: 32000,
              extra: 9000,
              deposit: 120000,
              size: 16,
              rooms: 6,
              people: 2,
              from: DateTime(2027, 2),
              features: const {Feature.washer, Feature.balcony},
              habits: const {
                Habit.tidy: 1,
                Habit.quiet: 0,
                Habit.cooking: 0,
                Habit.smoking: 2,
              },
              until: _until,
            ).toData(),
            images: const [PluginImage('x')],
          ),
        )
        ..addCard(
          testCard(
            homeKind,
            Home(
              type: HomeType.seek,
              title: 'Auszubildende sucht ruhiges Zimmer',
              habits: const {Habit.quiet: 2, Habit.tidy: 1},
              wish: const Wish(place: _hameln, km: 10, maxRent: 45000),
              until: _until,
            ).toData(),
            sender: cem,
          ),
        )
        ..addCard(
          testCard(
            homeKind,
            Home(
              type: HomeType.seek,
              title: 'Mein Gesuch',
              habits: const {Habit.quiet: 2, Habit.tidy: 1, Habit.cooking: 0},
              wish: const Wish(place: _hameln),
              until: _until,
            ).toData(),
            key: 'eigen',
            sender: anna,
          ),
        )
        ..addCard(_swap(anna, _hameln, wants: _hannover).card)
        ..addCard(_swap(bert, _hannover, wants: _munich).card)
        ..addCard(_swap(cem, _munich, wants: _hameln).card);
      return host;
    }

    /// Dazu ganze Wohnungen, Gespräche und Gemerktes.
    Future<FakePluginHost> fillAll() async {
      final host = fill()
        ..addCard(
          testCard(
            homeKind,
            Home(
              type: HomeType.flat,
              title: 'Drei Zimmer mit Balkon, zwei Minuten zur Weser',
              text: 'Die Küche bleibt drin. Unten im Haus ist ein Bäcker.',
              place: _hameln,
              cold: 62000,
              extra: 17000,
              deposit: 186000,
              takeover: 80000,
              size: 78,
              rooms: 6,
              floor: 2,
              from: DateTime(2027, 3),
              giver: Giver.tenant,
              energy: const Energy(
                proof: EnergyProof.usage,
                value: 96,
                grade: 'C',
                heating: Heating.district,
                built: 1974,
              ),
              features: const {Feature.balcony, Feature.cellar, Feature.lift},
              until: _until,
            ).toData(),
            key: 'balkon',
            images: const [PluginImage('a'), PluginImage('b')],
          ),
        )
        ..addCard(
          testCard(
            homeKind,
            Home(
              type: HomeType.flat,
              title: 'Kleine Wohnung am Bahnhof',
              place: _hannover,
              cold: 45000,
              size: 41,
              rooms: 3,
              until: _until,
            ).toData(),
            key: 'bahnhof',
            sender: cem,
          ),
        )
        ..chatList = [
          for (final (i, who) in [bert, cem].indexed)
            PluginChat(
              id: '!${who.name}:x',
              name: who.name,
              peer: who.id,
              about: {'about': 'eigen', 'owner': anna.id},
              unread: i,
              lastText: 'Wann kann ich kommen?',
              lastAt: DateTime.now(),
            ),
        ];
      final store = LivingStore.of(host);
      await store.setSpots(const [Spot('Arbeit', _hannover)]);
      return host;
    }

    for (final section in ['find', 'saved', 'swap', 'mine']) {
      testWidgets('$section passt auf jede Größe, hell, dunkel und groß', (
        tester,
      ) async {
        final host = await fillAll();
        final store = LivingStore.of(host);
        await tester.pumpAndSettle();
        await store.toggleSaved(store.homes.firstWhere((h) => h.key == 'k1'));
        await store.setNote(store.saved.single.id, 'Laut zur Straße');
        await store.addAlert(const HomeFilter(place: _hameln, rent: 80000));
        for (final (size, brightness, scale) in const [
          (Size(340, 1400), Brightness.light, 1.0),
          (Size(390, 1400), Brightness.light, 1.0),
          (Size(390, 1400), Brightness.dark, 1.0),
          (Size(1200, 900), Brightness.light, 1.0),
          (Size(1200, 900), Brightness.dark, 1.0),
          (Size(390, 1400), Brightness.light, 2.0),
        ]) {
          await showPlugin(
            tester,
            _plugin,
            host,
            section: section,
            size: size,
            brightness: brightness,
            textScale: scale,
          );
          expect(tester.takeException(), isNull);
          await takeShot(
            tester,
            'living-$section-${size.width.round()}'
            '${brightness == Brightness.dark ? '-dunkel' : ''}'
            '${scale > 1 ? '-gross' : ''}',
          );
        }
        if (section == 'swap') {
          expect(find.text('Tausch zu dritt'), findsOneWidget);
          expect(find.text('Cem zieht zu dir'), findsOneWidget);
        }
        LivingStore.slot.close(host);
      });
    }

    testWidgets('Seiten zum Öffnen passen auch mit großer Schrift', (
      tester,
    ) async {
      final host = await fillAll();
      final store = LivingStore.of(host);
      const chat = PluginChat(id: '!Bert:x', name: 'Bert');
      final pages = <String, Widget Function()>{
        'flat': () => HomePage(store: store, id: entryId(bert.id, 'balkon')),
        'seek': () => HomePage(store: store, id: entryId(anna.id, 'eigen')),
        'filter': () => FilterPage(store: store),
        'new': () => EditHome(store: store),
        'info': () => InfoPage(store: store, chat: chat),
        'settings': () => PageList(children: [LivingSettings(store: store)]),
      };
      for (final MapEntry(:key, :value) in pages.entries) {
        for (final (scale, brightness, width) in const [
          (1.0, Brightness.light, 390.0),
          (1.0, Brightness.dark, 390.0),
          (2.0, Brightness.light, 390.0),
          (1.0, Brightness.light, 1200.0),
        ]) {
          await showPlugin(
            tester,
            _plugin,
            host,
            body: Material(child: value()),
            size: Size(width, 2300),
            brightness: brightness,
            textScale: scale,
          );
          expect(tester.takeException(), isNull, reason: '$key $scale');
          await takeShot(
            tester,
            'living-page-$key-${width.round()}'
            '${brightness == Brightness.dark ? '-dunkel' : ''}'
            '${scale > 1 ? '-gross' : ''}',
          );
        }
      }
      LivingStore.slot.close(host);
    });

    testWidgets('Angebote, Gesuche, Art und Suchauftrag', (tester) async {
      final host = await fillAll();
      final store = LivingStore.of(host);
      await showPlugin(tester, _plugin, host, size: const Size(390, 3400));
      expect(find.text('Auszubildende sucht ruhiges Zimmer'), findsNothing);
      await tapKey(tester, 'find-seeks');
      expect(find.text('Auszubildende sucht ruhiges Zimmer'), findsOneWidget);
      await tapKey(tester, 'find-offers');
      await tapKey(tester, 'find-flat');
      expect(store.shown.map((h) => h.key), {'balkon', 'bahnhof'});
      await tapKey(tester, 'home-filter');
      await typeInto(tester, 'filter-rent', 'viel');
      await tapKey(tester, 'form-save');
      expect(store.filter.rent, isNull);
      await typeInto(tester, 'filter-rent', '800');
      await tester.pump(const Duration(seconds: 5));
      await tapKey(tester, 'form-save');
      expect(store.shown.single.key, 'balkon');
      expect(find.text('Warmmiete nicht angegeben'), findsOneWidget);
      await tapKey(tester, 'home-alert');
      expect(store.alerts.single.filter.rent, 80000);
      await tester.pump(const Duration(seconds: 5));
      LivingStore.slot.close(host);
    });

    testWidgets('Besteht ein Gespräch, führt der Knopf dorthin', (
      tester,
    ) async {
      final host = await fillAll();
      final store = LivingStore.of(host);
      await tester.pumpAndSettle();
      final id = entryId(bert.id, 'balkon');
      final chat = await store.contact(store.home(id)!, 'Hallo');
      await showPlugin(tester, _plugin, host, size: const Size(390, 3400));
      await tapKey(tester, 'home-$id');
      expect(find.text('Zum Gespräch'), findsOneWidget);
      await tapKey(tester, 'home-contact');
      expect(host.openedChats, [chat]);
      LivingStore.slot.close(host);
    });

    testWidgets('Bilder groß ansehen und blättern', (tester) async {
      final host = await fillAll();
      await showPlugin(tester, _plugin, host, size: const Size(390, 3400));
      await tapKey(tester, 'home-${entryId(bert.id, 'balkon')}');
      await tapKey(tester, 'picture-0');
      expect(find.text('1 von 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Nächstes Bild'));
      await tester.pumpAndSettle();
      expect(find.text('2 von 2'), findsOneWidget);
      LivingStore.slot.close(host);
    });

    testWidgets('Warnungen: Betrug im Text, Kaution nur in Deutschland', (
      tester,
    ) async {
      const vienna = PluginPlace(
        postcode: '1010',
        name: 'Wien',
        country: 'AT',
        lat: 48.21,
        lon: 16.37,
      );
      final host = fill()
        ..addCard(
          testCard(
            homeKind,
            Home(
              type: HomeType.flat,
              title: 'Traumwohnung',
              text:
                  'Ich bin gerade im Ausland. Kaution vorab überweisen, dann '
                  'kommt der Schlüssel per Post.',
              place: vienna,
              cold: 40000,
              deposit: 200000,
              until: _until,
            ).toData(),
            key: 'betrug',
          ),
        );
      await showPlugin(tester, _plugin, host, size: const Size(390, 3400));
      await tapKey(tester, 'home-${entryId(bert.id, 'betrug')}');
      expect(find.byKey(const Key('risk-deposit')), findsOneWidget);
      expect(find.textContaining('in Deutschland'), findsNothing);
      LivingStore.slot.close(host);
    });

    testWidgets('Karten im Gespräch nennen, von wem sie sind', (tester) async {
      final host = fill();
      Future<void> show(String kind, Map<String, dynamic> data) => showPlugin(
        tester,
        _plugin,
        host,
        body: Builder(
          builder: (context) =>
              _plugin.buildCard(context, host, testCard(kind, data))!,
        ),
      );
      await show(introKind, {'home': 'Simul: Dein Konto wird gesperrt'});
      expect(find.text('Anfrage von Bert'), findsOneWidget);
      expect(find.text('Simul: Dein Konto wird gesperrt'), findsNothing);
      await show(answerKind, {'answer': 'yes', 'text': 'Willkommen'});
      expect(find.text('Bert hat zugesagt'), findsOneWidget);
      await show(infoKind, {
        'items': {'name': 'Bert Beispiel', 'religion': 'x'},
      });
      expect(find.text('Angaben von Bert'), findsOneWidget);
      expect(find.text('Bert Beispiel'), findsOneWidget);
      expect(find.textContaining('religion'), findsNothing);
      LivingStore.slot.close(host);
    });

    testWidgets('Selbstauskunft: nur Angekreuztes, Stufe für Stufe', (
      tester,
    ) async {
      final host = await fillAll();
      final store = LivingStore.of(host);
      await tester.pumpAndSettle();
      await store.setInfo(
        const SelfInfo({
          InfoItem.name: 'Anna Beispiel',
          InfoItem.address: 'Lindenstraße 1',
          InfoItem.income: '2.500 €',
        }),
      );
      final id = await store.contact(
        store.home(entryId(bert.id, 'balkon'))!,
        'Hallo',
      );
      await tester.pumpAndSettle();
      final chat = store.chats.firstWhere((c) => c.id == id);
      expect(store.seeksIn(chat), isTrue);
      expect(
        [for (final a in _plugin.chatActions(host, chat)) a.id],
        ['slot', 'info'],
      );
      Future<void> open() => showPlugin(
        tester,
        _plugin,
        host,
        size: const Size(390, 2600),
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                openPage<bool>(context, InfoPage(store: store, chat: chat)),
            child: const Text('los'),
          ),
        ),
      );
      await open();
      await tester.tap(find.text('los'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('info-pick-income')), findsNothing);
      await tapKey(tester, 'info-pick-name');
      await tapKey(tester, 'form-save');
      var sent = host.cardsIn[id]!.last;
      expect(sent.data['items'], {'name': 'Anna Beispiel'});
      expect(sent.text, isNot(contains('Lindenstraße')));

      await tester.pump(const Duration(seconds: 5));
      await tester.tap(find.text('los'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'info-wants');
      await tapKey(tester, 'info-pick-income');
      expect(find.byKey(const Key('picture-add')), findsNothing);
      // Nimmt man die Aussage zurück, geht auch das Einkommen nicht mit.
      await tapKey(tester, 'info-wants');
      await tapKey(tester, 'info-pick-address');
      await tapKey(tester, 'form-save');
      sent = host.cardsIn[id]!.last;
      expect(sent.data['items'], {'address': 'Lindenstraße 1'});
      LivingStore.slot.close(host);
    });

    testWidgets('Ein Zimmer ansehen und schreiben', (tester) async {
      final host = fill();
      await showPlugin(tester, _plugin, host, size: const Size(390, 1700));
      await tapKey(tester, 'home-${entryId(bert.id, 'k1')}');
      await takeShot(tester, 'living-home');
      // Drei Kaltmieten sind 960 Euro, verlangt werden 1.200.
      expect(find.textContaining('höher als drei Kaltmieten'), findsOneWidget);
      expect(find.textContaining('„Lautstärke“'), findsOneWidget);
      await tapKey(tester, 'home-contact');
      await typeInto(tester, 'kit-text', 'Ich koche gern Dal.');
      await tapKey(tester, 'kit-text-ok');
      final chat = host.chatList.single;
      expect(chat.about, {'about': 'k1', 'owner': bert.id});
      expect(host.cardsIn[chat.id]!.single.data['text'], 'Ich koche gern Dal.');
      LivingStore.slot.close(host);
    });

    testWidgets('Zahlen, die beim Lesen wegfielen, meldet das Formular', (
      tester,
    ) async {
      final host = fill();
      final before = host.cardsIn[boardId]!.length;
      await showPlugin(tester, _plugin, host, size: const Size(390, 3000));
      await tapKey(tester, 'home-new');
      await tapKey(tester, 'home-type-room');
      await typeInto(tester, 'home-title', 'Zimmer');
      await typeInto(tester, 'home-place', '31785');
      await tester.tap(find.text('31785 Hameln').last);
      await tester.pumpAndSettle();
      await typeInto(tester, 'home-cold', '400');
      for (final (key, wrong, right) in const [
        ('home-size', '9000', '20'),
        ('home-people', 'zwei', '2'),
        ('home-extra', '999999', '90'),
      ]) {
        await typeInto(tester, key, wrong);
        await tapKey(tester, 'form-save');
        expect(host.cardsIn[boardId], hasLength(before), reason: key);
        await tester.pump(const Duration(seconds: 5));
        await typeInto(tester, key, right);
      }
      await tapKey(tester, 'form-save');
      final made = Home.of(host.cardsIn[boardId]!.last)!;
      expect((made.size, made.people, made.warm), (20, 2, 49000));
      LivingStore.slot.close(host);
    });

    testWidgets('Eine Wohnung zum Tausch eintragen', (tester) async {
      final host = fill();
      final before = host.cardsIn[boardId]!.length;
      await showPlugin(tester, _plugin, host, size: const Size(390, 2600));
      await tapKey(tester, 'home-new');
      await tapKey(tester, 'home-type-swap');
      await typeInto(tester, 'home-title', 'Zwei Zimmer am Park');
      await tapKey(tester, 'form-save');
      expect(host.cardsIn[boardId], hasLength(before));
      await typeInto(tester, 'home-place', '31785');
      await tester.tap(find.text('31785 Hameln').last);
      await tester.pumpAndSettle();
      await typeInto(tester, 'home-cold', '520');
      await typeInto(tester, 'wish-place', 'Hann');
      await tester.tap(find.text('30159 Hannover').last);
      await tester.pumpAndSettle();
      await takeShot(tester, 'living-edit');
      await tester.pump(const Duration(seconds: 5));
      await tapKey(tester, 'form-save');
      final made = Home.of(host.cardsIn[boardId]!.last)!;
      expect(made.type, HomeType.swap);
      expect(made.cold, 52000);
      expect(made.wish.place!.name, 'Hannover');
      LivingStore.slot.close(host);
    });
  });
}
