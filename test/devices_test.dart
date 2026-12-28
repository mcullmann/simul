import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';

import 'support/fakes.dart';

const bertRoom = '!bert:matrix.test';

Finder key(String value) => find.byKey(Key(value));

Future<TestApp> start(
  WidgetTester tester, {
  FakeCore? core,
  String settings = '{"shareClipboard":true}',
}) => pumpApp(
  tester,
  core: (core ?? FakeCore())..rooms = [room(bertRoom, 'Bert')],
  secrets: MemorySecretStore(value: savedAnna),
  settings: MemorySettingsStore(settings),
);

void main() {
  /// Zwischenablage des Systems, nur für den Test.
  String? clipboard;

  setUp(() {
    clipboard = 'https://example.org';
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          switch (call.method) {
            case 'Clipboard.getData':
              return clipboard == null ? null : {'text': clipboard};
            case 'Clipboard.setData':
              clipboard = (call.arguments as Map)['text'] as String;
          }
          return null;
        });
  });

  Future<void> send(WidgetTester tester) async {
    await tester.tap(key('main-menu'));
    await tester.pumpAndSettle();
    await tester.tap(key('send-clipboard'));
    await tester.pumpAndSettle();
  }

  testWidgets('anfangs ist der Austausch aus', (tester) async {
    final app = await start(tester, settings: '{}');
    await tester.tap(key('main-menu'));
    await tester.pumpAndSettle();
    expect(key('send-clipboard'), findsNothing);
    expect(app.core.acceptsClipboard, isFalse);

    await tester.tap(key('settings-button'));
    await tester.pumpAndSettle();
    await tester.tap(key('settings-devices'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(key('share-clipboard-switch'));
    await tester.pumpAndSettle();
    await tester.tap(key('share-clipboard-switch'));
    await tester.pumpAndSettle();
    expect(app.core.acceptsClipboard, isTrue);
    expect(app.settings.value, contains('"shareClipboard":true'));

    await tester.tap(key('share-clipboard-switch'));
    await tester.pumpAndSettle();
    expect(app.core.acceptsClipboard, isFalse);
  });

  testWidgets('Senden nennt die Geräte, die übernommen haben', (tester) async {
    final app = await start(tester);
    await send(tester);

    expect(app.core.sharedClipboards, ['https://example.org']);
    expect(find.text('Zwischenablage übertragen an Laptop'), findsOneWidget);
  });

  testWidgets('antwortet kein Gerät, steht das da', (tester) async {
    await start(tester, core: FakeCore()..clipboardDevices = []);
    await send(tester);
    expect(find.textContaining('Kein Gerät hat geantwortet'), findsOneWidget);
  });

  testWidgets('ein Fehler wird angezeigt', (tester) async {
    await start(tester, core: FakeCore()..clipboardError = 'Nicht bestätigt');
    await send(tester);
    expect(find.text('Nicht bestätigt'), findsOneWidget);
  });

  for (final (name, width) in [('breit', 1200.0), ('schmal', 400.0)]) {
    testWidgets('empfangener Text landet in der Zwischenablage ($name)', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final app = await start(tester);
      const item = ClipboardItemInfo(deviceName: 'Handy', text: 'Vom Handy');

      app.core.clipboardItems.add(item);
      await tester.pumpAndSettle();
      expect(clipboard, 'Vom Handy');
      expect(find.text('Zwischenablage von Handy übernommen'), findsOneWidget);

      // Auch bei offenem Chat, und derselbe Text zählt ein zweites Mal.
      await tester.tap(key('room-$bertRoom'));
      await tester.pumpAndSettle();
      clipboard = 'inzwischen etwas anderes';
      app.core.clipboardItems.add(item);
      await tester.pumpAndSettle();
      expect(clipboard, 'Vom Handy');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('ausgeschaltet bleibt die Zwischenablage unberührt', (
    tester,
  ) async {
    final app = await start(tester, settings: '{}');
    app.core.clipboardItems.add(
      const ClipboardItemInfo(deviceName: 'Handy', text: 'Vom Handy'),
    );
    await tester.pumpAndSettle();
    expect(clipboard, 'https://example.org');
  });
}
