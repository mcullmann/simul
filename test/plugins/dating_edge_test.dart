import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/dating/catalog.dart';
import 'package:messenger/src/plugins/dating/controller.dart';
import 'package:messenger/src/plugins/dating/model.dart';

import '../support/fake_plugin_host.dart';

const _board = '!erfurt:matrix.test';
final _now = DateTime(2026, 12, 24, 20);

Profile _profile(String name, {String gender = 'w', int age = 0}) => Profile(
  mode: Mode.serious,
  name: name,
  age: age,
  gender: gender,
  area: Area.around(50.98, 11.03),
  intents: const ['Feste Beziehung'],
  prompts: const {'Ein guter Sonntag': 'Berge', 'Darüber lache ich': 'Alles'},
);

PluginCard _card(String user, {DateTime? at, bool isOwn = false}) => PluginCard(
  id: '\$$user',
  roomId: _board,
  kind: 'profile',
  data: _profile(user, gender: 'm', age: 35).toCard(),
  text: '',
  images: const [PluginImage('x')],
  sender: PluginUser(id: '@$user:matrix.test', name: user),
  at: at ?? _now,
  isOwn: isOwn,
);

/// Ein Server, dessen Antworten auf Zeichen auf sich warten lassen.
class _SlowHost extends FakePluginHost {
  final reached = Completer<void>();

  @override
  Future<void> sendSignal(
    String userId,
    String kind, [
    Map<String, dynamic> data = const {},
  ]) async {
    await reached.future;
    return super.sendSignal(userId, kind, data);
  }
}

T _joined<T extends FakePluginHost>(T host) => host
  ..clock = (() => _now)
  ..joined = [
    const PluginBoard(
      id: _board,
      name: 'Erfurt',
      members: 3,
      access: BoardAccess.sealed,
    ),
  ];

Future<void> _settle() => pumpEventQueue(times: 50);

Iterable<PluginCard> _own(FakePluginHost host) =>
    host.cardsIn[_board]?.where((c) => c.isOwn) ?? const [];

void main() {
  Future<DatingController> start(
    FakePluginHost host, {
    DateTime Function()? now,
  }) async {
    final dating = DatingController(host, now: now ?? () => _now);
    addTearDown(dating.dispose);
    await dating.start();
    await dating.open(DateTime(1994, 5));
    return dating;
  }

  test('Wer gerade ein Ja bekommt, kommt nicht kurz zurück', () async {
    final host = _joined(_SlowHost());
    final dating = await start(host);
    await dating.saveProfile(_profile('Anna'));
    host
      ..addCard(_card('ben'))
      ..addCard(_card('carl'));
    await _settle();
    final [first, second] = dating.fresh(Mode.serious);
    unawaited(dating.hold(Mode.serious, first));
    // Das nächste Ja sendet das vorige, der Server lässt sich Zeit.
    unawaited(dating.hold(Mode.serious, second));
    await _settle();
    expect(dating.fresh(Mode.serious), isEmpty);
    host.reached.complete();
    await _settle();
    expect(dating.isLiked(Mode.serious, first.id), isTrue);
  });

  test('Eine fremde Karte aus der Zukunft löscht kein neueres eigenes '
      'Profil', () async {
    final host = _joined(FakePluginHost());
    final dating = await start(host);
    await dating.saveProfile(_profile('Anna'));
    // Den Zeitpunkt bestimmt der Server des Absenders.
    host.addCard(_card('ben', at: _now.add(const Duration(days: 9000))));
    await _settle();
    await dating.setPaused(Mode.serious, true);
    await _settle();
    expect(_own(host), isEmpty);
    // Später stellt das Telefon ein neues ein.
    host.addCard(
      _card('anna', at: _now.add(const Duration(days: 2)), isOwn: true),
    );
    await _settle();
    expect(_own(host), hasLength(1));
  });

  test('Nach dem Aktualisieren ersetzt Simul Profile mit Bedingungen '
      'sofort', () async {
    final host = _joined(FakePluginHost());
    final before = await start(host);
    await before.saveProfile(_profile('Anna'));
    before.dispose();
    // So lagen Stand und Karte in der vorigen Fassung.
    final state = await host.read('state') as Map;
    final old = _own(host).single;
    final data = {...old.data, 'wants': <String, Object?>{}}..remove('key');
    host.cardsIn[_board] = [
      PluginCard(
        id: old.id,
        roomId: _board,
        kind: 'profile',
        data: data,
        text: '',
        sender: host.me,
        at: old.at,
        isOwn: true,
      ),
    ];
    await host.write(
      'state',
      {
        ...state,
        'published': {
          _board: {
            'serious': {
              'at': _now.millisecondsSinceEpoch,
              'members': 3,
              'data': '{}',
            },
          },
        },
      }..remove('postings'),
    );
    final after = DatingController(host, now: () => _now);
    addTearDown(after.dispose);
    await after.start();
    await _settle();
    expect(_own(host).single.data, isNot(contains('wants')));
  });

  test('Ein Nein bei nachgehender Uhr gilt auch, wenn sie wieder '
      'stimmt', () async {
    var clock = _now.subtract(const Duration(days: 400));
    final host = _joined(FakePluginHost());
    final dating = await start(host, now: () => clock);
    await dating.saveProfile(_profile('Anna'));
    host.addCard(_card('ben', at: _now.subtract(const Duration(days: 401))));
    await _settle();
    await dating.pass(Mode.serious, dating.fresh(Mode.serious).single);
    clock = _now;
    host.addCard(_card('ben'));
    await _settle();
    await dating.save();
    expect(dating.fresh(Mode.serious), isEmpty);
  });

  testWidgets('Ein großer Treffpunkt hält einen kleinen nicht auf', (
    tester,
  ) async {
    var clock = _now;
    PluginBoard board(String id, int members) => PluginBoard(
      id: id,
      name: id,
      members: members,
      access: BoardAccess.sealed,
    );
    final host = FakePluginHost()
      ..clock = (() => clock)
      ..joined = [board('!gross:matrix.test', 900), board(_board, 3)];
    final dating = DatingController(host, now: () => clock);
    await dating.start();
    await dating.open(DateTime(1994, 5));
    await dating.saveProfile(_profile('Anna'));
    await tester.pump();
    final before = _own(host).single.id;
    clock = clock.add(const Duration(seconds: 10));
    // Erst kommt jemand an den großen, dann an den kleinen.
    host
      ..joined = [board('!gross:matrix.test', 901), board(_board, 4)]
      ..changed();
    await tester.pump();
    clock = clock.add(const Duration(minutes: 2));
    await tester.pump(const Duration(minutes: 2));
    await tester.pump();
    expect(_own(host).single.id, isNot(before));
    dating.dispose();
  });
}
