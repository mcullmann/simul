import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/file_service.dart';
import 'package:messenger/src/core/messenger_core.dart';

import 'support/fakes.dart';

const bertRoom = '!bert:matrix.test';
const vereinRoom = '!verein:matrix.test';

Future<TestApp> openChat(
  WidgetTester tester,
  FakeCore core, {
  String roomId = bertRoom,
}) async {
  final app = await pumpApp(
    tester,
    core: core,
    secrets: MemorySecretStore(value: savedAnna),
  );
  await tester.tap(find.byKey(Key('room-$roomId')));
  await tester.pumpAndSettle();
  return app;
}

Future<void> openMenu(WidgetTester tester, String messageId) async {
  await tester.longPress(find.byKey(Key('bubble-$messageId')));
  await tester.pumpAndSettle();
}

HintInfo hint(String roomId, String room, String sender, String? body) =>
    HintInfo(
      roomId: roomId,
      roomName: room,
      senderName: sender,
      body: body,
      isInvite: false,
    );

void main() {
  group('Antworten', () {
    testWidgets('eine Antwort zitiert die Nachricht', (tester) async {
      final core = FakeCore()
        ..rooms = [room(bertRoom, 'Bert')]
        ..messages[bertRoom] = [message('1', 'Kommst du morgen?')];
      await openChat(tester, core);

      await openMenu(tester, '1');
      await tester.tap(find.byKey(const Key('action-reply')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reply-bar')), findsOneWidget);
      expect(find.text('Antwort an Bert'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('message-input')), 'Ja!');
      await tester.pump();
      await tester.tap(find.byKey(const Key('send-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('reply-bar')), findsNothing);
      final sent = core.messages[bertRoom]!.last;
      expect(sent.body, 'Ja!');
      expect(sent.replyTo!.eventId, r'$1');
      expect(
        find.descendant(
          of: find.byKey(const Key('quote')),
          matching: find.text('Kommst du morgen?'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('eine begonnene Antwort lässt sich verwerfen', (tester) async {
      final core = FakeCore()
        ..rooms = [room(bertRoom, 'Bert')]
        ..messages[bertRoom] = [message('1', 'Kommst du morgen?')];
      await openChat(tester, core);
      await openMenu(tester, '1');
      await tester.tap(find.byKey(const Key('action-reply')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('reply-cancel')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('message-input')), 'Hm');
      await tester.pump();
      await tester.tap(find.byKey(const Key('send-button')));
      await tester.pumpAndSettle();

      expect(core.messages[bertRoom]!.last.replyTo, isNull);
    });

    testWidgets('auch die rechte Maustaste öffnet das Menü', (tester) async {
      final core = FakeCore()
        ..rooms = [room(bertRoom, 'Bert')]
        ..messages[bertRoom] = [message('1', 'Hallo')];
      await openChat(tester, core);

      await tester.tap(
        find.byKey(const Key('bubble-1')),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('action-reply')), findsOneWidget);
    });

    testWidgets('noch nicht gesendete Nachrichten haben kein Menü', (
      tester,
    ) async {
      final core = FakeCore()
        ..rooms = [room(bertRoom, 'Bert')]
        ..messages[bertRoom] = [
          message('1', 'Unterwegs', own: true, state: SendState.sending),
        ];
      await openChat(tester, core);

      await openMenu(tester, '1');

      expect(find.byKey(const Key('action-reply')), findsNothing);
    });
  });

  group('Reaktionen', () {
    testWidgets('eine Reaktion lässt sich setzen und zurücknehmen', (
      tester,
    ) async {
      final core = FakeCore()
        ..rooms = [room(bertRoom, 'Bert')]
        ..messages[bertRoom] = [message('1', 'Geschafft!')];
      await openChat(tester, core);

      await openMenu(tester, '1');
      await tester.tap(find.byKey(const Key('quick-👍')));
      await tester.pumpAndSettle();

      expect(core.messages[bertRoom]!.single.reactions.single.mine, isTrue);
      expect(find.byKey(const Key('reaction-1-👍')), findsOneWidget);

      await tester.tap(find.byKey(const Key('reaction-1-👍')));
      await tester.pumpAndSettle();

      expect(core.messages[bertRoom]!.single.reactions, isEmpty);
      expect(find.byKey(const Key('reaction-1-👍')), findsNothing);
    });

    testWidgets('nach einer Reaktion öffnet sich das Menü erneut', (
      tester,
    ) async {
      final core = FakeCore()
        ..rooms = [room(bertRoom, 'Bert')]
        ..messages[bertRoom] = [message('1', 'Geschafft!')];
      await openChat(tester, core);
      await openMenu(tester, '1');
      await tester.tap(find.byKey(const Key('quick-👍')));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Geschafft!'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('action-reply')), findsOneWidget);
    });

    testWidgets('fremde Reaktionen zeigen ihre Anzahl', (tester) async {
      final core = FakeCore()
        ..rooms = [room(bertRoom, 'Bert')]
        ..messages[bertRoom] = [
          message(
            '1',
            'Geschafft!',
            reactions: [
              ReactionInfo(
                key: '🎉',
                count: BigInt.from(3),
                mine: false,
                senders: const [],
              ),
            ],
          ),
        ];
      await openChat(tester, core);

      expect(
        find.descendant(
          of: find.byKey(const Key('reaction-1-🎉')),
          matching: find.text('3'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('reaction-1-🎉')));
      await tester.pumpAndSettle();

      final reaction = core.messages[bertRoom]!.single.reactions.single;
      expect(reaction.count, BigInt.from(4));
      expect(reaction.mine, isTrue);
    });
  });

  group('Bilder und Dateien', () {
    final photo = AttachmentInfo(
      name: 'urlaub.png',
      mime: 'image/png',
      size: BigInt.from(2048),
      width: 800,
      height: 600,
      waveform: Uint8List(0),
    );
    final pdf = AttachmentInfo(
      name: 'vertrag.pdf',
      mime: 'application/pdf',
      size: BigInt.from(3 * 1024 * 1024),
      waveform: Uint8List(0),
    );

    testWidgets('ein Bild wird als Vorschau geladen und groß geöffnet', (
      tester,
    ) async {
      final core = FakeCore()
        ..rooms = [room(bertRoom, 'Bert')]
        ..messages[bertRoom] = [
          message(
            '1',
            'urlaub.png',
            kind: MessageKind.image,
            attachment: photo,
          ),
        ];
      await openChat(tester, core);

      expect(core.loaded, [(r'$1', true)]);
      expect(find.byKey(const Key('image-1')), findsOneWidget);
      // Der Dateiname ist keine Bildunterschrift.
      expect(find.text('urlaub.png'), findsNothing);

      await tester.tap(find.byKey(const Key('image-1')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('viewer-image')), findsOneWidget);
      expect(core.loaded, contains((r'$1', false)));

      await tester.tap(find.byKey(const Key('viewer-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('viewer-image')), findsNothing);
    });

    testWidgets('eine Bildunterschrift steht unter dem Bild', (tester) async {
      final core = FakeCore()
        ..rooms = [room(bertRoom, 'Bert')]
        ..messages[bertRoom] = [
          message('1', 'Am Strand', kind: MessageKind.image, attachment: photo),
        ];
      await openChat(tester, core);

      expect(find.text('Am Strand'), findsOneWidget);
    });

    testWidgets('eine Datei zeigt Name und Größe und lässt sich speichern', (
      tester,
    ) async {
      final core = FakeCore()
        ..rooms = [room(bertRoom, 'Bert')]
        ..messages[bertRoom] = [
          message('1', 'vertrag.pdf', kind: MessageKind.file, attachment: pdf),
        ];
      final app = await openChat(tester, core);
      app.files.saveTarget = '/tmp/ziel/vertrag.pdf';

      expect(find.text('vertrag.pdf'), findsOneWidget);
      expect(find.text('3,0 MB'), findsOneWidget);
      // Dateien werden erst auf Wunsch geladen.
      expect(core.loaded, isEmpty);

      await tester.tap(find.byKey(const Key('save-1')));
      await tester.pumpAndSettle();

      expect(app.files.suggested, ['vertrag.pdf']);
      expect(core.saved, [(r'$1', '/tmp/ziel/vertrag.pdf')]);
      expect(find.textContaining('Gespeichert'), findsOneWidget);
    });

    testWidgets('bricht der Nutzer das Speichern ab, passiert nichts', (
      tester,
    ) async {
      final core = FakeCore()
        ..rooms = [room(bertRoom, 'Bert')]
        ..messages[bertRoom] = [
          message('1', 'vertrag.pdf', kind: MessageKind.file, attachment: pdf),
        ];
      final app = await openChat(tester, core);
      app.files.saveTarget = null;

      await tester.tap(find.byKey(const Key('save-1')));
      await tester.pumpAndSettle();

      expect(core.saved, isEmpty);
    });

    testWidgets('gewählte Dateien werden gesendet, Bilder mit Maßen', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await openChat(tester, core);
      app.files.toPick = const [
        PickedFile(path: '/tmp/foto.png', width: 640, height: 480),
        PickedFile(path: '/tmp/notiz.txt'),
      ];

      await tester.tap(find.byKey(const Key('attach-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('attach-file')));
      await tester.pumpAndSettle();

      expect(core.sentFiles, [
        (bertRoom, '/tmp/foto.png', 640, 480),
        (bertRoom, '/tmp/notiz.txt', null, null),
      ]);
      expect(find.textContaining('wird gesendet'), findsNothing);
    });

    testWidgets('lässt sich eine Datei nicht senden, steht da warum', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await openChat(tester, core);
      app.files.toPick = const [PickedFile(path: '/tmp/kaputt.bin')];

      await tester.tap(find.byKey(const Key('attach-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('attach-file')));
      await tester.pumpAndSettle();

      expect(core.sentFiles, isEmpty);
      expect(find.text('Die Datei lässt sich nicht lesen'), findsOneWidget);
    });
  });

  group('Gruppen', () {
    testWidgets('der Name steht nur am Anfang eines Blocks', (tester) async {
      final core = FakeCore()
        ..rooms = [room(vereinRoom, 'Verein', direct: false)]
        ..messages[vereinRoom] = [
          message('1', 'Erste', sender: 'Bert'),
          message('2', 'Zweite', sender: 'Bert', minute: 1),
          message('3', 'Dritte', sender: 'Carla', minute: 2),
        ];
      await openChat(tester, core, roomId: vereinRoom);

      expect(find.text('Bert'), findsOneWidget);
      expect(find.text('Carla'), findsOneWidget);
    });
  });

  group('Chatliste', () {
    testWidgets('die Suche filtert nach Namen', (tester) async {
      final core = FakeCore()
        ..rooms = [
          room(bertRoom, 'Bert'),
          room(vereinRoom, 'Verein', direct: false),
        ];
      await pumpApp(
        tester,
        core: core,
        secrets: MemorySecretStore(value: savedAnna),
      );

      await tester.enterText(find.byKey(const Key('room-search')), 'ver');
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('room-$vereinRoom')), findsOneWidget);
      expect(find.byKey(const Key('room-$bertRoom')), findsNothing);

      await tester.enterText(find.byKey(const Key('room-search')), 'xyz');
      await tester.pumpAndSettle();
      expect(find.text('Nichts gefunden'), findsOneWidget);
    });
  });

  group('Benachrichtigungen', () {
    Future<TestApp> start(WidgetTester tester) => pumpApp(
      tester,
      core: FakeCore()
        ..rooms = [
          room(bertRoom, 'Bert'),
          room(vereinRoom, 'Verein', direct: false),
        ],
      secrets: MemorySecretStore(value: savedAnna),
    );

    testWidgets('eine neue Nachricht wird mit Text gemeldet', (tester) async {
      final app = await start(tester);

      app.core.hints.add(hint(bertRoom, 'Bert', 'Bert', 'Bist du da?'));
      app.core.hints.add(hint(vereinRoom, 'Verein', 'Carla', 'Training!'));
      app.core.hints.add(hint(bertRoom, 'Bert', 'Bert', null));
      await tester.pumpAndSettle();

      expect(app.notifier.shown, [
        (bertRoom, 'Bert', 'Bist du da?'),
        (vereinRoom, 'Verein', 'Carla: Training!'),
        (bertRoom, 'Bert', 'Neue Nachricht'),
      ]);
    });

    testWidgets('der offene Chat meldet nichts', (tester) async {
      final app = await start(tester);
      await tester.tap(find.byKey(const Key('room-$bertRoom')));
      await tester.pumpAndSettle();

      app.core.hints.add(hint(bertRoom, 'Bert', 'Bert', 'Bist du da?'));
      app.core.hints.add(hint(vereinRoom, 'Verein', 'Carla', 'Training!'));
      await tester.pumpAndSettle();

      expect(app.notifier.shown, [(vereinRoom, 'Verein', 'Carla: Training!')]);
    });

    testWidgets('ein Tipp auf die Benachrichtigung öffnet den Chat', (
      tester,
    ) async {
      final app = await start(tester);
      app.core.messages[bertRoom] = [message('1', 'Bist du da?')];
      app.core.hints.add(hint(bertRoom, 'Bert', 'Bert', 'Bist du da?'));
      await tester.pumpAndSettle();

      app.notifier.onOpen!(bertRoom);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('message-input')), findsOneWidget);
      expect(find.text('Bist du da?'), findsOneWidget);
    });

    testWidgets('ausgeschaltet wird nichts gemeldet', (tester) async {
      final app = await pumpApp(
        tester,
        core: FakeCore()..rooms = [room(bertRoom, 'Bert')],
        secrets: MemorySecretStore(value: savedAnna),
        settings: MemorySettingsStore('{"notifications":false}'),
      );

      app.core.hints.add(hint(bertRoom, 'Bert', 'Bert', 'Bist du da?'));
      await tester.pumpAndSettle();

      expect(app.notifier.shown, isEmpty);
    });

    testWidgets('ohne Anmeldung wird nichts gemeldet', (tester) async {
      final app = await pumpApp(tester);

      app.core.hints.add(hint(bertRoom, 'Bert', 'Bert', 'Bist du da?'));
      await tester.pumpAndSettle();

      expect(app.notifier.shown, isEmpty);
    });
  });
}
