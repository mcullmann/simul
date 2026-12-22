import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';

import 'support/fakes.dart';

const bertRoom = '!bert:matrix.test';

Finder byKey(String key) => find.byKey(Key(key));

Future<void> tap(WidgetTester tester, String key) async {
  await tester.tap(byKey(key));
  await tester.pumpAndSettle();
}

/// Lässt einem Sprung Zeit, ältere Nachrichten nachzuladen.
Future<void> settleJump(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

Future<void> menu(WidgetTester tester, String id, String action) async {
  await tester.longPress(byKey('bubble-$id'));
  await tester.pumpAndSettle();
  await tap(tester, action);
}

String input(WidgetTester tester) =>
    tester.widget<TextField>(byKey('message-input')).controller!.text;

Future<TestApp> pump(WidgetTester tester, FakeCore core) => pumpApp(
  tester,
  core: core,
  secrets: MemorySecretStore(value: savedAnna),
);

FakeCore coreWithChat() => FakeCore()
  ..rooms = [room(bertRoom, 'Bert')]
  ..messages[bertRoom] = [
    message('1', 'Wann denn?'),
    message('2', 'Um acht', own: true),
  ];

/// Ein langer Verlauf, von dem nur das Ende geladen ist.
FakeCore coreWithHistory() {
  final all = [for (var i = 0; i < 120; i++) message('n$i', 'Zeile $i')];
  return FakeCore()
    ..rooms = [room(bertRoom, 'Bert')]
    ..older[bertRoom] = all.sublist(0, 90)
    ..messages[bertRoom] = [
      ...all.sublist(90),
      message(
        'antwort',
        'Genau das',
        replyTo: const ReplyInfo(
          eventId: r'$n40',
          sender: '@bert:matrix.test',
          senderName: 'Bert',
          body: 'Zeile 40',
        ),
      ),
    ];
}

void main() {
  group('Bearbeiten', () {
    testWidgets('ändert die Nachricht und holt den Entwurf zurück', (
      tester,
    ) async {
      final app = await pump(tester, coreWithChat());
      await tap(tester, 'room-$bertRoom');
      await tester.enterText(byKey('message-input'), 'Entwurf');
      await menu(tester, '2', 'action-edit');
      expect(find.text('Nachricht bearbeiten'), findsOneWidget);
      expect(input(tester), 'Um acht');

      await tester.enterText(byKey('message-input'), 'Um neun');
      await tap(tester, 'send-button');
      expect(app.core.messages[bertRoom], hasLength(2));
      expect(app.core.messages[bertRoom]!.last.body, 'Um neun');
      expect(find.textContaining('bearbeitet'), findsOneWidget);
      expect(find.text('Nachricht bearbeiten'), findsNothing);
      expect(input(tester), 'Entwurf');
    });

    testWidgets('Escape bricht ab', (tester) async {
      final app = await pump(tester, coreWithChat());
      await tap(tester, 'room-$bertRoom');
      await menu(tester, '2', 'action-edit');
      await tester.enterText(byKey('message-input'), 'Falsch');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(app.core.messages[bertRoom]!.last.body, 'Um acht');
      expect(input(tester), isEmpty);
    });

    testWidgets('scheitert es, bleibt der neue Text stehen', (tester) async {
      await pump(tester, coreWithChat()..editError = 'Keine Verbindung');
      await tap(tester, 'room-$bertRoom');
      await menu(tester, '2', 'action-edit');
      await tester.enterText(byKey('message-input'), 'Um neun');
      await tap(tester, 'send-button');
      expect(find.text('Keine Verbindung'), findsOneWidget);
      expect(find.text('Nachricht bearbeiten'), findsOneWidget);
      expect(input(tester), 'Um neun');
    });

    testWidgets('fremde Nachrichten lassen sich weder ändern noch löschen', (
      tester,
    ) async {
      await pump(tester, coreWithChat());
      await tap(tester, 'room-$bertRoom');
      await tester.longPress(byKey('bubble-1'));
      await tester.pumpAndSettle();
      expect(byKey('action-reply'), findsOneWidget);
      expect(byKey('action-edit'), findsNothing);
      expect(byKey('action-delete'), findsNothing);
    });
  });

  testWidgets('Löschen erst nach Rückfrage', (tester) async {
    await pump(tester, coreWithChat());
    await tap(tester, 'room-$bertRoom');
    await menu(tester, '2', 'action-delete');
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(find.text('Um acht'), findsOneWidget);

    await menu(tester, '2', 'action-delete');
    await tap(tester, 'dialog-confirm');
    expect(find.text('Um acht'), findsNothing);
    expect(find.text('Nachricht gelöscht'), findsOneWidget);
  });

  group('Suche', () {
    testWidgets('findet Nachrichten und springt dorthin', (tester) async {
      await pump(tester, coreWithHistory());
      await tester.enterText(byKey('room-search'), 'Zeile 7');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Nachrichten'), findsOneWidget);
      expect(find.text('Nichts gefunden'), findsNothing);

      await tap(tester, r'hit-$n7');
      await settleJump(tester);
      final list = tester.getRect(byKey('message-list'));
      final target = tester.getRect(byKey('message-focused'));
      expect(list.contains(target.center), isTrue);
      expect(
        find.descendant(
          of: byKey('message-focused'),
          matching: find.text('Zeile 7'),
        ),
        findsOneWidget,
      );
      // Darunter steht die nächste, darüber die vorige Nachricht.
      expect(
        tester.getCenter(find.text('Zeile 8')).dy,
        greaterThan(target.center.dy),
      );
      expect(
        tester.getCenter(find.text('Zeile 6')).dy,
        lessThan(target.center.dy),
      );

      await tap(tester, 'to-end');
      expect(find.text('Genau das'), findsOneWidget);
      expect(byKey('message-focused'), findsNothing);
    });

    testWidgets('ohne Treffer steht das da', (tester) async {
      await pump(tester, coreWithChat());
      await tester.enterText(byKey('room-search'), 'xyz');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Nichts gefunden'), findsOneWidget);
    });
  });

  group('Zitat', () {
    testWidgets('antippen springt zum Original', (tester) async {
      await pump(tester, coreWithHistory());
      await tap(tester, 'room-$bertRoom');
      await tap(tester, 'quote');
      await settleJump(tester);
      expect(
        find.descendant(
          of: byKey('message-focused'),
          matching: find.text('Zeile 40'),
        ),
        findsOneWidget,
      );
      // Eine neue Nachricht verschiebt nichts, Senden springt ans Ende.
      final before = tester.getRect(byKey('message-focused'));
      await tester.enterText(byKey('message-input'), 'Danke');
      expect(tester.getRect(byKey('message-focused')), before);
      await tester.pump();
      await tap(tester, 'send-button');
      expect(find.text('Danke'), findsOneWidget);
    });

    testWidgets('fehlt das Original, steht das da', (tester) async {
      final core = coreWithHistory();
      core.older[bertRoom]!.removeWhere((m) => m.id == 'n40');
      await pump(tester, core);
      await tap(tester, 'room-$bertRoom');
      await tap(tester, 'quote');
      await settleJump(tester);
      expect(find.text('Nachricht nicht gefunden'), findsOneWidget);
    });
  });
}
