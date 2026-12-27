import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/chat/format.dart';
import 'package:messenger/src/chat/rich_text.dart';
import 'package:messenger/src/core/messenger_core.dart';

import 'support/fakes.dart';

Finder key(String value) => find.byKey(Key(value));

Future<void> tap(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

const phone = Size(390, 844);
const desktop = Size(1200, 900);

Future<TestApp> open(
  WidgetTester tester, {
  FakeCore? core,
  Size size = desktop,
  bool signedIn = true,
  FakeClipboard? clipboard,
}) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return pumpApp(
    tester,
    core: core ?? (FakeCore()..rooms = [room('!bert', 'Bert')]),
    clipboard: clipboard,
    secrets: signedIn ? MemorySecretStore(value: savedAnna) : null,
  );
}

String fieldText(WidgetTester tester, String name) => tester
    .widget<EditableText>(
      find.descendant(of: key(name), matching: find.byType(EditableText)),
    )
    .controller
    .text;

void main() {
  group('Anmeldung', () {
    testWidgets('der Server folgt der Matrix-ID, bis ihn jemand ändert', (
      tester,
    ) async {
      await open(tester, signedIn: false);
      await tester.enterText(key('username'), '@anna:verein.example');
      expect(fieldText(tester, 'homeserver'), 'verein.example');
      await tester.enterText(key('homeserver'), 'matrix.verein.example');
      await tester.enterText(key('username'), '@anna:anders.example');
      expect(fieldText(tester, 'homeserver'), 'matrix.verein.example');
    });

    testWidgets('das Passwort ist nur auf Wunsch zu sehen', (tester) async {
      await open(tester, signedIn: false);
      bool hidden() => tester
          .widget<EditableText>(
            find.descendant(
              of: key('password'),
              matching: find.byType(EditableText),
            ),
          )
          .obscureText;
      expect(hidden(), isTrue);
      await tap(tester, 'show-password');
      expect(hidden(), isFalse);
      await tap(tester, 'show-password');
      expect(hidden(), isTrue);
    });

    testWidgets('ohne Konto geht es zur Registrierung im Browser', (
      tester,
    ) async {
      final app = await open(tester, signedIn: false, size: phone);
      await tap(tester, 'no-account');
      await tap(tester, 'register-link');
      expect(app.openedLinks, ['https://account.matrix.org/register']);
    });
  });

  testWidgets('Abmelden fragt nach und warnt ohne Sicherheitsschlüssel', (
    tester,
  ) async {
    final app = await open(
      tester,
      core: FakeCore()..recovery = RecoveryStatus.notSetUp,
    );
    await tap(tester, 'main-menu');
    await tap(tester, 'logout-button');
    expect(find.textContaining('nicht mehr lesen'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(app.core.loggedOut, isFalse);
    expect(key('main-menu'), findsOneWidget);
  });

  group('Verbindung', () {
    testWidgets('ein Ausfall ist zu sehen und verschwindet wieder', (
      tester,
    ) async {
      final app = await open(tester);
      expect(key('offline-banner'), findsNothing);
      app.core.setConnection(Connection.offline);
      await tester.pumpAndSettle();
      expect(key('offline-banner'), findsOneWidget);
      await tap(tester, 'room-!bert');
      expect(key('connection-line'), findsOneWidget);
      app.core.setConnection(Connection.online);
      await tester.pumpAndSettle();
      expect(key('offline-banner'), findsNothing);
      expect(key('connection-line'), findsNothing);
    });

    testWidgets('ein abgemeldetes Gerät bietet die Anmeldung an', (
      tester,
    ) async {
      final app = await open(tester, size: phone);
      app.core.setConnection(Connection.signedOut);
      await tester.pumpAndSettle();
      expect(key('signed-out-banner'), findsOneWidget);
      await tester.tap(find.text('Neu anmelden'));
      await tester.pumpAndSettle();
      expect(key('dialog-confirm'), findsOneWidget);
    });
  });

  group('Sicherheitsschlüssel', () {
    testWidgets('einrichten zeigt ihn und wartet auf die Bestätigung', (
      tester,
    ) async {
      final app = await open(
        tester,
        core: FakeCore()..recovery = RecoveryStatus.notSetUp,
        size: phone,
      );
      await tester.tap(find.text('Einrichten'));
      await tester.pumpAndSettle();
      await tap(tester, 'recovery-next');
      expect(find.text('EsTe stT est KEYx'), findsOneWidget);

      bool canFinish() =>
          tester.widget<FilledButton>(key('recovery-next')).onPressed != null;
      expect(canFinish(), isFalse);
      // Die Zurück-Taste schließt das Fenster nicht versehentlich.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(key('new-recovery-key'), findsOneWidget);

      await tap(tester, 'recovery-kept');
      expect(canFinish(), isTrue);
      await tap(tester, 'recovery-next');
      expect(key('new-recovery-key'), findsNothing);
      expect(key('recovery-setup-banner'), findsNothing);
      expect(app.core.recovery, RecoveryStatus.complete);
    });

    testWidgets('der kopierte Schlüssel geht nicht an andere Geräte', (
      tester,
    ) async {
      final clipboard = FakeClipboard();
      final app = await open(
        tester,
        clipboard: clipboard,
        core: FakeCore()..recovery = RecoveryStatus.notSetUp,
      );
      await tester.tap(find.text('Einrichten'));
      await tester.pumpAndSettle();
      await tap(tester, 'recovery-next');
      await tap(tester, 'copy-recovery-key');
      expect(find.textContaining('Kopiert.'), findsOneWidget);
      expect(clipboard.text, 'EsTe stT est KEYx');
      expect(app.core.sharedClipboards, isEmpty);
    });

    testWidgets('später heißt bis zum nächsten Start', (tester) async {
      await open(tester, core: FakeCore()..recovery = RecoveryStatus.notSetUp);
      await tester.tap(find.text('Später'));
      await tester.pumpAndSettle();
      expect(key('recovery-setup-banner'), findsNothing);
      await tap(tester, 'main-menu');
      expect(key('recovery-button'), findsOneWidget);
    });
  });

  group('Nachrichten, die nicht hinausgingen,', () {
    Future<TestApp> chat(WidgetTester tester, SendState state) async {
      final core = FakeCore()
        ..rooms = [room('!bert', 'Bert')]
        ..messages['!bert'] = [message('m1', 'Hallo', own: true, state: state)];
      final app = await open(tester, core: core);
      await tap(tester, 'room-!bert');
      await tester.longPress(find.text('Hallo').last);
      await tester.pumpAndSettle();
      return app;
    }

    testWidgets('lassen sich noch einmal senden', (tester) async {
      final app = await chat(tester, SendState.failed);
      await tap(tester, 'action-resend');
      expect(app.core.resent, ['m1']);
    });

    testWidgets('lassen sich verwerfen, solange sie warten', (tester) async {
      final app = await chat(tester, SendState.sending);
      expect(key('action-resend'), findsNothing);
      expect(key('action-reply'), findsNothing);
      await tap(tester, 'action-discard');
      expect(app.core.discarded, ['m1']);
      expect(key('message-m1'), findsNothing);
    });
  });

  group('Links', () {
    List<String?> links(String text) => [
      for (final part in splitLinks(text))
        if (part.link != null) part.link,
    ];

    test('enden vor dem Satzzeichen', () {
      expect(links('Siehe https://a.example/x?b=1. Und (https://b.example)!'), [
        'https://a.example/x?b=1',
        'https://b.example',
      ]);
      expect(links('https://a.example/wiki/Ast_(Baum)'), [
        'https://a.example/wiki/Ast_(Baum)',
      ]);
      expect(links('https://müller.example'), ['https://müller.example']);
    });

    test('der Text bleibt vollständig', () {
      const text = 'a https://a.example, b http://x@y.example c.';
      expect(splitLinks(text).map((p) => p.text).join(), text);
    });

    test('die täuschen könnten, bleiben Text', () {
      for (final text in [
        'https://bank.example@boese.example',
        'https://bank.example\u202Egnp.exe',
        'https://b\u0430nk.example/konto',
        'https://a.example/${'x' * 2000}',
        'javascript:alert(1)',
        'file:///etc/passwd',
        'https://',
      ]) {
        expect(links(text), isEmpty, reason: text);
      }
    });

    testWidgets('öffnen genau das, was dasteht', (tester) async {
      final core = FakeCore()
        ..rooms = [room('!bert', 'Bert')]
        ..messages['!bert'] = [message('m1', 'https://a.example/x')];
      final app = await open(tester, core: core);
      await tap(tester, 'room-!bert');
      await tester.tap(
        find.text('https://a.example/x', findRichText: true).last,
      );
      await tester.pumpAndSettle();
      expect(app.openedLinks, ['https://a.example/x']);
    });
  });

  test('Zeitangaben: Wochentag für die letzten Tage, sonst Datum', () {
    final now = DateTime.now();
    BigInt at(DateTime t) => BigInt.from(t.millisecondsSinceEpoch);
    BigInt ago(int days) =>
        at(DateTime(now.year, now.month, now.day - days, 12));
    expect(dayLabel(ago(0)), 'Heute');
    expect(dayLabel(ago(1)), 'Gestern');
    expect(dayLabel(ago(3)), matches(r'^(\w+tag|Mittwoch)$'));
    expect(dayLabel(at(DateTime(2021, 3, 5, 12))), '5. März 2021');
    expect(shortWhen(ago(1)), 'Gestern');
    expect(shortWhen(ago(3)), hasLength(2));
    expect(shortWhen(at(DateTime(2021, 3, 5, 12))), '05.03.21');
  });

  group('Einstellungen', () {
    testWidgets('auf schmalen Fenstern führt Zurück zur Übersicht', (
      tester,
    ) async {
      await open(tester, size: phone);
      await tap(tester, 'main-menu');
      await tap(tester, 'settings-button');
      expect(key('notifications-switch'), findsNothing);
      await tap(tester, 'settings-notifications');
      expect(key('notifications-switch'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(key('settings-privacy'), findsOneWidget);
      await tap(tester, 'settings-close');
      expect(key('settings-privacy'), findsNothing);
    });

    for (final size in [phone, const Size(320, 480), desktop]) {
      testWidgets('jede Seite passt auf ${size.width} Punkte', (tester) async {
        await open(tester, size: size);
        await tap(tester, 'main-menu');
        await tap(tester, 'settings-button');
        for (final page in [
          ...['notifications', 'appearance', 'privacy', 'chats', 'calls'],
          ...['devices', 'services'],
        ]) {
          await tap(tester, 'settings-$page');
          if (size.width < 720) await tap(tester, 'settings-back');
        }
      });
    }
  });

  testWidgets('Texte des Systems sind deutsch', (tester) async {
    await open(tester);
    final context = tester.element(key('main-menu'));
    expect(Localizations.localeOf(context), const Locale('de'));
    expect(MaterialLocalizations.of(context).backButtonTooltip, 'Zurück');
  });
}
