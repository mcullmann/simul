import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/settings/settings.dart';
import 'package:messenger/src/shortcuts/key_combo.dart';
import 'package:messenger/src/sound/sound_mixer.dart';

import 'support/fakes.dart';

const bertRoom = '!bert:matrix.test';

Future<TestApp> start(
  WidgetTester tester, {
  String? settings,
  bool call = false,
}) async {
  final app = await pumpApp(
    tester,
    core: FakeCore()..rooms = [room(bertRoom, 'Bert')],
    secrets: MemorySecretStore(value: savedAnna),
    settings: MemorySettingsStore(settings),
  );
  app.mixer.running = const [
    SoundApp('spiel', 'Rennspiel', volume: 0.8),
    SoundApp('musik', 'Musik', volume: 0.5),
  ];
  if (call) {
    await tester.tap(find.byKey(const Key('room-$bertRoom')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('call-button')));
    await tester.pumpAndSettle();
  }
  return app;
}

Future<void> tap(WidgetTester tester, String key) async {
  final target = find.byKey(Key(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester tester, List<LogicalKeyboardKey> keys) async {
  for (final key in keys) {
    await tester.sendKeyDownEvent(key);
  }
  for (final key in keys.reversed) {
    await tester.sendKeyUpEvent(key);
  }
  await tester.pumpAndSettle();
}

Future<void> openSettings(WidgetTester tester) async {
  await tap(tester, 'main-menu');
  await tap(tester, 'settings-button');
  await tap(tester, 'settings-calls');
}

/// Zieht den Regler einer Zeile ganz nach links.
Future<void> silence(WidgetTester tester, String key) async {
  await tester.drag(
    find.descendant(of: find.byKey(Key(key)), matching: find.byType(Slider)),
    const Offset(-600, 0),
  );
  await tester.pump();
}

void main() {
  test('Tasten überstehen Schreiben und Lesen', () {
    for (final text in ['ctrl+M', 'ctrl+alt+Up', 'F9', 'meta+NumAdd']) {
      expect(KeyCombo.parse(text).toString(), text);
    }
    for (final bad in ['M', 'shift+M', 'ctrl+Quatsch', 'foo+M', '', 7]) {
      expect(KeyCombo.parse(bad), isNull, reason: '$bad');
    }
    expect(
      const KeyCombo('Up', control: true, alt: true).label,
      'Strg+Alt+Pfeil hoch',
    );
  });

  test('Einstellungen zum Ton bleiben gespeichert, Unsinn wird verworfen', () {
    const settings = AppSettings(
      soundMixer: false,
      callVolume: 1.5,
      shortcuts: {QuickAction.appsLouder: KeyCombo('F9')},
    );
    final back = AppSettings.fromJson(
      jsonDecode(jsonEncode(settings.toJson())) as Map<String, dynamic>,
    );
    expect(back.soundMixer, isFalse);
    expect(back.callVolume, 1.5);
    expect(back.shortcuts, settings.shortcuts);

    final odd = AppSettings.fromJson({
      'callVolume': 40,
      'shortcuts': {'soundMixer': 'M', 'gibtsnicht': 'ctrl+M'},
    });
    expect(odd.callVolume, 1);
    expect(odd.shortcuts, isEmpty);
  });

  group('Mischer', () {
    testWidgets('regelt den Anruf und jedes Programm für sich', (tester) async {
      final app = await start(tester, call: true);
      await tap(tester, 'call-mixer');
      expect(find.text('Rennspiel'), findsOneWidget);
      expect(find.text('80 %'), findsOneWidget);

      await silence(tester, 'volume-spiel');
      expect(app.mixer.running.first.volume, 0);
      expect(app.mixer.running.last.volume, 0.5);
      expect(app.media.connections.single.volume, isNull);

      await silence(tester, 'volume-call');
      expect(app.media.connections.single.volume, 0);
      expect(jsonDecode(app.settings.value!)['callVolume'], 0);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('die gemerkte Lautstärke gilt im nächsten Anruf', (
      tester,
    ) async {
      final app = await start(
        tester,
        call: true,
        settings: '{"callVolume":0.4}',
      );
      expect(app.media.connections.single.volume, 0.4);
    });

    testWidgets('Strg+M öffnet und schließt ihn, das Menü öffnet ihn auch', (
      tester,
    ) async {
      await start(tester);
      const keys = [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyM];
      await press(tester, keys);
      expect(find.byKey(const Key('sound-dialog')), findsOneWidget);
      await press(tester, keys);
      expect(find.byKey(const Key('sound-dialog')), findsNothing);

      await tap(tester, 'main-menu');
      await tap(tester, 'mixer-button');
      expect(find.byKey(const Key('sound-dialog')), findsOneWidget);
    });

    testWidgets('ausgeschaltet sind Menü, Knopf und Tasten weg', (
      tester,
    ) async {
      final app = await start(
        tester,
        call: true,
        settings:
            '{"soundMixer":false,'
            '"shortcuts":{"soundMixer":"ctrl+M","appsLouder":"F9"}}',
      );
      expect(app.hotkeys.keys, isEmpty);
      expect(find.byKey(const Key('call-mixer')), findsNothing);
      await press(tester, [
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyM,
      ]);
      expect(find.byKey(const Key('sound-dialog')), findsNothing);
      await tap(tester, 'main-menu');
      expect(find.byKey(const Key('mixer-button')), findsNothing);
    });
  });

  group('Tasten in anderen Programmen', () {
    testWidgets('ändern Spiel und Anruf', (tester) async {
      final app = await start(
        tester,
        call: true,
        settings:
            '{"shortcuts":{"appsQuieter":"F8","callLouder":"F9",'
            '"soundMixer":"ctrl+M"}}',
      );
      // Nur die Lautstärke gilt überall, das Fenster nur in Simul.
      expect(app.hotkeys.keys.keys, {
        QuickAction.appsQuieter,
        QuickAction.callLouder,
      });

      app.hotkeys.press!(QuickAction.appsQuieter);
      app.hotkeys.press!(QuickAction.callLouder);
      await tester.pumpAndSettle();
      expect(app.mixer.running.first.volume, closeTo(0.7, 0.001));
      expect(app.mixer.running.last.volume, closeTo(0.4, 0.001));
      expect(app.media.connections.single.volume, closeTo(1.1, 0.001));
    });

    testWidgets('lassen sich in den Einstellungen festlegen und entfernen', (
      tester,
    ) async {
      final app = await start(tester);
      app.hotkeys.taken = {QuickAction.appsLouder};
      await openSettings(tester);
      await tap(tester, 'key-appsLouder');

      // Eine Schreibtaste allein geht nicht.
      await press(tester, [LogicalKeyboardKey.keyK]);
      expect(find.textContaining('zusammen mit Strg'), findsOneWidget);
      await press(tester, [
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.altLeft,
        LogicalKeyboardKey.arrowUp,
      ]);
      expect(find.text('Strg+Alt+Pfeil hoch'), findsOneWidget);
      expect(
        find.text('Diese Taste belegt schon ein anderes Programm.'),
        findsOneWidget,
      );
      expect(
        (jsonDecode(app.settings.value!)['shortcuts'] as Map)['appsLouder'],
        'ctrl+alt+Up',
      );

      await tap(tester, 'key-clear-appsLouder');
      expect(app.hotkeys.keys, isEmpty);
    });
  });

  group('Ton beim Teilen', () {
    Future<void> openShare(WidgetTester tester) async {
      await tap(tester, 'call-screen');
      await tester.tap(find.text('Bildschirm 1'));
      await tester.pumpAndSettle();
      await tap(tester, 'share-audio');
    }

    testWidgets('einzelne Programme lassen sich wählen und später ändern', (
      tester,
    ) async {
      final app = await start(tester, call: true);
      await openShare(tester);
      await tap(tester, 'sound-only');
      await tap(tester, 'sound-app-spiel');
      await tap(tester, 'call-screen-confirm');
      expect(
        app.media.connections.single.share!.sound,
        const SharedSound.only({'spiel'}),
      );

      await tap(tester, 'call-shared-sound');
      await tap(tester, 'sound-app-spiel');
      await tap(tester, 'sound-app-musik');
      expect(app.mixer.shared, const SharedSound.only({'musik'}));
    });

    testWidgets('ausgeschaltet bleibt ein einfacher Schalter', (tester) async {
      final app = await start(
        tester,
        call: true,
        settings: '{"chooseSharedSound":false}',
      );
      await openShare(tester);
      expect(find.byKey(const Key('sound-only')), findsNothing);
      await tap(tester, 'call-screen-confirm');
      expect(
        app.media.connections.single.share!.sound,
        const SharedSound.everything(),
      );
      expect(find.byKey(const Key('call-shared-sound')), findsNothing);
    });
  });
}
