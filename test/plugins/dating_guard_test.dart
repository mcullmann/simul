import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/dating/catalog.dart';
import 'package:messenger/src/plugins/dating/chat_cards.dart';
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

PluginCard _inChat(
  String kind,
  Map<String, dynamic> data, {
  bool isOwn = false,
  bool edited = false,
}) => PluginCard(
  id: '\$$kind',
  roomId: '!chat:matrix.test',
  kind: kind,
  data: {'v': 1, ...data},
  text: '',
  sender: const PluginUser(id: '@ben:matrix.test', name: 'Ben'),
  at: _now,
  isOwn: isOwn,
  edited: edited,
);

void main() {
  test('Nach der Zusage kann niemand Ort oder Zeit austauschen', () {
    final date = _inChat('date', {
      'at': 1,
      'what': 'Kaffee',
      'place': 'Bei mir',
    }, edited: true);
    final yes = _inChat('reply', {'to': date.id, 'yes': true}, isOwn: true);
    expect(planOf(date, [date, yes]), isNot(Plan.agreed));
  });

  test('Eine nachträglich geänderte Antwort zählt nicht als Zusage', () {
    final date = _inChat('date', {'at': 1, 'what': 'Kaffee'}, isOwn: true);
    final yes = _inChat('reply', {'to': date.id, 'yes': true}, edited: true);
    expect(planOf(date, [date, yes]), isNot(Plan.agreed));
  });

  for (final (name, off) in [
    ('nach', const Duration(hours: -3)),
    ('vor', const Duration(days: 40)),
  ]) {
    test('Pause entfernt das Profil, auch wenn die Uhr $name geht', () async {
      final host = FakePluginHost()
        ..clock = (() => _now)
        ..joined = [
          const PluginBoard(
            id: _board,
            name: 'Erfurt',
            members: 3,
            access: BoardAccess.sealed,
          ),
        ];
      final dating = DatingController(host, now: () => _now.add(off));
      addTearDown(dating.dispose);
      await dating.start();
      await dating.open(DateTime(1990, 5, 1));
      await dating.saveProfile(_own(Mode.serious), photos: [_picture]);
      await _settle();
      expect(_published(host), hasLength(1));
      await dating.setPaused(Mode.serious, true);
      await _settle();
      expect(_published(host), isEmpty);
    });
  }

  test(
    'Eine vorgehende Uhr löscht kein neueres Profil vom anderen Gerät',
    () async {
      final host = FakePluginHost()
        ..clock = (() => _now)
        ..joined = [
          const PluginBoard(
            id: _board,
            name: 'Erfurt',
            members: 3,
            access: BoardAccess.sealed,
          ),
        ];
      final dating = DatingController(
        host,
        now: () => _now.add(const Duration(days: 40)),
      );
      addTearDown(dating.dispose);
      await dating.start();
      await dating.open(DateTime(1990, 5, 1));
      await dating.saveProfile(_own(Mode.serious), photos: [_picture]);
      await _settle();
      await dating.setPaused(Mode.serious, true);
      await _settle();
      // Zwei Stunden später stellt das Telefon ein neues Profil ein.
      host.addCard(
        PluginCard(
          id: r'$telefon',
          roomId: _board,
          kind: 'profile',
          data: _own(Mode.serious).copyWith(age: 36).toCard(),
          text: '',
          sender: host.me,
          at: _now.add(const Duration(hours: 2)),
          isOwn: true,
        ),
      );
      await _settle();
      expect(_published(host).map((c) => c.id), [r'$telefon']);
    },
  );

  test('Eine kurz falsche Uhr vergisst nicht, wen man abgelehnt hat', () async {
    var now = _now;
    final host = FakePluginHost()
      ..joined = [
        const PluginBoard(
          id: _board,
          name: 'Erfurt',
          members: 3,
          access: BoardAccess.sealed,
        ),
      ];
    final dating = DatingController(host, now: () => now);
    addTearDown(dating.dispose);
    await dating.start();
    await dating.open(DateTime(1990, 5, 1));
    await dating.saveProfile(_own(Mode.serious), photos: [_picture]);
    host.addCard(_card('ben'));
    await _settle();
    await dating.pass(Mode.serious, dating.fresh(Mode.serious).single);
    now = _now.add(const Duration(days: 400));
    await dating.setPerDay(5);
    now = _now;
    await dating.setPerDay(5);
    expect(dating.fresh(Mode.serious), isEmpty);
  });
}
