import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';

import 'support/fakes.dart';

const bertRoom = '!bert:matrix.test';

Future<TestApp> pumpSignedIn(WidgetTester tester, FakeCore core) => pumpApp(
  tester,
  core: core,
  secrets: MemorySecretStore(value: savedAnna),
);

void main() {
  testWidgets('die Chatliste zeigt Chats mit ungelesenen Nachrichten', (
    tester,
  ) async {
    final core = FakeCore()
      ..rooms = [
        room(bertRoom, 'Bert', unread: 3),
        room('!verein:matrix.test', 'Verein', direct: false),
      ];

    await pumpSignedIn(tester, core);

    expect(find.text('Bert'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Verein'), findsOneWidget);
    expect(find.text('Gruppe'), findsOneWidget);
  });

  testWidgets('unter dem Namen steht die letzte Nachricht', (tester) async {
    final core = FakeCore()
      ..rooms = [
        room(bertRoom, 'Bert', preview: preview('Bin gleich\nda')),
        room('!c:matrix.test', 'Cara', preview: preview('Klar', own: true)),
        room(
          '!verein:matrix.test',
          'Verein',
          direct: false,
          preview: preview('Training um acht', sender: 'Dora'),
        ),
        room('!leer:matrix.test', 'Leer'),
      ];
    await pumpSignedIn(tester, core);

    // Im Direktchat ohne Namen, eigene mit „Du“, in Gruppen mit Absender.
    expect(find.text('Bin gleich da'), findsOneWidget);
    expect(find.text('Du: Klar'), findsOneWidget);
    expect(find.text('Dora: Training um acht'), findsOneWidget);
    expect(find.text('Direktchat'), findsOneWidget);
  });

  testWidgets('neue Chats erscheinen ohne Neuladen', (tester) async {
    final core = FakeCore();
    await pumpSignedIn(tester, core);
    expect(find.text('Noch keine Chats'), findsOneWidget);

    core.setRooms([room(bertRoom, 'Bert')]);
    await tester.pumpAndSettle();

    expect(find.text('Bert'), findsOneWidget);
  });

  testWidgets('ein Chat zeigt den Verlauf und markiert ihn als gelesen', (
    tester,
  ) async {
    final core = FakeCore()
      ..rooms = [room(bertRoom, 'Bert', unread: 1)]
      ..messages[bertRoom] = [message('1', 'Hallo Anna')];
    await pumpSignedIn(tester, core);

    await tester.tap(find.byKey(const Key('room-$bertRoom')));
    await tester.pumpAndSettle();

    expect(find.text('Hallo Anna'), findsOneWidget);
    expect(find.byKey(const Key('chat-title')), findsOneWidget);
    expect(core.markedRead, contains(bertRoom));
  });

  testWidgets('Senden leert das Feld und zeigt die Nachricht', (tester) async {
    final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
    await pumpSignedIn(tester, core);
    await tester.tap(find.byKey(const Key('room-$bertRoom')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('message-input')),
      'Hallo Bert',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('send-button')));
    await tester.pumpAndSettle();

    expect(core.messages[bertRoom]!.single.body, 'Hallo Bert');
    expect(find.text('Hallo Bert'), findsOneWidget);
    final input = tester.widget<TextField>(
      find.byKey(const Key('message-input')),
    );
    expect(input.controller!.text, isEmpty);
  });

  testWidgets('leere Nachrichten werden nicht gesendet', (tester) async {
    final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
    await pumpSignedIn(tester, core);
    await tester.tap(find.byKey(const Key('room-$bertRoom')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('message-input')), '   ');
    await tester.pump();
    expect(find.byKey(const Key('send-button')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(core.messages[bertRoom], isNull);
  });

  testWidgets('eingehende Nachrichten erscheinen im offenen Chat', (
    tester,
  ) async {
    final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
    await pumpSignedIn(tester, core);
    await tester.tap(find.byKey(const Key('room-$bertRoom')));
    await tester.pumpAndSettle();

    core.addMessage(bertRoom, message('2', 'Bist du da?'));
    await tester.pumpAndSettle();

    expect(find.text('Bist du da?'), findsOneWidget);
  });

  testWidgets(
    'nicht entschlüsselbare und fehlgeschlagene Nachrichten sind erkennbar',
    (tester) async {
      final core = FakeCore()
        ..rooms = [room(bertRoom, 'Bert')]
        ..messages[bertRoom] = [
          message('1', '', kind: MessageKind.undecryptable),
          message('2', 'Kommt nicht an', own: true, state: SendState.failed),
        ];
      await pumpSignedIn(tester, core);

      await tester.tap(find.byKey(const Key('room-$bertRoom')));
      await tester.pumpAndSettle();

      expect(
        find.text('Nachricht kann noch nicht entschlüsselt werden'),
        findsOneWidget,
      );
      expect(find.textContaining('nicht gesendet'), findsOneWidget);
    },
  );

  testWidgets('eine Einladung lässt sich annehmen', (tester) async {
    final core = FakeCore()..rooms = [room(bertRoom, 'Bert', invite: true)];
    await pumpSignedIn(tester, core);
    expect(find.text('Einladung'), findsOneWidget);

    await tester.tap(find.byKey(const Key('accept-$bertRoom')));
    await tester.pumpAndSettle();

    expect(find.text('Einladung'), findsNothing);
    expect(find.byKey(const Key('message-input')), findsOneWidget);
  });

  testWidgets('ein neuer Chat lässt sich per Matrix-ID starten', (
    tester,
  ) async {
    final core = FakeCore();
    await pumpSignedIn(tester, core);

    await tester.tap(find.byKey(const Key('new-chat')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('dialog-input')), 'bert');
    await tester.tap(find.byKey(const Key('dialog-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Ungültige Matrix-ID'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('dialog-input')),
      '@bert:matrix.test',
    );
    await tester.tap(find.byKey(const Key('dialog-submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('message-input')), findsOneWidget);
    expect(core.rooms.single.name, '@bert:matrix.test');
  });

  testWidgets('fehlen Schlüssel, führt ein Hinweis zum Sicherheitsschlüssel', (
    tester,
  ) async {
    final core = FakeCore()..recovery = RecoveryStatus.needsKey;
    await pumpSignedIn(tester, core);
    expect(find.byKey(const Key('recovery-banner')), findsOneWidget);

    await tester.tap(find.text('Sicherheitsschlüssel eingeben'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('dialog-input')), 'falsch');
    await tester.tap(find.byKey(const Key('dialog-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Der Sicherheitsschlüssel ist falsch'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('dialog-input')),
      'richtiger-schluessel',
    );
    await tester.tap(find.byKey(const Key('dialog-submit')));
    await tester.pumpAndSettle();

    expect(core.recoveryKeys, ['richtiger-schluessel']);
    expect(find.byKey(const Key('recovery-banner')), findsNothing);
  });
}
