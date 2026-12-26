// Was im Verein zählt, von wem es kommen darf und wer davon erfährt.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/circle/circle.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugins/club/club_plugin.dart';
import 'package:messenger/src/plugins/club/desk.dart';
import 'package:messenger/src/plugins/club/store.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/rounds.dart';

const _dora = PluginUser(id: '@dora:matrix.test', name: 'Dora');

DateTime _ago(Duration past) => DateTime.now().subtract(past);

Map<String, dynamic> _event(
  String title, {
  List<String> groups = const [],
  DateTime? stamp,
  int? places,
}) => {
  ...Occasion(
    title: title,
    day: dayOf(soon()),
    minutes: 600,
    asks: true,
    groups: groups,
    places: places,
  ).toData(),
  if (stamp != null) 'stamp': stamp.millisecondsSinceEpoch,
};

/// Bert hat die Aufsicht, mit [leads] auch Anna, das eigene Konto. Cem leitet
/// die Gruppe t1.
FakePluginHost _host({bool leads = true, FakePluginHost? host}) =>
    (host ?? FakePluginHost())
      ..clock = DateTime.now
      ..joined = [
        testBoard(
          name: 'Chor',
          members: 4,
          canModerate: leads,
          isFounder: leads,
          data: {'v': 1, 'chat': '!chat'},
        ),
      ]
      ..membersIn[boardId] = [
        PluginMember(user: anna, isOwn: true, moderates: leads),
        const PluginMember(user: bert, moderates: true),
        const PluginMember(user: cem),
        const PluginMember(user: _dora),
      ]
      ..cardsIn[boardId] = [
        testCard(newsKind, {'title': 'Noten'}, key: 'n1'),
        testCard(teamKind, {
          'name': 'Tenor',
          'leads': [cem.id],
        }, key: 't1'),
        testCard(teamKind, {'name': 'Alt'}, key: 't2'),
        for (final (user, team) in [(anna, 't1'), (cem, 't1'), (bert, 't2')])
          testCard(
            selfKind,
            {
              'teams': [team],
            },
            sender: user,
            key: 'self',
          ),
        testCard(occasionKind, _event('Probe', groups: ['t1']), key: 'e1'),
      ];

/// Mitglieder kommen erst nach den Karten an.
class _LateMembers extends FakePluginHost {
  final gate = Completer<void>();

  @override
  Stream<List<PluginMember>> members(String roomId) async* {
    await gate.future;
    yield* super.members(roomId);
  }
}

