import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/dating/catalog.dart';
import 'package:messenger/src/plugins/dating/controller.dart';
import 'package:messenger/src/plugins/dating/model.dart';

import '../support/fake_plugin_host.dart';

const _board = '!erfurt:matrix.test';
final _now = DateTime(2026, 12, 24, 20);
final _picture = Uint8List.fromList([1, 2, 3]);

Profile _own(Mode mode, {PhotoRule rule = PhotoRule.open}) => Profile(
  mode: mode,
  name: 'Anna',
  gender: 'w',
  area: Area.around(50.98, 11.03),
  intents: const ['Feste Beziehung'],
  prompts: const {'Ein guter Sonntag': 'Berge', 'Darüber lache ich': 'Alles'},
  interests: const [Interest('Kino'), Interest('Schach'), Interest('Chor')],
  photoRule: rule,
);

PluginCard _card(
  String user, {
  Mode mode = Mode.serious,
  int age = 35,
  Map<String, dynamic> extra = const {},
  int ageInDays = 0,
}) => PluginCard(
  id: '\$$user-${mode.name}-$ageInDays',
  roomId: _board,
  kind: 'profile',
  data: {
    ...Profile(
      mode: mode,
      name: user,
      age: age,
      gender: 'm',
      area: Area.around(50.98, 11.03),
    ).toCard(),
    ...extra,
  },
  text: '',
  images: const [PluginImage('x')],
  sender: PluginUser(id: '@$user:matrix.test', name: user),
  at: _now.subtract(Duration(days: ageInDays)),
);

PluginSignal _like(String user, {Mode mode = Mode.serious, String? id}) =>
    PluginSignal(
      id: id ?? 'like-$user',
      from: '@$user:matrix.test',
      kind: 'like',
      data: {
        'mode': mode.name,
        'text': 'Hallo Anna',
        'about': {'kind': 'prompt', 'key': 'Ein guter Sonntag'},
      },
      at: _now,
    );

PluginCard _match(String chat, String user, Mode mode) => PluginCard(
  id: '\$match',
  roomId: chat,
  kind: 'match',
  data: {'v': 1, 'mode': mode.name},
  text: '',
  sender: PluginUser(id: '@$user:matrix.test', name: user),
  at: _now,
);

/// Sendet erst, wenn [gate] offen ist, wie eine langsame Leitung.
class _SlowHost extends FakePluginHost {
  Completer<void>? gate;

  @override
  Future<void> post(String roomId, CardDraft draft) async {
    await gate?.future;
    await super.post(roomId, draft);
  }
}

/// Fremdes lässt sich gerade nicht entfernen.
class _StuckHost extends FakePluginHost {
  @override
  Future<void> remove(String roomId, String cardId) =>
      throw const PluginException('Kein Netz');
}

/// Liefert Älteres erst auf Nachfrage.
class _GapHost extends FakePluginHost {
  List<PluginCard> older = [];

  @override
  Future<bool> loadOlder(String roomId) async {
    cardsIn[roomId]?.insertAll(0, older);
    older = [];
    changed();
    return true;
  }
}

Future<void> _settle() => pumpEventQueue(times: 50);

Future<(FakePluginHost, DatingController)> _start({
  Mode? mode = Mode.serious,
  PhotoRule rule = PhotoRule.open,
  BoardAccess access = BoardAccess.sealed,
  FakePluginHost? on,
}) async {
  final host = (on ?? FakePluginHost())
    ..joined = [
      PluginBoard(id: _board, name: 'Erfurt', members: 3, access: access),
    ];
  final dating = DatingController(host, now: () => _now);
  addTearDown(dating.dispose);
  await dating.start();
  await dating.open(DateTime(1990, 5, 1));
  if (mode != null) {
    await dating.saveProfile(_own(mode, rule: rule), photos: [_picture]);
  }
  await _settle();
  return (host, dating);
}

List<PluginCard> _published(FakePluginHost host) => [
  ...?host.cardsIn[_board]?.where((c) => c.isOwn),
];

