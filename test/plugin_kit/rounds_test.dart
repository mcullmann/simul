import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugin/kit/rounds/rounds.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/rounds.dart';

RoundStore _open(FakePluginHost host, {int maxAsk = 1}) => RoundStore(
  host,
  fits: (round, wish) => wish.topics.contains(round.topic),
  maxAsk: maxAsk,
);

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

    test('Dauer: auch über Mitternacht und mehrere Tage', () {
      final now = DateTime(2027, 5, 3, 12);
      final round = Round(
        title: 'Filmabend',
        start: DateTime(2027, 5, 4, 20),
        seats: 3,
        lasts: 300,
      );
      expect(round.when(now), 'morgen, 20:00 bis 1:00');
      final meet = Meet.from('k', round);
      expect(meet.isOver(DateTime(2027, 5, 5, 0, 59)), isFalse);
      expect(meet.isOver(DateTime(2027, 5, 5, 1, 1)), isTrue);
      final read = Meet.of(testCard(meetKind, meet.toDraft(now).data))!;
      expect(read.lasts, 300);
      final long = Round(
        title: 'Wandern',
        start: DateTime(2027, 5, 4, 9),
        seats: 3,
        lasts: 30 * 60,
      );
      expect(long.when(now), 'morgen, 9:00 bis Mi 5.5., 15:00');
    });

    test('jeden 1. und letzten Dienstag im Monat', () {
      final round = Round(
        title: 'Stammtisch',
        start: DateTime(2027, 5, 1, 19),
        seats: 8,
        days: const {2},
        weeks: const {1, Scheduled.lastWeek},
        until: DateTime(2027, 7),
      );
      expect(round.next(DateTime(2027, 5, 1)), DateTime(2027, 5, 4, 19));
      expect(round.next(DateTime(2027, 5, 5)), DateTime(2027, 5, 25, 19));
      expect(round.next(DateTime(2027, 5, 26)), DateTime(2027, 6, 1, 19));
      expect(
        round.when(DateTime(2027, 5, 1)),
        'jeden 1. und letzten Di im Monat, 19:00',
      );
      // Während es läuft, gilt noch der heutige Termin.
      expect(round.current(DateTime(2027, 5, 4, 21)), DateTime(2027, 5, 4, 19));
      expect(Round.of(roundCardOf(round))!.weeks, {1, 5});
    });

    test('Mindestzahl zählt mit, wer anbietet', () {
      final round = Round(title: 'x', start: soon(), seats: 4, least: 4);
      expect(round.lacking, 3);
      expect(round.copyWith(taken: 2).lacking, 1);
      expect(round.copyWith(taken: 4).lacking, 0);
      expect(
        Round.of(testCard(roundKind, {...round.toData(), 'least': 9}))!.least,
        isNull,
        reason: 'mehr als Plätze da sind',
      );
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
      store = _open(host, maxAsk: 2);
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

    test('zählt nur einmal, solange die Bearbeitung unterwegs ist', () async {
      host.signalList = [
        testSignal('ask', {'round': round.key, 'seats': 2}),
      ];
      host.changed();
      await settle();
      final sent = host.underway = [];
      await store.accept(store.requests.single);
      await settle();
      await settle();
      expect(sent.map((d) => d.data['taken']), [2]);

      // Wer jetzt etwas ändert, setzt auf dem Gesendeten auf.
      final old = store.mine.single;
      expect(old.value.taken, 0);
      await store.change(
        old,
        testRound(title: 'Zusammen backen', start: old.value.start),
        text: 'Backen',
      );
      await settle();
      expect(sent, hasLength(2));
      expect(sent.last.data['taken'], 2);

      // Bert kommt dazu und geht wieder.
      final group = host.chatList.single;
      const self = PluginMember(user: anna, isOwn: true, moderates: true);
      for (final members in [
        [self, const PluginMember(user: bert)],
        [self],
      ]) {
        host.membersIn[group.id] = members;
        host.changed();
        await settle();
        await settle();
      }
      expect(sent, hasLength(3));
      expect(sent.last.data['title'], 'Zusammen backen');
      expect(sent.last.data['taken'] ?? 0, 0);
      expect(sent.last.text, 'Backen');
    });

    test('zählt nach einer Absage nicht mehr', () async {
      final late = _LateStore(host);
      addTearDown(late.dispose);
      host.signalList = [
        testSignal('ask', {'round': round.key}),
      ];
      host.changed();
      await settle();
      await late.accept(late.requests.single);
      await settle();
      final group = host.chatList.single;
      const self = PluginMember(user: anna, isOwn: true, moderates: true);
      host.membersIn[group.id] = [self, const PluginMember(user: bert)];
      host.changed();
      await settle();

      store.dispose();
      final sent = host.underway = [];
      await late.cancel(late.mine.single, text: 'Abgesagt');
      await settle();
      late.ahead = const Duration(minutes: 2);
      host.membersIn[group.id] = [self];
      host.changed();
      await settle();
      await settle();
      expect(sent.map((d) => d.data['cancelled']), [true]);
      store = _LateStore(host);
    });

    group('sagt zu, solange eine Bearbeitung unterwegs ist:', () {
      late String group;

      setUp(() async {
        host.signalList = [
          testSignal('ask', {'round': round.key}),
        ];
        host.changed();
        await settle();
        await store.accept(store.requests.single);
        await settle();
        group = host.chatList.single.id;
        host.membersIn[group] = const [
          PluginMember(user: anna, isOwn: true, moderates: true),
          PluginMember(user: bert),
        ];
        host.signalList = [
          testSignal('ask', {
            'round': round.key,
            'note': 'Musterweg',
          }, from: cem),
        ];
        host.changed();
        await settle();
        host.underway = [];
      });

      Meet told() => Meet.of(
        host.cardsIn[group]!.lastWhere((card) => card.kind == meetKind),
      )!;

      test('In der Gruppe bleibt die neue Zeit', () async {
        final old = store.mine.single;
        final start = old.value.start.add(const Duration(hours: 2));
        await store.change(old, testRound(start: start), text: 'x');
        await store.accept(store.requests.single);
        expect(told().start, start);

        // Zurück auf die alte Zeit ist wieder eine Verlegung.
        await store.change(old, old.value, text: 'x');
        expect(told().start, old.value.start);
        expect(told().isMove, isTrue);
      });

      test('Abgesagtes bleibt abgesagt', () async {
        final request = store.requests.single;
        final invited = host.invited.length;
        final done = store.cancel(store.mine.single, text: 'x');
        await expectLater(
          store.accept(request),
          throwsA(isA<PluginException>()),
        );
        await done;
        expect(told().cancelled, isTrue);
        expect(host.invited, hasLength(invited));
      });

      test('Eine Absage währenddessen gilt', () async {
        final done = store.accept(store.requests.single);
        await Future<void>.microtask(() {});
        await store.cancel(store.mine.single, text: 'x');
        await done;
        await settle();
        expect(told().cancelled, isTrue);
        expect(host.stored['rounds.own'], isNot(contains('Musterweg')));
      });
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

    test(
      'sagt beim Absagen auch denen Bescheid, die angefragt haben',
      () async {
        host.signalList = [
          testSignal('ask', {'round': round.key}),
        ];
        host.changed();
        await settle();
        await store.cancel(store.mine.single, text: 'Abgesagt');
        final (to, kind, data) = host.sentSignals.single;
        expect((to, kind), (bert.id, 'no'));
        expect(data, {'round': round.key, 'cancelled': true});
      },
    );

    test('Absagen, die nicht hinausgehen, werden nachgeholt', () async {
      host.signalList = [
        testSignal('ask', {'round': round.key}),
        testSignal('ask', {'round': round.key}, from: cem),
      ];
      host.changed();
      await settle();
      await store.accept(store.requestsFor(round).last);
      await settle();
      final group = host.chatList.single.id;
      host.failing = (what) => what == bert.id || what == group;
      await store.discard(store.mine.single, text: 'Abgesagt');
      await settle();
      expect(host.cardsIn[boardId], isEmpty);
      expect(Meet.latest(host.cardsIn[group]!, anna.id)!.$2.cancelled, isFalse);
      expect(host.signalList.single.from, bert.id);

      // Auch erst nach einem Neustart.
      host.failing = null;
      store.dispose();
      store = _open(host);
      await settle();
      expect(Meet.latest(host.cardsIn[group]!, anna.id)!.$2.cancelled, isTrue);
      expect(host.sentSignals.last.$1, bert.id);
      expect(host.sentSignals.last.$3['cancelled'], isTrue);
      expect(host.signalList, isEmpty);
    });

    test('Eine Änderung kommt in der Gruppe einmal an', () async {
      host.signalList = [
        testSignal('ask', {'round': round.key}),
      ];
      host.changed();
      await settle();
      await store.accept(store.requests.single);
      await settle();
      final group = host.chatList.single.id;
      final seen = <String>{};
      final cards = host.cards(group).listen((cards) {
        seen.addAll(cards.map((c) => c.id));
      });
      await settle();
      expect(seen, hasLength(1));
      await store.change(
        store.mine.single,
        testRound(start: soon(3)),
        text: 'Kochen',
      );
      await settle();
      expect(seen, hasLength(2));
      await cards.cancel();
    });

    test('Entfernen sagt vorher ab', () async {
      host.signalList = [
        testSignal('ask', {'round': round.key}),
        testSignal('ask', {'round': round.key}, from: cem),
      ];
      host.changed();
      await settle();
      await store.accept(store.requestsFor(round).first);
      await settle();
      await store.discard(store.mine.single, text: 'Abgesagt');
      await settle();
      expect(host.cardsIn[boardId], isEmpty);
      expect(host.sentSignals.last.$2, 'no');
      final cards = host.cardsIn[host.chatList.single.id]!;
      expect(Meet.latest(cards, anna.id)!.$2.cancelled, isTrue);
    });

    test('der Treffpunkt geht nie in eine untergeschobene Gruppe', () async {
      host
        ..chatList = [
          PluginChat(
            id: '!falle:matrix.test',
            name: 'x',
            founder: bert.id,
            about: {'about': round.key, 'owner': anna.id},
            isGroup: true,
          ),
        ]
        ..signalList = [
          testSignal('ask', {'round': round.key}, from: cem),
        ];
      host.changed();
      await settle();
      await store.accept(store.requests.single);
      await store.change(store.mine.single, testRound(), text: 'Kochen');
      await settle();
      expect(host.cardsIn['!falle:matrix.test'], isNull);
      expect(host.invited.single.$1, isNot('!falle:matrix.test'));
      expect(host.chatList, hasLength(2));
    });

    test('Zwei Zusagen zugleich: eine Gruppe, kein Platz doppelt', () async {
      await store.change(round, testRound(seats: 1), text: 'Kochen');
      host.signalList = [
        testSignal('ask', {'round': round.key}),
        testSignal('ask', {'round': round.key}, from: cem),
      ];
      host.changed();
      await settle();
      final [first, second] = store.requests;
      await Future.wait([
        store.accept(first),
        expectLater(store.accept(second), throwsA(isA<PluginException>())),
      ]);
      expect(host.chatList, hasLength(1));
      expect(host.invited.map((i) => i.$2), [bert.id]);
      expect(store.requests.single.userId, cem.id);
    });

    test('Eine Einladung gilt einmal', () async {
      await store.invite(round, bert.id);
      host.signalList = [
        testSignal('ask', {'round': round.key}),
      ];
      host.changed();
      await settle();
      expect(host.invited, hasLength(1));
      await store.exclude(store.mine.single, bert.id);
      host.signalList = [
        testSignal('ask', {'round': round.key}),
      ];
      host.changed();
      await settle();
      expect(host.invited, hasLength(1));
      expect(host.excluded.single.$2, bert.id);
      expect(store.requests, hasLength(1), reason: 'jetzt entscheidet Anna');
    });

    test('Geschlossen gilt auch für Eingeladene', () async {
      await store.invite(round, bert.id);
      await store.change(
        round,
        round.value.copyWith(closed: true),
        text: 'Kochen',
      );
      host.signalList = [
        testSignal('ask', {'round': round.key}),
      ];
      host.changed();
      await settle();
      expect(host.invited, isEmpty);
    });

    test(
      'Nur wer an der Tafel ist, kann anfragen, und nicht beliebig viel',
      () async {
        host
          ..membersIn[boardId] = const [
            PluginMember(user: anna, isOwn: true),
            PluginMember(user: bert),
            PluginMember(user: cem, invited: true),
          ]
          ..signalList = [
            testSignal('ask', {'round': round.key, 'seats': 30}),
            testSignal('ask', {'round': round.key}, from: cem),
          ];
        host.changed();
        await settle();
        expect(store.requests.single.userId, bert.id);
        expect(store.requests.single.seats, 2);
      },
    );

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

  group('Wer kommt', () {
    final start = soon(1);
    PluginCard say(Coming coming, PluginUser from, {DateTime? to, int? late}) =>
        testCard(
          comingKind,
          Arrival(coming, to ?? start, late: late).toDraft().data,
          sender: from,
        );

    test('Es zählt die jüngste Meldung zu genau diesem Termin', () {
      final answers = arrivalsIn([
        say(Coming.yes, bert),
        say(Coming.late, bert, late: 20),
        say(Coming.yes, cem, to: soon(2)),
      ], start);
      expect(answers.keys, [bert.id]);
      expect(answers[bert.id]!.label, 'kommt 20 Min. später');
    });

    test('Fremde Angaben werden geprüft', () {
      expect(Arrival.of(testCard(comingKind, {'coming': 'x'})), isNull);
      final data = say(Coming.late, bert, late: 20).data;
      expect(
        Arrival.of(testCard(comingKind, {...data, 'late': 99999}))!.late,
        isNull,
      );
    });

    test('Die eigene frühere Meldung verschwindet', () async {
      final host = FakePluginHost();
      await sayComing(host, '!g', Arrival(Coming.yes, start));
      await sayComing(host, '!g', Arrival(Coming.here, start));
      expect(host.cardsIn['!g'], hasLength(1));
      expect(
        arrivalsIn(host.cardsIn['!g']!, start)[anna.id]!.coming,
        Coming.here,
      );
    });

    test('gefragt wird am Vortag, bei Regelmäßigem drei Tage vorher', () {
      final once = testRound(start: DateTime(2027, 5, 4, 19));
      expect(asksNow(once, once.start, DateTime(2027, 5, 2, 23)), isFalse);
      expect(asksNow(once, once.start, DateTime(2027, 5, 3)), isTrue);
      final weekly = testRound(days: {2});
      expect(
        asksNow(weekly, DateTime(2027, 5, 4, 19), DateTime(2027, 5, 1)),
        isTrue,
      );
    });
  });

  test(
    'Wer ausgeschlossen ist, kommt nicht über eine alte Einladung zurück',
    () async {
      final host = roundHost();
      final store = _open(host);
      await settle();
      final round = (await store.offer(boardId, testRound(), text: 'Kochen'))!;
      await store.invite(round, bert.id);
      host.signalList = [
        testSignal('ask', {'round': round.key}),
      ];
      host.changed();
      await settle();
      final group = host.chatList.single.id;
      await store.exclude(round, bert.id);
      expect(host.excluded, [(group, bert.id)]);
      expect(store.isInvited(round, bert.id), isFalse);
      store.dispose();
    },
  );

  test('Regelmäßiges lässt sich verlängern', () async {
    final host = roundHost();
    final store = _open(host);
    await settle();
    final now = DateTime.now();
    final old = Round(
      title: 'Stammtisch',
      start: soon(),
      seats: 8,
      days: const {2},
      until: now.add(const Duration(days: 5)),
    );
    final entry = (await store.offer(boardId, old, text: 'Stammtisch'))!;
    expect(store.expires(entry), isTrue);
    await store.extend(entry);
    await settle();
    final after = store.mine.single;
    expect(after.key, entry.key);
    expect(store.expires(after), isFalse);
    expect(host.cardsIn[boardId], hasLength(1));
    store.dispose();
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
      founder: from.id,
      isGroup: true,
      isRequest: true,
    );

    PluginSignal yes({PluginUser from = bert}) => testSignal('yes', {
      'round': 'r1',
      'group': '!gruppe:matrix.test',
    }, from: from);

    test('fragt an, die Zusage nimmt Simul an', () async {
      await store.ask(store.rounds.single, note: 'Gern');
      final (to, kind, data) = host.sentSignals.single;
      expect((to, kind), (bert.id, 'ask'));
      expect(data, {'round': 'r1', 'note': 'Gern'});
      expect(store.asked(store.rounds.single), AskState.sent);
      host
        ..signalList = [yes()]
        ..chatList = [invitation(bert)];
      host.changed();
      await settle();
      expect(host.chatList.single.isRequest, isFalse);
      expect(host.notes.single, 'Du bist dabei: Zusammen kochen');
    });

    test('Einladungen von anderen bleiben eine Anfrage', () async {
      await store.ask(store.rounds.single);
      host
        ..signalList = [yes(), yes(from: cem)]
        ..chatList = [invitation(cem)];
      host.changed();
      await settle();
      expect(host.chatList.single.isRequest, isTrue);
    });

    test('auch andere Gruppen derselben Person', () async {
      await store.ask(store.rounds.single);
      host.chatList = [invitation(bert)];
      host.changed();
      await settle();
      expect(host.chatList.single.isRequest, isTrue, reason: 'keine Zusage');
    });

    test('Eine Gruppe zählt nur, wenn der Anbieter sie angelegt hat', () async {
      PluginChat group(PluginUser? founder) => PluginChat(
        id: '!g:matrix.test',
        name: 'x',
        isGroup: true,
        founder: founder?.id,
        about: {'about': 'r1', 'owner': bert.id},
      );
      for (final founder in [cem, null]) {
        host.chatList = [group(founder)];
        host.changed();
        await settle();
        expect(store.asked(store.rounds.single), isNull);
        expect(store.attending, isEmpty);
      }
      host.chatList = [group(bert)];
      host.changed();
      await settle();
      expect(store.asked(store.rounds.single), AskState.joined);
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

/// Ein Bestand, dessen Uhr vorgeht.
class _LateStore extends RoundStore {
  _LateStore(super.host) : super(fits: (_, _) => false, maxAsk: 6);

  Duration ahead = Duration.zero;

  @override
  DateTime get now => super.now.add(ahead);
}
