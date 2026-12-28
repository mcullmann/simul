import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/payment/money.dart';
import 'package:messenger/src/payment/qr_view.dart';

import 'support/fakes.dart';

const bertRoom = '!bert:matrix.test';
const bert = '@bert:matrix.test';
const code =
    'BCD\n002\n1\nSCT\n\nBert Test\nDE89370400440532013000\nEUR12.50\n\n\nPizza';

Finder key(String value) => find.byKey(Key(value));

Future<void> tap(WidgetTester tester, String value) async {
  await tester.ensureVisible(key(value));
  await tester.pumpAndSettle();
  await tester.tap(key(value));
  await tester.pumpAndSettle();
}

PaymentInfo payment({
  PaymentKind kind = PaymentKind.request,
  PaymentState state = PaymentState.open,
  String? peer = '@anna:matrix.test',
  int cents = 1250,
  List<PaymentShareInfo> shares = const [],
}) => PaymentInfo(
  kind: kind,
  cents: cents,
  purpose: 'Pizza',
  peer: peer,
  state: state,
  transfer: const PaymentTransferInfo(
    name: 'Bert Test',
    iban: 'DE89 3704 0044 0532 0130 00',
    code: code,
  ),
  links: const [
    PaymentLinkInfo(provider: 'PayPal', url: 'https://paypal.me/bert/12.50EUR'),
  ],
  shares: shares,
  inLedger: false,
);

FakeCore coreWith([List<MessageInfo> messages = const []]) => FakeCore()
  ..rooms = [room(bertRoom, 'Bert')]
  ..messages[bertRoom] = [...messages];

Future<TestApp> open(
  WidgetTester tester,
  FakeCore core, {
  String settings = '{"payments":true}',
}) async {
  final app = await pumpApp(
    tester,
    core: core,
    secrets: MemorySecretStore(value: savedAnna),
    settings: MemorySettingsStore(settings),
  );
  await tap(tester, 'room-$bertRoom');
  return app;
}

MessageInfo request({
  bool own = false,
  PaymentState state = PaymentState.open,
}) => message(
  'geld',
  'Zahlungsanfrage: 12,50 € für Pizza',
  own: own,
  kind: MessageKind.payment,
  payment: payment(state: state, peer: own ? bert : anna.userId),
);

const profile = PaymentProfileInfo(name: 'Anna', iban: 'DE89', links: []);

