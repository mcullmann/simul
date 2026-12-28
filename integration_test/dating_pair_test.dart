// Ende-zu-Ende-Test für „Kennenlernen“ mit zwei Konten in zwei Programmen, die
// über Dateien aufeinander warten. Aufruf siehe scripts/dating_pair.sh. Ohne
// DATING_ROLE übersprungen.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/app/app.dart';
import 'package:messenger/src/auth/session_controller.dart';
import 'package:messenger/src/notify/notifier.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/areas.dart';
import 'package:messenger/src/plugin/registry.dart';
import 'package:messenger/src/plugins/dating/catalog.dart';
import 'package:messenger/src/plugins/dating/chat_cards.dart';
import 'package:messenger/src/plugins/dating/controller.dart';
import 'package:messenger/src/plugins/dating/model.dart';
import 'package:messenger/src/rust/frb_generated.dart';
import 'package:messenger/src/settings/settings.dart';

import 'support.dart';

final homeserver =
    Platform.environment['MESSENGER_CALLTEST_HOMESERVER'] ??
    'http://127.0.0.1:6168';
final _role = Platform.environment['DATING_ROLE'];
final _meet = Platform.environment['DATING_DIR'] ?? '';

Future<Uint8List> _picture() async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(const Color(0xFF8899AA), BlendMode.src);
  final image = await recorder.endRecording().toImage(64, 80);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Zwei Menschen lernen sich kennen', (tester) async {
    expectLocal(homeserver);
    await RustLib.init();
    final isNora = _role == 'nora';
    final name = isNora ? 'Nora' : 'Olaf';
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final user = '${name.toLowerCase()}$stamp';
    await registerTestUser(homeserver, user, 'pw-$stamp');
    final dir = Directory.systemTemp.createTempSync('messenger-e2e-');
    addTearDown(() => dir.deleteSync(recursive: true));

    void say(String step) {
      debugPrint('SCHRITT $name: $step');
      File('$_meet/$name-$step').writeAsStringSync('');
    }

    Future<void> until(bool Function() done, String reason) async {
      for (var i = 0; i < 900; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (done()) return;
      }
      fail('$name, Zeit abgelaufen: $reason');
    }

    Future<void> heard(String step) =>
        until(() => File('$_meet/$step').existsSync(), step);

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
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MessengerApp(),
      ),
    );
    await pumpUntil(tester, find.byKey(const Key('login-button')));
    for (final (key, text) in [
      ('homeserver', homeserver),
      ('username', user),
      ('password', 'pw-$stamp'),
    ]) {
      await tester.enterText(find.byKey(Key(key)), text);
    }
    await tester.tap(find.byKey(const Key('login-button')));
    await until(
      () => container.read(sessionProvider).value != null,
      'Anmeldung',
    );
    final settings = container.read(settingsProvider);
    await container
        .read(settingsProvider.notifier)
        .change(
          settings.withArea(settings.area('dating').copyWith(enabled: true)),
        );
    final host = container.read(pluginHostProvider('dating'));
    final dating = DatingController.of(host);
    await until(() => dating.ready, 'bereit');
    await dating.open(DateTime(1990, 5));

    // Karten eines Gesprächs mitlesen.
    var cards = const <PluginCard>[];
    void follow(String chatId) {
      final sub = host.cards(chatId).listen((next) => cards = next);
      addTearDown(sub.cancel);
    }

    PluginCard? find1(String kind, {required bool own}) =>
        cards.where((c) => c.kind == kind && c.isOwn == own).firstOrNull;

    final place = (await host.places('99084')).first;
    Profile profile({required bool invisible}) => Profile(
      mode: Mode.serious,
      name: name,
      gender: isNora ? 'w' : 'm',
      area: Area.around(place.lat, place.lon),
      place: '${place.postcode} ${place.name}',
      intents: const ['Feste Beziehung'],
      prompts: const {
        'Ein guter Sonntag': 'Berge',
        'Darüber lache ich': 'Alles',
      },
      wants: const {
        'smoke': {'no'},
      },
      photoRule: PhotoRule.match,
      invisible: invisible,
    );
    await dating.saveProfile(
      profile(invisible: !isNora),
      photos: [await _picture()],
    );
    const mode = Mode.serious;

    if (isNora) {
      final board = await host.createBoard(
        'Erfurt $stamp',
        access: BoardAccess.onRequest,
      );
      File('$_meet/board.tmp')
        ..writeAsStringSync('Erfurt $stamp')
        ..renameSync('$_meet/board');
      await until(
        () => dating.boards.any((b) => b.requests.isNotEmpty),
        'Anfrage',
      );
      final request = dating.boards.first.requests.single;
      await host.answerRequest(board, request.user.id, accept: true);
      say('zugesagt');
      await until(() => dating.ownCard(mode) != null, 'eigenes Profil');
      final text = dating.ownCard(mode)!.data.toString();
      expect(text, isNot(contains('99084')));
      expect(dating.ownCard(mode)!.data, isNot(contains('wants')));
      expect(dating.ownCard(mode)!.images, isEmpty);

      await until(() => dating.interested(mode).isNotEmpty, 'Interesse');
      say('gesehen');
      await until(() => dating.interested(mode).isEmpty, 'Rücknahme');
      say('leer');
      await until(() => dating.interested(mode).isNotEmpty, 'noch einmal');
      final olaf = dating.interested(mode).single;
      expect(olaf.person.isInvisible, isTrue);
      expect(olaf.person.profile.name, 'Olaf');
      expect(olaf.text, 'Hallo Nora');
      say('interesse');
      final chat = await dating.like(mode, olaf.person, text: 'Hallo Olaf');
      expect(chat, isNotNull);
      follow(chat!);
      await until(
        () => find1('photos', own: false)?.images.length == 1,
        'Bilder von Olaf',
      );
      say('bilder');

      await host.post(
        chat,
        CardDraft(
          kind: 'date',
          data: {
            'v': 1,
            'at': DateTime.now()
                .add(const Duration(days: 2))
                .millisecondsSinceEpoch,
            'what': 'Kaffee trinken',
            'place': 'Domplatz',
          },
          text: 'Vorschlag',
        ),
      );
      Plan plan() => switch (find1('date', own: true)) {
        final date? => planOf(date, cards),
        null => Plan.open,
      };
      await until(() => plan() == Plan.agreed, 'Zusage');
      say('verabredet');
      final date = find1('date', own: true)!;
      await host.edit(
        chat,
        date.id,
        CardDraft(
          kind: 'date',
          data: {...date.data, 'place': 'Woanders'},
          text: 'Vorschlag',
        ),
      );
      await until(() => plan() == Plan.changed, 'geändert');
      await heard('Olaf-geaendert');

      await dating.setPaused(mode, true);
      await until(() => dating.ownCard(mode) == null, 'zurückgezogen');
      say('pause');
      await heard('Olaf-weg');
      await dating.setPaused(mode, false);
      await until(() => dating.ownCard(mode) != null, 'wieder da');
      say('wieder');
      await heard('Olaf-ende');
      // Er stellt sein Profil offen hin, sie meldet es und schließt ihn aus.
      await until(
        () => dating.everyone(mode).any((p) => !p.isInvisible),
        'Olaf sichtbar',
      );
      expect(
        await dating.report(dating.everyone(mode).single, 'Test'),
        'Blockiert und gemeldet.',
      );
      await heard('Olaf-ausgeschlossen');
      await dating.leaveMeetingPoint(board);
      await until(() => !dating.hasMeetingPoint, 'verlassen');
    } else {
      await heard('board');
      final query = File('$_meet/board').readAsStringSync();
      final found = (await host.findBoards(query)).single;
      expect(found.access, BoardAccess.onRequest);
      await host.askToJoin(found);
      await heard('Nora-zugesagt');
      await until(() => dating.invitations.isNotEmpty, 'Einladung');
      await host.joinBoard(dating.invitations.first);
      await until(() => dating.fresh(mode).isNotEmpty, 'Noras Profil');
      final nora = dating.fresh(mode).single;
      expect(nora.profile.name, 'Nora');
      // Unsichtbar heißt: Am Treffpunkt steht nichts.
      expect(dating.ownCard(mode), isNull);
      expect(await dating.like(mode, nora, text: 'Hallo Nora'), isNull);
      await heard('Nora-gesehen');
      await dating.withdrawLike(dating.sentLikes(mode).single);
      await heard('Nora-leer');
      expect(await dating.like(mode, nora, text: 'Hallo Nora'), isNull);
      say('gemeldet');
      await until(() => dating.chatWith(nora.id) != null, 'Gespräch');
      final chat = dating.chatWith(nora.id)!;
      follow(chat.id);
      await until(
        () => find1('match', own: false)?.images.length == 1,
        'Karte mit Bildern von Nora',
      );
      await until(() => dating.photosShared(chat.id), 'eigene Bilder');
      expect(dating.modeOf(chat), mode);

      await until(() => find1('date', own: false) != null, 'Vorschlag');
      await host.post(
        chat.id,
        CardDraft(
          kind: 'reply',
          data: {'v': 1, 'to': find1('date', own: false)!.id, 'yes': true},
          text: 'Passt, bis dann!',
        ),
      );
      await until(() {
        final date = find1('date', own: false)!;
        return date.edited && planOf(date, cards) == Plan.changed;
      }, 'Änderung');
      expect(find1('date', own: false)!.data['place'], 'Woanders');
      say('geaendert');

      await heard('Nora-pause');
      await until(() => dating.everyone(mode).isEmpty, 'Nora in Pause');
      say('weg');
      await heard('Nora-wieder');
      await until(() => dating.everyone(mode).isNotEmpty, 'Nora wieder da');
      await dating.endChat(chat, 'Alles Gute');
      await until(() => dating.chatWith(nora.id) == null, 'beendet');
      await dating.saveProfile(profile(invisible: false));
      say('ende');
      await until(() => !dating.hasMeetingPoint, 'ausgeschlossen');
      say('ausgeschlossen');
    }
    File('$_meet/$name.ok').writeAsStringSync('');
    debugPrint('BESTANDEN $name');
  }, skip: _role == null);
}
