// Ende-zu-Ende-Test für das Plugin „Kennenlernen“: vom Einlass bis zum Profil
// am Treffpunkt, mit Rust-Kern und lokalem Wegwerf-Testserver. Synapse, weil
// Conduit das Verzeichnis nicht nach Raumtypen filtert.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/app/app.dart';
import 'package:messenger/src/app/router.dart';
import 'package:messenger/src/auth/session_controller.dart';
import 'package:messenger/src/notify/notifier.dart';
import 'package:messenger/src/plugin/areas.dart';
import 'package:messenger/src/plugin/registry.dart';
import 'package:messenger/src/plugins/dating/catalog.dart';
import 'package:messenger/src/plugins/dating/controller.dart';
import 'package:messenger/src/plugins/dating/model.dart';
import 'package:messenger/src/rust/frb_generated.dart';
import 'package:messenger/src/settings/settings.dart';

import 'support.dart';

final homeserver =
    Platform.environment['MESSENGER_CALLTEST_HOMESERVER'] ??
    'http://127.0.0.1:6168';

Finder _byKey(String key) => find.byKey(Key(key));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    expectLocal(homeserver);
    await RustLib.init();
  });

  testWidgets('Einlass, Treffpunkt gründen und Profil veröffentlichen', (
    tester,
  ) async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    await registerTestUser(homeserver, 'nora$stamp', 'pw-$stamp');
    final dir = Directory.systemTemp.createTempSync('messenger-e2e-');
    addTearDown(() => dir.deleteSync(recursive: true));

    Future<void> tap(String key) async {
      await pumpUntil(tester, _byKey(key), reason: key);
      await tester.ensureVisible(_byKey(key));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(_byKey(key));
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> until(bool Function() done, String reason) async {
      for (var i = 0; i < 600; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (done()) return;
      }
      fail('Zeit abgelaufen: $reason');
    }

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
    await pumpUntil(tester, _byKey('login-button'));
    await tester.enterText(_byKey('homeserver'), homeserver);
    await tester.enterText(_byKey('username'), 'nora$stamp');
    await tester.enterText(_byKey('password'), 'pw-$stamp');
    await tap('login-button');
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
    container.read(routerProvider).go(areaLocation('dating'));

    await pumpUntil(tester, _byKey('dating-born'));
    await tester.enterText(_byKey('dating-born'), '01.05.1990');
    await tap('dating-agree');
    await tap('dating-enter');
    await tap('dating-mode-friends');
    await pumpUntil(tester, _byKey('dating-create-profile'));

    final host = container.read(pluginHostProvider('dating'));
    final dating = DatingController.of(host);
    final place = (await host.places('99084')).first;
    await dating.saveProfile(
      Profile(
        mode: Mode.friends,
        name: 'Nora',
        area: Area.around(place.lat, place.lon),
        place: '${place.postcode} ${place.name}',
        intents: [intents[Mode.friends]!.first],
        interests: const [
          Interest('Wandern'),
          Interest('Brettspiele'),
          Interest('Kochen'),
        ],
      ),
    );
    expect(dating.profile(Mode.friends).missing, isEmpty);

    await tap('dating-create-board');
    await tap('dating-board-create');
    await until(
      () => dating.ownCard(Mode.friends) != null,
      'Profil am Treffpunkt',
    );
    final card = dating.ownCard(Mode.friends)!;
    expect(Profile.parse(card.data)!.name, 'Nora');
    expect(card.data.toString(), isNot(contains('99084')));

    // Löschen nimmt es auch dort wieder weg.
    await dating.deleteProfile(Mode.friends);
    await until(
      () => dating.ownCard(Mode.friends) == null,
      'Profil vom Treffpunkt entfernt',
    );
  });
}
