import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';

import 'support/fakes.dart';

const team = '!team:matrix.test';
final thread = threadChat(team, r'$1');

FakeCore teamCore() {
  final root = message('1', 'Wer bringt was mit?', threadReplies: 1);
  final answer = message('2', 'Salat', threadRoot: r'$1');
  return FakeCore()
    ..rooms = [room(team, 'Team', direct: false)]
    ..messages[team] = [root, answer, message('3', 'Nebenbei')]
    ..messages[thread] = [root, answer];
}

Future<void> open(WidgetTester tester, FakeCore core) async {
  await pumpApp(
    tester,
    core: core,
    secrets: MemorySecretStore(value: savedAnna),
  );
  await tap(tester, 'room-$team');
}

Future<void> tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Antworten stehen im Chat als Zeile und führen hinein', (
    tester,
  ) async {
    final core = teamCore();
    await open(tester, core);
    expect(find.textContaining('in Unterhaltung: Salat'), findsOneWidget);
    expect(find.text('1 Antwort'), findsOneWidget);
    await tap(tester, 'thread-line-2');

    expect(find.text('Unterhaltung'), findsOneWidget);
    expect(find.text('in Team'), findsOneWidget);
    expect(find.text('Nebenbei'), findsNothing);
    expect(find.text('1 Antwort'), findsNothing);
    await tester.enterText(find.byKey(const Key('message-input')), 'Brot');
    await tester.pump();
    await tap(tester, 'send-button');
    expect(core.messages[thread]!.last.body, 'Brot');
    expect(core.messages[team]!.length, 3);

    // Besprechungen und Anrufe gehören zum Chat, nicht in die Unterhaltung.
    expect(find.byKey(const Key('chat-menu')), findsNothing);
    await tap(tester, 'attach-button');
    expect(find.byKey(const Key('attach-poll')), findsOneWidget);
    expect(find.byKey(const Key('attach-meeting')), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await tap(tester, 'chat-back');
    expect(find.text('Nebenbei'), findsOneWidget);
  });

  testWidgets('weiterleiten aus der Unterhaltung warnt vor Klartext', (
    tester,
  ) async {
    final core = teamCore()
      ..rooms = [
        room(team, 'Team', direct: false),
        room('!offen:m', 'Offen', direct: false, encrypted: false),
      ];
    await open(tester, core);
    await tap(tester, 'thread-line-2');
    await tester.tap(find.text('Salat'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tap(tester, 'action-forward');
    await tap(tester, 'forward-!offen:m');
    expect(find.textContaining('Nicht verschlüsselt'), findsOneWidget);
  });

  testWidgets('aus jeder Nachricht wird eine Unterhaltung', (tester) async {
    final core = teamCore()
      ..messages[threadChat(team, r'$3')] = [message('3', 'Nebenbei')];
    await open(tester, core);
    await tester.tap(find.text('Nebenbei'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tap(tester, 'action-thread');
    expect(find.text('Unterhaltung'), findsOneWidget);
    await tester.tap(find.text('Nebenbei'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('action-thread')), findsNothing);
  });

  testWidgets('später senden: vormerken, verwerfen, abschicken', (
    tester,
  ) async {
    var time = DateTime(2026, 12, 29, 18);
    final core = teamCore();
    await pumpApp(
      tester,
      core: core,
      secrets: MemorySecretStore(value: savedAnna),
      clock: () => time,
    );
    await tap(tester, 'room-$team');
    Future<void> later(String text) async {
      final input = find.byKey(const Key('message-input'));
      await tester.tap(input);
      await tester.enterText(input, text);
      await tester.pump();
      await tap(tester, 'attach-button');
      await tap(tester, 'attach-later');
    }

    await tap(tester, 'attach-button');
    await tap(tester, 'attach-later');
    expect(find.text('Schreib zuerst den Text'), findsOneWidget);
    // Der Hinweis liegt kurz über dem Eingabefeld.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await later('Guten Morgen');
    await tap(tester, 'later-submit');
    expect(find.textContaining('30. Dezember, 08:00 Uhr'), findsOneWidget);
    await later('Bis gleich');
    await tap(tester, 'later-hour');
    expect(find.text('2 Nachrichten warten'), findsOneWidget);
    expect(core.messages[team]!.length, 3);

    time = DateTime(2026, 12, 29, 19);
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(core.messages[team]!.last.body, 'Bis gleich');

    await tap(tester, 'scheduled-bar');
    await tap(tester, 'scheduled-remove-0');
    expect(core.scheduled, isEmpty);
    expect(find.text('Nichts mehr'), findsOneWidget);
  });

  testWidgets('Dateien: suchen und zur Nachricht springen', (tester) async {
    SharedFileInfo file(String id, String name, MessageKind kind) =>
        SharedFileInfo(
          eventId: '\$$id',
          kind: kind,
          sender: '@bert:matrix.test',
          senderName: 'Bert',
          timestampMs: BigInt.from(1766300000000),
          attachment: AttachmentInfo(
            name: name,
            size: BigInt.from(2048),
            waveform: Uint8List(0),
          ),
        );
    final core = teamCore()
      ..files = [
        file('3', 'Einkauf.txt', MessageKind.file),
        file('1', 'Foto.png', MessageKind.image),
      ];
    await open(tester, core);
    await tap(tester, 'chat-menu');
    await tap(tester, 'room-files');
    expect(find.text('Foto.png'), findsOneWidget);
    expect(find.textContaining('Bert · '), findsNWidgets(2));
    await tester.enterText(find.byKey(const Key('files-search')), 'EINK');
    await tester.pumpAndSettle();
    expect(find.text('Foto.png'), findsNothing);
    await tap(tester, r'file-$3');
    expect(find.byKey(const Key('message-focused')), findsOneWidget);
  });
}
