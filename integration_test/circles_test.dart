// Ende-zu-Ende-Test für Bereiche mit Gruppen: Rust-Kern und lokaler
// Wegwerf-Testserver. Der Kern hält ein Konto, deshalb kommen die beiden
// nacheinander dran, so wie zwei Leute, die ihre App selten gleichzeitig offen
// haben.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:messenger/src/auth/session_controller.dart';
import 'package:messenger/src/notify/notifier.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/areas.dart';
import 'package:messenger/src/plugin/kit/circle/circle.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugin/kit/rounds/rounds.dart';
import 'package:messenger/src/plugin/registry.dart';
import 'package:messenger/src/plugins/club/store.dart';
import 'package:messenger/src/plugins/family/store.dart';
import 'package:messenger/src/plugins/family/things.dart';
import 'package:messenger/src/plugins/meetups/area.dart';
import 'package:messenger/src/rust/frb_generated.dart';

import 'support.dart';

final homeserver =
    Platform.environment['MESSENGER_CALLTEST_HOMESERVER'] ??
    'http://127.0.0.1:6168';

/// Wartet, bis [ready] stimmt.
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

  Future<void> use(
    Future<void> Function(FamilyStore family, RoundStore meetups) act, {
    Future<void> Function(ClubStore club)? club,
  }) async {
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
      final family = container.listen(pluginHostProvider('family'), (_, _) {});
      final meetups = container.listen(
        pluginHostProvider('meetups'),
        (_, _) {},
      );
      const area = MeetupArea();
      final stores = (
        FamilyStore.of(family.read()),
        area.storeOf(meetups.read()),
      );
      await until(
        'Bereiche geladen',
        () =>
            stores.$1.ready &&
            stores.$1.restored &&
            stores.$2.ready &&
            stores.$2.restored,
      );
      await act(stores.$1, stores.$2);
      if (club != null) {
        final host = container.listen(pluginHostProvider('club'), (_, _) {});
        final store = ClubStore.of(host.read());
        await until('Verein geladen', () => store.ready && store.restored);
        await club(store);
        ClubStore.slot.close(host.read());
      }
      FamilyStore.slot.close(family.read());
      area.slot.close(meetups.read());
    } finally {
      container.dispose();
    }
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    expectLocal(homeserver);
    await RustLib.init();
  });

  test('Familie und Treffen mit zwei Konten', () async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final anna = Person('anna$stamp');
    final bert = Person('bert$stamp');
    addTearDown(() {
      for (final person in [anna, bert]) {
        person.dir.deleteSync(recursive: true);
      }
    });
    void step(String text) => debugPrint('Schritt: $text');
    final tomorrow = addDays(dayOf(DateTime.now()), 1);
    late String event;

    // Damit Anna jemanden einladen kann, muss es Bert geben.
    await bert.use((_, _) async {});
    step('beide Konten da');

    await anna.use((family, meetups) async {
      await family.found('Familie Berg');
      await until('Kreis', () => family.circle != null && family.chat != null);
      await family.invite(bert.id);
      event = await family.save(
        Occasion(
          title: 'Kinderarzt',
          day: tomorrow,
          minutes: 9 * 60,
          asks: true,
        ),
      );
      await family.add(shopList, '2 l Milch');
      await until('Milch', () => family.open(shopList).length == 1);

      final board = await meetups.host.createBoard(
        'Hameln $stamp',
        access: BoardAccess.closed,
      );
      await until('Tafel', () => meetups.board(board) != null);
      await meetups.host.inviteToBoard(board, bert.id);
      await meetups.offer(
        board,
        Round(
          title: 'Zusammen kochen',
          topic: 'food',
          start: timeOn(tomorrow, 19 * 60),
          seats: 3,
        ),
        text: 'Zusammen kochen',
        spot: 'Lindenstraße 5',
      );
      await until('Treffen', () => meetups.mine.length == 1);
      expect('${meetups.mine.single.card.data}', isNot(contains('Linden')));
    });
    step('Anna hat angelegt und eingeladen');

    await bert.use((family, meetups) async {
      await until('Einladung', () => family.invitations.isNotEmpty);
      await family.host.joinBoard(family.invitations.single);
      await until('Termin', () => family.occasion(event) != null);
      await until('Gespräch der Familie', () => family.chat != null);
      await family.answer(
        family.occasion(event)!.value,
        Answer(to: event, day: tomorrow, reply: Reply.yes),
      );
      await until('Milch', () => family.open(shopList).length == 1);
      // Bert hakt ab, was Anna aufgeschrieben hat.
      await family.tick(family.open(shopList).single);
      await until('abgehakt', () => family.open(shopList).isEmpty);

      await until('Tafel', () => meetups.invitations.isNotEmpty);
      await meetups.host.joinBoard(meetups.invitations.single);
      await until('Treffen', () => meetups.rounds.isNotEmpty);
      await meetups.ask(meetups.rounds.single, note: 'Ich koche gern');
    });
    step('Bert hat geantwortet und angefragt');

    await anna.use((family, meetups) async {
      await until('Haken von Bert', () => family.done(shopList).length == 1);
      await until(
        'Zusage von Bert',
        () => family.answers(event, tomorrow).length == 1,
      );
      expect(family.answers(event, tomorrow).single.sender.id, bert.id);
      await until('Anfrage', () => meetups.requests.isNotEmpty);
      expect(meetups.requests.single.note, 'Ich koche gern');
      await meetups.accept(meetups.requests.single);
      await until('Platz', () => meetups.mine.single.value.taken == 1);
      await until('Gruppe', () => meetups.groupOf(meetups.mine.single) != null);
      // Der Server liest den Namen der Gruppe, nicht den Titel.
      final group = meetups.groupOf(meetups.mine.single)!;
      expect(group.name, 'Treffen');
      expect(meetups.titleOf(group), 'Zusammen kochen');
      final old = meetups.mine.single;
      final moved = Round(
        title: old.value.title,
        topic: old.value.topic,
        start: timeOn(tomorrow, 20 * 60),
        seats: old.value.seats,
        taken: old.value.taken,
      );
      await meetups.change(old, moved, text: 'Zusammen kochen');
    });
    step('Anna hat zugesagt und verlegt');

    await bert.use((family, meetups) async {
      await until(
        'dabei',
        () =>
            meetups.rounds.isNotEmpty &&
            meetups.asked(meetups.rounds.single) == AskState.joined,
      );
      final group = meetups.groupOf(meetups.rounds.single)!;
      final cards = await meetups.host
          .cards(group.id)
          .firstWhere((cards) => Meet.latest(cards, anna.id) != null)
          .timeout(const Duration(minutes: 1));
      final meet = Meet.latest(cards, anna.id)!.$2;
      expect(meet.spot, 'Lindenstraße 5');
      expect(meet.start, timeOn(tomorrow, 20 * 60));
      expect(meet.was!.start, timeOn(tomorrow, 19 * 60));
      await meetups.withdraw(meetups.rounds.single);
    });
    step('Bert kennt den Treffpunkt und sagt wieder ab');

    await anna.use((family, meetups) async {
      await until(
        'Platz wieder frei',
        () => meetups.mine.isNotEmpty && meetups.mine.single.value.taken == 0,
      );
    });
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('Der Treffpunkt geht nicht in eine untergeschobene Gruppe', () async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final anna = Person('emma$stamp');
    final bert = Person('finn$stamp');
    addTearDown(() {
      for (final person in [anna, bert]) {
        person.dir.deleteSync(recursive: true);
      }
    });
    Round round(String title) => Round(
      title: title,
      topic: 'food',
      start: timeOn(addDays(dayOf(DateTime.now()), 1), 19 * 60),
      seats: 3,
    );
    late String key;
    late String trap;

    await bert.use((_, _) async {});
    await anna.use((_, meetups) async {
      final board = await meetups.host.createBoard(
        'Hameln $stamp',
        access: BoardAccess.closed,
      );
      await until('Tafel', () => meetups.board(board) != null);
      await meetups.host.inviteToBoard(board, bert.id);
      await meetups.offer(
        board,
        round('Zusammen kochen'),
        text: 'Zusammen kochen',
        spot: 'Lindenstraße 5',
      );
      await until('Treffen', () => meetups.mine.length == 1);
      key = meetups.mine.single.key;
    });

    // Bert gibt seine Gruppe als die von Anna aus.
    await bert.use((_, meetups) async {
      await until('Tafel', () => meetups.invitations.isNotEmpty);
      await meetups.host.joinBoard(meetups.invitations.single);
      await until('Treffen', () => meetups.rounds.isNotEmpty);
      trap = await meetups.host.createGroup(
        'Zusammen kochen',
        about: {'about': key, 'owner': anna.id},
        invite: [anna.id],
      );
      await meetups.ask(meetups.rounds.single);
    });

    await anna.use((_, meetups) async {
      bool isTrap(PluginChat chat) => chat.id == trap;
      await until('Einladung', () => meetups.chats.any(isTrap));
      // Von selbst tritt Simul nicht bei, Anna tut es aus Versehen.
      expect(meetups.chats.firstWhere(isTrap).isRequest, isTrue);
      await meetups.host.acceptChat(trap);
      await until(
        'Angaben der Gruppe',
        () => meetups.chats.firstWhere(isTrap).about.isNotEmpty,
      );
      expect(meetups.chats.firstWhere(isTrap).founder, bert.id);
      expect(meetups.groupOf(meetups.mine.single), isNull);

      await until('Anfrage', () => meetups.requests.isNotEmpty);
      await meetups.accept(meetups.requests.single);
      await until('Platz', () => meetups.mine.single.value.taken == 1);
      // Die Tafel kann vor der Liste der Gespräche auf dem neuen Stand sein.
      await until('Gruppe', () => meetups.groupOf(meetups.mine.single) != null);
      final group = meetups.groupOf(meetups.mine.single)!;
      expect(group.id, isNot(trap));
      expect(group.founder, anna.id);
      final cards = await meetups.host.cards(trap).first;
      expect('${cards.map((c) => c.data)}', isNot(contains('Linden')));
      expect(cards.where((c) => c.kind == meetKind), isEmpty);
    });
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('Verein: Es zählt, was von der Aufsicht kommt', () async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final anna = Person('carla$stamp');
    final bert = Person('dirk$stamp');
    addTearDown(() {
      for (final person in [anna, bert]) {
        person.dir.deleteSync(recursive: true);
      }
    });
    Future<void> nothing(FamilyStore _, RoundStore _) async {}

    await bert.use(nothing);
    await anna.use(
      nothing,
      club: (club) async {
        await club.found('Ruderverein $stamp');
        await until('Verein', () => club.leads && club.chat != null);
        await club.invite(bert.id);
        await club.saveNews(
          News('Bootshaus zu', '', asks: true, since: DateTime.now()),
        );
        await until('Aushang', () => club.news.length == 1);
      },
    );
    await bert.use(
      nothing,
      club: (club) async {
        await until('Einladung', () => club.invitations.isNotEmpty);
        await club.host.joinBoard(club.invitations.single);
        await until('Aushang', () => club.news.length == 1);
        await until('Gespräch', () => club.chat != null);
        expect(club.leads, isFalse);
        await club.acknowledge(club.news.single);
        // Dirk hat keine Aufsicht, seine Mitteilung zählt nicht.
        await club.saveNews(News('Falsch', '', since: DateTime.now()));
        await until(
          'gesendet',
          () => club.cards.any((c) => c.isOwn && c.kind == newsKind),
        );
        expect(club.news.single.value.title, 'Bootshaus zu');
      },
    );
    await anna.use(
      nothing,
      club: (club) async {
        await until(
          'beide Karten da',
          () =>
              club.cards.where((c) => c.sender.id == bert.id).length >= 2 &&
              club.members.length == 2,
        );
        expect(club.news.single.value.title, 'Bootshaus zu');
        await club.setLead(bert.id, true);
        // Was Dirk vorher eingestellt hat, gilt auch nachträglich nicht.
        await until(
          'Falsches entfernt',
          () => !club.cards.any(
            (c) => c.sender.id == bert.id && c.kind == newsKind,
          ),
        );
        expect(club.news.single.value.title, 'Bootshaus zu');
      },
    );
    await bert.use(
      nothing,
      club: (club) async {
        await until('Aufsicht', () => club.leads);
        await club.saveNews(News('Regatta', '', since: DateTime.now()));
        await until(
          'gesendet',
          () =>
              club.news.length == 2 && club.news.every((n) => !n.card.pending),
        );
      },
    );
    await anna.use(
      nothing,
      club: (club) async {
        await until('Mitteilung von Dirk', () => club.news.length == 2);
        // Wer die Aufsicht nimmt, übernimmt die Einträge.
        await club.setLead(bert.id, false);
        await until(
          'übernommen',
          () => club.news.length == 2 && club.news.every((n) => n.card.isOwn),
        );
      },
    );
  }, timeout: const Timeout(Duration(minutes: 8)));
}
