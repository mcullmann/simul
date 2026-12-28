import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/voice/voice_audio.dart';

import 'support/fakes.dart';

const bertRoom = '!bert:matrix.test';
const vereinRoom = '!verein:matrix.test';

MessageInfo voice(String id, {int seconds = 10}) => message(
  id,
  '',
  kind: MessageKind.voice,
  attachment: AttachmentInfo(
    name: 'Sprachnachricht.ogg',
    mime: 'audio/ogg',
    size: BigInt.from(4000),
    durationMs: BigInt.from(seconds * 1000),
    waveform: Uint8List.fromList(const [10, 80, 30, 100, 5]),
  ),
);

Finder key(String value) => find.byKey(Key(value));

Future<TestApp> openChat(WidgetTester tester, FakeCore core) async {
  final app = await pumpApp(
    tester,
    core: core,
    secrets: MemorySecretStore(value: savedAnna),
  );
  await tester.tap(key('room-$bertRoom'));
  await tester.pumpAndSettle();
  return app;
}

FakeCore coreWith(List<MessageInfo> messages) => FakeCore()
  ..rooms = [room(bertRoom, 'Bert'), room(vereinRoom, 'Verein')]
  ..messages[bertRoom] = messages
  ..messages[vereinRoom] = [];

/// Nimmt wirklich kurz auf: Die Dauer misst eine echte Uhr.
Future<FakeVoiceRecorder> record(WidgetTester tester, TestApp app) async {
  await tester.tap(key('record-button'));
  await tester.pumpAndSettle();
  final recorder = app.voice.recorders.last;
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 550)),
  );
  recorder.levels.add(0.2);
  recorder.levels.add(0.9);
  await tester.pumpAndSettle();
  return recorder;
}

