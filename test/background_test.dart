import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/background/app_window.dart';
import 'package:messenger/src/call/ringer.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/lock/device_unlock.dart';

import 'support/fakes.dart';

const chat = '!chat:matrix.test';

const call = IncomingCallInfo(
  roomId: chat,
  roomName: 'Bert',
  callerId: '@bert:matrix.test',
  callerName: 'Bert',
);

Future<void> tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<TestApp> start(
  WidgetTester tester,
  FakeWindow window, {
  Map<String, Object?> settings = const {},
  FakeUnlock? unlock,
  bool hidden = false,
}) async {
  addTearDown(
    () => tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    ),
  );
  final app = await pumpApp(
    tester,
    core: FakeCore()..rooms = [room(chat, 'Bert', call: true)],
    secrets: MemorySecretStore(value: savedAnna),
    settings: MemorySettingsStore(jsonEncode(settings)),
    window: window,
    unlock: unlock,
    startedHidden: hidden,
  );
  await tester.pumpAndSettle();
  return app;
}

/// Schließt das Fenster. Flutter zeichnet danach nur noch, wenn es muss.
void hide(WidgetTester tester, FakeWindow window) {
  tester.binding
    ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
    ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  window.close();
}

void main() {
  testWidgets('sagt beim ersten Schließen, dass Simul weiterläuft', (
    tester,
  ) async {
    final window = FakeWindow();
    final app = await start(tester, window);
    expect(window.keepRunning, isTrue);

    hide(tester, window);
    await tester.idle();
    expect(app.notifier.shown.single.$2, 'Simul läuft weiter');

    window.close();
    await tester.idle();
    expect(app.notifier.shown, hasLength(1));

    app.notifier.onOpen!('');
    expect(window.shown, 1);
  });

  testWidgets('ohne Fenster klingelt es', (tester) async {
    final window = FakeWindow();
    final app = await start(tester, window);
    hide(tester, window);
    expect(tester.binding.framesEnabled, isFalse);

    app.core.incomingCalls.add(call);
    await tester.idle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    // Das Bild je Sekunde baut den Anruf auf.
    await tester.binding.delayed(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump();

    expect(app.ringer.playing, CallTone.ringtone);
    expect(app.notifier.shown, contains((chat, 'Bert', 'Eingehender Anruf')));
  });

  testWidgets('mit dem Rechner gestartet fragt niemand nach der Sperre', (
    tester,
  ) async {
    final unlock = FakeUnlock();
    await start(
      tester,
      FakeWindow(),
      settings: {'lockAfter': 0},
      unlock: unlock,
      hidden: true,
    );
    expect(unlock.asked, 0);

    // Erst wenn das Fenster erscheint.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(unlock.asked, 1);
  });

  testWidgets('hinter der Sperre bleibt der Anrufer ungenannt', (tester) async {
    final app = await start(
      tester,
      FakeWindow(),
      settings: {'lockAfter': 0},
      unlock: FakeUnlock()..answer = Unlock.refused,
    );
    app.core.incomingCalls.add(call);
    await tester.pump();
    expect(app.notifier.shown.single, (chat, 'Simul', 'Eingehender Anruf'));
  });

  testWidgets('ausgeschaltet schließt das Fenster Simul ganz', (tester) async {
    final window = FakeWindow();
    await start(tester, window, settings: {'keepRunning': false});
    expect(window.keepRunning, isFalse);

    await tap(tester, 'main-menu');
    await tap(tester, 'settings-button');
    await tap(tester, 'settings-devices');
    await tap(tester, 'keep-running-switch');
    expect(window.keepRunning, isTrue);
  });

  testWidgets('trägt sich für den Start mit dem Rechner ein', (tester) async {
    final window = FakeWindow();
    await start(tester, window);
    await tap(tester, 'main-menu');
    await tap(tester, 'settings-button');
    await tap(tester, 'settings-devices');
    await tap(tester, 'autostart-switch');
    expect(window.onStart, isTrue);

    window.works = false;
    await tap(tester, 'autostart-switch');
    expect(window.onStart, isTrue);
    expect(find.text('Das hat nicht geklappt'), findsOneWidget);
  });

  testWidgets('beendet sich über das Menü', (tester) async {
    final window = FakeWindow();
    await start(tester, window);
    await tap(tester, 'main-menu');
    await tap(tester, 'quit-button');
    expect(window.quits, 1);
  });

  testWidgets('auf dem Handy gibt es davon nichts', (tester) async {
    await start(tester, FakeWindow(supported: false));
    await tap(tester, 'main-menu');
    expect(find.byKey(const Key('quit-button')), findsNothing);
    await tap(tester, 'settings-button');
    await tap(tester, 'settings-devices');
    expect(find.byKey(const Key('keep-running-switch')), findsNothing);
  });

  group('unter Android', () {
    FakeWindow phone() =>
        FakeWindow(canAutostart: false, onPhone: true)..limited = true;

    testWidgets('lässt sich das Stromsparen ausnehmen', (tester) async {
      final window = phone();
      await start(tester, window);
      await tap(tester, 'main-menu');
      expect(find.byKey(const Key('quit-button')), findsNothing);
      await tap(tester, 'settings-button');
      await tap(tester, 'settings-devices');
      expect(find.text('Verbunden bleiben'), findsOneWidget);
      expect(find.byKey(const Key('autostart-switch')), findsNothing);

      await tap(tester, 'allow-battery');
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('allow-battery')), findsNothing);
    });

    testWidgets('weiß der Dienst von laufenden Anrufen', (tester) async {
      final window = phone();
      await start(tester, window);
      await tap(tester, 'room-$chat');
      await tap(tester, 'call-button');
      expect(window.inCall, isTrue);
      await tap(tester, 'call-hangup');
      expect(window.inCall, isFalse);
    });

    testWidgets('öffnet eine angetippte Meldung den Chat', (tester) async {
      final window = phone();
      await start(tester, window);
      window.openRoom(chat);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('message-input')), findsOneWidget);
    });
  });

  test('der Eintrag für Linux verträgt jeden Pfad', () {
    expect(
      linuxAutostartEntry(r'/opt/Mein "Simul"/100%/$x'),
      contains(r'Exec="/opt/Mein \\"Simul\\"/100%%/\\$x" --hidden'),
    );
    expect(
      linuxAutostartFile({'HOME': '/home/anna'}).path,
      '/home/anna/.config/autostart/app.simul.client.desktop',
    );
    expect(
      linuxAutostartFile({'HOME': '/home/anna', 'XDG_CONFIG_HOME': '/cfg'})
          .path,
      '/cfg/autostart/app.simul.client.desktop',
    );
  });
}
