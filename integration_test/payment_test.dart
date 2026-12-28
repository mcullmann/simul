// Ende-zu-Ende-Test für Zahlungsanfragen und Gruppenkasse: Oberfläche,
// Rust-Kern und lokaler Wegwerf-Testserver. Es fließt nie Geld, die IBAN ist
// das Beispiel aus der Norm.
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

Finder key(String value) => find.byKey(Key(value));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    expectLocal(homeserver);
    await RustLib.init();
  });

  testWidgets('Geld anfordern, Eingang bestätigen, Gruppenkasse', (
    tester,
  ) async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final carla = 'carla$stamp';
    final dora = 'dora$stamp';
    await registerTestUser(homeserver, carla, 'pw-$stamp');
    await registerTestUser(homeserver, dora, 'pw2-$stamp');
    final dir = Directory.systemTemp.createTempSync('messenger-e2e-');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/settings.json').writeAsStringSync('{"payments":true}');

    Future<void> tap(String value) async {
      await pumpUntil(tester, key(value));
      await tester.ensureVisible(key(value));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(key(value));
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> enter(String field, String value) async {
      await pumpUntil(tester, key(field));
      // Antippen wie ein Mensch: enterText allein holt ein Feld, das den Fokus
      // verloren hat, kein zweites Mal zurück.
      await tester.ensureVisible(key(field));
      await tester.tap(key(field));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(key(field), value);
      await tester.pump();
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
    await enter('homeserver', homeserver);
    await enter('username', carla);
    await enter('password', 'pw-$stamp');
    await tap('login-button');
    await tap('new-chat');
    await enter('dialog-input', '@$dora:matrix.test');
    await tap('dialog-submit');

    // Anfragen: Eine falsche IBAN fällt auf, eine richtige wird gemerkt.
    await tap('payment-menu');
    await tap('request-money');
    await enter('profile-name', 'Carla Test');
    await enter('profile-iban', 'DE89 3704 0044 0532 0130 01');
    await tap('profile-save');
    await pumpUntil(tester, find.textContaining('Die IBAN stimmt nicht'));
    await enter('profile-iban', 'DE89 3704 0044 0532 0130 00');
    await tap('profile-save');
    await enter('amount-input', '12,50');
    await enter('purpose-input', 'Pizza');
    await tap('amount-submit');
    await tap('confirm-payment');
    await pumpUntil(tester, find.text('12,50 € erhalten'));
    expect(find.text('Erhalten'), findsOneWidget);
    expect(key('confirm-payment'), findsNothing);

    // Ausgabe teilen, Schulden als bekommen eintragen.
    await tap('payment-menu');
    await tap('open-ledger');
    await pumpUntil(tester, find.textContaining('Noch leer'));
    await tap('add-expense');
    await enter('amount-input', '30');
    await enter('purpose-input', 'Einkauf');
    await tap('amount-submit');
    await pumpUntil(tester, find.text('+15,00 €'));
    await tap('settled-@$dora:matrix.test');
    await tap('settle-confirm');
    await pumpUntil(tester, find.text('Alles ausgeglichen'));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