void main() {
  test('der Verlauf wird gekürzt und behält laute Stellen', () {
    expect(waveformOf(const []), isEmpty);
    expect(waveformOf(const [0, 0.5, 1]), [0, 50, 100]);
    final long = [...List.filled(999, 0.1), 1.0];
    final short = waveformOf(long);
    expect(short, hasLength(100));
    expect(short.first, 10);
    expect(short.last, 100);
  });

  test('Dezibel werden zu Werten von 0 bis 1', () {
    expect(levelFromDecibel(double.negativeInfinity), 0);
    expect(levelFromDecibel(-160), 0);
    expect(levelFromDecibel(-25), 0.5);
    expect(levelFromDecibel(0), 1);
  });

  group('Aufnehmen', () {
    testWidgets('das Mikrofon steht nur bei leerem Feld da', (tester) async {
      await openChat(tester, coreWith([]));
      expect(key('record-button'), findsOneWidget);
      expect(key('send-button'), findsNothing);

      await tester.enterText(key('message-input'), 'Hallo');
      await tester.pumpAndSettle();
      expect(key('record-button'), findsNothing);
      expect(key('send-button'), findsOneWidget);
    });

    testWidgets('eine Aufnahme wird gesendet und danach gelöscht', (
      tester,
    ) async {
      final app = await openChat(tester, coreWith([]));
      final recorder = await record(tester, app);
      expect(key('recording-time'), findsOneWidget);
      expect(key('message-input'), findsNothing);

      await tester.tap(key('send-button'));
      await tester.pumpAndSettle();

      expect(app.core.sentVoices.single.$1, bertRoom);
      expect(app.core.sentVoices.single.$3, [20, 90]);
      expect(recorder.discarded, ['/tmp/aufnahme.ogg']);
      expect(recorder.disposed, isTrue);
      expect(key('message-input'), findsOneWidget);
    });

    testWidgets('sie kann eine Antwort sein', (tester) async {
      final app = await openChat(tester, coreWith([message('1', 'Und?')]));
      await tester.longPress(key('bubble-1'));
      await tester.pumpAndSettle();
      await tester.tap(key('action-reply'));
      await tester.pumpAndSettle();

      await record(tester, app);
      await tester.tap(key('send-button'));
      await tester.pumpAndSettle();

      expect(app.core.sentVoices.single.$4, r'$1');
      expect(key('reply-bar'), findsNothing);
    });

    testWidgets('Verwerfen sendet nichts und gibt das Mikrofon frei', (
      tester,
    ) async {
      final app = await openChat(tester, coreWith([]));
      final recorder = await record(tester, app);

      await tester.tap(key('recording-cancel'));
      await tester.pumpAndSettle();

      expect(app.core.sentVoices, isEmpty);
      expect(recorder.disposed, isTrue);
      expect(key('record-button'), findsOneWidget);
    });

    testWidgets('den Chat zu wechseln verwirft die Aufnahme', (tester) async {
      final app = await openChat(tester, coreWith([]));
      final recorder = await record(tester, app);

      await tester.tap(
        key('chat-back').evaluate().isEmpty
            ? key('room-$vereinRoom')
            : key('chat-back'),
      );
      await tester.pumpAndSettle();

      expect(app.core.sentVoices, isEmpty);
      expect(recorder.disposed, isTrue);
    });

    testWidgets('eine versehentliche Berührung sendet nichts', (tester) async {
      final app = await openChat(tester, coreWith([]));
      await tester.tap(key('record-button'));
      await tester.pumpAndSettle();
      await tester.tap(key('send-button'));
      await tester.pumpAndSettle();

      expect(app.core.sentVoices, isEmpty);
      expect(find.text('Die Aufnahme war zu kurz'), findsOneWidget);
      expect(app.voice.recorders.single.disposed, isTrue);
    });

    testWidgets('ohne Mikrofon erscheint ein Hinweis', (tester) async {
      final app = await openChat(tester, coreWith([]));
      app.voice.error = 'Kein Mikrofon gefunden';
      await tester.tap(key('record-button'));
      await tester.pumpAndSettle();

      expect(find.text('Kein Mikrofon gefunden'), findsOneWidget);
      expect(key('message-input'), findsOneWidget);
      expect(app.voice.recorders.single.disposed, isTrue);
    });

    testWidgets('scheitert das Senden, bleibt keine Datei liegen', (
      tester,
    ) async {
      final core = coreWith([])..voiceError = 'Server nicht erreichbar';
      final app = await openChat(tester, core);
      final recorder = await record(tester, app);
      await tester.tap(key('send-button'));
      await tester.pumpAndSettle();

      expect(find.text('Server nicht erreichbar'), findsOneWidget);
      expect(recorder.discarded, hasLength(1));
      expect(key('record-button'), findsOneWidget);
    });
  });

  group('Abspielen', () {
    testWidgets('Abspielen, anhalten, Tempo und Ende', (tester) async {
      final app = await openChat(tester, coreWith([voice('1')]));
      expect(find.text('0:10'), findsOneWidget);

      await tester.tap(key('voice-play-1'));
      await tester.pumpAndSettle();
      final player = app.voice.players.single;
      expect(app.core.loaded.last, (r'$1', false));
      expect(player.playing, isTrue);

      player.positions.add(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('0:04'), findsOneWidget);

      await tester.tap(key('voice-speed-1'));
      await tester.pumpAndSettle();
      expect(player.speed, 1.5);
      expect(find.text('1,5×'), findsOneWidget);

      await tester.tap(key('voice-play-1'));
      await tester.pumpAndSettle();
      expect(player.playing, isFalse);
      await tester.tap(key('voice-play-1'));
      await tester.pumpAndSettle();
      expect(player.playing, isTrue);
      expect(app.voice.players, hasLength(1));

      player.ends.add(null);
      await tester.pumpAndSettle();
      expect(player.disposed, isTrue);
      expect(find.text('0:10'), findsOneWidget);
    });

    testWidgets('ein Tipp in den Verlauf springt dorthin', (tester) async {
      final app = await openChat(tester, coreWith([voice('1')]));
      await tester.tap(key('voice-wave-1'));
      await tester.pumpAndSettle();

      final player = app.voice.players.single;
      expect(player.playing, isTrue);
      expect(player.seeks.single.inMilliseconds, closeTo(5000, 200));
    });

    testWidgets('eine zweite Nachricht beendet die erste', (tester) async {
      final app = await openChat(tester, coreWith([voice('1'), voice('2')]));
      await tester.tap(key('voice-play-1'));
      await tester.pumpAndSettle();
      await tester.tap(key('voice-play-2'));
      await tester.pumpAndSettle();

      expect(app.voice.players[0].disposed, isTrue);
      expect(app.voice.players[1].playing, isTrue);
    });

    testWidgets('eine Aufnahme hält die Wiedergabe an', (tester) async {
      final app = await openChat(tester, coreWith([voice('1')]));
      await tester.tap(key('voice-play-1'));
      await tester.pumpAndSettle();
      await tester.tap(key('record-button'));
      await tester.pumpAndSettle();

      expect(app.voice.players.single.playing, isFalse);
    });

    testWidgets('ein unbekanntes Format führt zu einem Hinweis', (
      tester,
    ) async {
      final app = await openChat(tester, coreWith([voice('1')]));
      app.voice.error = 'Geht nicht';
      await tester.tap(key('voice-play-1'));
      await tester.pumpAndSettle();

      expect(find.text('Geht nicht'), findsOneWidget);
      expect(app.voice.players.single.disposed, isTrue);
      expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    });
  });
}