void main() {
  Future<ClubStore> open(FakePluginHost host) async {
    final store = ClubStore.of(host);
    const ClubPlugin().start(host);
    addTearDown(() => const ClubPlugin().stop(host));
    await settle();
    return store;
  }

  group('Aufsicht', () {
    test('Einträge bleiben, wenn jemand ausgeschlossen wird', () async {
      final host = _host();
      final store = await open(host);
      await store.exclude(bert.id);
      host.membersIn[boardId]!.removeWhere((m) => m.user.id == bert.id);
      host.changed();
      await settle();
      expect(store.news.single.card.isOwn, isTrue);
      expect(store.occasions.single.value.title, 'Probe');
    });

    test('Einträge bleiben, wenn jemand selbst geht', () async {
      final host = _host();
      final store = await open(host);
      host.membersIn[boardId]!.removeWhere((m) => m.user.id == bert.id);
      host.changed();
      await settle();
      expect(store.news.single.value.title, 'Noten');
      expect(store.occasions.single.value.title, 'Probe');
      expect(store.teams, {'t2': 'Alt', 't1': 'Tenor'});
    });

    test('lädt in alten Räumen nur noch selbst ein', () async {
      final host = _host()
        ..chatList = const [
          PluginChat(id: '!chat', name: 'Chor', isGroup: true),
        ];
      await open(host);
      expect(host.restricted, [boardId, '!chat']);
      final other = _host(leads: false);
      await open(other);
      expect(other.restricted, isEmpty);
    });
  });

  group('Meldungen', () {
    test('Neues, auch wenn die Mitglieder später laden', () async {
      final host = _LateMembers();
      _host(leads: false, host: host);
      await host.write(
        'seen',
        _ago(const Duration(hours: 5)).millisecondsSinceEpoch,
      );
      await open(host);
      expect(host.notes, isEmpty);
      host.gate.complete();
      await settle();
      host.changed();
      await settle();
      expect(host.notes, contains('Chor: Noten'));
    });

    test('Änderung und Streichung eines Termins', () async {
      final host = _host(leads: false);
      await open(host);
      final start = DateTime.now().add(const Duration(seconds: 5));
      var n = 0;
      Future<void> post(Map<String, dynamic> data) async {
        final at = start.add(Duration(minutes: ++n));
        host.addCard(
          testCard(
            occasionKind,
            {
              ...data,
              'stamp': at.millisecondsSinceEpoch,
              'news': at.millisecondsSinceEpoch,
            },
            id: 'x$n',
            key: 'f',
            at: at,
          ),
        );
        await settle();
      }

      final day = dayOf(soon());
      final before = Occasion(title: 'Fest', day: day, minutes: 600).toData();
      final after = Occasion(title: 'Fest', day: day, minutes: 900).toData();
      await post(before);
      await post({...after, 'was': before});
      await post({'gone': true, 'was': after});
      final date = showDay(day);
      expect(host.notes, [
        'Chor: Bert hat eingetragen: Fest, $date, 10:00',
        'Chor: Bert hat geändert: Fest, $date, 15:00 statt $date, '
            '10:00',
        'Chor: Bert hat gestrichen: Fest, $date, 15:00',
      ]);
    });

    test('nur, was die eigenen Gruppen angeht', () async {
      final host = _host(leads: false);
      await open(host);
      final at = DateTime.now().add(const Duration(seconds: 5));
      for (final (i, team) in ['t1', 't2'].indexed) {
        host.addCard(
          testCard(
            newsKind,
            {
              'title': 'Für $team',
              'groups': [team],
            },
            id: 'g$i',
            key: 'g$i',
            at: at,
          ),
        );
      }
      await settle();
      expect(host.notes, ['Chor: Für t1']);
    });

    test('eine Mitteilung meldet sich erneut nur auf Wunsch', () async {
      final host = _host();
      final store = await open(host);
      final key = await store.saveNews(
        News('Fest', '', asks: true, since: DateTime.now()),
      );
      await settle();
      PluginCard card() => store.newsItem(key)!.card;
      final first = card().data['news'];
      expect(first, isNotNull);
      await store.acknowledge(store.newsItem(key)!);
      await settle();
      expect(store.readers(key), {anna.id});

      final old = store.newsItem(key)!.value;
      await store.saveNews(
        News('Fest!', '', asks: true, since: old.since),
        key: key,
      );
      await settle();
      expect(card().data['news'], first, reason: 'nur ein Tippfehler');
      expect(store.readers(key), {anna.id});

      await store.saveNews(
        News('Fest verlegt', '', asks: true, edition: 2, since: old.since),
        key: key,
      );
      await settle();
      expect(card().data['news'], greaterThan(first as int));
      expect(store.readers(key), isEmpty, reason: 'neu zu bestätigen');
      await store.acknowledge(store.newsItem(key)!);
      await settle();
      expect(store.readers(key), {anna.id});
    });

    test('die Bitte um Antwort erreicht nur Säumige', () async {
      final host = _host(leads: false);
      final store = await open(host);
      Future<void> nudge(String id, Duration later) async {
        final at = DateTime.now().add(later);
        host.addCard(
          testCard(
            nudgeKind,
            {
              'to': 'e1',
              'day': dayCode(soon()),
              'at': at.millisecondsSinceEpoch,
              'stamp': at.millisecondsSinceEpoch,
              'news': at.millisecondsSinceEpoch,
            },
            id: id,
            key: Answer.keyOf('e1', soon()),
            at: at,
          ),
        );
        await settle();
      }

      await nudge('u1', const Duration(seconds: 5));
      expect(host.notes.single, startsWith('Chor: Bitte antworte: Probe'));
      await store.answer(
        store.occasions.single.value,
        Answer(to: 'e1', day: dayOf(soon()), reply: Reply.no),
      );
      await settle();
      await nudge('u2', const Duration(minutes: 5));
      expect(host.notes, hasLength(1));
    });
  });

  group('Gruppenleitung', () {
    PluginCard byCem(
      String kind,
      String key,
      Map<String, dynamic> data, {
      int minutes = 1,
    }) {
      final at = DateTime.now().subtract(Duration(minutes: minutes));
      return testCard(
        kind,
        {...data, 'stamp': at.millisecondsSinceEpoch},
        id: 'cem-$key-$minutes',
        key: key,
        sender: cem,
        at: at,
      );
    }

    test('trägt für ihre Gruppe ein, sonst nichts', () async {
      final host = _host();
      final store = await open(host);
      host
        ..addCard(
          byCem(occasionKind, 't1.a', _event('Tenorprobe', groups: ['t1'])),
        )
        ..addCard(byCem(occasionKind, 't1.b', _event('Für alle')))
        ..addCard(
          byCem(occasionKind, 't1.c', _event('Auch Alt', groups: ['t1', 't2'])),
        )
        ..addCard(byCem(occasionKind, 't2.d', _event('Alt', groups: ['t2'])))
        ..addCard(
          byCem(occasionKind, 'x', _event('Ohne Vorsatz', groups: ['t1'])),
        )
        ..addCard(
          byCem(teamKind, 't1.t', {
            'name': 'Neu',
            'groups': ['t1'],
          }),
        )
        ..addCard(
          byCem(newsKind, 't1.n', {
            'title': 'Ja',
            'groups': ['t1'],
          }),
        );
      await settle();
      expect(store.occasions.map((o) => o.value.title).toSet(), {
        'Probe',
        'Tenorprobe',
      });
      expect(store.news.map((n) => n.value.title).toSet(), {'Noten', 'Ja'});
      expect(store.teams.values, ['Alt', 'Tenor']);
    });

    test('ersetzt und löscht nichts von der Aufsicht', () async {
      final host = _host();
      final store = await open(host);
      host
        ..addCard(
          byCem(occasionKind, 'e1', {
            'gone': true,
            'groups': ['t1'],
          }),
        )
        ..addCard(
          byCem(newsKind, 'n1', {
            'title': 'Falsch',
            'groups': ['t1'],
          }),
        );
      await settle();
      expect(store.occasions.single.value.title, 'Probe');
      expect(store.news.single.value.title, 'Noten');
    });

    test('holt nichts zurück, was die Aufsicht allen zugewiesen hat', () async {
      final host = _host();
      final store = await open(host);
      host.addCard(
        byCem(occasionKind, 't1.a', _event('Ausflug', groups: ['t1'])),
      );
      await settle();
      await store.save(
        Occasion(title: 'Ausflug für alle', day: dayOf(soon())),
        key: 't1.a',
      );
      await settle();
      host.addCard(
        byCem(
          occasionKind,
          't1.a',
          _event('Nur Tenor', groups: ['t1']),
          minutes: -5,
        ),
      );
      await settle();
      expect(store.occasion('t1.a')!.value.title, 'Ausflug für alle');
    });

    test('ihre Einträge bleiben, wenn sie die Leitung verliert', () async {
      final host = _host();
      final store = await open(host);
      host.addCard(
        byCem(occasionKind, 't1.a', _event('Tenorprobe', groups: ['t1'])),
      );
      await settle();
      await store.saveTeam(const Team('Tenor'), id: 't1');
      await settle();
      expect(store.occasion('t1.a')!.card.isOwn, isTrue);
      host.addCard(
        byCem(
          occasionKind,
          't1.z',
          _event('Danach', groups: ['t1']),
          minutes: -5,
        ),
      );
      await settle();
      expect(store.occasion('t1.z'), isNull);
    });

    test('wer nicht mehr dabei ist, leitet nichts', () async {
      final host = _host();
      final store = await open(host);
      host.membersIn[boardId]!.removeWhere((m) => m.user.id == cem.id);
      host.changed();
      await settle();
      host.addCard(
        byCem(occasionKind, 't1.a', _event('Danach', groups: ['t1'])),
      );
      await settle();
      expect(store.occasion('t1.a'), isNull);
    });

    test('das eigene Konto bekommt passende Kennungen', () async {
      final host = _host(leads: false);
      host.cardsIn[boardId]!.add(
        testCard(teamKind, {
          'name': 'Bass',
          'leads': [anna.id],
        }, key: 't3'),
      );
      final store = await open(host);
      expect(store.writes, isTrue);
      expect(store.mayEdit(store.occasions.single), isFalse);
      final key = await store.save(
        Occasion(title: 'Bassprobe', day: dayOf(soon()), groups: ['t3']),
      );
      await settle();
      final mine = store.occasion(key)!;
      expect(key, startsWith('t3.'));
      expect(store.mayEdit(mine), isTrue);
      await store.drop(mine);
      await settle();
      expect(store.occasion(key), isNull);
    });
  });

  group('Wer gemeint ist', () {
    test('Eltern antworten für ihre Kinder', () async {
      final host = _host();
      host.cardsIn[boardId]!.add(
        testCard(
          selfKind,
          {
            'teams': <String>[],
            'kids': [
              {
                'id': 'k1',
                'name': 'Mia',
                'teams': ['t1'],
              },
              {
                'id': 'k2',
                'name': 'Ole',
                'teams': ['t2'],
              },
            ],
          },
          sender: _dora,
          key: 'self',
        ),
      );
      final store = await open(host);
      final probe = store.occasions.single;
      List<String> names(Occasion o) => [
        for (final askee in store.expected(o)) askee.name,
      ];
      expect(names(probe.value), ['Anna', 'Cem', 'Mia (Dora)']);
      expect(names(Occasion(title: 'Fest', day: soon())), [
        'Anna',
        'Bert',
        'Cem',
        'Dora',
        'Mia (Dora)',
        'Ole (Dora)',
      ]);
      void reply(String who) => host.addCard(
        testCard(
          answerKind,
          Answer(
            to: 'e1',
            day: dayOf(soon()),
            reply: Reply.yes,
            who: who,
          ).toData(),
          sender: _dora,
          id: 'a-$who',
          key: Answer.keyOf('e1', soon(), who),
        ),
      );
      reply('k1');
      reply('erfunden');
      await settle();
      final answers = store.answers('e1', soon());
      expect(answers.single.value.who, 'k1');
      expect(store.askeeName(_dora, 'k1'), 'Mia (Dora)');
    });

    test(
      'eigenes Kind eintragen, ändern und mit Antworten entfernen',
      () async {
        final host = _host();
        final store = await open(host);
        await store.saveKid(const Kid('k9', 'Mia', ['t1']));
        await settle();
        expect(store.kidsOf(anna.id).single.name, 'Mia');
        expect(store.teamsOf(anna.id), ['t1'], reason: 'bleibt erhalten');
        expect(
          store
              .missing(Happening(store.occasions.single, dayOf(soon())))
              .map((a) => a.name),
          ['Du', 'Mia'],
        );
        await store.answer(
          store.occasions.single.value,
          Answer(to: 'e1', day: dayOf(soon()), reply: Reply.yes, who: 'k9'),
        );
        await settle();
        await store.dropKid('k9');
        await settle();
        expect(store.kidsOf(anna.id), isEmpty);
        expect(
          host.cardsIn[boardId]!.where((c) => c.isOwn && c.kind == answerKind),
          isEmpty,
        );
        expect(
          host.cardsIn[boardId]!.where((c) => c.isOwn && c.kind == selfKind),
          hasLength(1),
          reason: 'ältere Fassungen nennen das Kind noch',
        );
      },
    );

    test('die Aufsicht teilt ein, die eigene Wahl danach geht vor', () async {
      final host = _host();
      final store = await open(host);
      await store.assign(cem.id, ['t2']);
      await settle();
      expect(store.teamsOf(cem.id), ['t2']);
      final at = DateTime.now().add(const Duration(minutes: 1));
      host.addCard(
        testCard(
          selfKind,
          {
            'teams': ['t1'],
            'set': at.millisecondsSinceEpoch,
          },
          sender: cem,
          id: 'neu',
          key: 'self',
          at: at,
        ),
      );
      await settle();
      expect(store.teamsOf(cem.id), ['t1']);
    });
  });

  test('Warteliste: Die Reihenfolge hält die Aufsicht fest', () async {
    final host = _host();
    host.cardsIn[boardId]!.add(
      testCard(occasionKind, _event('Kurs', places: 1), key: 'k'),
    );
    final store = await open(host);
    void reply(PluginUser user, Duration ago, {String id = ''}) => host.addCard(
      testCard(
        answerKind,
        {
          ...Answer(to: 'k', day: dayOf(soon()), reply: Reply.yes).toData(),
          // Behauptet, schon lange zugesagt zu haben.
          'since': _ago(const Duration(days: 9)).millisecondsSinceEpoch,
        },
        sender: user,
        id: 'a-${user.name}$id',
        key: Answer.keyOf('k', soon()),
        at: _ago(ago),
      ),
    );
    reply(cem, const Duration(minutes: 9));
    await settle();
    reply(_dora, const Duration(minutes: 5));
    await settle();
    expect(store.line('k', soon()), [cem.id, _dora.id]);
    // Erneuert sein Gerät die Karte für neue Mitglieder, behält er den Platz.
    host.cardsIn[boardId]!.removeWhere((c) => c.id == 'a-Cem');
    reply(cem, const Duration(minutes: 1), id: '2');
    await settle();
    expect(store.line('k', soon()), [cem.id, _dora.id]);
    final next = Happening(store.occasion('k')!, dayOf(soon()));
    expect(store.waitingAt(next, cem.id), isNull);
    expect(store.waitingAt(next, _dora.id), 1);
  });

  group('Bearbeitete Karten', () {
    // Wie m.replace aus einem anderen Client: Kennung und Zeitpunkt bleiben.
    void swap(FakePluginHost host, String id, Map<String, dynamic> data) {
      final all = host.cardsIn[boardId]!;
      final i = all.indexWhere((c) => c.id == id);
      final old = all[i];
      all[i] = PluginCard(
        id: old.id,
        roomId: old.roomId,
        kind: old.kind,
        data: {...data, 'v': 1, 'key': old.data['key']},
        text: '',
        sender: old.sender,
        at: old.at,
        edited: true,
      );
      host.changed();
    }

    test('der Leitung zählen nicht und werden nicht übernommen', () async {
      for (final groups in [
        <String>[],
        ['t2'],
        ['t1'],
      ]) {
        final host = _host()
          ..addCard(
            testCard(
              occasionKind,
              _event('Tenorprobe', groups: ['t1']),
              id: 'c1',
              sender: cem,
              key: 't1.x',
            ),
          );
        final store = await open(host);
        expect(store.occasion('t1.x')!.value.title, 'Tenorprobe');
        swap(host, 'c1', _event('Untergeschoben', groups: groups));
        await settle();
        expect(store.occasion('t1.x'), isNull);
      }
    });

    test('machen aus einer Absage keine frühe Zusage', () async {
      final host = _host();
      host.cardsIn[boardId]!
        ..add(testCard(occasionKind, _event('Fest', places: 1), key: 'fest'))
        ..add(
          testCard(
            answerKind,
            Answer(to: 'fest', day: dayOf(soon()), reply: Reply.no).toData(),
            sender: cem,
            key: Answer.keyOf('fest', soon()),
            id: 'nein',
          ),
        );
      final store = await open(host);
      swap(
        host,
        'nein',
        Answer(to: 'fest', day: dayOf(soon()), reply: Reply.yes).toData(),
      );
      await settle();
      expect(store.line('fest', soon()), isEmpty);
    });

    test('einer früheren Aufsicht werden nicht übernommen', () async {
      final host = _host();
      final store = await open(host);
      final id = store.news.single.card.id;
      host.membersIn[boardId]![1] = const PluginMember(user: bert);
      swap(host, id, {'title': 'Falsch'});
      await settle();
      expect(store.news.map((n) => n.value.title), isNot(contains('Falsch')));
    });
  });

  test('erfundenes Früher erreicht nur die eigene Gruppe', () async {
    for (final (sender, groups, told) in [
      (cem, <String>[], 0),
      (cem, ['t2'], 0),
      (bert, <String>[], 1),
    ]) {
      final host = _host();
      host.cardsIn[boardId]!
        ..removeWhere((c) => c.kind == selfKind && c.sender == anna)
        ..add(
          testCard(
            selfKind,
            {
              'teams': ['t2'],
            },
            sender: anna,
            key: 'self',
          ),
        );
      await open(host);
      host.notes.clear();
      final at = DateTime.now().add(const Duration(seconds: 3));
      host.addCard(
        testCard(
          occasionKind,
          {
            ..._event('Text', groups: ['t1']),
            'stamp': at.millisecondsSinceEpoch,
            'news': at.millisecondsSinceEpoch,
            'was': _event('Alt', groups: groups),
          },
          sender: sender,
          key: 't1.w',
          at: at,
        ),
      );
      await settle();
      expect(host.notes, hasLength(told), reason: '$sender $groups');
      if (sender == cem) {
        // Auch nicht, wenn die Aufsicht den Termin übernimmt.
        host.membersIn[boardId]!.removeWhere((m) => m.user.id == cem.id);
        host.changed();
        await settle();
        final taken = host.cardsIn[boardId]!.lastWhere(
          (c) => c.data['key'] == 't1.w',
        );
        expect(taken.isOwn, isTrue);
        expect(taken.data.child('was'), isEmpty);
      }
    }
  });

  test('Verspätetes und Gleichzeitiges meldet sich', () async {
    final host = _host();
    await open(host);
    host.notes.clear();
    final at = DateTime.now().add(const Duration(minutes: 1));
    for (final (key, time) in [
      ('a', at),
      ('b', at),
      ('c', at.subtract(const Duration(seconds: 30))),
    ]) {
      host.addCard(
        testCard(newsKind, {'title': key}, sender: bert, key: key, at: time),
      );
      await settle();
    }
    expect(host.notes, hasLength(3));
  });

  test('Abgelehntes gilt auch nach dem Übertragen nicht', () async {
    for (final asTeam in [true, false]) {
      final host = _host();
      host.cardsIn[boardId]!.add(
        testCard(
          occasionKind,
          _event('Falsch', groups: asTeam ? ['t2'] : []),
          id: 'falsch',
          sender: cem,
          key: 't2.x',
        ),
      );
      final store = await open(host);
      expect(store.occasion('t2.x'), isNull);
      if (asTeam) {
        await store.saveTeam(Team('Alt', [cem.id]), id: 't2');
      } else {
        await store.setLead(cem.id, true);
      }
      await settle();
      expect(store.occasion('t2.x'), isNull);
      expect(
        host.cardsIn[boardId]!.map((c) => c.id),
        isNot(contains('falsch')),
      );
    }
  });

  test('scheitert das Entfernen, wird die Aufsicht nicht vergeben', () async {
    final host = _host()
      ..addCard(
        testCard(newsKind, {'title': 'Falsch'}, sender: _dora, key: 'u'),
      );
    final store = await open(host);
    host.error = 'kein Netz';
    await expectLater(
      store.setLead(_dora.id, true),
      throwsA(isA<PluginException>()),
    );
    expect(host.moderators, isEmpty);
  });

  test(
    'eine übernommene Einteilung überstimmt die eigene Wahl nicht',
    () async {
      final (first, then) = (
        _ago(const Duration(days: 9)),
        _ago(const Duration(days: 2)),
      );
      final host = _host();
      host.cardsIn[boardId]!
        ..removeWhere((c) => c.kind == selfKind && c.sender == cem)
        ..add(
          testCard(
            rosterKind,
            {
              'user': cem.id,
              'teams': ['t1'],
              'stamp': first.millisecondsSinceEpoch,
              'set': first.millisecondsSinceEpoch,
            },
            key: 'r1',
            at: first,
          ),
        )
        ..add(
          testCard(
            selfKind,
            {
              'teams': ['t2'],
              'set': then.millisecondsSinceEpoch,
            },
            sender: cem,
            key: 'self',
            at: then,
          ),
        );
      final store = await open(host);
      expect(store.teamsOf(cem.id), ['t2']);
      host.membersIn[boardId]!.removeWhere((m) => m.user.id == bert.id);
      host.changed();
      await settle();
      expect(
        host.cardsIn[boardId]!.where((c) => c.kind == rosterKind && c.isOwn),
        isNotEmpty,
        reason: 'übernommen',
      );
      expect(store.teamsOf(cem.id), ['t2']);
    },
  );

  test('ein großer Verein passt in die Karten', () async {
    String id(int i) => '@mitglied-nummer-$i:verein.beispiel.de';
    int size(PluginCard card) => jsonEncode(card.data).length;
    final host = _host();
    host.membersIn[boardId]!.addAll([
      for (var i = 0; i < 700; i++)
        PluginMember(
          user: PluginUser(id: id(i), name: 'Mitglied $i'),
        ),
    ]);
    host.cardsIn[boardId]!
      ..add(testCard(occasionKind, _event('Fest', places: 5), key: 'fest'))
      ..addAll([
        for (var i = 0; i < 700; i++)
          testCard(
            answerKind,
            Answer(to: 'fest', day: dayOf(soon()), reply: Reply.yes).toData(),
            sender: PluginUser(id: id(i), name: 'Mitglied $i'),
            key: Answer.keyOf('fest', soon()),
            id: 'a$i',
          ),
      ]);
    final store = await open(host);
    final lines = host.cardsIn[boardId]!.where((c) => c.kind == lineKind);
    expect(lines, hasLength(1), reason: 'schreibt nicht endlos');
    expect(size(lines.single), lessThan(20 * 1024));
    expect(store.line('fest', soon()), hasLength(700));

    final desk = DeskStore.of(host);
    await desk.open();
    await settle();
    Attendance one(int n) => Attendance(
      to: 'fest',
      day: dayOf(DateTime.now()),
      title: 'Fest',
      here: {for (var i = 0; i < n; i += 2) id(i)},
      all: {for (var i = 0; i < n; i++) id(i)},
    );
    await desk.saveAttendance(one(700));
    await settle();
    final cards = host.cardsIn[desk.circle!.id]!;
    expect(cards.length, greaterThan(1));
    expect(cards.map(size), everyElement(lessThan(20 * 1024)));
    var read = desk.attendance('fest', DateTime.now())!;
    expect((read.here.length, read.all.length), (350, 700));
    await desk.saveAttendance(one(10));
    await settle();
    read = desk.attendance('fest', DateTime.now())!;
    expect((read.here.length, read.all.length), (5, 10));
  });

  group('Tafel der Aufsicht', () {
    Future<(FakePluginHost, ClubStore, DeskStore)> withDesk() async {
      final host = _host();
      final store = await open(host);
      final desk = DeskStore.of(host);
      await desk.open();
      await settle();
      return (host, store, desk);
    }

    test('gehört nicht zu den Vereinen und nur zur Aufsicht', () async {
      final (host, store, desk) = await withDesk();
      final id = desk.circle!.id;
      expect(store.boards.map((b) => b.id), [boardId]);
      expect(host.invited, [(id, bert.id)]);
      expect(host.moderators, [(id, bert.id, true)]);
    });

    test('wer die Aufsicht verliert, muss auch dort gehen', () async {
      final (host, store, desk) = await withDesk();
      final id = desk.circle!.id;
      host.membersIn[id] = [
        const PluginMember(user: anna, isOwn: true, moderates: true),
        const PluginMember(user: bert, moderates: true),
      ];
      host.addCard(
        testCard(
          dueKind,
          const Due(title: 'Beitrag', cents: 6000).toData(),
          room: id,
          key: 'd1',
        ),
      );
      await settle();
      await store.setLead(bert.id, false);
      host.membersIn[id]!.removeLast();
      host.changed();
      await settle();
      expect(host.excluded, [(id, bert.id)]);
      expect(desk.dues.single.card.isOwn, isTrue, reason: 'übernommen');
    });

    test('nennt Fremde und Fehlende', () async {
      final (host, _, desk) = await withDesk();
      host.membersIn[desk.circle!.id] = [
        const PluginMember(user: anna, isOwn: true, moderates: true),
        const PluginMember(user: cem, moderates: true),
      ];
      host.changed();
      await settle();
      expect(desk.strangers.single.user, cem);
      expect(desk.absent.single.user, bert);
    });

    test('eine untergeschobene Tafel zählt nicht', () async {
      final host = _host();
      host.joined.add(
        testBoard(id: '!falle', name: 'Aufsicht', kind: DeskStore.boardKind),
      );
      host.cardsIn[boardId]!.add(
        testCard(deskKind, {'board': '!falle'}, sender: cem, key: 'desk'),
      );
      await open(host);
      expect(DeskStore.of(host).circle, isNull);
    });

    test('Anwesenheit auswerten und nach der Frist löschen', () async {
      final (host, _, desk) = await withDesk();
      Attendance one(int days, Set<String> here) => Attendance(
        to: 'e$days',
        day: addDays(dayOf(DateTime.now()), -days),
        title: 'Probe',
        here: here,
        all: {anna.id, cem.id},
      );
      await desk.saveAttendance(one(1, {anna.id}));
      await desk.saveAttendance(one(8, {anna.id, cem.id}));
      await desk.saveAttendance(one(401, {cem.id}));
      await settle();
      expect(desk.presence(days: 365), {anna.id: (2, 2), cem.id: (1, 2)});
      expect(desk.presence(days: 7), {anna.id: (1, 1), cem.id: (0, 1)});
      expect(
        host.cardsIn[desk.circle!.id]!.where((c) => c.kind == presentKind),
        hasLength(2),
      );
      final record = desk.record(cem);
      expect(record, contains('Cem: nicht da'));
      expect(record, isNot(contains('Anna')));
    });

    test('Beiträge je Person', () async {
      final (host, _, desk) = await withDesk();
      final key = await desk.saveDue(const Due(title: 'Jahr', cents: 6000));
      await settle();
      await desk.setPaid(desk.due(key)!, cem.id, PaidState.paid);
      await settle();
      expect(desk.paid(key, cem.id)!.state, PaidState.paid);
      expect(desk.paid(key, bert.id), isNull);
      await desk.setPaid(desk.due(key)!, cem.id, PaidState.open);
      await settle();
      expect(desk.paid(key, cem.id)!.state, PaidState.open);
      await desk.drop(desk.due(key)!);
      await settle();
      expect(
        host.cardsIn[desk.circle!.id]!.where((c) => c.kind == paidKind),
        isEmpty,
      );
    });
  });

  test('Beträge lesen', () {
    expect(readCents('12'), 1200);
    expect(readCents('12,5'), 1250);
    expect(readCents(' 12.05 € '), 1205);
    for (final bad in ['', '0', '-1', '1,234', 'zwölf', '1.234,00']) {
      expect(readCents(bad), isNull, reason: bad);
    }
    expect(showCents(1205), '12,05 €');
  });
}
