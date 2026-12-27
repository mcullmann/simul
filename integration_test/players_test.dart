// Ende-zu-Ende-Test für Mitspieler: Rust-Kern und lokaler Wegwerf-Testserver.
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
import 'package:messenger/src/plugins/players/area.dart';
import 'package:messenger/src/plugins/players/game.dart';
import 'package:messenger/src/plugins/players/shelf.dart';
import 'package:messenger/src/plugins/players/table.dart';
import 'package:messenger/src/plugins/players/table_page.dart';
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

  Future<void> use(Future<void> Function(RoundStore store) act) async {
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
      final host = container.listen(pluginHostProvider('players'), (_, _) {});
      const area = PlayArea();
      final store = area.storeOf(host.read());
      await until('Bereich geladen', () => store.ready && store.restored);
      await act(store);
      area.slot.close(host.read());
    } finally {
      container.dispose();
    }
  }
}

Future<Party> partyIn(PluginHost host, String chat, int size) async => Party(
  await host
      .members(chat)
      .firstWhere((all) => all.where((m) => !m.invited).length == size)
      .timeout(const Duration(minutes: 1)),
);

Future<List<PluginCard>> cardsIn(
  PluginHost host,
  String chat,
  bool Function(List<PluginCard> cards) ready,
) async {
  // Nach einem Neustart ist nur das Jüngste geladen, wie auf der Seite auch.
  for (var i = 0; i < 8 && !await host.loadOlder(chat); i++) {}
  return host
      .cards(chat)
      .firstWhere((cards) => ready(cards) && !cards.any((c) => c.pending))
      .timeout(const Duration(minutes: 1));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    expectLocal(homeserver);
    await RustLib.init();
  });

  test('Runde, Spieltisch und Ergebnis mit zwei Konten', () async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final anna = Person('spielanna$stamp');
    final bert = Person('spielbert$stamp');
    addTearDown(() {
      for (final person in [anna, bert]) {
        person.dir.deleteSync(recursive: true);
      }
    });
    final tomorrow = addDays(dayOf(DateTime.now()), 1);

    await bert.use((_) async {});
    await anna.use((store) async {
      final board = await store.host.createBoard(
        'Spiele $stamp',
        access: BoardAccess.closed,
      );
      await until('Tafel', () => store.board(board) != null);
      await store.host.inviteToBoard(board, bert.id);
      await store.offer(
        board,
        Round(
          title: 'Spieleabend',
          topic: 'board',
          start: timeOn(tomorrow, 19 * 60),
          seats: 3,
          more: const Game(name: 'Catan', private: true).toData(),
        ),
        text: 'Spieleabend',
        spot: 'Lindenstraße 5',
      );
      await until('Runde', () => store.mine.length == 1);
    });

    await bert.use((store) async {
      await until('Tafel', () => store.invitations.isNotEmpty);
      await store.host.joinBoard(store.invitations.single);
      await until('Runde', () => store.rounds.isNotEmpty);
      expect(Game.of(store.rounds.single.value).private, isTrue);
      await store.ask(store.rounds.single);
    });

    await anna.use((store) async {
      await until('Anfrage', () => store.requests.isNotEmpty);
      await store.accept(store.requests.single);
      await until('Gruppe', () => store.groups.isNotEmpty);
      final chat = store.groups.single.id;
      // Bert ist erst eingeladen und muss die Auswahl trotzdem lesen können.
      final party = await partyIn(store.host, chat, 1);
      await savePick(
        store.host,
        chat,
        party,
        const [],
        const Pick(brings: [OwnGame('Catan', min: 3, max: 4)]),
      );
      await cardsIn(
        store.host,
        chat,
        (cards) => cards.any((c) => c.kind == pickKind),
      );
    });

    await bert.use((store) async {
      await until('dabei', () => store.groups.isNotEmpty);
      final chat = store.groups.single.id;
      final party = await partyIn(store.host, chat, 2);
      final cards = await cardsIn(
        store.host,
        chat,
        (cards) => cards.any((c) => c.kind == pickKind),
      );
      final table = tableOf(picksIn(cards, party.ids), 2);
      expect(table.single.game.name, 'Catan');
      expect(table.single.bringers, [anna.id]);
      await savePick(
        store.host,
        chat,
        party,
        cards,
        const Pick(likes: ['catan']),
      );
      await store.host.post(
        chat,
        Draw.make([...party.ids], 1).toDraft(party.plain),
      );
      await store.host.post(
        chat,
        Result(
          game: 'Catan',
          players: [...party.ids],
          winners: {bert.id},
          points: {bert.id: 10},
        ).toDraft(party.plain),
      );
      await cardsIn(
        store.host,
        chat,
        (cards) => cards.any((c) => c.kind == resultKind),
      );
    });

    await anna.use((store) async {
      await until('Gruppe', () => store.groups.isNotEmpty);
      final chat = store.groups.single.id;
      final party = await partyIn(store.host, chat, 2);
      final cards = await cardsIn(
        store.host,
        chat,
        (cards) => cards.any((c) => c.kind == resultKind),
      );
      final table = tableOf(picksIn(cards, party.ids), 2);
      expect(table.single.fans, [bert.id]);
      final draw = cards.firstWhere((c) => c.kind == drawKind);
      expect(Draw.of(draw)!.teams.single.toSet(), {anna.id, bert.id});
      final result = Result.of(cards.firstWhere((c) => c.kind == resultKind))!;
      expect(result.winners, {bert.id});
      expect(result.points, {bert.id: 10});
    });
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('Zwei Zusagen zugleich ergeben auf dem Server eine Gruppe', () async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final anna = Person('gastanna$stamp');
    final others = [Person('gastbert$stamp'), Person('gastcem$stamp')];
    addTearDown(() {
      for (final person in [anna, ...others]) {
        person.dir.deleteSync(recursive: true);
      }
    });
    for (final person in others) {
      await person.use((_) async {});
    }
    await anna.use((store) async {
      final board = await store.host.createBoard(
        'Gleichzeitig $stamp',
        access: BoardAccess.closed,
      );
      await until('Tafel', () => store.board(board) != null);
      for (final person in others) {
        await store.host.inviteToBoard(board, person.id);
      }
      await store.offer(
        board,
        Round(
          title: 'Doppelkopf',
          topic: 'board',
          start: timeOn(addDays(dayOf(DateTime.now()), 1), 19 * 60),
          seats: 3,
          more: const Game(name: 'Doppelkopf', private: false).toData(),
        ),
        text: 'Doppelkopf',
        spot: 'Bücherei',
      );
      await until('Runde', () => store.mine.length == 1);
    });
    for (final person in others) {
      await person.use((store) async {
        await until('Tafel', () => store.invitations.isNotEmpty);
        await store.host.joinBoard(store.invitations.single);
        await until('Runde', () => store.rounds.isNotEmpty);
        await store.ask(store.rounds.single);
      });
    }
    await anna.use((store) async {
      await until('zwei Anfragen', () => store.requests.length == 2);
      await Future.wait([...store.requests].map(store.accept));
      await until('beide vergeben', () => store.mine.single.value.taken == 2);
      await until('Gruppe', () => store.groups.isNotEmpty);
      // Eine zweite Gruppe käme verzögert.
      await Future<void>.delayed(const Duration(seconds: 3));
      final members = await store.host
          .members(store.groups.single.id)
          .firstWhere((all) => all.length == 3)
          .timeout(const Duration(minutes: 1));
      expect(
        {for (final member in members) member.user.id},
        {anna.id, for (final person in others) person.id},
      );
    });
  }, timeout: const Timeout(Duration(minutes: 8)));
}
