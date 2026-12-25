import 'dart:async';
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

/// Sendet erst, wenn [gate] offen ist, wie eine langsame Leitung.
class _SlowHost extends FakePluginHost {
  Completer<void>? gate;

  @override
  Future<void> post(String roomId, CardDraft draft) async {
    await gate?.future;
    await super.post(roomId, draft);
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
    host.changed();
    await _settle();
    expect([for (final c in host.chatList) c.isRequest], [false, true]);
    // Bei gegenseitigem Interesse gehen die Bilder von selbst mit, einmal.
    host.changed();
    await _settle();
    expect(host.cardsIn['!ben:matrix.test']!.single.kind, 'photos');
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
}