void main() {
  String? clipboard;

  setUp(() {
    clipboard = null;
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String;
          }
          return null;
        });
  });

  test('Beträge', () {
    expect(euros(5), '0,05 €');
    expect(euros(123456789), '1.234.567,89 €');
    expect(euros(-1250), '−12,50 €');
    expect(parseEuros('12,50'), 1250);
    expect(parseEuros(' 12.5 € '), 1250);
    expect(parseEuros('1.234,50'), 123450);
    expect(parseEuros('1.234'), 123400);
    for (final bad in ['', '0', '-5', '1,234', '12,345', 'zehn', '99999999']) {
      expect(parseEuros(bad), isNull, reason: bad);
    }
  });

  test('der längste Überweisungscode passt in die erlaubte Größe', () {
    // Version 13 hat 69 Module, mehr erlaubt die Norm nicht.
    expect(qrImage('x' * 331).moduleCount, lessThanOrEqualTo(69));
  });

  testWidgets('ohne Einschalten gibt es kein Geldsymbol', (tester) async {
    final app = await open(tester, coreWith(), settings: '{}');
    expect(key('payment-menu'), findsNothing);
    await tap(tester, 'main-menu');
    await tap(tester, 'settings-button');
    await tap(tester, 'settings-services');
    await tap(tester, 'payments-switch');
    expect(app.settings.value, contains('"payments":true'));
    await tap(tester, 'settings-close');
    expect(key('payment-menu'), findsOneWidget);
  });

  testWidgets('Anfordern fragt zuerst nach den eigenen Angaben', (
    tester,
  ) async {
    final app = await open(tester, coreWith());
    await tap(tester, 'payment-menu');
    await tap(tester, 'request-money');
    await tester.enterText(key('profile-name'), 'Anna Test');
    await tester.enterText(key('profile-iban'), 'falsch');
    await tap(tester, 'profile-save');
    expect(find.text('Die IBAN stimmt nicht'), findsOneWidget);
    await tester.enterText(key('profile-iban'), 'DE89');
    await tester.enterText(key('profile-paypal'), 'paypal.me/anna');
    await tap(tester, 'profile-save');
    expect(app.core.profile.links, ['paypal.me/anna']);

    await tester.enterText(key('amount-input'), 'viel');
    await tap(tester, 'amount-submit');
    expect(find.textContaining('Gib einen Betrag ein'), findsOneWidget);
    await tester.enterText(key('amount-input'), '12,50');
    await tester.enterText(key('purpose-input'), 'Pizza');
    await tap(tester, 'amount-submit');
    expect(app.core.payments, ['request $bert 1250 Pizza false']);
    expect(key('amount-input'), findsNothing);
  });

  testWidgets('in einer Gruppe wählt man, wer zahlen soll', (tester) async {
    final app = await open(
      tester,
      coreWith()
        ..profile = profile
        ..members = [
          MemberInfo(userId: anna.userId, name: 'Anna', isOwn: true),
          const MemberInfo(userId: bert, name: 'Bert', isOwn: false),
          const MemberInfo(userId: '@cleo:x', name: 'Cleo', isOwn: false),
        ],
    );
    await tap(tester, 'payment-menu');
    await tap(tester, 'request-money');
    await tester.enterText(key('amount-input'), '5');
    await tap(tester, 'amount-submit');
    expect(find.text('Wähle aus, wer zahlen soll'), findsOneWidget);
    await tap(tester, 'to-@cleo:x');
    app.core.paymentError = 'Keine Verbindung';
    await tap(tester, 'amount-submit');
    expect(find.text('Keine Verbindung'), findsOneWidget);
    app.core.paymentError = null;
    await tap(tester, 'amount-submit');
    expect(app.core.payments, ['request @cleo:x 500  false']);
  });

  for (final (name, width) in [('breit', 1200.0), ('schmal', 380.0)]) {
    testWidgets('bezahlen zeigt QR-Code und Angaben ($name)', (tester) async {
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final app = await open(tester, coreWith([request()]), settings: '{}');
      expect(find.text('Bittet dich um'), findsOneWidget);
      expect(find.text('12,50 €'), findsOneWidget);
      await tap(tester, 'pay-button');
      expect(tester.widget<QrView>(key('payment-qr')).data, code);
      expect(key('payee-changed'), findsNothing);
      expect(key('payee-new'), findsNothing);
      await tap(tester, 'copy-iban');
      expect(clipboard, 'DE89370400440532013000');
      await tap(tester, 'copy-amount');
      expect(clipboard, '12,50');
      await tap(tester, 'open-PayPal');
      expect(app.openedLinks, ['https://paypal.me/bert/12.50EUR']);
      expect(tester.takeException(), isNull);
      await tap(tester, 'mark-paid');
      expect(app.core.payments, [r'paid $geld']);
      expect(key('payment-qr'), findsNothing);
    });
  }

  testWidgets('der QR-Code lässt sich als Bild speichern', (tester) async {
    final app = await open(tester, coreWith([request()]));
    final target = File('${Directory.systemTemp.path}/simul-qr-test.png');
    addTearDown(() => target.existsSync() ? target.deleteSync() : null);
    app.files.saveTarget = target.path;
    await tap(tester, 'pay-button');
    await tester.ensureVisible(key('save-qr'));
    await tester.runAsync(() async {
      await tester.tap(key('save-qr'));
      for (var i = 0; i < 50 && !target.existsSync(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(target.readAsBytesSync().sublist(1, 4), 'PNG'.codeUnits);
    expect(find.textContaining('Gespeichert'), findsOneWidget);
  });

  testWidgets('andere Bankverbindung: erst nachfragen, dann zahlen', (
    tester,
  ) async {
    await open(tester, coreWith([request()])..trust = PayeeTrust.changed);
    await tap(tester, 'pay-button');
    expect(key('payee-changed'), findsOneWidget);
    expect(key('payment-qr'), findsNothing);
    expect(key('mark-paid'), findsNothing);
    await tap(tester, 'payee-checked');
    expect(key('payment-qr'), findsOneWidget);
    expect(key('mark-paid'), findsOneWidget);
  });

  testWidgets('wer angefragt hat, bestätigt den Eingang', (tester) async {
    final core = coreWith([request(own: true, state: PaymentState.paid)]);
    final app = await open(tester, core);
    expect(find.text('Als bezahlt gemeldet'), findsOneWidget);
    expect(key('pay-button'), findsNothing);
    await tap(tester, 'confirm-payment');
    expect(app.core.payments, [r'confirm $geld']);
  });

  testWidgets('erledigte Anfragen haben keinen Knopf mehr', (tester) async {
    await open(tester, coreWith([request(state: PaymentState.received)]));
    expect(find.text('Erhalten'), findsOneWidget);
    expect(key('pay-button'), findsNothing);
    expect(key('confirm-payment'), findsNothing);
  });

  group('Gruppenkasse', () {
    final ledger = LedgerInfo(
      entries: [
        LedgerEntryInfo(
          eventId: r'$einkauf',
          kind: PaymentKind.expense,
          sender: anna.userId,
          timestampMs: BigInt.from(1797750000000),
          cents: 3000,
          purpose: 'Einkauf',
          shares: [
            PaymentShareInfo(userId: anna.userId, cents: 1500),
            const PaymentShareInfo(userId: bert, cents: 1500),
          ],
        ),
      ],
      people: [
        LedgerPersonInfo(userId: anna.userId, name: 'Anna', cents: 1500),
        const LedgerPersonInfo(userId: bert, name: 'Bert', cents: -1500),
      ],
      transfers: [LedgerTransferInfo(from: bert, to: anna.userId, cents: 1500)],
      unreadable: 0,
    );

    testWidgets('zeigt den Stand und fordert Geld an', (tester) async {
      final app = await open(
        tester,
        coreWith()
          ..ledgerInfo = ledger
          ..profile = profile,
      );
      await tap(tester, 'payment-menu');
      await tap(tester, 'open-ledger');
      expect(find.text('+15,00 €'), findsOneWidget);
      expect(find.text('−15,00 €'), findsOneWidget);
      expect(find.text('Bert schuldet dir 15,00 €'), findsOneWidget);
      expect(find.text('Einkauf'), findsOneWidget);
      expect(key('ledger-incomplete'), findsNothing);

      await tap(tester, 'ask-$bert');
      await tap(tester, 'amount-submit');
      expect(app.core.payments, ['request $bert 1500 Gruppenkasse true']);
      await tap(tester, 'settled-$bert');
      await tap(tester, 'settle-confirm');
      expect(app.core.payments.last, 'settle $bert 1500');
    });

    testWidgets('Ausgabe eintragen, nicht alle zahlen mit', (tester) async {
      final app = await open(tester, coreWith());
      await tap(tester, 'payment-menu');
      await tap(tester, 'open-ledger');
      expect(find.textContaining('Noch leer'), findsOneWidget);
      await tap(tester, 'add-expense');
      await tester.enterText(key('amount-input'), '30');
      await tester.enterText(key('purpose-input'), 'Einkauf');
      await tap(tester, 'share-${anna.userId}');
      await tap(tester, 'amount-submit');
      expect(app.core.payments, ['expense 3000 Einkauf $bert']);
    });

    testWidgets('warnt, wenn Nachrichten fehlen', (tester) async {
      await open(
        tester,
        coreWith()
          ..ledgerInfo = LedgerInfo(
            entries: ledger.entries,
            people: ledger.people,
            transfers: ledger.transfers,
            unreadable: 3,
          ),
      );
      await tap(tester, 'payment-menu');
      await tap(tester, 'open-ledger');
      expect(key('ledger-incomplete'), findsOneWidget);
    });

    testWidgets('eine Ausgabe im Chat öffnet die Kasse', (tester) async {
      await open(
        tester,
        coreWith([
          message(
            'ausgabe',
            'Gruppenkasse',
            kind: MessageKind.payment,
            payment: payment(
              kind: PaymentKind.expense,
              shares: ledger.entries.first.shares,
            ),
          ),
        ])..ledgerInfo = ledger,
        settings: '{}',
      );
      expect(find.text('Geteilt durch 2'), findsOneWidget);
      await tap(tester, 'open-ledger-card');
      expect(find.text('Bert schuldet dir 15,00 €'), findsOneWidget);
    });
  });
}
