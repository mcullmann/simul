import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/app/router.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/plugin/areas.dart';
import 'package:messenger/src/plugin/registry.dart';

import 'support/example_plugin.dart';
import 'support/fakes.dart';

Finder key(String value) => find.byKey(Key(value));

/// Wie bei jemandem, der den Bereich schon benutzt hat.
String used({bool opensOnStart = false, bool ownAccount = false}) =>
    jsonEncode({
      'areas': [
        {'id': 'brett', 'enabled': true, 'ownAccount': ownAccount},
      ],
      'opensOnStart': opensOnStart,
    });

FakeCore usedCore() => FakeCore()
  ..rooms = [
    room('!bert', 'Bert', unread: 2),
    room('!frage', 'Frage Clara', unread: 3, area: areaRoom('brett')),
    room('!neu', 'Dora Neu', invite: true, area: areaRoom('brett')),
    room(
      '!tafel',
      'Tafel Hameln',
      direct: false,
      invite: true,
      area: areaRoom('brett', access: BoardAccessInfo.open),
    ),
  ];

Future<TestApp> open(
  WidgetTester tester, {
  FakeCore? core,
  MemorySettingsStore? settings,
  Map<String, MemorySecretStore>? areaSecrets,
}) {
  tester.view
    ..physicalSize = const Size(1200, 1000)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return pumpApp(
    tester,
    core: core ?? usedCore(),
    secrets: MemorySecretStore(value: savedAnna),
    settings: settings ?? MemorySettingsStore(used()),
    plugins: [ExamplePlugin()],
    areas: false,
    areaSecrets: areaSecrets,
  );
}

Future<void> tap(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

ProviderContainer container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

String location(WidgetTester tester) =>
    container(tester).read(routerProvider).state.uri.path;

void expectNothing() {
  for (final text in ['Frage Clara', 'Dora Neu', 'Tafel Hameln', 'Brett']) {
    expect(find.textContaining(text), findsNothing, reason: text);
  }
  expect(find.textContaining('Bereich'), findsNothing);
}

void main() {
  test('Ausgeliefert wird ohne Bereiche', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(showAreasProvider), isFalse);
    expect(container.read(pluginsProvider), isEmpty);
  });

  testWidgets('Chats, Menü und Einstellungen nennen keinen Bereich', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Bert'), findsWidgets);
    expect(key('dock'), findsNothing);
    expectNothing();
    await tap(tester, 'main-menu');
    expect(key('areas-button'), findsNothing);
    expectNothing();
    await tap(tester, 'settings-button');
    await tap(tester, 'settings-services');
    expect(key('services-setting'), findsNothing);
    expectNothing();
  });

  testWidgets('Die Startseite kennt keinen Bereich', (tester) async {
    await open(tester, settings: MemorySettingsStore(used(opensOnStart: true)));
    expect(key('start-page'), findsOneWidget);
    expect(key('place-chats'), findsOneWidget);
    expect(key('place-brett'), findsNothing);
    expect(key('start-areas'), findsNothing);
    expect(key('tile-offer'), findsNothing);
    expectNothing();
    await tester.enterText(key('start-search'), 'b');
    await tester.pumpAndSettle();
    expect(key('hit-room-!bert'), findsOneWidget);
    expect(key('hit-action-Bereiche'), findsNothing);
    expectNothing();
  });

  testWidgets('Die Startseite lässt sich in den Einstellungen wählen', (
    tester,
  ) async {
    final settings = MemorySettingsStore(used());
    await open(tester, settings: settings);
    await tap(tester, 'main-menu');
    await tap(tester, 'settings-button');
    await tap(tester, 'settings-chats');
    await tap(tester, 'opens-on-start');
    final saved = jsonDecode(settings.value!) as Map<String, dynamic>;
    expect(saved['opensOnStart'], isTrue);
    // Was der Nutzer für den Bereich gewählt hat, bleibt.
    final area = (saved['areas'] as List).single as Map<String, dynamic>;
    expect((area['id'], area['enabled']), ('brett', true));
  });

  testWidgets('Alte Wege führen zu den Chats', (tester) async {
    await open(tester);
    final router = container(tester).read(routerProvider);
    router.go(areaLocation('brett', section: inboxSection));
    await tester.pumpAndSettle();
    expect(location(tester), '/');
    router.go('/room/${Uri.encodeComponent('!frage')}');
    await tester.pumpAndSettle();
    expect(find.text('Bert'), findsWidgets);
    expect(key('composer'), findsNothing);
    expectNothing();
  });

  testWidgets('Aus Bereichen meldet sich und klingelt nichts', (tester) async {
    final app = await open(tester);
    app.core.hints.add(
      const HintInfo(
        roomId: '!frage',
        roomName: 'Frage Clara',
        senderName: 'Clara',
        isInvite: false,
        body: 'Hallo',
        area: 'brett',
      ),
    );
    app.core.incomingCalls.add(
      const IncomingCallInfo(
        roomId: '!frage',
        roomName: 'Frage Clara',
        callerId: '@clara:matrix.test',
        callerName: 'Clara',
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Clara ruft an'), findsNothing);
    expect(app.notifier.shown, isEmpty);
  });

  testWidgets('Das eigene Konto eines Bereichs läuft nicht, bleibt aber da', (
    tester,
  ) async {
    final secrets = {'brett': MemorySecretStore(value: savedAnna)};
    final app = await open(
      tester,
      settings: MemorySettingsStore(used(ownAccount: true)),
      areaSecrets: secrets,
    );
    expect(app.core.runningAreas, isEmpty);
    expect(secrets['brett']!.value, savedAnna);
    expectNothing();
  });
}
