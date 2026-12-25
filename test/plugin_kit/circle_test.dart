import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/circle/circle.dart';
import 'package:messenger/src/plugin/kit/kit.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/rounds.dart';

class _Store extends CircleStore {
  _Store(super.host);

  bool everyone = true;

  @override
  Set<String> get sharedKinds => const {occasionKind, 'note'};

  @override
  bool trusts(String boardId, String userId, String kind) =>
      everyone || userId == bert.id;

  @override
  String? announce(PluginCard card) => 'Neu: ${card.data['title']}';

  List<Shared<String>> get notes =>
      shared('note', (card) => card.data['title'] as String?);
}

class _Events extends CircleStore {
  _Events(super.host);

  @override
  Set<String> get sharedKinds => const {occasionKind};

  @override
  bool concerns(Occasion occasion) =>
      occasion.groups.isEmpty || occasion.groups.contains(host.me.id);

  @override
  String? announce(PluginCard card) => occasionNews(card);
}

PluginCard _note(
  String title, {
  String key = 'n1',
  PluginUser sender = bert,
  int minutesAgo = 10,
  bool gone = false,
  DateTime? stamp,
}) {
  final at = DateTime.now().subtract(Duration(minutes: minutesAgo));
  return testCard(
    'note',
    {
      'title': title,
      'stamp': (stamp ?? at).millisecondsSinceEpoch,
      if (gone) 'gone': true,
    },
    id: '\$$title-${sender.name}-$minutesAgo',
    key: key,
    sender: sender,
    at: at,
  );
}

