import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugins/living/home.dart';
import 'package:messenger/src/plugins/living/living_plugin.dart';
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

    for (final section in ['find', 'swap', 'mine']) {
      testWidgets('$section passt auf Telefon und Fenster', (tester) async {
        final host = fill();
        for (final size in const [
          Size(340, 700),
          Size(390, 844),
          Size(1200, 800),
        ]) {
          await showPlugin(tester, _plugin, host, section: section, size: size);
          expect(tester.takeException(), isNull);
          await takeShot(tester, 'living-$section-${size.width.round()}');
        }
        if (section == 'swap') {
          expect(find.text('Tausch zu dritt'), findsOneWidget);
          expect(find.text('Cem zieht zu dir'), findsOneWidget);
        }
        LivingStore.slot.close(host);
      });
    }

    testWidgets('Ein Zimmer ansehen und schreiben', (tester) async {
      final host = fill();
      await showPlugin(tester, _plugin, host, size: const Size(390, 1700));
      await tester.tap(find.text('Helles Zimmer in Dreier-WG, Altstadt'));
      await tester.pumpAndSettle();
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
