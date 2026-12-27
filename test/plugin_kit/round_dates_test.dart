import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugin/kit/rounds/rounds.dart';
import 'package:messenger/src/plugins/meetups/area.dart';
import 'package:messenger/src/plugins/players/area.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/rounds.dart';

RoundStore _open(FakePluginHost host) => RoundStore(
  host,
  fits: (round, wish) => wish.topics.contains(round.topic),
  groupName: (_) => 'Treffen',
);

final _group = _groupOf('r1');

/// Die Gruppe zur Runde mit der Kennung [round].
PluginChat _groupOf(String round) => PluginChat(
  id: '!g:matrix.test',
  name: 'Treffen',
  about: {'about': round, 'owner': '@bert:matrix.test'},
  founder: '@bert:matrix.test',
  isGroup: true,
);

void main() {
  group('Der Name der Gruppe', () {
    test('sagt dem Server nichts, der Titel kommt aus der Karte', () async {
      final host = roundHost();
      final store = _open(host);
      await settle();
      final round = (await store.offer(
        boardId,
        testRound(title: 'Selbsthilfe Angst'),
        text: 'x',
      ))!;
      host.signalList = [
        testSignal('ask', {'round': round.key}),
      ];
      host.changed();
      await settle();
      await store.accept(store.requests.single);
      await settle();
      final chat = host.chatList.single;
      expect('${chat.name} ${chat.about}', isNot(contains('Selbsthilfe')));
      expect(chat.name, 'Treffen');
      expect(store.titleOf(chat), 'Selbsthilfe Angst');
      store.dispose();
    });

    test('bleibt bekannt, wenn die Tafel nichts mehr davon weiß', () async {
      final meet = Meet.from('r1', testRound(start: soon(-3)));
      final host = roundHost()
        ..chatList = [_group]
        ..cardsIn[_group.id] = [
          // Nur wer die Runde anbietet, benennt sie.
          testCard(meetKind, meet.toDraft(DateTime.now()).data),
          testCard(meetKind, {
            ...meet.toDraft(DateTime.now()).data,
            'title': 'Falsch',
          }, sender: cem),
        ];
      var store = _open(host);
      final titles = <String?>[];
      final watching = store.watchTitle(_group).listen(titles.add);
      await settle();
      expect(store.titleOf(_group), 'Zusammen kochen');
      expect(titles, [null, 'Zusammen kochen']);
      await watching.cancel();
      store.dispose();
      host.cardsIn.clear();
      store = _open(host);
      await settle();
      expect(store.titleOf(_group), 'Zusammen kochen');
      store.dispose();
    });
  });

  group('Warteliste', () {
    test('wer nachrückt, entscheidet der Anbieter', () async {
      final host = roundHost();
      final store = _open(host);
      await settle();
      final round = (await store.offer(
        boardId,
        testRound(seats: 1),
        text: 'x',
      ))!;
      host.signalList = [
        testSignal('ask', {'round': round.key}),
      ];
      host.changed();
      await settle();
      await store.accept(store.requests.single);
      await settle();
      final group = host.chatList.single.id;
      host.membersIn[group] = const [
        PluginMember(user: anna, isOwn: true, moderates: true),
        PluginMember(user: bert),
      ];
      host.changed();
      await settle();
      // Auch eine Einladung überholt niemanden, der schon wartet.
      await store.invite(store.mine.single, cem.id);
      host.signalList = [
        testSignal('ask', {'round': round.key}, from: cem),
      ];
      host.notes.clear();
      host.changed();
      await settle();
      expect(store.hasRoom(store.requests.single), isFalse);
      expect(
        host.notes.single,
        'cem steht auf der Warteliste: Zusammen kochen',
      );

      host.membersIn[group] = const [
        PluginMember(user: anna, isOwn: true, moderates: true),
      ];
      host.changed();
      await settle();
      expect(
        host.notes.last,
        'Ein Platz ist frei: Zusammen kochen. Es warten: cem',
      );
      expect(store.requests, hasLength(1), reason: 'keine Zusage von selbst');
      expect(store.hasRoom(store.requests.single), isTrue);
      expect(host.invited.where((i) => i.$2 == cem.id), isEmpty);
      store.dispose();
    });

    test('wer wartet, sieht es', () async {
      final host = roundHost()
        ..cardsIn[boardId] = [roundCardOf(testRound(seats: 1, taken: 1))];
      final store = _open(host);
      await settle();
      expect(store.isWaiting(store.rounds.single), isFalse);
      await store.ask(store.rounds.single);
      expect(store.isWaiting(store.rounds.single), isTrue);
      store.dispose();
    });
  });

  group('Verlegt', () {
    test('die Gruppe liest alt und neu', () async {
      final host = roundHost();
      final store = _open(host);
      await settle();
      final round = (await store.offer(boardId, testRound(), text: 'x'))!;
      host.signalList = [
        testSignal('ask', {'round': round.key}),
      ];
      host.changed();
      await settle();
      await store.accept(store.requests.single);
      await settle();
      final group = host.chatList.single.id;
      final moved = testRound(start: soon(5, 20), taken: 1);
      await store.change(store.mine.single, moved, text: 'x');
      await settle();
      final card = host.cardsIn[group]!.single;
      final meet = Meet.of(card)!;
      expect(meet.was!.start, soon());
      expect(meet.start, soon(5, 20));
      expect(card.text, startsWith('Verlegt: Zusammen kochen\nbisher '));
      expect(card.text, contains('19:00\njetzt '));
      expect(meet.movedFor(bert.id, null)!.start, soon());
      expect(meet.movedFor(bert.id, soon())!.start, soon());
      expect(meet.movedFor(bert.id, soon(5, 20)), isNull, reason: 'bestätigt');
      // Ein neuer Treffpunkt ist keine Verlegung. Wer noch nicht geantwortet
      // hat, wird weiter gefragt, wer erst danach zusagt, nicht.
      await store.change(store.mine.single, moved, text: 'x', spot: 'Markt');
      await settle();
      final later = host.cardsIn[group]!.single;
      expect(later.text, startsWith('Zusammen kochen\n'));
      expect(Meet.of(later)!.isMove, isFalse);
      expect(Meet.of(later)!.movedFor(bert.id, null)!.start, soon());
      expect(Meet.of(later)!.movedFor(cem.id, null), isNull);
      store.dispose();
    });

    test('auch wenn die Gespräche noch nicht geladen sind', () async {
      final host = roundHost()
        ..stored['rounds.own'] = jsonEncode({
          'mine': {'spot': 'Markt', 'group': '!g:matrix.test'},
        })
        ..cardsIn[boardId] = [
          roundCardOf(testRound(), sender: anna, key: 'mine'),
        ];
      final store = _open(host);
      await settle();
      await store.change(
        store.mine.single,
        testRound(start: soon(5)),
        text: 'x',
      );
      await settle();
      expect(host.cardsIn['!g:matrix.test'], isNull);
      host.chatList = [
        PluginChat(
          id: '!g:matrix.test',
          name: 'Treffen',
          about: {'about': 'mine', 'owner': anna.id},
          founder: anna.id,
          isGroup: true,
        ),
      ];
      host.changed();
      await settle();
      final meet = Meet.of(host.cardsIn['!g:matrix.test']!.single)!;
      expect((meet.start, meet.was!.start), (soon(5), soon()));
      store.dispose();
    });

    test('bei Regelmäßigem genügt eine Antwort', () {
      final now = DateTime(2027, 5, 3, 12);
      final meet = Meet(
        key: 'k',
        title: 'x',
        start: DateTime(2027, 5, 1, 19),
        days: const {3},
        was: Slot(DateTime(2027, 5, 1, 19), days: const {2}),
        ask: {bert.id},
      );
      expect(meet.movedFor(bert.id, DateTime(2027, 5, 4, 19)), isNotNull);
      expect(meet.movedFor(bert.id, meet.next(now)), isNull);
    });

    test('gefragt wird sofort', () {
      final far = testRound(start: soon(20));
      final now = DateTime.now();
      expect(asksNow(far, far.start, now), isFalse);
      expect(asksNow(far, far.start, now, moved: true), isTrue);
    });
  });

  group('Kalenderdatei', () {
    late FakePluginHost host;
    late RoundStore store;

    setUp(() async {
      host = roundHost();
      store = _open(host);
    });
    tearDown(() => store.dispose());

    Future<Entry<Round>> put(Round round, {String key = 'r1'}) async {
      host
        ..chatList = [_groupOf(key)]
        ..cardsIn[boardId] = [roundCardOf(round, key: key)];
      host.changed();
      await settle();
      return store.round('${bert.id} $key')!;
    }

    Future<List<String>> save(Entry<Round> round, {String spot = ''}) async {
      expect(
        await store.saveCalendar(round, fileName: 'Treffen.ics', spot: spot),
        isTrue,
      );
      final file = utf8.decode(host.savedFiles.last.$2);
      expect(file.replaceAll('\r\n', ''), isNot(contains('\n')));
      for (final line in file.split('\r\n')) {
        expect(utf8.encode(line).length, lessThanOrEqualTo(75));
      }
      return file.replaceAll('\r\n ', '').split('\r\n');
    }

    String value(List<String> lines, String name) =>
        lines.firstWhere((l) => l.startsWith('$name:')).split(':').last;

    test('nennt Zeit in UTC, keine Personen und keine Kennungen', () async {
      final start = soon();
      final entry = await put(
        testRound(
          title: 'Kochen\r\nATTENDEE:mailto:x@y.z, scharf; ${'lang ' * 8}',
          start: start,
        ),
        // Lang genug, dass die gewürfelte UID sie nicht zufällig enthält.
        key: 'rundenkennung',
      );
      final lines = await save(entry);
      expect(lines.where((l) => l.startsWith('ATTENDEE')), isEmpty);
      expect(lines.any((l) => l.contains(r'\, scharf\;')), isTrue);
      final utc = start.toUtc();
      expect(
        value(lines, 'DTSTART'),
        '${icsDay(utc)}T${'${utc.hour}'.padLeft(2, '0')}0000Z',
      );
      final all = lines.join();
      for (final secret in [
        'matrix.test',
        'Bert',
        'rundenkennung',
        '!g',
        'LOCATION',
      ]) {
        expect(all, isNot(contains(secret)));
      }
      expect(await save(entry, spot: 'Markt 1'), contains('LOCATION:Markt 1'));
    });

    test('Änderung und Absage: gleiche UID, höhere SEQUENCE', () async {
      final first = await save(await put(testRound()));
      expect(first.any((l) => l.startsWith('SEQUENCE')), isFalse);
      expect(store.calendarIsOld(store.attending.single), isFalse);
      final moved = await put(testRound(start: soon(3)));
      expect(store.calendarIsOld(moved), isTrue);
      final second = await save(moved);
      expect(value(second, 'UID'), value(first, 'UID'));
      expect(value(second, 'SEQUENCE'), '1');
      expect(store.calendarIsOld(moved), isFalse);
      final off = await put(
        testRound(start: soon(3)).copyWith(cancelled: true),
      );
      final third = await save(off);
      expect(value(third, 'SEQUENCE'), '2');
      expect(third, contains('STATUS:CANCELLED'));
    });

    test('ein neuer Treffpunkt macht nur dessen Datei ungültig', () async {
      final entry = await put(testRound());
      await save(entry);
      expect(store.calendarIsOld(entry, spot: 'Neu 2'), isFalse);
      await save(entry, spot: 'Alt 1');
      expect(store.calendarIsOld(entry, spot: 'Alt 1'), isFalse);
      expect(store.calendarIsOld(entry, spot: 'Neu 2'), isTrue);
    });

    test('Regelmäßiges: jeder Termin zur Ortszeit, Entfallenes weg', () async {
      final start = soon();
      Round weekly(int day) => Round(
        title: 'Stammtisch',
        start: start,
        seats: 4,
        days: {day},
        until: DateTime.now().add(const Duration(days: 28)),
      );
      final entry = await put(weekly(2));
      final lines = await save(entry);
      expect(lines.where((l) => l == 'BEGIN:VEVENT').length, 4);
      final uids = lines.where((l) => l.startsWith('UID:')).toSet();
      expect(uids, hasLength(4));
      final next = await save(await put(weekly(3)));
      expect(next.where((l) => l == 'STATUS:CANCELLED').length, 4);
      expect(next.toSet(), containsAll(uids));
    });

    test('abgebrochen heißt: nichts gemerkt', () async {
      final entry = await put(testRound());
      host.savesFiles = false;
      expect(await store.saveCalendar(entry, fileName: 'x.ics'), isFalse);
      expect(store.inCalendar(entry), isFalse);
    });
  });

  test('Überschneidungen, auch mit Regelmäßigem', () {
    final now = DateTime(2027, 5, 3, 12);
    Round at(int day, int hour, {int? lasts, Set<int> days = const {}}) =>
        Round(
          title: 'x',
          start: DateTime(2027, 5, day, hour),
          seats: 3,
          lasts: lasts,
          days: days,
          until: days.isEmpty ? null : DateTime(2027, 7),
        );
    expect(overlap(at(4, 19), at(4, 20), now), isTrue);
    expect(overlap(at(4, 19), at(4, 21), now), isFalse);
    expect(overlap(at(4, 19, lasts: 300), at(4, 23), now), isTrue);
    expect(overlap(at(4, 19), at(5, 19), now), isFalse);
    // Der 11.5. ist ein Dienstag.
    expect(overlap(at(11, 19), at(4, 19, days: {2}), now), isTrue);
    expect(overlap(at(4, 19, days: {3}), at(11, 19), now), isFalse);
    expect(overlap(at(4, 19, days: {2, 5}), at(4, 20, days: {5}), now), isTrue);
    expect(overlap(at(4, 19, days: {2}), at(4, 19, days: {5}), now), isFalse);
  });

  test('30 Tage nach dem Ende bleibt hier nichts liegen', () async {
    final host = roundHost();
    var store = _open(host);
    await settle();
    final now = DateTime.now();
    await store.offer(boardId, testRound(), text: 'x', spot: 'Bleibt 1');
    await store.offer(
      boardId,
      testRound(start: soon(-29)),
      text: 'x',
      spot: 'Bleibt 2',
    );
    await store.offer(
      boardId,
      testRound(start: soon(-32)),
      text: 'x',
      spot: 'Weg 1',
    );
    await store.offer(
      boardId,
      Round(
        title: 'Stammtisch',
        start: soon(-90),
        seats: 3,
        days: const {2},
        until: now.add(const Duration(days: 2)),
      ),
      text: 'x',
      spot: 'Bleibt 3',
    );
    await settle();
    expect(host.stored['rounds.own'], isNot(contains('Weg 1')));
    for (var i = 1; i <= 3; i++) {
      expect(host.stored['rounds.own'], contains('Bleibt $i'));
    }
    store.dispose();

    // Von der Tafel verschwunden: Es zählt das zuletzt bekannte Ende.
    host.cardsIn.clear();
    host.stored['rounds.asked'] = jsonEncode({
      '${bert.id} alt': {'state': 'sent', 'at': 0, 'title': 'Altes'},
      '${bert.id} neu': {'state': 'sent', 'at': 0, 'title': 'Neues'},
    });
    final ends = jsonDecode(host.stored['rounds.ends']!) as Map;
    host.stored['rounds.ends'] = jsonEncode({
      ...ends,
      '${bert.id} alt': soon(-31).millisecondsSinceEpoch,
    });
    store = _open(host);
    await settle();
    expect(host.stored['rounds.asked'], isNot(contains('Altes')));
    expect(host.stored['rounds.asked'], contains('Neues'));
    expect(host.stored['rounds.own'], contains('Bleibt 1'));
    store.dispose();
  });

  test('Erinnerungen folgen dem Termin und enden mit der Absage', () async {
    final host = roundHost()
      ..chatList = [_group]
      ..cardsIn[boardId] = [roundCardOf(testRound(start: soon(3)))];
    var store = _open(host);
    await settle();
    expect(host.reminders.values.map((r) => r.$1).toSet(), {
      soon(2, 18),
      soon(3, 18),
    });
    host.cardsIn[boardId] = [roundCardOf(testRound(start: soon(4)))];
    host.changed();
    await settle();
    expect(host.reminders.values.map((r) => r.$1), contains(soon(4, 18)));
    expect(host.reminders, hasLength(2));
    // Die Absage kommt, während Simul zu war.
    store.dispose();
    host.cardsIn[boardId] = [
      roundCardOf(testRound(start: soon(4)).copyWith(cancelled: true)),
    ];
    store = _open(host);
    await settle();
    expect(host.reminders, isEmpty);
    store.dispose();
  });

  test('Filter: innerhalb einer Gruppe oder, zwischen Gruppen und', () {
    const area = PlayArea();
    final now = DateTime(2027, 5, 7, 12); // Freitag
    Round at(int day, {String topic = 'board'}) => testRound(
      title: 'Doppelkopf',
      topic: topic,
      start: DateTime(2027, 5, day, 19),
      more: const {
        'levels': ['new'],
      },
    );
    bool passes(RoundFilter filter, Round round) =>
        filter.passes(area, round, now);
    const weekend = RoundFilter(near: {NearDays.weekend});
    expect(
      [
        for (final d in [7, 8, 9, 10]) passes(weekend, at(d)),
      ],
      [false, true, true, false],
    );
    expect(passes(const RoundFilter(near: {NearDays.today}), at(7)), isTrue);
    expect(
      passes(
        const RoundFilter(near: {NearDays.weekend}, topics: {'sport'}),
        at(8),
      ),
      isFalse,
    );
    expect(passes(const RoundFilter(text: 'doppelk'), at(8)), isTrue);
    expect(passes(const RoundFilter(text: 'hameln'), at(8)), isTrue);
    expect(passes(const RoundFilter(text: 'skat'), at(8)), isFalse);
    expect(const MeetupArea().matchesText(at(8), 'doppel'), isTrue);
  });
}