void main() {
  group('Termine', () {
    Occasion event(DateTime day, Repeat repeat, {DateTime? last}) => Occasion(
      title: 'x',
      day: day,
      repeat: repeat,
      last: last,
      minutes: 19 * 60,
    );
    List<DateTime> days(Occasion o, DateTime from, DateTime to) =>
        o.days(from, to).toList();

    test('wöchentlich über die Zeitumstellung', () {
      final choir = event(DateTime(2027, 1, 5), Repeat.weekly);
      expect(days(choir, DateTime(2027, 3, 20), DateTime(2027, 4, 7)), [
        DateTime(2027, 3, 23),
        DateTime(2027, 3, 30),
        DateTime(2027, 4, 6),
      ]);
      expect(choir.startOn(DateTime(2027, 3, 30)).hour, 19);
    });

    test('am 31. und am 29. Februar', () {
      final rent = event(DateTime(2027, 1, 31), Repeat.monthly);
      expect(days(rent, DateTime(2027, 2, 1), DateTime(2027, 4, 30)), [
        DateTime(2027, 2, 28),
        DateTime(2027, 3, 31),
        DateTime(2027, 4, 30),
      ]);
      final leap = event(DateTime(2024, 2, 29), Repeat.yearly);
      expect(days(leap, DateTime(2027), DateTime(2028, 12)), [
        DateTime(2027, 2, 28),
        DateTime(2028, 2, 29),
      ]);
    });

    test('jeder Tag eines Jahres wird gefunden, egal wo die Suche beginnt', () {
      for (final repeat in Repeat.values) {
        final o = event(DateTime(2020, 5, 31), repeat);
        final all = days(o, DateTime(2020), DateTime(2032));
        for (var i = 0; i < 300; i++) {
          final from = DateTime(2024, 1, 1 + i);
          final to = DateTime(2024, 3, 1 + i);
          expect(days(o, from, to), [
            for (final d in all)
              if (!d.isBefore(from) && !d.isAfter(to)) d,
          ], reason: '$repeat $from');
        }
      }
    });

    test('mehrtägige dauern an, ausgefallene fehlen', () {
      final trip = event(
        DateTime(2027, 7, 1),
        Repeat.none,
        last: DateTime(2027, 7, 14),
      );
      final day = DateTime(2027, 7, 10);
      expect(days(trip, day, day), [DateTime(2027, 7, 1)]);
      expect(days(trip, DateTime(2027, 7, 15), DateTime(2027, 8)), isEmpty);
      final skip = event(
        DateTime(2027, 1, 5),
        Repeat.weekly,
      ).copyWith(skipped: {'20270112'});
      expect(days(skip, DateTime(2027, 1, 6), DateTime(2027, 1, 20)), [
        DateTime(2027, 1, 19),
      ]);
    });

    test('Hin und zurück durch eine Karte', () {
      final o = Occasion(
        title: 'Oma',
        type: 'birthday',
        day: DateTime(1947, 3, 3),
        repeat: Repeat.yearly,
        born: 1947,
        groups: const ['a'],
      );
      final again = Occasion.of(o.toData())!;
      expect(again.toData(), o.toData());
      expect(again.titleOn(DateTime(2027, 3, 3)), 'Oma wird 80');
      expect(Occasion.of({'title': 'x', 'day': '20270231'}), isNull);
    });
  });

  group('Gemeinsames', () {
    late FakePluginHost host;
    late _Store store;

    Future<void> open(List<PluginCard> cards, {bool everyone = true}) async {
      host = roundHost()..cardsIn[boardId] = cards;
      store = _Store(host)..everyone = everyone;
      addTearDown(store.dispose);
      await settle();
    }

    test('es gilt die jüngste Fassung, egal von wem', () async {
      await open([
        _note('neu', sender: cem, minutesAgo: 5),
        _note('alt', minutesAgo: 20),
      ]);
      expect(store.notes.single.value, 'neu');
      // Eine nur erneuerte alte Karte überholt sie nicht.
      host.addCard(_note('alt', minutesAgo: 1, stamp: soon(-3)));
      await settle();
      expect(store.notes.single.value, 'neu');
    });

    test('Fremdes ändern, eigene Reste verschwinden', () async {
      await open([_note('Milch', minutesAgo: 20)]);
      await store.put('note', {'title': 'Butter'}, text: '', key: 'n1');
      await store.put('note', {'title': 'Käse'}, text: '', key: 'n1');
      await settle();
      expect(store.notes.single.value, 'Käse');
      expect(host.cardsIn[boardId]!.where((c) => c.isOwn), hasLength(1));
      // Ändert Bert danach, räumt Anna ihre Fassung weg.
      host.addCard(
        testCard(
          'note',
          {
            'title': 'Quark',
            'stamp': DateTime.now()
                .add(const Duration(seconds: 5))
                .millisecondsSinceEpoch,
          },
          id: r'$spaeter',
          key: 'n1',
          at: DateTime.now().add(const Duration(seconds: 6)),
        ),
      );
      await settle();
      expect(store.notes.single.value, 'Quark');
      expect(host.cardsIn[boardId]!.where((c) => c.isOwn), isEmpty);
    });

    test('Fremdes entfernen', () async {
      await open([_note('Milch')]);
      await store.drop(store.notes.single);
      await settle();
      expect(store.notes, isEmpty);
      expect(host.cardsIn[boardId], hasLength(2), reason: 'Vermerk');
    });

    test('wer nichts zu sagen hat, ändert nichts', () async {
      await open([
        _note('gilt', minutesAgo: 20),
        _note('gilt nicht', sender: cem, minutesAgo: 1),
      ], everyone: false);
      expect(store.notes.single.value, 'gilt');
    });

    test('meldet Neues, aber nichts Erneuertes und nichts Eigenes', () async {
      await open([_note('früher')]);
      expect(host.notes, isEmpty);
      final later = DateTime.now().add(const Duration(seconds: 2));
      PluginCard card(
        String title,
        DateTime stamp,
        PluginUser sender, {
        bool renewed = false,
      }) => testCard(
        'note',
        {
          'title': title,
          'stamp': stamp.millisecondsSinceEpoch,
          if (renewed) 'since': stamp.millisecondsSinceEpoch,
        },
        key: title,
        sender: sender,
        at: later,
      );
      host
        ..addCard(card('Brot', later, bert))
        ..addCard(card('Uralt', soon(-9), bert, renewed: true))
        // Ohne Netz eingetragen, jetzt erst angekommen.
        ..addCard(card('Unterwegs', soon(-1), bert))
        ..addCard(card('Meins', later, anna));
      await settle();
      expect(host.notes, ['Neu: Brot', 'Neu: Unterwegs']);
    });

    test('ohne Netz bleibt die alte Fassung, bis die neue da ist', () async {
      await open([_note('Milch', sender: anna)]);
      host.offline = true;
      await store.put('note', {'title': 'Butter'}, text: '', key: 'n1');
      await settle();
      expect(store.notes.single.value, 'Butter');
      expect(host.cardsIn[boardId], hasLength(2));
      host.reconnect();
      await settle();
      expect(host.cardsIn[boardId]!.single.data['title'], 'Butter');
    });

    test('Löschen ohne Netz wirkt sofort und wird nachgeholt', () async {
      await open([_note('Milch', sender: anna)]);
      host.offline = true;
      await store.drop(store.notes.single);
      await settle();
      expect(store.notes, isEmpty);
      host.reconnect();
      await settle();
      expect(host.cardsIn[boardId]!.single.data['gone'], true);
    });

    test('die Aufsicht entfernt, was gestrichen ist', () async {
      host = roundHost(board: testBoard(canModerate: true))
        ..cardsIn[boardId] = [_note('Milch')];
      store = _Store(host);
      addTearDown(store.dispose);
      await settle();
      await store.drop(store.notes.single);
      await settle();
      expect(host.cardsIn[boardId]!.single.data['gone'], true);
    });
  });

  group('Neuigkeiten zu Terminen', () {
    /// Bert ändert, Anna erfährt davon.
    late FakePluginHost host;
    late _Events mine;
    late _Events his;

    setUp(() async {
      host = roundHost();
      mine = _Events(host);
      his = _Events(
        FakePluginHost(me: bert)
          ..clock = host.clock
          ..joined = [...host.joined],
      );
      addTearDown(mine.dispose);
      addTearDown(his.dispose);
      await settle();
    });

    Future<void> deliver() async {
      // Damit keine zwei Fassungen dieselbe Zeit tragen.
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final card = (his.host as FakePluginHost).cardsIn[boardId]!.last;
      host.addCard(
        testCard(
          card.kind,
          card.data,
          id: card.id,
          key: card.data['key'] as String,
          at: card.at,
        ),
      );
      await settle();
    }

    Occasion doctor({
      int day = 2,
      int minutes = 540,
      String note = '',
      String place = '',
      List<String> groups = const [],
    }) => Occasion(
      title: 'Arzt',
      day: dayOf(soon(day)),
      minutes: minutes,
      note: note,
      place: place,
      groups: groups,
    );

    test('neu, verschoben, Notiz, gestrichen', () async {
      final (first, second) = (showDay(soon()), showDay(soon(3)));
      final key = await his.save(doctor());
      await deliver();
      await his.save(doctor(day: 3, minutes: 600), key: key);
      await deliver();
      await his.save(doctor(day: 3, minutes: 600, note: 'Karte'), key: key);
      await deliver();
      await his.save(
        doctor(day: 3, minutes: 600, note: 'Karte', place: 'Praxis'),
        key: key,
      );
      await deliver();
      await his.drop(his.occasion(key)!);
      await deliver();
      expect(host.notes, [
        'Bert hat eingetragen: Arzt, $first, 9:00',
        'Bert hat geändert: Arzt, $second, 10:00 statt $first, 9:00',
        'Bert hat geändert: Arzt, Ort: Praxis',
        'Bert hat gestrichen: Arzt, $second, 10:00',
      ]);
    });

    test('nur, was einen angeht', () async {
      final key = await his.save(doctor(groups: [bert.id]));
      await deliver();
      expect(host.notes, isEmpty);
      await his.save(doctor(groups: [anna.id]), key: key);
      await deliver();
      await his.save(doctor(groups: [bert.id]), key: key);
      await deliver();
      expect(host.notes, hasLength(2), reason: 'dazu und wieder heraus');
    });

    test('eine verpasste Änderung kommt mit der nächsten an', () async {
      final key = await his.save(doctor());
      await deliver();
      // Diese Fassung sieht Anna nie.
      await his.save(doctor(minutes: 600), key: key);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await his.save(doctor(minutes: 600, note: 'Karte'), key: key);
      await deliver();
      expect(host.notes.last, contains('10:00 statt'));
    });
  });

  group('Der Kreis', () {
    test('entsteht als Tafel mit Gespräch', () async {
      final host = FakePluginHost()..clock = DateTime.now;
      final store = _Store(host);
      addTearDown(store.dispose);
      await settle();
      await store.found('Familie Berg');
      await settle();
      expect(store.circle!.name, 'Familie Berg');
      expect(store.circle!.access, BoardAccess.closed);
      expect(store.chat!.id, store.circle!.data['chat']);
      await store.invite(bert.id);
      expect(host.invited, [
        (store.circle!.id, bert.id),
        (store.chat!.id, bert.id),
      ]);
    });

    test('nimmt nur die Einladung in das eigene Gespräch an', () async {
      const chat = PluginChat(
        id: '!chat',
        name: 'x',
        isGroup: true,
        isRequest: true,
      );
      const other = PluginChat(
        id: '!fremd',
        name: 'x',
        isGroup: true,
        isRequest: true,
      );
      final host = roundHost(board: testBoard(data: {'v': 1, 'chat': '!chat'}))
        ..chatList = [chat, other];
      final store = _Store(host);
      addTearDown(store.dispose);
      await settle();
      expect([for (final c in host.chatList) c.isRequest], [false, true]);
    });

    test('Zusagen: eine je Person und Tag', () async {
      final host = roundHost();
      final store = _Store(host);
      addTearDown(store.dispose);
      await settle();
      final key = await store.save(
        Occasion(title: 'Probe', day: soon(), minutes: 60, asks: true),
      );
      for (final reply in [Reply.yes, Reply.no]) {
        await store.answer(
          store.occasion(key)!.value,
          Answer(to: key, day: soon(), reply: reply),
        );
        await settle();
      }
      expect(store.answers(key, soon()).single.value.reply, Reply.no);
      expect(store.myAnswer(key, soon(3)), isNull);
    });
  });
}