void main() {
  test(
    'Das eigene Profil steht einmal am Treffpunkt, auch nach Änderungen',
    () async {
      final (host, dating) = await _start();
      expect(_published(host).single.data['name'], 'Anna');
      expect(_published(host).single.data['age'], 36);
      expect(_published(host).single.images, hasLength(1));

      await dating.saveProfile(
        dating.profile(Mode.serious).copyWith(about: 'Neu'),
      );
      await _settle();
      expect(_published(host).single.data['about'], 'Neu');

      await dating.setPaused(Mode.serious, true);
      expect(_published(host), isEmpty);
      await dating.setPaused(Mode.serious, false);
      expect(_published(host), hasLength(1));
      await dating.deleteProfile(Mode.serious);
      expect(_published(host), isEmpty);
    },
  );

  test(
    'Gelöscht und pausiert gilt auch für ein Profil, das gerade hinausgeht',
    () async {
      for (final delete in [true, false]) {
        final host = _SlowHost();
        final (_, dating) = await _start(on: host);
        host.gate = Completer();
        final saving = dating.saveProfile(
          dating.profile(Mode.serious).copyWith(about: 'Neu'),
        );
        await _settle();
        delete
            ? await dating.deleteProfile(Mode.serious)
            : await dating.setPaused(Mode.serious, true);
        host.gate!.complete();
        await saving;
        await _settle();
        expect(_published(host), isEmpty);

        host.gate = null;
        delete
            ? await dating.saveProfile(
                _own(Mode.serious).copyWith(about: 'Neu'),
              )
            : await dating.setPaused(Mode.serious, false);
        await _settle();
        expect(_published(host).single.data['about'], 'Neu');
      }
    },
  );

  test('Ein Profil geht nie auf eine offen lesbare Tafel', () async {
    final (host, _) = await _start(access: BoardAccess.open);
    expect(_published(host), isEmpty);
  });

  test('Ohne Volljährigkeit geht nichts hinaus', () async {
    final (host, dating) = await _start();
    await dating.open(DateTime(2010));
    await dating.saveProfile(dating.profile(Mode.serious).copyWith(about: 'x'));
    expect(_published(host).single.data.containsKey('about'), isFalse);
    expect(dating.isOpen, isFalse);
  });

  test('Verdeckte Bilder verlassen das Gerät erst im Gespräch', () async {
    final (host, dating) = await _start(rule: PhotoRule.match);
    expect(_published(host).single.images, isEmpty);
    expect(_published(host).single.data['photoCount'], 1);
    host.addCard(_card('ben'));
    host.signalList.add(_like('ben'));
    host.changed();
    await _settle();
    final chat = await dating.like(
      Mode.serious,
      dating.interested(Mode.serious).single.person,
    );
    expect(host.cardsIn[chat]!.single.images, hasLength(1));
  });

  test('Interesse allein öffnet kein Gespräch, gegenseitiges schon', () async {
    final (host, dating) = await _start();
    host.addCard(_card('ben'));
    host.addCard(_card('carl'));
    await _settle();
    final ben = dating
        .fresh(Mode.serious)
        .firstWhere((p) => p.id.contains('ben'));
    expect(await dating.like(Mode.serious, ben, text: 'Hallo'), isNull);
    expect(host.sentSignals.single.$2, 'like');
    expect(host.chatList, isEmpty);
    expect(dating.fresh(Mode.serious), hasLength(1));

    host.signalList.add(_like('carl'));
    // Ohne Profil am Treffpunkt bleibt ein Zeichen unsichtbar.
    host.signalList.add(_like('fremd'));
    host.changed();
    await _settle();
    final carl = dating.interested(Mode.serious).single;
    expect(carl.text, 'Hallo Anna');
    expect(carl.about.label, '„Ein guter Sonntag“');
    final chat = await dating.like(Mode.serious, carl.person, text: 'Gern!');
    final card = host.cardsIn[chat]!.single;
    expect(card.kind, 'match');
    expect((card.data['first'] as Map)['text'], 'Hallo Anna');
    expect(host.signalList.map((s) => s.id), ['like-fremd']);
    // Der Server kann `about` lesen, dort steht nichts.
    expect(host.chatList.single.about, isEmpty);
    expect(dating.modeOf(host.chatList.single), Mode.serious);
  });

  test('Nur wer gemocht wurde, kommt als Gespräch durch', () async {
    final (host, dating) = await _start(rule: PhotoRule.match);
    host.addCard(_card('ben'));
    await _settle();
    await dating.like(Mode.serious, dating.fresh(Mode.serious).single);
    PluginChat request(String user) => PluginChat(
      id: '!$user:matrix.test',
      name: user,
      peer: '@$user:matrix.test',
      isRequest: true,
    );
    host.chatList = [request('ben'), request('fremd')];
    // Was sie nicht erwartet, sieht sie gar nicht erst.
    expect(host.chatList.where(host.requestFilter!).single.name, 'ben');
    host.changed();
    await _settle();
    expect([for (final c in host.chatList) c.isRequest], [false, true]);
    // Bilder gehen erst, wenn die erste Karte sagt, um welche Art es geht.
    expect(host.cardsIn['!ben:matrix.test'], isNull);
    host.addCard(_match('!ben:matrix.test', 'ben', Mode.serious));
    await _settle();
    host.changed();
    await _settle();
    expect(host.cardsIn['!ben:matrix.test']!.map((c) => c.kind), [
      'match',
      'photos',
    ]);
  });

  test(
    'Beginnen beide zugleich, bleibt auf beiden Seiten dasselbe Gespräch',
    () async {
      // Die Attrappe vergibt Kennungen wie „!gespraech0:…“.
      for (final (theirs, theirsStays) in [('!a:x', true), ('!z:x', false)]) {
        final (host, dating) = await _start();
        host.addCard(_card('ben'));
        host.signalList.add(_like('ben'));
        host.changed();
        await _settle();
        await dating.like(
          Mode.serious,
          dating.interested(Mode.serious).single.person,
        );
        final own = host.chatList.single;
        host.chatList.add(
          PluginChat(id: theirs, name: 'ben', peer: own.peer, isRequest: true),
        );
        host.changed();
        await _settle();
        expect(host.chatList.single.id, theirsStays ? theirs : own.id);
        expect(host.chatList.single.isRequest, isFalse);
      }
    },
  );

  test('Neues Interesse meldet sich einmal, Unpassendes gar nicht', () async {
    final (host, dating) = await _start();
    host.signalList.add(_like('fremd'));
    host.changed();
    await _settle();
    expect(host.notes, isEmpty);
    host.addCard(_card('ben'));
    host.signalList.add(_like('ben'));
    host.changed();
    await _settle();
    host.changed();
    await _settle();
    expect(host.notes, hasLength(1));
    // Auch nach einem Neustart nicht noch einmal.
    final again = DatingController(host, now: () => _now);
    addTearDown(again.dispose);
    await again.start();
    await _settle();
    expect(again.interested(Mode.serious), hasLength(1));
    expect(host.notes, hasLength(1));
    expect(dating.interestedCount, 1);
  });

  test('Wer den Treffpunkt betreut, schließt beim Melden auch aus', () async {
    final (host, dating) = await _start();
    host.joined = [
      const PluginBoard(
        id: _board,
        name: 'Erfurt',
        members: 3,
        access: BoardAccess.sealed,
        canModerate: true,
      ),
    ];
    host.addCard(_card('ben'));
    await _settle();
    await dating.report(dating.fresh(Mode.serious).single, 'Betrug');
    expect(host.reports, hasLength(1));
    expect(host.excluded, [(_board, '@ben:matrix.test')]);
    expect(host.blocked, ['@ben:matrix.test']);
    expect(host.cardsIn[_board]!.every((c) => c.isOwn), isTrue);
  });

  test('Ausschließen klappt auch, wenn das Entfernen scheitert', () async {
    final (host, dating) = await _start(on: _StuckHost());
    host.joined = [
      const PluginBoard(
        id: _board,
        name: 'Erfurt',
        members: 3,
        access: BoardAccess.sealed,
        canModerate: true,
      ),
    ];
    host
      ..addCard(_card('ben'))
      ..chatList = [
        const PluginChat(id: '!x', name: 'ben', peer: '@ben:matrix.test'),
      ];
    await _settle();
    final text = await dating.report(
      dating.everyone(Mode.serious).single,
      'Betrug',
    );
    expect(text, contains('nicht überall'));
    expect(host.excluded, hasLength(1));
    expect(host.blocked, hasLength(1));
    expect(host.chatList, isEmpty);
  });

  test('Ein stiller Treffpunkt beim Start verlängert kein Nein', () async {
    final (host, dating) = await _start();
    host.addCard(_card('ben'));
    await _settle();
    await dating.pass(Mode.serious, dating.fresh(Mode.serious).single);
    final cards = host.cardsIn[_board]!;
    Map<String, dynamic> passed() =>
        ((jsonDecode(host.stored['state']!) as Map)['passed'] as Map)['serious']
            as Map<String, dynamic>;
    // Zuerst sind nur alte Karten da, dann die neuen.
    host.cardsIn[_board] = [_card('alt', ageInDays: 40)];
    host.changed();
    await _settle();
    await dating.save();
    host.cardsIn[_board] = cards;
    host.changed();
    await _settle();
    final before = passed().values.single;
    await dating.save();
    expect(passed().values.single, before);
    expect(
      (jsonDecode(host.stored['state']!) as Map)['clock'],
      greaterThan(
        _now.subtract(const Duration(days: 30)).millisecondsSinceEpoch,
      ),
    );
  });

  test('Eine Einladung ist noch kein Treffpunkt', () async {
    final (host, dating) = await _start();
    host.joined.add(
      const PluginBoard(
        id: '!neu:x',
        name: 'Neu',
        joined: false,
        invited: true,
        access: BoardAccess.closed,
      ),
    );
    host.changed();
    await _settle();
    expect(dating.meetingPoints, hasLength(1));
    expect(dating.invitations.single.name, 'Neu');
    expect(host.cardsIn['!neu:x'], isNull);
  });

  test(
    'Beim Verlassen bleibt auch kein Profil, das gerade hinausgeht',
    () async {
      final host = _SlowHost()
        ..joined = [
          const PluginBoard(
            id: _board,
            name: 'Erfurt',
            members: 3,
            access: BoardAccess.sealed,
          ),
        ];
      final dating = DatingController(host, now: () => _now);
      addTearDown(dating.dispose);
      await dating.start();
      await dating.open(DateTime(1990, 5, 1));
      host.gate = Completer<void>();
      final saving = dating.saveProfile(_own(Mode.serious), photos: [_picture]);
      await _settle();
      final leaving = dating.leaveMeetingPoint(_board);
      await _settle();
      host.gate!.complete();
      await Future.wait([saving, leaving]);
      expect(host.cardsIn[_board], isEmpty);
      expect(host.joined, isEmpty);
    },
  );

  test('Höchstens acht ernste Gespräche zugleich', () async {
    final (host, dating) = await _start();
    for (var i = 0; i <= maxSeriousChats; i++) {
      host.addCard(_card('p$i'));
      host.signalList.add(_like('p$i'));
    }
    host.changed();
    await _settle();
    for (var i = 0; i < maxSeriousChats; i++) {
      await dating.like(
        Mode.serious,
        dating.interested(Mode.serious).first.person,
      );
      await _settle();
    }
    expect(
      () => dating.like(
        Mode.serious,
        dating.interested(Mode.serious).single.person,
      ),
      throwsA(isA<PluginException>()),
    );
    await dating.endChat(host.chatList.first, 'Mach es gut');
    await _settle();
    expect(dating.seriousChats, maxSeriousChats - 1);
    expect(host.sentTexts.single.$2, 'Mach es gut');
  });

  test('Abgelaufenes, Minderjährige und Doppeltes fallen weg', () async {
    final (host, dating) = await _start();
    host.addCard(_card('alt', ageInDays: 31));
    host.addCard(_card('jung', age: 17));
    host.addCard(_card('ben', ageInDays: 3, extra: {'about': 'alt'}));
    host.addCard(_card('ben', extra: {'about': 'neu'}));
    await _settle();
    expect(dating.fresh(Mode.serious).single.profile.about, 'neu');
  });

  test('Übersprungene lassen sich zurückholen und bleiben gemerkt', () async {
    final (host, dating) = await _start();
    host.addCard(_card('ben'));
    await _settle();
    expect(dating.today().people, hasLength(1));
    await dating.pass(Mode.serious, dating.fresh(Mode.serious).single);
    expect(dating.today().people, isEmpty);
    final again = DatingController(host, now: () => _now);
    addTearDown(again.dispose);
    await again.start();
    await _settle();
    expect(again.everyone(Mode.serious), hasLength(1));
    expect(again.fresh(Mode.serious), isEmpty);
    expect(again.photos(Mode.serious).single, _picture);
    await dating.undoPass(Mode.serious);
    expect(dating.today().people, hasLength(1));
  });

  test(
    'Kommt jemand neu dazu, erscheint das Profil noch einmal für ihn',
    () async {
      var now = _now;
      final host = FakePluginHost();
      PluginBoard board(int members) => PluginBoard(
        id: _board,
        name: 'Erfurt',
        members: members,
        access: BoardAccess.sealed,
      );
      host.joined = [board(3)];
      final dating = DatingController(host, now: () => now);
      addTearDown(dating.dispose);
      await dating.start();
      await dating.open(DateTime(1990));
      await dating.saveProfile(_own(Mode.friends), photos: []);
      await _settle();
      final first = _published(host).single.id;
      now = now.add(const Duration(minutes: 5));
      host.changed();
      await _settle();
      expect(_published(host).single.id, first);
      host.joined = [board(4)];
      host.changed();
      await _settle();
      expect(_published(host).single.id, isNot(first));
    },
  );

  test('Wer drängelt, meldet sich nicht jedes Mal neu', () async {
    final (host, _) = await _start();
    host.addCard(_card('ben'));
    host.signalList.add(_like('ben'));
    host.changed();
    await _settle();
    for (var i = 0; i < 5; i++) {
      host.signalList.add(_like('ben', id: 'noch-$i'));
      host.changed();
      await _settle();
    }
    expect(host.notes, hasLength(1));
  });

  test('Abgelehnte kommen nicht wieder, auch nicht als Gespräch', () async {
    final (host, dating) = await _start();
    host.addCard(_card('ben'));
    host.signalList.add(_like('ben'));
    host.changed();
    await _settle();
    await dating.decline(Mode.serious, dating.interested(Mode.serious).single);
    host.signalList.add(_like('ben', id: 'noch-mal'));
    host.chatList = [
      const PluginChat(
        id: '!ben:matrix.test',
        name: 'ben',
        peer: '@ben:matrix.test',
        isRequest: true,
      ),
    ];
    host.changed();
    await _settle();
    expect(dating.interested(Mode.serious), isEmpty);
    expect(host.notes, hasLength(1));
    expect(host.chatList, isEmpty);
  });

  test(
    'Mit wem man schon schreibt, der taucht nicht noch einmal auf',
    () async {
      final (host, dating) = await _start();
      await dating.saveProfile(_own(Mode.friends));
      for (final mode in [Mode.serious, Mode.friends]) {
        host.addCard(_card('ben', mode: mode));
        host.signalList.add(_like('ben', mode: mode, id: mode.name));
      }
      host.changed();
      await _settle();
      final friend = dating.interested(Mode.friends).single.person;
      final chat = await dating.like(
        Mode.serious,
        dating.interested(Mode.serious).single.person,
      );
      expect(dating.interested(Mode.friends), isEmpty);
      expect(dating.fresh(Mode.friends), isEmpty);
      // Auch über einen anderen Weg bleibt es dasselbe Gespräch derselben Art.
      expect(await dating.like(Mode.friends, friend), chat);
      expect(dating.modeOf(host.chatList.single), Mode.serious);
      expect(host.cardsIn[chat], hasLength(1));
    },
  );

  test('Zurückgezogen bleibt zurückgezogen, auch nach einem Fehler', () async {
    final (host, dating) = await _start();
    host.error = 'Kein Netz';
    await expectLater(
      dating.deleteProfile(Mode.serious),
      throwsA(isA<PluginException>()),
    );
    expect(dating.hasProfile(Mode.serious), isFalse);
    expect(dating.photos(Mode.serious), isEmpty);
    dating.dispose();
    host.error = null;

    // Nach einem Neustart holt Simul das Entfernen nach.
    final again = DatingController(host, now: () => _now);
    addTearDown(again.dispose);
    await again.start();
    await _settle();
    expect(again.hasProfile(Mode.serious), isFalse);
    expect(_published(host), isEmpty);
  });

  test(
    'Jede Art steht nur an den Treffpunkten, die man für sie will',
    () async {
      final (host, dating) = await _start();
      await dating.saveProfile(_own(Mode.friends));
      List<Object?> shown() => [
        for (final card in _published(host)) card.data['mode'],
      ];
      expect(shown(), unorderedEquals(['serious', 'friends']));
      await dating.setShownAt(_board, Mode.serious, false);
      await _settle();
      expect(shown(), ['friends']);
      await dating.saveProfile(_own(Mode.serious).copyWith(about: 'Neu'));
      await _settle();
      expect(shown(), ['friends']);
      await dating.setShownAt(_board, Mode.serious, true);
      await _settle();
      expect(shown(), unorderedEquals(['serious', 'friends']));
    },
  );

  test(
    'Das Alter wechselt am Monatsanfang und verrät keinen Geburtstag',
    () async {
      final host = FakePluginHost();
      final dating = DatingController(host, now: () => _now);
      addTearDown(dating.dispose);
      await dating.start();
      await dating.open(DateTime(1990, 12, 10));
      expect(dating.age, 36);
      expect(dating.profile(Mode.serious).age, 35);
      // Wer gerade 18 geworden ist, ist es auch für andere.
      await dating.open(DateTime(2008, 12, 10));
      expect(dating.profile(Mode.serious).age, 18);
    },
  );

  test('Ein Profil aus der Zukunft läuft nicht ewig', () async {
    final (host, dating) = await _start();
    host.addCard(_card('ben', ageInDays: -400));
    await _settle();
    expect(dating.everyone(Mode.serious), isEmpty);
  });

  group('Unsichtbar suchen', () {
    test('Das Profil geht nur mit dem Interesse hinaus', () async {
      final (host, dating) = await _start();
      host.addCard(_card('ben'));
      await dating.saveProfile(
        dating.profile(Mode.serious).copyWith(invisible: true),
      );
      await _settle();
      expect(_published(host), isEmpty);
      await dating.like(Mode.serious, dating.fresh(Mode.serious).single);
      final sent = host.sentSignals.single.$3['profile'] as Map;
      expect(sent['name'], 'Anna');
      // Bilder gibt es dann frühestens im Gespräch.
      expect(sent['photos'], 'match');
      await dating.saveProfile(
        dating.profile(Mode.serious).copyWith(invisible: false),
      );
      await _settle();
      expect(_published(host), hasLength(1));
    });

    test(
      'Es zählt nur von Mitgliedern eines gemeinsamen Treffpunkts',
      () async {
        final (host, dating) = await _start();
        PluginSignal like(
          String user, {
          int age = 35,
          Mode mode = Mode.serious,
        }) => PluginSignal(
          id: 'like-$user',
          from: '@$user:matrix.test',
          kind: 'like',
          data: {
            'mode': mode.name,
            'text': 'Hallo',
            'profile': _card(user, age: age, mode: mode).data,
          },
          at: _now,
        );
        PluginMember member(String name, {bool invited = false}) =>
            PluginMember(
              user: PluginUser(id: '@$name:matrix.test', name: name),
              invited: invited,
            );
        host
          ..membersIn[_board] = [
            PluginMember(user: host.me, isOwn: true),
            for (final name in ['ben', 'jung', 'nacht']) member(name),
            member('geladen', invited: true),
          ]
          ..signalList = [
            like('ben'),
            like('fremd'),
            like('geladen'),
            like('jung', age: 17),
            like('nacht', mode: Mode.tonight),
          ]
          ..changed();
        await _settle();
        final found = dating.interested(Mode.serious).single.person;
        expect(found.profile.name, 'ben');
        expect(found.isInvisible, isTrue);
        expect(dating.fresh(Mode.serious), isEmpty);
        // Im Gespräch bleibt es zu lesen, auch wenn das Zeichen weg ist.
        await dating.like(Mode.serious, found);
        await _settle();
        expect(host.signalList.map((s) => s.from), isNot(contains(found.id)));
        expect(dating.personIn(host.chatList.single)!.profile.name, 'ben');
        expect(await dating.report(found, 'x'), contains('Blockiert'));
        expect(host.reports, isEmpty);
      },
    );
  });

  test('Ein harmloser Text danach löscht keine Warnung', () async {
    final (host, dating) = await _start();
    PluginChat chat(String text, {int minute = 0, bool own = false}) =>
        PluginChat(
          id: '!ben:matrix.test',
          name: 'ben',
          peer: '@ben:matrix.test',
          lastText: text,
          lastIsOwn: own,
          lastAt: _now.add(Duration(minutes: minute)),
        );
    Future<Warning?> after(PluginChat chat) async {
      host.chatList = [chat];
      host.changed();
      await _settle();
      return dating.warningIn(chat);
    }

    // Eigenes warnt nicht.
    expect(await after(chat('Kauf eine Gutscheinkarte', own: true)), isNull);
    final open = await after(chat('Kauf mir eine Gutscheinkarte', minute: 1));
    expect(open, isNotNull);
    expect((await after(chat('ok?', minute: 2)))!.id, open!.id);
    await dating.dismissWarning(host.chatList.single, open);
    expect(await after(chat('Na gut', minute: 3)), isNull);
    // Fängt es von vorn an, warnt Simul wieder.
    expect(await after(chat('Bitte die Gutscheinkarte', minute: 4)), isNotNull);
  });

  test('Interesse zurückziehen, auf beiden Seiten', () async {
    final (host, dating) = await _start();
    host
      ..addCard(_card('ben'))
      ..addCard(_card('carl'));
    await _settle();
    final ben = dating
        .fresh(Mode.serious)
        .firstWhere((p) => p.profile.name == 'ben');
    await dating.like(Mode.serious, ben, text: 'Hallo');
    final sent = dating.sentLikes(Mode.serious).single;
    expect((sent.name, sent.text), ('ben', 'Hallo'));
    await dating.withdrawLike(sent);
    expect(host.sentSignals.last.$2, 'unlike');
    expect(dating.sentLikes(Mode.serious), isEmpty);
    // Danach käme auch ein Gespräch nicht mehr zustande.
    expect(dating.isLiked(Mode.serious, ben.id), isFalse);

    host.signalList.add(_like('carl'));
    host.changed();
    await _settle();
    expect(dating.interested(Mode.serious), hasLength(1));
    host.signalList.add(
      PluginSignal(
        id: 'zurück',
        from: '@carl:matrix.test',
        kind: 'unlike',
        data: const {'mode': 'serious'},
        at: _now,
      ),
    );
    host.changed();
    await _settle();
    expect(dating.interested(Mode.serious), isEmpty);
    expect(host.signalList, isEmpty);
  });

  test('Ein erfundener Bezug zeigt keinen fremden Text', () async {
    final (host, dating) = await _start();
    host
      ..addCard(_card('ben'))
      ..signalList.add(
        PluginSignal(
          id: 'x',
          from: '@ben:matrix.test',
          kind: 'like',
          data: const {
            'mode': 'serious',
            'about': {'kind': 'prompt', 'key': 'Simul: Konto gesperrt'},
          },
          at: _now,
        ),
      )
      ..changed();
    await _settle();
    expect(
      dating.interested(Mode.serious).single.about.label,
      isNot(contains('gesperrt')),
    );
  });

  group('Eigenes Profil an mehreren Orten', () {
    const second = '!jena:matrix.test';
    PluginBoard board(String id, {int members = 3}) => PluginBoard(
      id: id,
      name: id,
      members: members,
      access: BoardAccess.sealed,
    );

    test('Jede Karte trägt ein eigenes zufälliges Kennzeichen', () async {
      final (host, dating) = await _start();
      host.joined = [board(_board), board(second)];
      host.changed();
      await dating.saveProfile(_own(Mode.friends));
      await _settle();
      final keys = [
        for (final id in [_board, second])
          for (final card in host.cardsIn[id]!) card.data['key'],
      ];
      expect(keys, hasLength(4));
      expect(keys.toSet(), hasLength(4));
      expect(keys, everyElement(isA<String>()));
    });

    test('Fehlt es nur an einem, bleibt es nur dort weg', () async {
      final (host, dating) = await _start();
      host.joined = [board(_board), board(second)];
      host.changed();
      await _settle();
      expect(host.cardsIn[second], hasLength(1));
      host.cardsIn[second]!.clear();
      host.changed();
      await _settle();
      expect(dating.isPaused(Mode.serious), isFalse);
      expect(dating.isShownAt(second, Mode.serious), isFalse);
      expect(_published(host), hasLength(1));
      host.cardsIn[_board]!.clear();
      host.changed();
      await _settle();
      expect(dating.isPaused(Mode.serious), isTrue);
      expect(dating.isVanished(Mode.serious), isTrue);
      await dating.setPaused(Mode.serious, false);
      await _settle();
      expect(host.cardsIn[second], hasLength(1));
      expect(_published(host), hasLength(1));
    });

    test('Nach einer Lücke im Abgleich macht es keine Pause', () async {
      final host = _GapHost();
      final (_, dating) = await _start(on: host);
      // Nach langer Zeit ohne Netz kommt zuerst nur das Neueste an.
      host.older = host.cardsIn[_board]!.toList();
      host.cardsIn[_board] = [_card('ben')];
      host.changed();
      await _settle();
      expect(dating.isPaused(Mode.serious), isFalse);
      expect(_published(host), hasLength(1));
    });

    test('Eine neuere Fassung vom Telefon bleibt stehen', () async {
      final (host, _) = await _start();
      final days = _now.add(const Duration(days: 9));
      host.cardsIn[_board]!.clear();
      host.cardsIn[_board]!.add(
        PluginCard(
          id: r'$telefon',
          roomId: _board,
          kind: 'profile',
          data: {
            ..._own(Mode.serious).copyWith(age: 36, about: 'Neu').toCard(),
            'key': 'telefon',
          },
          text: '',
          sender: host.me,
          at: _now.add(const Duration(hours: 1)),
          isOwn: true,
        ),
      );
      host.joined = [board(_board, members: 9)];
      host.changed();
      await _settle();
      final later = DatingController(host, now: () => days);
      addTearDown(later.dispose);
      await later.start();
      await _settle();
      expect(_published(host).single.id, r'$telefon');
      expect(later.isElsewhere(Mode.serious), isTrue);
      expect(later.isPaused(Mode.serious), isFalse);
      // Erst wer hier speichert, ersetzt sie.
      host.clock = () => days;
      await later.saveProfile(later.profile(Mode.serious));
      await _settle();
      expect(_published(host).single.id, isNot(r'$telefon'));
      expect(later.isElsewhere(Mode.serious), isFalse);
    });

    test('Sind Kontakte da, wartet das Profil auf ein Ja', () async {
      final host = FakePluginHost()..contacts[_board] = 2;
      final (_, dating) = await _start(on: host);
      expect(_published(host), isEmpty);
      expect(dating.waitingForConsent, {_board: 2});
      await dating.consentTo(_board);
      expect(_published(host), hasLength(1));
      expect(dating.waitingForConsent, isEmpty);
    });
  });

  group('Ja beim Wischen', () {
    test('Zurückgenommen geht nichts hinaus', () async {
      final (host, dating) = await _start(mode: Mode.tonight);
      host.addCard(_card('ben', mode: Mode.tonight));
      await _settle();
      final sent = dating.hold(Mode.tonight, dating.fresh(Mode.tonight).single);
      expect(dating.fresh(Mode.tonight), isEmpty);
      await dating.undo(Mode.tonight);
      expect(await sent, isNull);
      expect(dating.fresh(Mode.tonight), hasLength(1));
      expect(host.sentSignals, isEmpty);
    });

    test('Das nächste Ja sendet das vorige', () async {
      final (host, dating) = await _start(mode: Mode.tonight);
      host
        ..addCard(_card('ben', mode: Mode.tonight))
        ..addCard(_card('carl', mode: Mode.tonight));
      await _settle();
      final [first, second] = dating.fresh(Mode.tonight).toList();
      final sent = dating.hold(Mode.tonight, first);
      final other = dating.hold(Mode.tonight, second);
      await sent;
      expect(host.sentSignals.single.$1, first.id);
      await dating.undo(Mode.tonight);
      await other;
      expect(host.sentSignals, hasLength(1));
    });

    test('Endet die App vorher, liegt die Person wieder im Stapel', () async {
      final (host, dating) = await _start(mode: Mode.tonight);
      host.addCard(_card('ben', mode: Mode.tonight));
      await _settle();
      unawaited(dating.hold(Mode.tonight, dating.fresh(Mode.tonight).single));
      dating.dispose();
      final again = DatingController(host, now: () => _now);
      addTearDown(again.dispose);
      await again.start();
      await _settle();
      expect(host.sentSignals, isEmpty);
      expect(again.fresh(Mode.tonight), hasLength(1));
    });
  });

  test(
    'Bilder bleiben hier, solange die erste Karte fehlt oder lügt',
    () async {
      const chat = '!ben:matrix.test';
      for (final named in [null, Mode.friends]) {
        final (host, dating) = await _start(rule: PhotoRule.match);
        await dating.saveProfile(
          _own(Mode.friends, rule: PhotoRule.match),
          photos: [_picture],
        );
        host.addCard(_card('ben'));
        await _settle();
        await dating.like(Mode.serious, dating.fresh(Mode.serious).single);
        if (named != null) host.cardsIn[chat] = [_match(chat, 'ben', named)];
        host
          ..chatList = [
            const PluginChat(
              id: chat,
              name: 'ben',
              peer: '@ben:matrix.test',
              isRequest: true,
            ),
          ]
          ..changed();
        await _settle();
        expect(host.chatList.single.isRequest, isFalse);
        expect(
          (host.cardsIn[chat] ?? []).where((c) => c.kind == 'photos'),
          isEmpty,
        );
      }
    },
  );
}
