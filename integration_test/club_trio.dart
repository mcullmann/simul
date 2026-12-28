// Ein Verein mit drei Programmen, die gleichzeitig laufen: Aufsicht, Leitung
// einer Gruppe und ein Elternteil. Ein Kern hält nur ein Konto, deshalb startet
// `scripts/club-trio.sh` dieses Programm dreimal, je mit einer Rolle. Es läuft
// nicht mit den übrigen Tests und nur gegen den lokalen Testserver.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:messenger/src/auth/session_controller.dart';
import 'package:messenger/src/notify/notifier.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/areas.dart';
import 'package:messenger/src/plugin/kit/circle/circle.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugin/registry.dart';
import 'package:messenger/src/plugins/club/desk.dart';
import 'package:messenger/src/plugins/club/store.dart';
import 'package:messenger/src/rust/frb_generated.dart';

import 'support.dart';

final _env = Platform.environment;
final _homeserver =
    _env['MESSENGER_CALLTEST_HOMESERVER'] ?? 'http://127.0.0.1:6168';
final _role = _env['CLUB_ROLE']!;

/// Hier melden die drei einander, wie weit sie sind.
final _shared = Directory(_env['CLUB_DIR']!);
final _stamp = _env['CLUB_STAMP']!;

String _id(String role) => '@$role$_stamp:matrix.test';

/// Scheitert eines, warten die anderen nicht weiter.
const _failed = 'gescheitert';

