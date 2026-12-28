import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/app/app.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/devices/clipboard_sync.dart';

import 'support/fakes.dart';

const on = '{"shareClipboard":true,"autoClipboard":true}';

Finder key(String value) => find.byKey(Key(value));

Future<TestApp> start(
  WidgetTester tester,
  FakeClipboard clipboard, {
  String settings = on,
  FakeCore? core,
}) => pumpApp(
  tester,
  core: core,
  secrets: MemorySecretStore(value: savedAnna),
  settings: MemorySettingsStore(settings),
  clipboard: clipboard,
);

/// Lässt Simul nachsehen, ob etwas kopiert wurde.
Future<void> look(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

Future<void> arrive(WidgetTester tester, TestApp app, String text) async {
  app.core.clipboardItems.add(
    ClipboardItemInfo(deviceName: 'Laptop', text: text),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

void main() {
  testWidgets('am Rechner geht jeder neu kopierte Text hinaus', (tester) async {
    final clipboard = FakeClipboard();
    final app = await start(tester, clipboard);
    await look(tester);
    // Was beim Start schon dalag, bleibt hier.
    expect(app.core.sharedClipboards, isEmpty);
    expect(clipboard.reads, 0);

    clipboard.copy('eins');
    await look(tester);
    clipboard.copy('zwei');
    await look(tester);
    await look(tester);
    expect(app.core.sharedClipboards, ['eins', 'zwei']);
    expect(find.textContaining('Zwischenablage'), findsNothing);
  });

  testWidgets('ohne den Schalter geht nichts von selbst', (tester) async {
    for (final settings in [
      '{"shareClipboard":true}',
      '{"autoClipboard":true}',
    ]) {
      final clipboard = FakeClipboard();
      final app = await start(tester, clipboard, settings: settings);
      clipboard.copy('eins');
      await look(tester);
      expect(app.core.sharedClipboards, isEmpty);
      expect(clipboard.reads, 0);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('Vertrauliches, Leeres und der Sicherheitsschlüssel bleiben da', (
    tester,
  ) async {
    final clipboard = FakeClipboard();
    final app = await start(tester, clipboard);
    clipboard.copy('hunter2', secret: true);
    await look(tester);
    clipboard.copy(null);
    await look(tester);
    clipboard.copy('EsTx ${List.filled(11, 'abcd').join(' ')}\n');
    await look(tester);
    expect(app.core.sharedClipboards, isEmpty);

    clipboard.copy('harmlos');
    await look(tester);
    expect(app.core.sharedClipboards, ['harmlos']);
  });

  test('erkennt den Sicherheitsschlüssel', () {
    final groups = ['EsTx', ...List.filled(11, 'abcd')];
    expect(isRecoveryKey(groups.join(' ')), isTrue);
    expect(isRecoveryKey(groups.join()), isTrue);
    expect(isRecoveryKey(groups.take(11).join(' ')), isFalse);
    expect(isRecoveryKey('Es war einmal ein ganz normaler Satz'), isFalse);
  });

  testWidgets('Übernommenes geht nicht zurück', (tester) async {
    final clipboard = FakeClipboard();
    final app = await start(tester, clipboard);
    await arrive(tester, app, 'vom Laptop');
    expect(clipboard.text, 'vom Laptop');
    await look(tester);
    // Auch nicht, wenn das System ihn noch einmal als neu meldet.
    clipboard.copy('vom Laptop');
    await look(tester);
    expect(app.core.sharedClipboards, isEmpty);
  });

  testWidgets('Privates aus Simul bleibt auf dem Gerät', (tester) async {
    for (final onPhone in [false, true]) {
      final clipboard = FakeClipboard(onPhone: onPhone);
      final app = await start(tester, clipboard);
      final before = clipboard.reads;
      final sent = app.core.sharedClipboards.length;
      final sync = ProviderScope.containerOf(
        tester.element(find.byType(MessengerApp)),
      ).read(clipboardSyncProvider);
      final done = sync.copyPrivate('Mein Krisenplan');
      await tester.pump();
      expect(await done, isTrue);
      expect(clipboard.text, 'Mein Krisenplan');
      await look(tester);
      expect(clipboard.reads, before);
      expect(app.core.sharedClipboards, hasLength(sent));
      expect(app.settings.value, isNot(contains('Krisenplan')));

      clipboard.busy = true;
      final failed = sync.copyPrivate('Noch etwas');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(await failed, isFalse);
      expect(clipboard.text, 'Mein Krisenplan');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('kommt der eigene Text auf Umwegen wieder, ist Schluss', (
    tester,
  ) async {
    final clipboard = FakeClipboard();
    final app = await start(tester, clipboard);
    clipboard.copy('eins');
    await look(tester);
    clipboard.copy('eins');
    await look(tester);
    expect(app.core.sharedClipboards, ['eins']);
  });

  testWidgets('eben Kopiertes geht hinaus, bevor es ersetzt wird', (
    tester,
  ) async {
    final clipboard = FakeClipboard();
    final app = await start(tester, clipboard);
    clipboard.copy('von hier');
    await arrive(tester, app, 'vom Laptop');
    expect(app.core.sharedClipboards, ['von hier']);
    expect(clipboard.text, 'vom Laptop');
  });

  testWidgets('ist die Zwischenablage belegt, klappt es später', (
    tester,
  ) async {
    final clipboard = FakeClipboard();
    final app = await start(tester, clipboard);
    clipboard.copy('eins');
    clipboard.busy = true;
    await look(tester);
    expect(app.core.sharedClipboards, isEmpty);
    clipboard.busy = false;
    await look(tester);
    expect(app.core.sharedClipboards, ['eins']);
  });

  testWidgets('derselbe Fehler steht am Rechner nur einmal da', (tester) async {
    final clipboard = FakeClipboard();
    await start(
      tester,
      clipboard,
      core: FakeCore()..clipboardError = 'Nicht bestätigt',
    );
    const text = 'Zwischenablage nicht gesendet: Nicht bestätigt';
    clipboard.copy('eins');
    await look(tester);
    expect(find.text(text), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text(text), findsNothing);
    clipboard.copy('zwei');
    await look(tester);
    expect(find.text(text), findsNothing);
  });

  group('am Handy', () {
    testWidgets('geht beim Öffnen hinaus, was vorher kopiert wurde', (
      tester,
    ) async {
      final clipboard = FakeClipboard(onPhone: true, count: 7);
      final app = await start(
        tester,
        clipboard,
        settings:
            '{"shareClipboard":true,"autoClipboard":true,"clipboardSeen":6}',
      );
      await look(tester);
      expect(app.core.sharedClipboards, ['von vorher']);
      expect(find.text('Zwischenablage übertragen an Laptop'), findsOneWidget);
      expect(app.settings.value, contains('"clipboardSeen":7'));
      expect(app.settings.value, isNot(contains('von vorher')));
    });

    testWidgets('geht Altes nach einem Neustart nicht noch einmal hinaus', (
      tester,
    ) async {
      final clipboard = FakeClipboard(onPhone: true, count: 7);
      final app = await start(
        tester,
        clipboard,
        settings:
            '{"shareClipboard":true,"autoClipboard":true,"clipboardSeen":7}',
      );
      await look(tester);
      expect(clipboard.reads, 0);
      expect(app.core.sharedClipboards, isEmpty);
    });

    testWidgets('liest Simul nur, während es vorne ist', (tester) async {
      final clipboard = FakeClipboard(onPhone: true);
      final app = await start(tester, clipboard);
      final binding = tester.binding;
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        binding.handleAppLifecycleStateChanged(state);
      }
      clipboard.copy('in einer anderen App kopiert');
      await look(tester);
      expect(app.core.sharedClipboards, isEmpty);
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      await tester.pump();
      expect(app.core.sharedClipboards, ['in einer anderen App kopiert']);
    });
  });

  group('Einschalten', () {
    Future<void> openSettings(WidgetTester tester) async {
      await tester.tap(key('main-menu'));
      await tester.pumpAndSettle();
      await tester.tap(key('settings-button'));
      await tester.pumpAndSettle();
      await tester.tap(key('settings-devices'));
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, String name) async {
      await tester.ensureVisible(key(name));
      await tester.pumpAndSettle();
      await tester.tap(key(name));
      await tester.pumpAndSettle();
    }

    testWidgets('warnt vor Passwörtern und lässt sich abbrechen', (
      tester,
    ) async {
      final clipboard = FakeClipboard();
      final app = await start(tester, clipboard, settings: '{}');
      await openSettings(tester);
      expect(key('auto-clipboard-switch'), findsNothing);
      await tap(tester, 'share-clipboard-switch');
      await tap(tester, 'auto-clipboard-switch');
      expect(find.text('Auch Passwörter werden gesendet'), findsOneWidget);
      expect(find.textContaining('iPhone'), findsNothing);
      await tap(tester, 'auto-clipboard-cancel');
      expect(app.settings.value, contains('"autoClipboard":false'));

      await tap(tester, 'auto-clipboard-switch');
      await tap(tester, 'auto-clipboard-confirm');
      expect(app.settings.value, contains('"autoClipboard":true'));
      expect(find.textContaining('Achtung'), findsOneWidget);
      await look(tester);
      expect(app.core.sharedClipboards, isEmpty);
      clipboard.copy('danach');
      await look(tester);
      expect(app.core.sharedClipboards, ['danach']);

      // Aus und wieder ein beim Austausch schaltet nur den Austausch ein.
      await tap(tester, 'share-clipboard-switch');
      await tap(tester, 'share-clipboard-switch');
      expect(app.settings.value, contains('"autoClipboard":false'));
      clipboard.copy('später');
      await look(tester);
      expect(app.core.sharedClipboards, ['danach']);
    });

    testWidgets('nennt am iPhone die Grenzen und sendet nichts Altes', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final clipboard = FakeClipboard(onPhone: true, asksBeforeReading: true);
      final app = await start(
        tester,
        clipboard,
        settings: '{"shareClipboard":true}',
      );
      await openSettings(tester);
      // Die Zeile der Tastenkürzel ist mit der breiten Testschrift zu lang.
      tester.takeException();
      await tap(tester, 'auto-clipboard-switch');
      expect(find.textContaining('Aus anderen Apps einsetzen'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tap(tester, 'auto-clipboard-confirm');
      await look(tester);
      expect(clipboard.reads, 0);
      expect(app.core.sharedClipboards, isEmpty);
    });
  });
}
