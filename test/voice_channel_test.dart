import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/call/call_controller.dart';
import 'package:messenger/src/call/call_media.dart';
import 'package:messenger/src/call/ringer.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/shortcuts/key_combo.dart';

import 'support/fakes.dart';

const bertRoom = '!bert:matrix.test';
const runde = '!runde:matrix.test';
const allgemein = '!allgemein:matrix.test';
const zocken = '!zocken:matrix.test';
const pause = '!pause:matrix.test';
const bertId = '@bert:matrix.test';
const caraId = '@cara:matrix.test';
const bert = CallerInfo(userId: bertId, name: 'Bert');
const cara = CallerInfo(userId: caraId, name: 'Cara');

FakeCore gaming({List<CallerInfo> callers = const [], bool manage = false}) =>
    FakeCore()
      ..rooms = [
        room(bertRoom, 'Bert'),
        room(allgemein, 'Allgemein', direct: false),
        room(zocken, 'Zocken', direct: false, voice: true),
        room(pause, 'Pause', direct: false, voice: true),
      ]
      ..communities = [
        community(
          runde,
          'Spielrunde',
          manage: manage,
          rooms: [allgemein, zocken, pause],
        ),
      ]
      ..channels[runde] = [
        channelGroup(runde, null, [
          channel(allgemein, 'Allgemein'),
          channel(zocken, 'Zocken', voice: true, callers: callers),
          channel(pause, 'Pause', voice: true),
        ], manage: manage),
      ];

Finder byKey(String key) => find.byKey(Key(key));

Future<void> tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(byKey(key));
  await tester.tap(byKey(key));
  await tester.pumpAndSettle();
}

