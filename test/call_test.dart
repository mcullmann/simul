import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/call/call_media.dart';
import 'package:messenger/src/call/ringer.dart';
import 'package:messenger/src/core/messenger_core.dart';

import 'support/fakes.dart';

const bertRoom = '!bert:matrix.test';
const bertId = '@bert:matrix.test';

Future<TestApp> openChat(WidgetTester tester, FakeCore core) async {
  final app = await pumpApp(
    tester,
    core: core,
    secrets: MemorySecretStore(value: savedAnna),
  );
  await tester.tap(find.byKey(const Key('room-$bertRoom')));
  await tester.pumpAndSettle();
  return app;
}

Future<TestApp> startCall(WidgetTester tester, FakeCore core) async {
  final app = await openChat(tester, core);
  await tester.tap(find.byKey(const Key('call-button')));
  await tester.pumpAndSettle();
  return app;
}

const ring = IncomingCallInfo(
  roomId: bertRoom,
  roomName: 'Bert',
  callerId: bertId,
  callerName: 'Bert',
);

void main() {
  group('Anrufen', () {
    testWidgets('der Hörer im Chat verbindet und zeigt die Anrufleiste', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);

      expect(core.joinedCalls, [bertRoom]);
      final connection = app.media.connections.single;
      expect(connection.url, 'ws://127.0.0.1:7880');
      expect(connection.token, 'test-zugang');
      expect(connection.microphone, isTrue);
      expect(find.byKey(const Key('call-bar')), findsOneWidget);
      expect(find.text('Anruf mit Bert'), findsOneWidget);
    });

    testWidgets('ein angefangener Text bleibt beim Anrufen stehen', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      await openChat(tester, core);
      await tester.enterText(find.byKey(const Key('message-input')), 'Moment');

      await tester.tap(find.byKey(const Key('call-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('call-bar')), findsOneWidget);
      expect(find.text('Moment'), findsOneWidget);

      await tester.tap(find.byKey(const Key('call-hangup')));
      await tester.pumpAndSettle();
      expect(find.text('Moment'), findsOneWidget);
    });

    testWidgets('Auflegen beendet Verbindung und Teilnahme', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);

      await tester.tap(find.byKey(const Key('call-hangup')));
      await tester.pumpAndSettle();

      expect(app.media.connections.single.isClosed, isTrue);
      expect(core.leftCalls, [bertRoom]);
      expect(find.byKey(const Key('call-bar')), findsNothing);
    });

    testWidgets('Stumm schaltet das Mikrofon aus und wieder ein', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);
      final connection = app.media.connections.single;

      await tester.tap(find.byKey(const Key('call-mute')));
      await tester.pumpAndSettle();
      expect(connection.microphone, isFalse);
      expect(find.byTooltip('Mikrofon einschalten'), findsOneWidget);

      await tester.tap(find.byKey(const Key('call-mute')));
      await tester.pumpAndSettle();
      expect(connection.microphone, isTrue);
    });

    testWidgets('ohne Mikrofon kommt kein Anruf zustande', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await openChat(tester, core);
      app.media.microphoneAllowed = false;

      await tester.tap(find.byKey(const Key('call-button')));
      await tester.pumpAndSettle();

      expect(core.joinedCalls, isEmpty);
      expect(find.text('Ohne Mikrofon ist kein Anruf möglich'), findsOneWidget);
      expect(find.byKey(const Key('call-bar')), findsNothing);
    });

    testWidgets('ohne nutzbares Mikrofon hört man stumm mit', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await openChat(tester, core);
      app.media.microphoneWorks = false;

      await tester.tap(find.byKey(const Key('call-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('call-bar')), findsOneWidget);
      expect(find.byTooltip('Mikrofon einschalten'), findsOneWidget);
      expect(core.leftCalls, isEmpty);

      // Auch ein neuer Versuch scheitert, ohne dass der Anruf abbricht.
      await tester.tap(find.byKey(const Key('call-mute')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Mikrofon einschalten'), findsOneWidget);
      expect(find.text('Das Mikrofon lässt sich nicht einschalten'), findsOne);
    });

    testWidgets('ein Rechner ohne Tongerät bekommt eine klare Meldung', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await openChat(tester, core);
      app.media.connectError = 'Auf diesem Rechner gibt es kein Tongerät';

      await tester.tap(find.byKey(const Key('call-button')));
      await tester.pumpAndSettle();

      expect(find.text('Auf diesem Rechner gibt es kein Tongerät'), findsOne);
      expect(core.leftCalls, [bertRoom]);
      expect(find.byKey(const Key('call-bar')), findsNothing);
    });

    testWidgets('ein Fehler des Servers wird angezeigt', (tester) async {
      final core = FakeCore()
        ..rooms = [room(bertRoom, 'Bert')]
        ..callError = 'Dieser Server unterstützt keine Anrufe';
      await startCall(tester, core);

      expect(
        find.text('Dieser Server unterstützt keine Anrufe'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('call-bar')), findsNothing);
    });

    testWidgets('scheitert die Verbindung, wird die Teilnahme zurückgenommen', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await openChat(tester, core);
      app.media.failConnect = true;

      await tester.tap(find.byKey(const Key('call-button')));
      await tester.pumpAndSettle();

      expect(core.leftCalls, [bertRoom]);
      expect(find.text('Der Anruf konnte nicht verbunden werden'), findsOne);
      expect(find.byKey(const Key('call-bar')), findsNothing);
    });
  });

  group('Im Anruf', () {
    testWidgets('Schlüssel der anderen werden genau einmal gesetzt', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);
      final key = CallKeyInfo(
        identity: '$bertId:BERTGERAET',
        index: 0,
        key: Uint8List.fromList(List.filled(16, 2)),
      );

      core.setCall(bertRoom, [anna.userId, bertId], keys: [key]);
      await tester.pumpAndSettle();
      core.setCall(bertRoom, [anna.userId, bertId], keys: [key]);
      await tester.pumpAndSettle();

      expect(app.media.connections.single.keys, [('$bertId:BERTGERAET', 0)]);

      // Nach einem Wechsel meldet der Kern auch den eigenen neuen Schlüssel.
      final own = CallKeyInfo(
        identity: '${anna.userId}:ANNAGERAET',
        index: 1,
        key: Uint8List.fromList(List.filled(16, 3)),
      );
      core.setCall(bertRoom, [anna.userId, bertId], keys: [key, own]);
      await tester.pumpAndSettle();
      expect(app.media.connections.single.keys, [
        ('$bertId:BERTGERAET', 0),
        ('${anna.userId}:ANNAGERAET', 1),
      ]);
    });

    testWidgets('die Leiste zeigt, ob der andere schon da ist', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      await startCall(tester, core);
      expect(find.text('Es klingelt …'), findsOneWidget);

      core.setCall(bertRoom, [anna.userId, bertId]);
      await tester.pumpAndSettle();

      expect(find.text('Es klingelt …'), findsNothing);
      expect(find.byKey(const Key('call-duration')), findsOneWidget);
    });

    testWidgets('legt der andere auf, endet der Anruf', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);
      core.setCall(bertRoom, [anna.userId, bertId]);
      await tester.pumpAndSettle();

      core.setCall(bertRoom, [anna.userId]);
      await tester.pumpAndSettle();

      expect(app.media.connections.single.isClosed, isTrue);
      expect(core.leftCalls, [bertRoom]);
      expect(find.byKey(const Key('call-bar')), findsNothing);
    });

    testWidgets('bricht die Verbindung ab, endet der Anruf', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);

      app.media.connections.single.drop();
      await tester.pumpAndSettle();

      expect(core.leftCalls, [bertRoom]);
      expect(find.byKey(const Key('call-bar')), findsNothing);
    });

    testWidgets('die Leiste bleibt, wenn man den Chat verlässt', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      await startCall(tester, core);

      await tester.tap(find.byKey(const Key('chat-back')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('room-$bertRoom')), findsOneWidget);
      expect(find.byKey(const Key('call-bar')), findsOneWidget);
    });
  });

  group('Angerufen werden', () {
    testWidgets('Annehmen tritt dem Anruf bei', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert', call: true)];
      final app = await pumpApp(
        tester,
        core: core,
        secrets: MemorySecretStore(value: savedAnna),
      );

      core.incomingCalls.add(ring);
      await tester.pumpAndSettle();
      expect(find.text('Bert ruft an'), findsOneWidget);

      await tester.tap(find.byKey(const Key('call-accept')));
      await tester.pumpAndSettle();

      expect(find.text('Bert ruft an'), findsNothing);
      expect(core.joinedCalls, [bertRoom]);
      expect(app.media.connections, hasLength(1));
      expect(find.byKey(const Key('call-bar')), findsOneWidget);
    });

    testWidgets('Ablehnen tritt nicht bei', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert', call: true)];
      await pumpApp(
        tester,
        core: core,
        secrets: MemorySecretStore(value: savedAnna),
      );
      core.incomingCalls.add(ring);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('call-decline')));
      await tester.pumpAndSettle();

      expect(find.text('Bert ruft an'), findsNothing);
      expect(core.joinedCalls, isEmpty);
    });

    testWidgets('legt der Anrufer vorher auf, hört es auf zu klingeln', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert', call: true)];
      await pumpApp(
        tester,
        core: core,
        secrets: MemorySecretStore(value: savedAnna),
      );
      core.incomingCalls.add(ring);
      await tester.pumpAndSettle();
      expect(find.text('Bert ruft an'), findsOneWidget);

      core.setRooms([room(bertRoom, 'Bert')]);
      await tester.pumpAndSettle();

      expect(find.text('Bert ruft an'), findsNothing);
    });

    testWidgets('das System meldet den Anruf', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert', call: true)];
      final app = await pumpApp(
        tester,
        core: core,
        secrets: MemorySecretStore(value: savedAnna),
      );

      core.incomingCalls.add(ring);
      await tester.pumpAndSettle();

      expect(app.notifier.shown, [(bertRoom, 'Bert', 'Eingehender Anruf')]);
    });
  });

  group('Laufender Anruf im Raum', () {
    testWidgets('Chatliste und Chat zeigen ihn an', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert', call: true)];
      await openChat(tester, core);

      expect(find.byKey(const Key('room-call-$bertRoom')), findsOneWidget);
      expect(find.byTooltip('Anruf beitreten'), findsOneWidget);
    });

    testWidgets('ohne Anruf heißt der Knopf Anrufen', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      await openChat(tester, core);

      expect(find.byKey(const Key('room-call-$bertRoom')), findsNothing);
      expect(find.byTooltip('Anrufen'), findsOneWidget);
    });
  });

  group('Töne', () {
    Future<TestApp> beingCalled(
      WidgetTester tester,
      FakeCore core, {
      MemorySettingsStore? settings,
    }) async {
      final app = await pumpApp(
        tester,
        core: core,
        secrets: MemorySecretStore(value: savedAnna),
        settings: settings,
      );
      core.incomingCalls.add(ring);
      await tester.pumpAndSettle();
      return app;
    }

    testWidgets('beim Angerufenen klingelt es bis zum Annehmen', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert', call: true)];
      final app = await beingCalled(tester, core);
      expect(app.ringer.playing, CallTone.ringtone);

      core.setCall(bertRoom, [bertId, anna.userId]);
      await tester.tap(find.byKey(const Key('call-accept')));
      await tester.pumpAndSettle();

      expect(app.ringer.playing, isNull);
    });

    testWidgets('Ablehnen beendet das Klingeln', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert', call: true)];
      final app = await beingCalled(tester, core);

      await tester.tap(find.byKey(const Key('call-decline')));
      await tester.pumpAndSettle();

      expect(app.ringer.playing, isNull);
    });

    testWidgets('abgeschaltet bleibt es still', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert', call: true)];
      final app = await beingCalled(
        tester,
        core,
        settings: MemorySettingsStore('{"ringtone":false}'),
      );

      expect(find.text('Bert ruft an'), findsOneWidget);
      expect(app.ringer.playing, isNull);
    });

    testWidgets('auf einem anderen eigenen Gerät angenommen: es hört auf', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert', call: true)];
      final app = await beingCalled(tester, core);

      core.setCall(bertRoom, [bertId, anna.userId]);
      await tester.pumpAndSettle();

      expect(find.text('Bert ruft an'), findsNothing);
      expect(app.ringer.playing, isNull);
      expect(core.joinedCalls, isEmpty);
    });

    testWidgets('der Anrufer hört das Freizeichen, bis jemand kommt', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);
      expect(app.ringer.playing, CallTone.ringback);

      core.setCall(bertRoom, [anna.userId, bertId]);
      await tester.pumpAndSettle();

      expect(app.ringer.playing, isNull);
    });

    testWidgets('Auflegen beendet das Freizeichen', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);

      await tester.tap(find.byKey(const Key('call-hangup')));
      await tester.pumpAndSettle();

      expect(app.ringer.playing, isNull);
    });

    testWidgets('geht niemand ran, sagt die Leiste das', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);

      await tester.pump(const Duration(seconds: 31));

      expect(app.ringer.playing, isNull);
      expect(find.text('Keine Antwort'), findsOneWidget);
      // Eine weitere Meldung des Kerns lässt es nicht wieder klingeln.
      core.setCall(bertRoom, [anna.userId]);
      await tester.pumpAndSettle();
      expect(app.ringer.playing, isNull);
    });

    test('die Töne sind gültige WAV-Dateien ohne Übersteuern', () {
      for (final tone in CallTone.values) {
        final data = ByteData.sublistView(callToneWav(tone));
        expect(String.fromCharCodes(callToneWav(tone).take(4)), 'RIFF');
        expect(data.getUint32(4, Endian.little), data.lengthInBytes - 8);
        expect(data.getUint32(40, Endian.little), data.lengthInBytes - 44);
        var peak = 0;
        for (var i = 44; i < data.lengthInBytes; i += 2) {
          final value = data.getInt16(i, Endian.little).abs();
          if (value > peak) peak = value;
        }
        expect(peak, inInclusiveRange(3000, 32000));
        // Anfang und Ende sind still, damit die Schleife nicht knackt.
        expect(data.getInt16(44, Endian.little), 0);
        expect(
          data.getInt16(data.lengthInBytes - 2, Endian.little).abs(),
          lessThan(200),
        );
      }
    });
  });

  group('Mikrofon und Lautsprecher', () {
    const devices = AudioDevices(
      inputs: [
        AudioDevice('mic1', 'Eingebaut'),
        AudioDevice('mic2', 'Headset'),
      ],
      outputs: [AudioDevice('out1', 'Boxen'), AudioDevice('out2', 'Kopfhörer')],
    );

    Future<void> choose(WidgetTester tester, String key, String label) async {
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    testWidgets('im Anruf wechselt die Wahl sofort und wird gemerkt', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);
      app.media.devices = devices;

      await tester.tap(find.byKey(const Key('call-devices')));
      await tester.pumpAndSettle();
      await choose(tester, 'audio-input', 'Headset');
      await choose(tester, 'audio-output', 'Kopfhörer');

      final connection = app.media.connections.single;
      expect(connection.microphones, ['mic2']);
      expect(connection.speakers, ['out2']);
      expect(app.settings.value, contains('"microphone":"mic2"'));

      await choose(tester, 'audio-input', 'Wie im System');
      expect(connection.microphones, ['mic2', null]);
      expect(app.settings.value, isNot(contains('"microphone"')));
    });

    testWidgets('der nächste Anruf benutzt die gemerkten Geräte', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await pumpApp(
        tester,
        core: core,
        secrets: MemorySecretStore(value: savedAnna),
        settings: MemorySettingsStore('{"microphone":"mic2","speaker":"out2"}'),
      );
      await tester.tap(find.byKey(const Key('room-$bertRoom')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('call-button')));
      await tester.pumpAndSettle();

      final connection = app.media.connections.single;
      expect(connection.microphones, ['mic2']);
      expect(connection.speakers, ['out2']);
      expect(connection.microphone, isTrue);
    });

    testWidgets('gibt es nichts auszuwählen, steht das da', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      await startCall(tester, core);

      await tester.tap(find.byKey(const Key('call-devices')));
      await tester.pumpAndSettle();

      expect(
        find.text('Auf diesem Gerät gibt es nichts auszuwählen.'),
        findsOneWidget,
      );
    });
  });
}
