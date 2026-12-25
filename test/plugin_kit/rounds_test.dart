import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugin/kit/rounds/rounds.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/rounds.dart';

RoundStore _open(FakePluginHost host) =>
    RoundStore(host, fits: (round, wish) => wish.topics.contains(round.topic));

void main() {
  group('Eine Runde', () {
    test('steht bis zu ihrem Beginn an der Tafel', () {
      final round = testRound();
      expect(round.isOpen(soon(1)), isTrue);
      expect(round.isOpen(soon(3)), isFalse);
      expect(round.copyWith(cancelled: true).isOpen(soon(1)), isFalse);
    });

    test('regelmäßig: nächster Tag, auch über die Zeitumstellung', () {
      final round = testRound(start: DateTime(2027, 3, 1, 7, 15), days: {1, 3});
      expect(
        round.next(DateTime(2027, 3, 26, 8)),
        DateTime(2027, 3, 29, 7, 15),
      );
      expect(
        round.next(DateTime(2027, 3, 29, 8)),
        DateTime(2027, 3, 31, 7, 15),
      );
      expect(round.when(DateTime(2027, 3, 26)), 'Mo, Mi um 7:15');
      expect(showWeekdays({1, 2, 3, 4, 5}), 'Mo bis Fr');
    });

    test('Fremde Angaben werden geprüft', () {
      final data = testRound().toData();
      expect(Round.of(testCard(roundKind, {...data, 'seats': 9999})), isNull);
      expect(Round.of(testCard(roundKind, {...data, 'title': ' '})), isNull);
      final forever = Round.of(
        testCard(roundKind, {
          ...data,
          'days': [1, 9, 'x'],
          'until': DateTime(2090).millisecondsSinceEpoch,
        }),
      )!;
      expect(forever.days, {1});
      expect(forever.until!.isBefore(soon(61)), isTrue);
    });
  });

  test('Ein Gesuch passt nach Zeit und Entfernung', () {
    final wish = Wish(
      topics: const ['food'],
      until: soon(10),
      times: const {DayPart.evening, DayPart.weekendEvening},
      place: hannover,
    );
    final now = DateTime.now();
    expect(wish.suits(testRound(), now), isFalse, reason: '45 km');
    expect(wish.suits(testRound(place: hannover), now), isTrue);
    expect(wish.suits(testRound(place: null), now), isTrue);
    expect(
      wish.suits(testRound(place: hannover, start: soon(2, 10)), now),
      isFalse,
    );
  });

  group('Wer anbietet', () {
    late FakePluginHost host;
    late RoundStore store;
    late Entry<Round> round;

    setUp(() async {
      host = roundHost();
      store = _open(host);
      await settle();
      round = (await store.offer(
        boardId,
        testRound(),
        text: 'Kochen',
        spot: 'Lindenstraße 5',
      ))!;
      await settle();
    });
    tearDown(() => store.dispose());

    test('der Treffpunkt steht nicht auf der Tafel', () {
      expect(
        '${host.cardsIn[boardId]!.single.data}',
        isNot(contains('Linden')),
      );
    });

    test('sieht Anfragen und sagt zu: Gruppe, Treffpunkt, Plätze', () async {
      host.signalList = [
        testSignal('ask', {'round': round.key, 'note': 'Gern', 'seats': 2}),
        testSignal('ask', {'round': 'fremd'}, from: cem),
      ];
      host.changed();
      await settle();
      expect(store.requests.single.note, 'Gern');
      expect(host.notes.single, contains('möchte mitmachen'));

      await store.accept(store.requests.single);
      await settle();
      final group = host.chatList.single;
      expect(group.isGroup, isTrue);
      expect(group.about, {'about': round.key, 'owner': anna.id});
      expect(host.invited, [(group.id, bert.id)]);
      final (_, meet) = Meet.latest(host.cardsIn[group.id]!, anna.id)!;
      expect(meet.spot, 'Lindenstraße 5');
      expect(store.mine.single.value.taken, 2);
      expect(store.requests, isEmpty);

      // Der Nächste kommt in dieselbe Gruppe und kann den Treffpunkt lesen.
      host.membersIn[group.id] = [
        const PluginMember(user: anna, isOwn: true, moderates: true),
        const PluginMember(user: bert),
      ];
      host.signalList = [
        testSignal('ask', {'round': round.key}, from: cem),
      ];
      host.changed();
      await settle();
      await store.accept(store.requests.single);
      await settle();
      expect(host.chatList, hasLength(1));
      expect(host.cardsIn[group.id], hasLength(1));
      expect(store.mine.single.value.taken, 3);

      // Wer geht, macht seine Plätze frei.
      host.membersIn[group.id] = [
        const PluginMember(user: anna, isOwn: true, moderates: true),
        const PluginMember(user: cem),
      ];
      host.changed();
      await settle();
      expect(store.mine.single.value.taken, 1);
    });

    test('lehnt ab', () async {
      host.signalList = [
        testSignal('ask', {'round': round.key}),
      ];
      host.changed();
      await settle();
      await store.decline(store.requests.single);
      expect(host.sentSignals.single.$2, 'no');
      expect(host.signalList, isEmpty);
    });

    test('wer eingeladen wurde und anfragt, ist sofort dabei', () async {
      await store.invite(round, bert.id);
      host.signalList = [
        testSignal('ask', {'round': round.key}),
      ];
      host.changed();
      await settle();
      expect(host.invited.single.$2, bert.id);
    });

    test('sagt ab: von der Tafel weg, in der Gruppe zu lesen', () async {
      host.signalList = [
        testSignal('ask', {'round': round.key}),
      ];
      host.changed();
      await settle();
      await store.accept(store.requests.single);
      await settle();
      await store.cancel(store.mine.single, text: 'Abgesagt');
      await settle();
      expect(store.rounds, isEmpty);
      final cards = host.cardsIn[host.chatList.single.id]!;
      expect(Meet.latest(cards, anna.id)!.$2.cancelled, isTrue);
    });

    test('findet passende Gesuche', () async {
      host.addCard(
        testCard(
          wishKind,
          Wish(topics: const ['food'], until: soon(9)).toData(),
        ),
      );
      host.addCard(
        testCard(
          wishKind,
          Wish(topics: const ['walk'], until: soon(9)).toData(),
          sender: cem,
        ),
      );
      await settle();
      expect(store.wishesFor(round).map((w) => w.sender.name), ['Bert']);
    });
  });

  group('Wer mitmacht', () {
    late FakePluginHost host;
    late RoundStore store;

    setUp(() async {
      host = roundHost();
      host.cardsIn[boardId] = [roundCardOf(testRound())];
      store = _open(host);
      await settle();
    });
    tearDown(() => store.dispose());

    PluginChat invitation(PluginUser from) => PluginChat(
      id: '!gruppe:matrix.test',
      name: 'Zusammen kochen',
      peer: from.id,
      isGroup: true,
      isRequest: true,
    );

    test('fragt an, die Zusage nimmt Simul an', () async {
      await store.ask(store.rounds.single, note: 'Gern');
      final (to, kind, data) = host.sentSignals.single;
      expect((to, kind), (bert.id, 'ask'));
      expect(data, {'round': 'r1', 'note': 'Gern'});
      expect(store.asked(store.rounds.single), AskState.sent);
      host.chatList = [invitation(bert)];
      host.changed();
      await settle();
      expect(host.chatList.single.isRequest, isFalse);
      expect(host.notes.single, 'Du bist dabei: Zusammen kochen');
    });

    test('Einladungen von anderen bleiben eine Anfrage', () async {
      await store.ask(store.rounds.single);
      host.chatList = [invitation(cem)];
      host.changed();
      await settle();
      expect(host.chatList.single.isRequest, isTrue);
    });

    test('erfährt von einer Absage und einer Einladung', () async {
      final round = store.rounds.single;
      host.signalList = [
        testSignal('invite', {'round': 'r1'}),
      ];
      host.changed();
      await settle();
      expect(store.invitedTo.single.id, round.id);
      await store.ask(round);
      expect(store.invitedTo, isEmpty);
      host.signalList = [
        testSignal('no', {'round': 'r1'}),
        testSignal('no', {'round': 'r1'}, from: cem),
      ];
      host.changed();
      await settle();
      expect(store.asked(round), AskState.declined);
      expect(host.signalList, isEmpty);
    });

    test('zieht zurück, die Anfrage verschwindet beim Gastgeber', () async {
      await store.ask(store.rounds.single);
      await store.withdraw(store.rounds.single);
      expect(host.sentSignals.last.$2, 'out');
      expect(store.asked(store.rounds.single), isNull);
    });

    test('der Stand überlebt einen Neustart', () async {
      await store.ask(store.rounds.single);
      await settle();
      final again = _open(host);
      await settle();
      expect(again.asked(again.rounds.single), AskState.sent);
      again.dispose();
    });
  });
}
