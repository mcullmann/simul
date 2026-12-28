// Ende-zu-Ende-Test für Bereiche: ein Bereich aus einer Datei, erst mit dem
// privaten, dann mit einem eigenen Konto, auch nach einem Neustart.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/app/app.dart';
import 'package:messenger/src/auth/session_controller.dart';
import 'package:messenger/src/notify/notifier.dart';
import 'package:messenger/src/plugin/area_accounts.dart';
import 'package:messenger/src/plugin/registry.dart';
import 'package:messenger/src/rust/frb_generated.dart';

import 'support.dart';

final homeserver =
    Platform.environment['MESSENGER_TEST_HOMESERVER'] ??
    'http://127.0.0.1:6167';

const _shelf = {
  'format': 1,
  'id': 'x-regal',
  'name': 'Regal',
  'tagline': 'Bücher verschenken.',
  'icon': 'book',
  'entry': {
    'one': 'Buch',
    'many': 'Bücher',
    'title': 'titel',
    'fields': [
      {'id': 'titel', 'label': 'Titel', 'type': 'text', 'required': true},
    ],
  },
};

Finder key(String value) => find.byKey(Key(value));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    expectLocal(homeserver);
    await RustLib.init();
  });

  testWidgets('Ein Bereich aus einer Datei mit eigenem Konto', (tester) async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final emil = 'emil$stamp';
    final second = 'zweit$stamp';
    await registerTestUser(homeserver, emil, 'pw-$stamp');
    await registerTestUser(homeserver, second, 'pw2-$stamp');
    final dir = Directory.systemTemp.createTempSync('messenger-e2e-');
    addTearDown(() => dir.deleteSync(recursive: true));
    Directory('${dir.path}/areas').createSync();
    File('${dir.path}/areas/regal.json').writeAsStringSync(jsonEncode(_shelf));
    File('${dir.path}/settings.json')
        .writeAsStringSync('{"areas":[{"id":"x-regal","enabled":true}]}');

    Future<void> tap(String value) async {
      await pumpUntil(tester, key(value));
      await tester.ensureVisible(key(value));
      // Manche Knöpfe schieben sich erst herein.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(key(value));
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> enter(String field, String value) async {
      await pumpUntil(tester, key(field));
      final inner = find.descendant(
        of: key(field),
        matching: find.byType(EditableText),
      );
      await tester.ensureVisible(inner);
      await tester.tap(inner);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(inner, value);
      await tester.pump();
    }

    Future<void> start() async {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            appDirProvider.overrideWith((ref) async => dir),
            secretStoreProvider.overrideWith(
              (ref) async => FileSecretStore(File('${dir.path}/session.json')),
            ),
            areaSecretProvider.overrideWith(
              (ref, area) async =>
                  FileSecretStore(File('${dir.path}/session-$area.json')),
            ),
            systemNotifierProvider.overrideWithValue(SilentNotifier()),
            showAreasProvider.overrideWithValue(true),
          ],
          child: const MessengerApp(),
        ),
      );
    }

    Future<void> signIn(String name, String password) async {
      await enter('homeserver', homeserver);
      await enter('username', name);
      await enter('password', password);
      await tap('login-button');
    }

    Future<void> openBoard(String name) async {
      await tap('board-create');
      await enter('board-name', name);
      await tap('board-ok');
    }

    await start();
    await signIn(emil, 'pw-$stamp');
    await tap('place-x-regal');
    await openBoard('Privat gegründet');
    await pumpUntil(tester, find.text('Privat gegründet'));

    // Mit eigenem Konto ist von dem privaten nichts mehr zu sehen.
    await tap('area-settings');
    await tap('area-account');
    await signIn(second, 'pw2-$stamp');
    await pumpUntil(tester, key('area-address'));
    expect(
      tester.widget<SelectableText>(key('area-address')).data,
      '@$second:matrix.test',
    );
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Fertig').last);
      await tester.pump(const Duration(milliseconds: 600));
    }
    await pumpUntil(tester, key('board-create'));
    expect(find.text('Privat gegründet'), findsNothing);
    await openBoard('Mit eigenem Konto');
    await tap('entry-new');
    await enter('field-titel', 'Der Zauberberg');
    await tap('form-save');
    await pumpUntil(tester, find.text('Der Zauberberg'));

    // Nach einem Neustart läuft das eigene Konto wieder.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await start();
    await tap('place-x-regal');
    await pumpUntil(tester, find.text('Der Zauberberg'));
    expect(find.text('Privat gegründet'), findsNothing);

    // Abgemeldet gilt wieder das private.
    await tap('area-settings');
    await tap('area-account');
    await tap('area-logout');
    await tap('area-logout-confirm');
    await pumpUntil(tester, find.textContaining('@$emil:matrix.test'));
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Fertig').last);
      await tester.pump(const Duration(milliseconds: 600));
    }
    await pumpUntil(tester, find.text('Privat gegründet'));
    expect(find.text('Der Zauberberg'), findsNothing);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