Future<TestApp> open(
  WidgetTester tester,
  FakeCore core, {
  Size size = const Size(1200, 800),
  Map<String, Object?> settings = const {},
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  final app = await pumpApp(
    tester,
    core: core,
    secrets: MemorySecretStore(value: savedAnna),
    settings: MemorySettingsStore(jsonEncode(settings)),
  );
  await tap(tester, 'community-$runde');
  return app;
}

/// Setzt Anna in den Kanal „Zocken“, wo schon Bert sitzt.
Future<(TestApp, FakeCallConnection)> enter(
  WidgetTester tester, {
  Size size = const Size(1200, 800),
  Map<String, Object?> settings = const {},
}) async {
  final core = gaming(callers: [bert]);
  final app = await open(tester, core, size: size, settings: settings);
  await tap(tester, 'channel-$zocken');
  core.setCall(zocken, [bertId, anna.userId]);
  await tester.pumpAndSettle();
  return (app, app.media.connections.single);
}

const f8 = {
  'shortcuts': {'talk': 'F8'},
  'pushToTalk': true,
};

void main() {
  testWidgets('unter dem Kanal steht, wer darin sitzt', (tester) async {
    final app = await open(tester, gaming(callers: [bert, cara]));
    expect(byKey('voice-person-$bertId'), findsOneWidget);
    expect(byKey('voice-person-$caraId'), findsOneWidget);
    // Nur Ansehen verbindet nicht.
    expect(app.core.joinedCalls, isEmpty);
  });

  testWidgets('ein Klick setzt einen hinein, ohne Klingeln', (tester) async {
    final app = await open(tester, gaming());
    await tap(tester, 'channel-$zocken');

    expect(app.core.joinedCalls, [zocken]);
    expect(app.media.connections.single.microphone, isTrue);
    expect(app.ringer.playing, isNull);
    expect(app.ringer.cues, [CallCue.joined]);
    // Breit steht alles unter der Liste, nicht noch einmal oben.
    expect(byKey('voice-panel'), findsOneWidget);
    expect(byKey('call-bar'), findsNothing);
    expect(find.text('Zocken · Spielrunde'), findsOneWidget);
    expect(byKey('voice-person-${anna.userId}'), findsOneWidget);
  });

  testWidgets('man bleibt sitzen, wenn alle anderen gehen', (tester) async {
    final (app, connection) = await enter(tester);
    app.ringer.cues.clear();

    app.core.setCall(zocken, [anna.userId, bertId, caraId]);
    await tester.pumpAndSettle();
    app.core.setCall(zocken, [anna.userId]);
    await tester.pumpAndSettle();

    expect(app.ringer.cues, [CallCue.joined, CallCue.left]);
    expect(connection.isClosed, isFalse);
    expect(byKey('voice-panel'), findsOneWidget);
    expect(app.ringer.playing, isNull);

    await tap(tester, 'call-hangup');
    expect(connection.isClosed, isTrue);
    expect(app.core.leftCalls, [zocken]);
    expect(byKey('voice-panel'), findsNothing);
    expect(byKey('voice-join'), findsOneWidget);
  });

  testWidgets('ein Klick auf einen anderen Kanal wechselt', (tester) async {
    final (app, connection) = await enter(tester);
    await tap(tester, 'channel-$pause');
    expect(connection.isClosed, isTrue);
    expect(app.core.leftCalls, [zocken]);
    expect(app.core.joinedCalls, [zocken, pause]);
    expect(find.text('Pause · Spielrunde'), findsOneWidget);
  });

  testWidgets('ein Textkanal lässt einen im Sprachkanal', (tester) async {
    final (app, connection) = await enter(tester);
    await tap(tester, 'channel-$allgemein');
    expect(connection.isClosed, isFalse);
    expect(byKey('voice-panel'), findsOneWidget);
    await tap(tester, 'voice-panel-open');
    expect(byKey('call-stage'), findsOneWidget);
    expect(app.core.joinedCalls, [zocken]);
  });

  testWidgets('aus einem Anruf reißt einen kein Klick heraus', (tester) async {
    final app = await open(tester, gaming());
    await tap(tester, 'community-home');
    await tap(tester, 'room-$bertRoom');
    await tap(tester, 'call-button');
    await tap(tester, 'community-$runde');
    await tap(tester, 'channel-$zocken');
    expect(app.core.joinedCalls, [bertRoom]);
    expect(app.media.connections.single.isClosed, isFalse);
    expect(find.text('Du bist schon in einem Anruf'), findsOneWidget);
  });

  testWidgets('im Sprachkanal klingelt ein Anruf und lässt sich annehmen', (
    tester,
  ) async {
    final (app, connection) = await enter(tester);
    app.core.incomingCalls.add(
      const IncomingCallInfo(
        roomId: bertRoom,
        roomName: 'Bert',
        callerId: bertId,
        callerName: 'Bert',
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'call-accept');
    expect(connection.isClosed, isTrue);
    expect(app.core.joinedCalls, [zocken, bertRoom]);
  });

  testWidgets('wer spricht, bekommt einen Ring, wer stumm ist, ein Zeichen', (
    tester,
  ) async {
    final (_, connection) = await enter(tester);
    connection.peopleUpdates.add({
      bertId: const CallPerson(speaking: true),
      anna.userId: const CallPerson(),
    });
    await tester.pumpAndSettle();
    expect(byKey('voice-speaking-$bertId'), findsOneWidget);
    expect(byKey('call-speaking-$bertId'), findsOneWidget);

    connection.peopleUpdates.add({bertId: const CallPerson(muted: true)});
    await tester.pumpAndSettle();
    expect(byKey('voice-speaking-$bertId'), findsNothing);
    expect(
      find.descendant(
        of: byKey('voice-person-$bertId'),
        matching: find.byIcon(Icons.mic_off),
      ),
      findsOneWidget,
    );
  });

  testWidgets('wer streamt, trägt LIVE und steht groß in der Ansicht', (
    tester,
  ) async {
    final (_, connection) = await enter(tester);
    connection.show(const FakeCallVideo(bertId, screen: true));
    await tester.pumpAndSettle();
    expect(find.text('LIVE'), findsOneWidget);
    expect(
      tester.getSize(byKey('call-video-$bertId-screen')).width,
      greaterThan(tester.getSize(byKey('call-video-avatar-$bertId')).width * 2),
    );

    await tap(tester, 'call-stage-expand');
    expect(tester.getSize(byKey('call-stage')).width, 1200);
    await tap(tester, 'call-stage-expand');
    expect(tester.getSize(byKey('call-stage')).width, lessThan(1200));
  });

  testWidgets('taub heißt nichts hören und nicht gehört werden', (
    tester,
  ) async {
    final (app, connection) = await enter(tester);
    await tap(tester, 'call-deafen');
    expect(connection.volume, 0);
    expect(connection.microphone, isFalse);
    // Verstellen macht den Ton nicht heimlich wieder an.
    app.hotkeys.press?.call(QuickAction.callLouder);
    await tester.pumpAndSettle();
    expect(connection.volume, 0);

    await tap(tester, 'call-deafen');
    expect(connection.volume, greaterThan(0));
    expect(connection.microphone, isTrue);
  });

  testWidgets('nach dem Taubsein bleibt stumm, wer stumm war', (tester) async {
    final (_, connection) = await enter(tester);
    await tap(tester, 'call-mute');
    await tap(tester, 'call-deafen');
    await tap(tester, 'call-deafen');
    expect(connection.microphone, isFalse);
    // Das Mikrofon antippen hebt dagegen beides auf.
    await tap(tester, 'call-deafen');
    await tap(tester, 'call-mute');
    expect(connection.microphone, isTrue);
    expect(connection.volume, greaterThan(0));
  });

  testWidgets('jeder lässt sich einzeln leiser stellen', (tester) async {
    final (app, connection) = await enter(tester);
    await tap(tester, 'voice-person-$bertId');
    await tester.drag(find.byType(Slider), const Offset(-600, 0));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(connection.personVolumes, {bertId: 0});
    expect(jsonDecode(app.settings.value!)['personVolumes'], {bertId: 0});

    await tap(tester, 'person-volume-reset');
    expect(connection.personVolumes, {bertId: 1});
    expect(jsonDecode(app.settings.value!)['personVolumes'], isNull);
  });

  testWidgets('gemerkte Lautstärken gelten beim nächsten Mal', (tester) async {
    final (_, connection) = await enter(
      tester,
      settings: {
        'personVolumes': {bertId: 0.4, caraId: 9},
      },
    );
    expect(connection.personVolumes, {bertId: 0.4});
  });

  group('Sprechtaste', () {
    testWidgets('das Mikrofon ist nur offen, solange sie gehalten wird', (
      tester,
    ) async {
      final (app, connection) = await enter(tester, settings: f8);
      expect(connection.microphone, isNot(isTrue));
      expect(find.text('Zum Sprechen F8 halten'), findsOneWidget);

      app.hotkeys.press!(QuickAction.talk);
      await tester.pump();
      expect(connection.microphone, isTrue);
      // Gedrückt halten wiederholt den Druck.
      app.hotkeys.press!(QuickAction.talk);
      app.hotkeys.release!(QuickAction.talk);
      await tester.pump();
      expect(connection.microphone, isTrue, reason: 'die letzte Silbe');
      await tester.pump(talkTail);
      await tester.pump();
      expect(connection.microphone, isFalse);
    });

    testWidgets('stumm bleibt stumm, auch mit gedrückter Taste', (
      tester,
    ) async {
      final (app, connection) = await enter(tester, settings: f8);
      await tap(tester, 'call-mute');
      app.hotkeys.press!(QuickAction.talk);
      await tester.pumpAndSettle();
      expect(connection.microphone, isNot(isTrue));
      app.hotkeys.release!(QuickAction.talk);
      await tester.pumpAndSettle(talkTail);
    });

    testWidgets('sie wirkt auch in Simul selbst', (tester) async {
      final (_, connection) = await enter(tester, settings: f8);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.f8);
      await tester.pump();
      expect(connection.microphone, isTrue);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.f8);
      await tester.pump(talkTail);
      await tester.pump();
      expect(connection.microphone, isFalse);
    });

    testWidgets('ohne festgelegte Taste steht das da', (tester) async {
      await enter(tester, settings: {'pushToTalk': true});
      expect(
        find.text('Keine Sprechtaste festgelegt, niemand hört dich.'),
        findsOneWidget,
      );
    });

    testWidgets('einschalten schließt das offene Mikrofon sofort', (
      tester,
    ) async {
      final (_, connection) = await enter(tester);
      expect(connection.microphone, isTrue);
      await tap(tester, 'voice-settings');
      await tap(tester, 'push-to-talk');
      expect(connection.microphone, isFalse);
      expect(byKey('key-talk'), findsOneWidget);
      await tap(tester, 'push-to-talk');
      expect(connection.microphone, isTrue);
    });
  });

  testWidgets('eine Taste schaltet stumm, gehalten nur einmal', (tester) async {
    final (app, connection) = await enter(
      tester,
      settings: {
        'shortcuts': {'mute': 'F9'},
      },
    );
    app.hotkeys.press!(QuickAction.mute);
    app.hotkeys.press!(QuickAction.mute);
    await tester.pumpAndSettle();
    expect(connection.microphone, isFalse);
    app.hotkeys.release!(QuickAction.mute);
    app.hotkeys.press!(QuickAction.mute);
    await tester.pumpAndSettle();
    expect(connection.microphone, isTrue);
  });

  testWidgets('kurze Töne lassen sich abschalten', (tester) async {
    final (app, _) = await enter(tester, settings: {'callCues': false});
    await tap(tester, 'call-mute');
    expect(app.ringer.cues, isEmpty);
  });

  testWidgets('schmal steht die Leiste oben', (tester) async {
    await enter(tester, size: const Size(390, 844));
    expect(byKey('voice-panel'), findsNothing);
    expect(byKey('call-bar'), findsOneWidget);
    expect(find.text('Sprachkanal Zocken'), findsOneWidget);
    expect(byKey('call-deafen'), findsOneWidget);
    expect(byKey('call-stage'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('auflegen während des Verbindens lässt nichts offen', (
    tester,
  ) async {
    final app = await open(tester, gaming());
    final gate = app.media.gate = Completer<void>();
    await tap(tester, 'channel-$zocken');
    await tap(tester, 'call-hangup');
    gate.complete();
    await tester.pumpAndSettle();
    expect(app.media.connections.single.isClosed, isTrue);
    expect(app.media.connections.single.microphone, isNull);
    expect(byKey('voice-panel'), findsNothing);
  });

  testWidgets('wer darf, legt einen Sprachkanal an', (tester) async {
    final app = await open(tester, gaming(manage: true));
    await tap(tester, 'community-menu');
    await tap(tester, 'voice-add');
    await tester.enterText(byKey('dialog-input'), 'Turnier');
    await tap(tester, 'dialog-submit');
    expect(find.text('Turnier'), findsOneWidget);
    // Anlegen allein öffnet kein Mikrofon.
    expect(app.core.joinedCalls, isEmpty);
  });

  test('jeder kurze Ton ist eine eigene WAV-Datei', () {
    final all = {for (final c in CallCue.values) c: callCueWav(c)};
    for (final wav in all.values) {
      expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
      expect(wav.length, lessThan(40000));
    }
    expect(all[CallCue.joined], isNot(all[CallCue.left]));
  });
}