Future<void> _until(String what, bool Function() ready) async {
  for (var i = 0; i < 1200; i++) {
    if (ready()) {
      debugPrint('TRIO $_role: $what');
      return;
    }
    if (File('${_shared.path}/$_failed').existsSync()) {
      fail('$_role hört auf bei „$what“: gescheitert');
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  fail('Zeit abgelaufen bei $_role: $what');
}

void _mark(String step) => File('${_shared.path}/$step').createSync();

Future<void> _wait(String step) =>
    _until(step, () => File('${_shared.path}/$step').existsSync());

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('Verein mit drei Konten gleichzeitig: $_role', () async {
    expectLocal(_homeserver);
    await RustLib.init();
    final name = '$_role$_stamp';
    final dir = Directory('${_shared.path}/daten-$_role')..createSync();
    final container = ProviderContainer(
      overrides: [
        appDirProvider.overrideWith((ref) async => dir),
        secretStoreProvider.overrideWith(
          (ref) async => FileSecretStore(File('${dir.path}/session.json')),
        ),
        systemNotifierProvider.overrideWithValue(SilentNotifier()),
        showAreasProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);
    await container.read(sessionProvider.future);
    await registerTestUser(_homeserver, name, 'pw-$name');
    await container
        .read(sessionProvider.notifier)
        .login(homeserver: _homeserver, username: name, password: 'pw-$name');
    final host = container.listen(pluginHostProvider('club'), (_, _) {}).read();
    final desk = DeskStore.of(host);
    final club = desk.club;
    addTearDown(() {
      DeskStore.slot.close(host);
      ClubStore.slot.close(host);
    });
    await _until('geladen', () => club.ready && club.restored);
    _mark('da-$_role');
    try {
      await switch (_role) {
        'lead' => _lead(club, desk),
        'coach' => _coach(club, desk),
        _ => _parent(club, desk),
      };
    } catch (_) {
      _mark(_failed);
      rethrow;
    }
    _mark('fertig-$_role');
    for (final role in ['lead', 'coach', 'parent']) {
      await _wait('fertig-$role');
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}

final DateTime _day = addDays(dayOf(DateTime.now()), 3);

Shared<Occasion>? _find(ClubStore club, String title) =>
    club.occasions.where((o) => o.value.title == title).firstOrNull;

/// Die Warteliste, wie sie dieses Gerät zeigt.
List<String> _line(ClubStore club) => switch (_find(club, 'Kurs')) {
  final item? => club.line(item.key, _day),
  null => const [],
};

final _coachId = _id('coach');
final _kidId = '${_id('parent')} mia';

Future<void> _lead(ClubStore club, DeskStore desk) async {
  await _wait('da-coach');
  await _wait('da-parent');
  final forged = <String>{};
  void look() => forged.addAll(
    club.occasions
        .map((o) => o.value.title)
        .where((title) => title.startsWith('Falsch')),
  );
  club.addListener(look);
  addTearDown(() => club.removeListener(look));
  await club.found('Trio');
  await _until('Verein', () => club.leads && club.chat != null);
  await club.invite(_coachId);
  await club.invite(_id('parent'));
  await _until(
    'alle da',
    () => club.members.where((m) => !m.invited).length == 3,
  );
  await club.saveTeam(Team('Jugend', [_coachId]));
  await _until('Gruppe', () => club.teams.length == 1);
  await club.save(
    Occasion(title: 'Kurs', day: _day, minutes: 600, asks: true, places: 1),
  );
  await _until('Termin der Leitung', () => _find(club, 'Tenorprobe') != null);
  await _until('Termin zum Fälschen', () => _find(club, 'Umbau') != null);
  _mark('umbau-gesehen');
  await _wait('gefälscht');
  // Falsch 1 kam vorher und wird vom Gerät der Leitung selbst aufgeräumt.
  await _until(
    'Fälschungen angekommen',
    () =>
        club.cards.any((c) => c.data['title'] == 'Falsch 2') &&
        _find(club, 'Umbau') == null,
  );
  expect(club.cards.where((c) => c.edited), isEmpty);
  expect(_find(club, 'Kurs')!.value.places, 1);

  await _until(
    'Reihenfolge',
    () => listEquals(_line(club), [_coachId, _kidId]),
  );
  // Festgehalten, nicht nur berechnet.
  await _until(
    'Reihenfolge gesendet',
    () => club.cards.any((c) => c.kind == lineKind && c.isOwn),
  );
  _mark('reihe');
  await _wait('abgesagt');
  await _until('nachgerückt', () => listEquals(_line(club), [_kidId]));

  // Verlegen, dann ein Tag, der ausfällt.
  final item = _find(club, 'Kurs')!;
  await club.save(
    Occasion.of({...item.value.toData(), 'minutes': 660})!,
    key: item.key,
  );
  await _wait('verlegt-gesehen');
  await club.setOff(_find(club, 'Kurs')!, _day, 'Halle gesperrt');
  await _wait('ausfall-gesehen');

  await desk.open();
  await _until('Tafel der Aufsicht', () => desk.circle != null);
  await desk.saveDue(const Due(title: 'Beitrag', cents: 6000));
  await _until('Beitrag', () => desk.dues.length == 1);
  _mark('tafel');
  await _wait('ausgesperrt');
  await club.setLead(_coachId, true);
  await _wait('beitrag-gesehen');
  await _until('Beitrag der Leitung', () => desk.dues.length == 2);
  await club.setLead(_coachId, false);
  _mark('entzogen');
  await _until(
    'übernommen',
    () => desk.dues.length == 2 && desk.dues.every((d) => d.card.isOwn),
  );
  expect(desk.strangers, isEmpty);
  expect(_find(club, 'Tenorprobe'), isNotNull);
  expect(forged, isEmpty, reason: 'keine Fälschung galt auch nur kurz');
}

Future<void> _join(ClubStore club) async {
  await _until('Einladung', () => club.invitations.isNotEmpty);
  await club.host.joinBoard(club.invitations.single);
  await _until('Verein und Gespräch', () => club.chat != null);
}

Future<void> _coach(ClubStore club, DeskStore desk) async {
  await _join(club);
  await _until('leitet', () => club.led.length == 1);
  expect(club.leads, isFalse);
  final team = club.led.single;
  await club.save(
    Occasion(title: 'Tenorprobe', day: _day, minutes: 1140, groups: [team]),
  );
  await _until('eigener Termin', () => _find(club, 'Tenorprobe') != null);
  await _until('Kurs', () => _find(club, 'Kurs') != null);

  final changed = await club.save(
    Occasion(title: 'Umbau', day: _day, groups: [team]),
  );
  await _wait('umbau-gesehen');

  // Was die Oberfläche nicht anbietet, versucht ein anderer Client.
  final kurs = _find(club, 'Kurs')!;
  CardDraft forged(String title, String key, List<String> groups) => CardDraft(
    kind: occasionKind,
    data: {
      ...Occasion(title: title, day: _day, groups: groups).toData(),
      'v': 1,
      'key': key,
      'stamp': DateTime.now().millisecondsSinceEpoch,
    },
    text: title,
  );
  Future<void> forge(String title, String key, List<String> groups) =>
      club.host.post(club.circle!.id, forged(title, key, groups));
  await forge('Falsch 1', kurs.key, [team]);
  await forge('Falsch 2', '$team.x', const []);
  await club.host.edit(
    club.circle!.id,
    _find(club, 'Umbau')!.card.id,
    forged('Falsch 3', changed, const []),
  );
  for (final room in [club.circle!.id, club.chat!.id]) {
    await expectLater(
      club.host.inviteToBoard(room, '@fremd:matrix.test'),
      throwsA(isA<PluginException>()),
      reason: 'einladen darf nur die Aufsicht',
    );
  }
  _mark('gefälscht');

  Future<void> reply(Reply reply) =>
      club.answer(kurs.value, Answer(to: kurs.key, day: _day, reply: reply));
  await reply(Reply.yes);
  await _until(
    'Reihenfolge',
    () => listEquals(_line(club), [_coachId, _kidId]),
  );
  await _wait('reihe');
  await _wait('wartet');
  await reply(Reply.no);
  _mark('abgesagt');

  await _wait('tafel');
  await _until('Tafel genannt', () => club.deskId != null);
  expect(desk.circle, isNull);
  _mark('ausgesperrt-coach');
  await _until('Aufsicht', () => club.leads);
  await _until('von selbst beigetreten', () => desk.circle != null);
  await _until('Beitrag', () => desk.dues.length == 1);
  await desk.saveDue(const Due(title: 'Turnier', cents: 500));
  await _until('zweiter Beitrag', () => desk.dues.length == 2);
  _mark('beitrag-gesehen');
  await _wait('entzogen');
  await _until('ausgeschlossen', () => desk.circle == null && !club.leads);
}

Future<void> _parent(ClubStore club, DeskStore desk) async {
  await _join(club);
  await _until('Gruppe', () => club.teams.length == 1);
  await club.saveKid(Kid('mia', 'Mia', [club.teams.keys.single]));
  await _until('Kind', () => club.kidsOf(club.host.me.id).length == 1);
  await _until('Termin für Mia', () => _find(club, 'Tenorprobe') != null);
  expect(club.mine(_find(club, 'Tenorprobe')!.value).map((a) => a.name), [
    'Mia',
  ]);
  await _until(
    'Leitung steht in der Reihe',
    () => listEquals(_line(club), [_coachId]),
  );
  final kurs = _find(club, 'Kurs')!;
  await club.answer(
    kurs.value,
    Answer(to: kurs.key, day: _day, reply: Reply.yes, who: 'mia'),
  );
  Happening next() => Happening(_find(club, 'Kurs')!, _day);
  await _until('wartet auf Platz', () => club.waitingAt(next(), _kidId) == 1);
  await _wait('reihe');
  _mark('wartet');
  await _until(
    'nachgerückt',
    () => _line(club).isNotEmpty && club.waitingAt(next(), _kidId) == null,
  );
  await _until('verlegt', () => next().occasion.minutes == 660);
  final was = next().item!.card.data['was'] as Map<String, dynamic>;
  expect(was['minutes'], 600, reason: 'die Meldung nennt, was vorher galt');
  _mark('verlegt-gesehen');
  await _until('fällt aus', () => next().off == 'Halle gesperrt');
  _mark('ausfall-gesehen');

  await _wait('tafel');
  await _until('Tafel genannt', () => club.deskId != null);
  await _wait('ausgesperrt-coach');
  expect(desk.circle, isNull);
  await expectLater(
    club.host.joinBoard(
      PluginBoard(id: club.deskId!, name: 'Aufsicht', joined: false),
    ),
    throwsA(isA<PluginException>()),
    reason: 'die Tafel der Aufsicht bleibt zu',
  );
  expect(
    club.cards.where((c) => {dueKind, paidKind, presentKind}.contains(c.kind)),
    isEmpty,
  );
  _mark('ausgesperrt');
}
