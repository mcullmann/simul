// Ende-zu-Ende-Test für Communities: Oberfläche, Rust-Kern und lokaler
// Wegwerf-Testserver. Läuft nur gegen localhost, nie gegen echte Konten.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/app/app.dart';
import 'package:messenger/src/auth/session_controller.dart';
import 'package:messenger/src/notify/notifier.dart';
import 'package:messenger/src/rust/frb_generated.dart';

import 'support.dart';

final homeserver =
    Platform.environment['MESSENGER_TEST_HOMESERVER'] ??
    'http://127.0.0.1:6167';

Finder _byKey(String key) => find.byKey(Key(key));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    expectLocal(homeserver);
    await RustLib.init();
  });

  testWidgets('Community mit Kategorie und Kanal anlegen und schreiben', (
    tester,
  ) async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final emma = 'emma$stamp';
    await registerTestUser(homeserver, emma, 'pw-$stamp');
    final dir = Directory.systemTemp.createTempSync('messenger-e2e-');
    addTearDown(() => dir.deleteSync(recursive: true));

    Future<void> tap(String key) async {
      await pumpUntil(tester, _byKey(key), reason: key);
      // Menüs und Dialoge brauchen einen Moment, bis sie stehen.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(_byKey(key));
    }

    Future<void> submit(String text) async {
      await pumpUntil(tester, _byKey('dialog-input'));
      await tester.enterText(_byKey('dialog-input'), text);
      await tester.tap(_byKey('dialog-submit'));
      for (var i = 0; i < 300; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (_byKey('dialog-input').evaluate().isEmpty) return;
      }
      fail('Dialog für „$text“ blieb offen');
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDirProvider.overrideWith((ref) async => dir),
          secretStoreProvider.overrideWith(
            (ref) async => FileSecretStore(File('${dir.path}/session.json')),
          ),
          systemNotifierProvider.overrideWithValue(SilentNotifier()),
        ],
        child: const MessengerApp(),
      ),
    );
    await pumpUntil(tester, _byKey('login-button'));
    await tester.enterText(_byKey('homeserver'), homeserver);
    await tester.enterText(_byKey('username'), emma);
    await tester.enterText(_byKey('password'), 'pw-$stamp');
    await tap('login-button');

    await pumpUntil(tester, _byKey('new-chat'));
    expect(_byKey('community-home'), findsNothing);
    await tap('main-menu');
    await tap('new-community');
    await submit('Verein');
    await pumpUntil(tester, _byKey('community-title'), reason: 'Community');

    await tap('community-menu');
    await tap('category-add');
    await submit('Jugend');
    await pumpUntil(tester, find.text('Jugend'), reason: 'Kategorie');
    await pumpUntil(tester, find.byTooltip('Kanal in „Jugend“ anlegen'));
    await tester.tap(find.byTooltip('Kanal in „Jugend“ anlegen'));
    await submit('Training');

    // Der neue Kanal ist offen und steht in der Liste.
    await pumpUntil(tester, _byKey('message-input'));
    await tester.enterText(_byKey('message-input'), 'Heute um acht');
    await tester.pump();
    await tester.tap(_byKey('send-button'));
    await pumpUntil(tester, find.text('Heute um acht'));
    await pumpUntil(
      tester,
      find.descendant(
        of: _byKey('channel-list'),
        matching: find.text('Training'),
      ),
      reason: 'Kanal in der Liste',
    );

    // In der Chatliste taucht er nicht auf.
    await tap('community-home');
    await pumpUntil(tester, _byKey('new-chat'));
    expect(
      find.descendant(
        of: _byKey('shell-list'),
        matching: find.text('Training'),
      ),
      findsNothing,
    );

    await tap('main-menu');
    await tap('logout-button');
    await pumpUntil(tester, _byKey('login-button'));
  });
}
