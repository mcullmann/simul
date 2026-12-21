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
    await tester.tap(find.byKey(const Key('main-menu')));
    await pumpUntil(tester, find.byKey(const Key('logout-button')));
    await tester.tap(find.byKey(const Key('logout-button')));
    await pumpUntil(tester, find.byKey(const Key('login-button')));
  });
}
