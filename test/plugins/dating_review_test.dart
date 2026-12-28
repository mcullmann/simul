import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/dating/catalog.dart';
import 'package:messenger/src/plugins/dating/controller.dart';
import 'package:messenger/src/plugins/dating/dating_plugin.dart';
import 'package:messenger/src/plugins/dating/look.dart';
import 'package:messenger/src/plugins/dating/matching.dart';
import 'package:messenger/src/plugins/dating/model.dart';
import 'package:messenger/src/plugins/dating/person_view.dart';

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

/// Wie [_SlowHost], nur scheitert allein das Melden.
class _NoReportHost extends FakePluginHost {
  @override
  Future<void> report(String roomId, String cardId, String reason) async =>
      throw const PluginException('Der Server nimmt keine Meldungen an.');
}

PluginChat _request(String user) => PluginChat(
  id: '!anfrage-$user:matrix.test',
  name: user,
  peer: '@$user:matrix.test',
  isRequest: true,
);

void main() {
  test(
    'Freundschaft: „Ich möchte Männer kennenlernen“ findet Männer',
    () async {
      final (host, dating) = await _start(mode: null);
      // So legt der Editor es an: ohne Geschlecht, denn danach fragt er nicht.
      await dating.saveProfile(
        Profile(
          mode: Mode.friends,
          name: 'Anna',
          area: Area.around(50.98, 11.03),
          interests: const [
            Interest('Kino'),
            Interest('Schach'),
            Interest('Chor'),
          ],
          seeks: const {'m'},
        ),
      );
      host.addCard(
        PluginCard(
          id: r'$ben',
          roomId: _board,
          kind: 'profile',
          data: Profile(
            mode: Mode.friends,
            name: 'Ben',
            age: 35,
            area: Area.around(50.98, 11.03),
          ).toCard(),
          text: '',
          sender: const PluginUser(id: '@ben:matrix.test', name: 'Ben'),
          at: _now,
        ),
      );
      await _settle();
      // Weder das eigene noch das fremde Profil kann ein Geschlecht nennen,
      // also darf die Auswahl nicht alle ausschließen.
      expect(dating.everyone(Mode.friends), hasLength(1));
    },
  );

  test('Blockieren klappt auch, wenn das Melden scheitert', () async {
    final (host, dating) = await _start(on: _NoReportHost());
    host.addCard(_card('ben'));
    await _settle();
    final ben = dating.everyone(Mode.serious).single;
    try {
      await dating.report(ben, 'Belästigung');
    } on PluginException {
      // Die Meldung darf scheitern, der Schutz nicht.
    }
    expect(host.blocked, ['@ben:matrix.test']);
  });

  test(
    'Verdeckte Bilder gehen nur bei Interesse in derselben Art hinaus',
    () async {
      final (host, dating) = await _start(rule: PhotoRule.match);
      await dating.saveProfile(_own(Mode.friends), photos: const []);
      host
        ..addCard(_card('ben'))
        ..addCard(_card('ben', mode: Mode.friends));
      await _settle();
      await dating.like(Mode.serious, dating.everyone(Mode.serious).single);
      await dating.like(Mode.friends, dating.everyone(Mode.friends).single);
      // Ben antwortet nur auf die Freundschaft. Sein Zeichen ging verloren, die
      // Karte im Gespräch nennt aber die Art.
      final request = _request('ben');
      host
        ..chatList = [request]
        ..cardsIn[request.id] = [
          PluginCard(
            id: r'$match',
            roomId: request.id,
            kind: 'match',
            data: const {'v': 1, 'mode': 'friends'},
            text: '',
            sender: const PluginUser(id: '@ben:matrix.test', name: 'ben'),
            at: _now,
          ),
        ]
        ..changed();
      await _settle();
      expect(
        host.cardsIn[request.id]!.where((c) => c.kind == 'photos'),
        isEmpty,
        reason: 'Die Bilder aus der ernsten Suche gehen Ben hier nichts an.',
      );
    },
  );

  test(
    'Ein auf einem anderen Gerät gelöschtes Profil kommt nicht zurück',
    () async {
      final (host, dating) = await _start();
      expect(_published(host), hasLength(1));
      // Dasselbe Konto löscht am Telefon.
      host.cardsIn[_board]!.removeWhere((c) => c.isOwn);
      host.changed();
      await _settle();
      // Hier kommt Tage später jemand neu dazu.
      host
        ..joined = [
          const PluginBoard(
            id: _board,
            name: 'Erfurt',
            members: 600,
            access: BoardAccess.sealed,
          ),
        ]
        ..changed();
      final later = DatingController(
        host,
        now: () => _now.add(const Duration(days: 8)),
      );
      addTearDown(later.dispose);
      await later.start();
      await _settle();
      expect(_published(host), isEmpty);
    },
  );

  test('Nur was angezeigt wird, steht im Profil für andere', () async {
    final (host, dating) = await _start();
    await dating.saveProfile(
      dating
          .profile(Mode.serious)
          .copyWith(
            wants: const {
              'religion': {'none'},
              'body': {'slim'},
            },
            answers: const {
              'sex': Answer(0, {0}, weight: 3),
            },
          ),
    );
    await _settle();
    final data = _published(host).single.data;
    expect(data['wants'] ?? const {}, isEmpty);
    expect((data['answers'] as Map)['sex'], isNot(contains('weight')));
  });

  testWidgets('Alle sechs Bilder eines Profils sind zu sehen', (tester) async {
    for (final mode in Mode.values) {
      final host = FakePluginHost();
      final dating = DatingController.of(host);
      addTearDown(() => DatingController.drop(host));
      final card = PluginCard(
        id: r'$ben',
        roomId: _board,
        kind: 'profile',
        data: const {},
        text: '',
        images: [for (var i = 0; i < 6; i++) PluginImage('$i')],
        sender: const PluginUser(id: '@ben:matrix.test', name: 'Ben'),
        at: _now,
      );
      final profile = _own(mode).copyWith(age: 35, photoCount: 6);
      await tester.pumpWidget(
        pluginApp(
          _Page(
            SingleChildScrollView(
              child: PersonView(
                dating: dating,
                person: Person(
                  user: card.sender,
                  profile: profile,
                  card: card,
                  fit: const Fit(score: 1, km: 1),
                ),
              ),
            ),
          ),
          host,
        ),
      );
      await tester.pump();
      expect(find.byType(ProfilePhoto), findsNWidgets(6), reason: mode.label);
    }
  });
}

class _Page extends DatingPlugin {
  const _Page(this.body);

  final Widget body;

  @override
  List<PluginSection> get sections => [
    PluginSection(id: 'x', label: 'x', icon: Icons.abc, build: (_, _) => body),
  ];
}
