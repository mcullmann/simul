// Ende-zu-Ende-Test für Mitfahren: Rust-Kern und lokaler Wegwerf-Testserver.
// Der Kern hält ein Konto, deshalb kommen beide Personen nacheinander dran.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:messenger/src/auth/session_controller.dart';
import 'package:messenger/src/notify/notifier.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/areas.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugin/kit/rounds/rounds.dart';
import 'package:messenger/src/plugin/registry.dart';
import 'package:messenger/src/plugins/rides/area.dart';
import 'package:messenger/src/plugins/rides/ride.dart';
import 'package:messenger/src/plugins/rides/store.dart';
import 'package:messenger/src/rust/frb_generated.dart';

import 'support.dart';

final homeserver =
    Platform.environment['MESSENGER_CALLTEST_HOMESERVER'] ??
    'http://127.0.0.1:6168';

Future<void> until(String what, bool Function() ready) async {
  for (var i = 0; i < 600; i++) {
    if (ready()) return;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  fail('Zeit abgelaufen: $what');
}

/// Eine Person mit eigenem Verzeichnis. Ihre Sitzung bleibt darin liegen.
class Person {
  Person(this.name) : dir = Directory.systemTemp.createTempSync('simul-e2e-');

  final String name;
  final Directory dir;
  bool _known = false;

  String get id => '@$name:matrix.test';

  Future<void> use(Future<void> Function(RideStore store) act) async {
    final container = ProviderContainer(
      overrides: [
        appDirProvider.overrideWith((ref) async => dir),
        secretStoreProvider.overrideWith(
          (ref) async => FileSecretStore(File('${dir.path}/session.json')),
        ),
        systemNotifierProvider.overrideWithValue(SilentNotifier()),
        showAreasProvider.overrideWithValue(true),
      ],
    );
    try {
      final restored = await container.read(sessionProvider.future);
      if (!_known) {
        await registerTestUser(homeserver, name, 'pw-$name');
        await container
            .read(sessionProvider.notifier)
            .login(
              homeserver: homeserver,
              username: name,
              password: 'pw-$name',
            );
        _known = true;
      } else {
        expect(restored?.userId, id, reason: 'Sitzung wiederhergestellt');
      }
      final host = container.listen(pluginHostProvider('rides'), (_, _) {});
      const area = RideArea();
      final store = area.ridesOf(host.read());
      await until('Bereich geladen', () => store.ready && store.restored);
      await act(store);
      area.slot.close(host.read());
    } finally {
      container.dispose();
    }
  }
}

PluginPlace _place(String postcode, String name, double lat, double lon) =>
    PluginPlace(
      postcode: postcode,
      name: name,
      country: 'DE',
      lat: lat,
      lon: lon,
    );

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    expectLocal(homeserver);
    await RustLib.init();
  });

  test('Pendelfahrt: Anfrage, Zusage, Ausfall und Absage', () async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final anna = Person('fahranna$stamp');
    final bert = Person('fahrbert$stamp');
    addTearDown(() {
      for (final person in [anna, bert]) {
        person.dir.deleteSync(recursive: true);
      }
    });
    final hameln = _place('31785', 'Hameln', 52.10, 9.36);
    final springe = _place('31832', 'Springe', 52.21, 9.55);
    final hannover = _place('30159', 'Hannover', 52.37, 9.74);
    const plate = 'HM-XY 123';

    Future<Meet> meetIn(RideStore store, bool Function(Meet meet) ready) async {
      final group = store.groups.single;
      for (var i = 0; i < 8 && !await store.host.loadOlder(group.id); i++) {}
      return store.host
          .cards(group.id)
          .map((cards) => Meet.latest(cards, anna.id)?.$2)
          .firstWhere((meet) => meet != null && ready(meet))
          .timeout(const Duration(minutes: 1))
          .then((meet) => meet!);
    }

    await bert.use((_) async {});
    await anna.use((store) async {
      final board = await store.host.createBoard(
        'Fahrten $stamp',
        access: BoardAccess.closed,
      );
      await until('Tafel', () => store.board(board) != null);
      await store.host.inviteToBoard(board, bert.id);
      final now = DateTime.now();
      final ride = Round(
        title: 'Woanders hin',
        topic: 'commute',
        start: timeOn(now, 7 * 60),
        days: const {1, 2, 3, 4, 5},
        until: now.add(Round.regularLife),
        seats: 1,
        place: hameln,
        more: Ride(to: hannover, back: 17 * 60).toData(),
      );
      await store.offer(
        board,
        ride,
        text: 'Fahrt',
        spot: 'P+R Süd',
        note: plate,
      );
      await until('Fahrt', () => store.mine.length == 1);
      final card = store.mine.single.card;
      expect('${card.data} ${card.text}', isNot(contains(plate)));
    });

    await bert.use((store) async {
      await until('Tafel', () => store.invitations.isNotEmpty);
      await store.host.joinBoard(store.invitations.single);
      await until('Fahrt', () => store.rounds.isNotEmpty);
      final round = store.rounds.single;
      expect(round.value.title, 'Hameln nach Hannover');
      await store.ask(
        round,
        note: 'Musterweg 5',
        more: RideAsk(from: springe, to: hannover, days: const {1}).toData(),
      );
    });

    await anna.use((store) async {
      await until('Anfrage', () => store.requests.isNotEmpty);
      await store.accept(store.requests.single);
      await until(
        'Plätze je Tag',
        () => store.mine.single.value.used['out1'] == 1,
      );
      final round = store.mine.single.value;
      // Nur montags hin ist der eine Platz vergeben.
      expect(round.used, {'out1': 1});
      expect(round.freeIn({'back1'}), 1);
      await until('Gruppe', () => store.groups.isNotEmpty);
      expect(store.groups.single.name, 'Fahrt');
      final day = Ride.days(round, store.now).first;
      await store.setOff(
        store.mine.single,
        day,
        off: true,
        asText: (_) => 'Fahrt',
      );
      await until('fällt aus', () => store.mine.single.value.off.isNotEmpty);
      await meetIn(store, (meet) => meet.off.isNotEmpty);
    });

    await bert.use((store) async {
      await until('dabei', () => store.groups.isNotEmpty);
      final meet = await meetIn(store, (meet) => meet.off.isNotEmpty);
      expect((meet.spot, meet.note), ('P+R Süd', plate));
      await until('Karte', () => store.rounds.isNotEmpty);
      expect(RideAsk.of(store.ownAsk(store.rounds.single))!.days, {1});
    });

    await anna.use((store) async {
      await until('Fahrt', () => store.mine.isNotEmpty);
      await until('Gruppe', () => store.groups.isNotEmpty);
      final key = store.mine.single.key;
      await until('Einstieg', () => store.askOf(key, bert.id).note != '');
      await store.cancel(store.mine.single, text: 'Abgesagt');
      expect(store.askOf(key, bert.id).note, '');
      expect(store.noteOf(key), '');
      await meetIn(store, (meet) => meet.cancelled);
    });

    await bert.use((store) async {
      await until('Gruppe', () => store.groups.isNotEmpty);
      final meet = await meetIn(store, (meet) => meet.cancelled);
      expect((meet.spot, meet.note), ('', ''));
    });
  }, timeout: const Timeout(Duration(minutes: 8)));
}
