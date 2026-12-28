import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/call/call_media.dart';
import 'package:messenger/src/call/ringer.dart';
import 'package:messenger/src/sound/sound_mixer.dart';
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

  group('Video', () {
    const bertCamera = FakeCallVideo(bertId);

    testWidgets('die Kamera lässt sich ein- und ausschalten', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      await startCall(tester, core);
      expect(find.byKey(const Key('call-stage')), findsNothing);

      await tester.tap(find.byKey(const Key('call-camera')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('call-stage')), findsOneWidget);
      expect(find.text('Du'), findsOneWidget);
      expect(find.byTooltip('Kamera ausschalten'), findsOneWidget);

      await tester.tap(find.byKey(const Key('call-camera')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('call-stage')), findsNothing);
    });

    testWidgets('ohne Kamera läuft der Anruf mit Hinweis weiter', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);
      app.media.connections.single.cameraWorks = false;

      await tester.tap(find.byKey(const Key('call-camera')));
      await tester.pumpAndSettle();
      expect(find.text('Die Kamera lässt sich nicht einschalten'), findsOne);
      expect(find.byKey(const Key('call-stage')), findsNothing);

      app.media.connections.single.cameraWorks = true;
      app.media.cameraAllowed = false;
      await tester.tap(find.byKey(const Key('call-camera')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('call-stage')), findsNothing);
      expect(core.leftCalls, isEmpty);
    });

    testWidgets('zu zweit ist der andere groß und man selbst klein', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);
      app.media.connections.single.show(bertCamera);
      await tester.tap(find.byKey(const Key('call-camera')));
      await tester.pumpAndSettle();

      final other = tester.getSize(find.byKey(const Key('call-video-$bertId')));
      final own = tester.getSize(find.byKey(Key('call-video-${anna.userId}')));
      expect(other.width, greaterThan(own.width * 3));
    });

    testWidgets('ein geteilter Bildschirm bekommt den meisten Platz', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);
      app.media.connections.single
        ..show(bertCamera)
        ..show(const FakeCallVideo(bertId, screen: true));
      await tester.pumpAndSettle();

      expect(find.text('Bert (Bildschirm)'), findsOneWidget);
      final screen = tester.getSize(
        find.byKey(const Key('call-video-$bertId-screen')),
      );
      final camera = tester.getSize(
        find.byKey(const Key('call-video-$bertId')),
      );
      expect(screen.width, greaterThan(camera.width * 2));
    });

    testWidgets('den Bildschirm teilt man erst nach der Auswahl', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);

      await tester.tap(find.byKey(const Key('call-screen')));
      await tester.pumpAndSettle();
      expect(find.text('Was möchtest du teilen?'), findsOneWidget);
      expect(find.byKey(const Key('share-hint')), findsOneWidget);
      expect(find.byKey(const Key('share-caution')), findsNothing);
      // Ohne Auswahl geht nichts hinaus.
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('call-screen-confirm')))
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('call-stage')), findsNothing);

      await tester.tap(find.byKey(const Key('call-screen')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('share-windows')));
      await tester.pumpAndSettle();
      expect(find.text('Bildschirm 1'), findsNothing);
      await tester.tap(find.text('Präsentation'));
      await tester.ensureVisible(find.byKey(const Key('share-quality-game')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('share-quality-game')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('share-audio')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('share-audio')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('call-screen-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Du (Bildschirm)'), findsOneWidget);
      final share = app.media.connections.single.share!;
      expect(share.sourceId, '77');
      expect(share.quality, ScreenQuality.game);
      expect(share.sound, const SharedSound.everything());

      await tester.tap(find.byKey(const Key('call-screen')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('call-stage')), findsNothing);
    });

    testWidgets('ohne Liste fragt das System, ohne Ton kein Schalter', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);
      app.media
        ..sources = const []
        ..canShareAudio = false;
      await tester.tap(find.byKey(const Key('call-screen')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('share-audio')), findsNothing);
      await tester.tap(find.byKey(const Key('call-screen-confirm')));
      await tester.pumpAndSettle();
      expect(app.media.connections.single.share!.sourceId, isNull);
    });

    testWidgets('ein Tipp macht ein Bild groß, noch einer wieder klein', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);
      app.media.connections.single
        ..show(bertCamera)
        ..show(const FakeCallVideo(bertId, screen: true));
      await tester.pumpAndSettle();
      final camera = find.byKey(const Key('call-video-$bertId'));
      final screen = find.byKey(const Key('call-video-$bertId-screen'));

      await tester.tap(camera);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(camera).width,
        greaterThan(tester.getSize(screen).width * 2),
      );
      await tester.tap(camera);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(screen).width,
        greaterThan(tester.getSize(camera).width * 2),
      );
    });

    testWidgets('am Handy fehlt der Knopf zum Teilen', (tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await openChat(tester, core);
      app.media.canShareScreen = false;
      await tester.tap(find.byKey(const Key('call-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('call-screen')), findsNothing);
    });

    testWidgets('groß anzeigen und zurück behält den angefangenen Text', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);
      await tester.enterText(find.byKey(const Key('message-input')), 'Moment');
      app.media.connections.single.show(bertCamera);
      await tester.pumpAndSettle();
      final small = tester.getSize(find.byKey(const Key('call-stage')));

      await tester.tap(find.byKey(const Key('call-stage-expand')));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const Key('call-stage'))).height,
        greaterThan(small.height * 2),
      );

      await tester.tap(find.byKey(const Key('call-stage-expand')));
      await tester.pumpAndSettle();
      expect(find.text('Moment'), findsOneWidget);
    });

    testWidgets('viele Bilder passen auch auf ein schmales Handy', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);
      for (var i = 0; i < 9; i++) {
        app.media.connections.single.show(FakeCallVideo('@gast$i:matrix.test'));
        await tester.pumpAndSettle();
      }

      // Überläufe meldet der Test von selbst als Fehler.
      expect(find.byKey(const Key('call-video-@gast8:matrix.test')), findsOne);
    });

    testWidgets('die gewählte Kamera gilt auch im nächsten Anruf', (
      tester,
    ) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);
      app.media.devices = const AudioDevices(
        cameras: [AudioDevice('cam1', 'Eingebaut'), AudioDevice('cam2', 'USB')],
      );
      await tester.tap(find.byKey(const Key('call-devices')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('video-input')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('USB').last);
      await tester.pumpAndSettle();
      expect(app.media.connections.single.cameras, ['cam2']);
      await tester.tap(find.byKey(const Key('audio-devices-close')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('call-hangup')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('call-button')));
      await tester.pumpAndSettle();
      expect(app.media.connections.last.cameras, ['cam2']);
    });
  });

  group('Zeichen im Anruf', () {
    Future<(FakeCore, TestApp)> talk(WidgetTester tester) async {
      final core = FakeCore()..rooms = [room(bertRoom, 'Bert')];
      final app = await startCall(tester, core);
      core.setCall(bertRoom, [anna.userId, bertId]);
      await tester.pumpAndSettle();
      return (core, app);
    }

    testWidgets('Hand heben und senken', (tester) async {
      final (core, _) = await talk(tester);
      await tester.tap(find.byKey(const Key('call-hand')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Hand senken'), findsOneWidget);
      // Die eigene Hand muss einem niemand melden.
      expect(find.textContaining('meldet sich'), findsNothing);
      await tester.tap(find.byKey(const Key('call-hand')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Hand heben'), findsOneWidget);

      core.signalError = 'kein Netz';
      await tester.tap(find.byKey(const Key('call-hand')));
      await tester.pumpAndSettle();
      expect(find.text('Das Melden hat nicht geklappt'), findsOneWidget);
    });

    testWidgets('meldet sich jemand, steht er auf der Redeliste', (
      tester,
    ) async {
      final (core, app) = await talk(tester);
      core.setCall(bertRoom, [anna.userId, bertId], hands: [bertId]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Bert meldet sich'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Bert meldet sich'), findsNothing);

      app.media.connections.single.peopleUpdates.add({
        bertId: const CallPerson(muted: true),
      });
      await tester.tap(find.byKey(const Key('call-people')));
      await tester.pumpAndSettle();
      expect(find.text('Im Anruf (2)'), findsOneWidget);
      expect(find.byKey(const Key('call-hand-place')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('call-person-$bertId')),
          matching: find.byTooltip('Mikrofon aus'),
        ),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(find.byKey(const Key('call-person-$bertId'))).dy,
        lessThan(
          tester.getTopLeft(find.byKey(Key('call-person-${anna.userId}'))).dy,
        ),
      );
    });

    testWidgets('Reaktionen erscheinen kurz bei allen', (tester) async {
      final (core, _) = await talk(tester);
      await tester.tap(find.byKey(const Key('call-react')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('call-react-👏')));
      core.callReactions.add(
        const CallReactionInfo(userId: bertId, emoji: '🎉'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Du'), findsOneWidget);
      expect(find.text('🎉'), findsNWidgets(2));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Du'), findsNothing);
    });

    testWidgets('wer spricht, ist umrandet, wer sich meldet, trägt die Hand', (
      tester,
    ) async {
      final (core, app) = await talk(tester);
      final connection = app.media.connections.single
        ..show(FakeCallVideo(bertId));
      connection.peopleUpdates.add({bertId: const CallPerson(speaking: true)});
      core.setCall(bertRoom, [anna.userId, bertId], hands: [bertId]);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('call-speaking-$bertId')), findsOneWidget);
      expect(find.byKey(const Key('call-video-hand-$bertId')), findsOneWidget);
    });

    testWidgets('auf dem Handy passt die Leiste in zwei Zeilen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await talk(tester);
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.byKey(const Key('call-mute'))).dy,
        greaterThan(tester.getTopLeft(find.byKey(const Key('call-hangup'))).dy),
      );
    });
  });
}
