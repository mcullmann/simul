import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

/// An- und Abmelden greifen auf echte Dateien zu. Solche Zugriffe laufen im
/// Widget-Test nur innerhalb von `runAsync` weiter.
Future<void> settleWithIo(WidgetTester tester) async {
  for (var i = 0; i < 25; i++) {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  await tester.pumpAndSettle();
}

Future<void> fillAndSubmit(WidgetTester tester, String password) async {
  await tester.enterText(
    find.byKey(const Key('homeserver')),
    'http://127.0.0.1:6167',
  );
  await tester.enterText(find.byKey(const Key('username')), 'anna');
  await tester.enterText(find.byKey(const Key('password')), password);
  await tester.tap(find.byKey(const Key('login-button')));
  await settleWithIo(tester);
}

Future<void> logout(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('main-menu')));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const Key('logout-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('logout-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('dialog-confirm')));
  await settleWithIo(tester);
}

void main() {
  testWidgets('ohne Sitzung erscheint die Anmeldung', (tester) async {
    await pumpApp(tester);

    expect(find.byKey(const Key('login-button')), findsOneWidget);
    expect(find.text('Chats'), findsNothing);
  });

  testWidgets('leere Felder werden nicht abgeschickt', (tester) async {
    final app = await pumpApp(tester);

    await tester.tap(find.byKey(const Key('login-button')));
    await tester.pumpAndSettle();

    expect(find.text('Bitte ausfüllen'), findsNWidgets(3));
    expect(app.core.loginCalls, 0);
  });

  testWidgets(
    'richtige Anmeldung führt zur Chatliste und speichert die Sitzung',
    (tester) async {
      final app = await pumpApp(tester);

      await fillAndSubmit(tester, 'richtig');

      expect(find.text('Chats'), findsOneWidget);
      expect(app.secrets.value, contains('sitzung-anna'));
      expect(app.secrets.value, isNot(contains('richtig')));
    },
  );

  testWidgets('falsches Passwort zeigt den Fehler und speichert nichts', (
    tester,
  ) async {
    final app = await pumpApp(tester);

    await fillAndSubmit(tester, 'falsch');

    expect(find.text('Benutzername oder Passwort falsch'), findsOneWidget);
    expect(find.text('Chats'), findsNothing);
    expect(app.secrets.value, isNull);
  });

  testWidgets('gespeicherte Sitzung öffnet direkt die Chatliste', (
    tester,
  ) async {
    await pumpApp(tester, secrets: MemorySecretStore(value: savedAnna));

    expect(find.text('Chats'), findsOneWidget);
    expect(find.byKey(const Key('login-button')), findsNothing);
  });

  testWidgets('unbrauchbare gespeicherte Sitzung führt zur Anmeldung', (
    tester,
  ) async {
    await pumpApp(tester, secrets: MemorySecretStore(value: 'kaputt'));

    expect(find.byKey(const Key('login-button')), findsOneWidget);
  });

  testWidgets('Abmelden löscht die Sitzung und führt zur Anmeldung', (
    tester,
  ) async {
    final app = await pumpApp(
      tester,
      secrets: MemorySecretStore(value: savedAnna),
    );

    await logout(tester);

    expect(find.byKey(const Key('login-button')), findsOneWidget);
    expect(app.core.loggedOut, isTrue);
    expect(app.secrets.value, isNull);
  });

  testWidgets('ohne Schlüsselbund erscheint ein Hinweis', (tester) async {
    await pumpApp(
      tester,
      secrets: MemorySecretStore(value: savedAnna, isProtected: false),
    );

    expect(find.byKey(const Key('keyring-banner')), findsOneWidget);
  });
}
