// Ende-zu-Ende-Test für Anrufe: Oberfläche, Rust-Kern, Test-Homeserver und
// ein echter LiveKit-Server (scripts/calltest.sh). Läuft nur gegen localhost.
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
    Platform.environment['MESSENGER_CALLTEST_HOMESERVER'] ??
    'http://127.0.0.1:6168';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    expectLocal(homeserver);
    await RustLib.init();
  });

  testWidgets('Anrufen verbindet mit LiveKit, Auflegen beendet den Anruf', (
    tester,
  ) async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final emil = 'emil$stamp';
    final frida = 'frida$stamp';
    final password = 'pw-$stamp';
    await registerTestUser(homeserver, emil, password);
    await registerTestUser(homeserver, frida, 'pw2-$stamp');

    final dir = Directory.systemTemp.createTempSync('messenger-e2e-call-');
    addTearDown(() => dir.deleteSync(recursive: true));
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

    await pumpUntil(tester, find.byKey(const Key('login-button')));
    await tester.enterText(find.byKey(const Key('homeserver')), homeserver);
    await tester.enterText(find.byKey(const Key('username')), emil);
    await tester.enterText(find.byKey(const Key('password')), password);
    await tester.tap(find.byKey(const Key('login-button')));
    await pumpUntil(tester, find.byKey(const Key('new-chat')));

    await tester.tap(find.byKey(const Key('new-chat')));
    await pumpUntil(tester, find.byKey(const Key('dialog-input')));
    await tester.enterText(
      find.byKey(const Key('dialog-input')),
      '@$frida:matrix.test',
    );
    await tester.tap(find.byKey(const Key('dialog-submit')));
    await pumpUntil(tester, find.byKey(const Key('call-button')));

    // Anrufen: Die Leiste zeigt "Es klingelt" erst, wenn die Verbindung zum
    // LiveKit-Server steht. Auf Rechnern ohne Mikrofon bleibt man stumm im
    // Anruf; dann steht dort der Hinweis zum Mikrofon.
    await tester.tap(find.byKey(const Key('call-button')));
    await pumpUntil(tester, find.byKey(const Key('call-bar')));
    await pumpUntil(
      tester,
      find.byWidgetPredicate(
        (w) =>
            w is Text &&
            (w.data == 'Es klingelt …' ||
                w.data == 'Das Mikrofon lässt sich nicht einschalten'),
      ),
      reason: 'Verbindung zum LiveKit-Server',
    );
    // Der Raum zeigt jetzt einen laufenden Anruf.
    await pumpUntil(tester, find.byTooltip('Anruf beitreten'));

    await tester.tap(find.byKey(const Key('call-hangup')));
    await pumpUntil(tester, find.byTooltip('Anrufen'), reason: 'Anruf beendet');
    expect(find.byKey(const Key('call-bar')), findsNothing);

    // Abmelden, damit der Kern sauber stoppt.
    await logoutByMenu(tester);
    await pumpUntil(tester, find.byKey(const Key('login-button')));
  });

  testWidgets('In einen Sprachkanal setzt man sich mit einem Klick', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1200, 800);
    addTearDown(tester.view.reset);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final gerd = 'gerd$stamp';
    await registerTestUser(homeserver, gerd, 'pw-$stamp');
    final dir = Directory.systemTemp.createTempSync('messenger-e2e-voice-');
    addTearDown(() => dir.deleteSync(recursive: true));
    Finder byKey(String key) => find.byKey(Key(key));
    Future<void> tap(String key) async {
      await pumpUntil(tester, byKey(key), reason: key);
      // Menüs und Dialoge brauchen einen Moment, bis sie stehen.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(byKey(key));
    }

    Future<void> submit(String text) async {
      await pumpUntil(tester, byKey('dialog-input'));
      await tester.enterText(byKey('dialog-input'), text);
      await tester.tap(byKey('dialog-submit'));
      for (var i = 0; i < 300; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (byKey('dialog-input').evaluate().isEmpty) return;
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
    await pumpUntil(tester, byKey('login-button'));
    await tester.enterText(byKey('homeserver'), homeserver);
    await tester.enterText(byKey('username'), gerd);
    await tester.enterText(byKey('password'), 'pw-$stamp');
    await tap('login-button');
    await pumpUntil(tester, byKey('new-chat'));
    await tap('main-menu');
    await tap('new-community');
    await submit('Spielrunde');
    await tap('community-menu');
    await tap('voice-add');
    await submit('Zocken');

    await pumpUntil(tester, find.text('Zocken'), reason: 'Sprachkanal');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Zocken').first);
    // „Verbunden“ steht erst da, wenn LiveKit antwortet.
    await pumpUntil(tester, find.text('Verbunden'), reason: 'LiveKit');
    // Der Server hat die eigene Teilnahme bestätigt.
    await pumpUntil(tester, byKey('call-stage'), reason: 'Kacheln');
    expect(byKey('call-bar'), findsNothing);

    await tap('call-hangup');
    await pumpUntil(
      tester,
      find.text('Gerade ist niemand hier'),
      reason: 'Kanal leer',
    );
    expect(byKey('voice-panel'), findsNothing);
    await tap('community-home');
    await tester.pump(const Duration(milliseconds: 400));
    await logoutByMenu(tester);
    await pumpUntil(tester, byKey('login-button'));
  });
}
