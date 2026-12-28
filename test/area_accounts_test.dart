import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';

import 'support/example_plugin.dart';
import 'support/fakes.dart';

/// Lässt echte Dateizugriffe zu, die Testzeit steht sonst still.
Future<void> settleWithIo(WidgetTester tester) async {
  for (var i = 0; i < 25; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

MemorySettingsStore settings({bool own = false, bool enabled = true}) =>
    MemorySettingsStore(
      jsonEncode({
        'areas': [
          {'id': 'brett', 'enabled': enabled, 'ownAccount': own},
        ],
      }),
    );

/// Beide Konten haben ein Gespräch im selben Bereich.
FakeCore twoAccounts() => FakeCore()
  ..rooms = [
    room('!bert', 'Bert'),
    room('!alt', 'Vom privaten Konto', area: areaRoom('brett')),
  ]
  ..areaRooms['brett'] = [
    room('!neu', 'Vom eigenen Konto', area: areaRoom('brett')),
    room('!fremd', 'Privates des zweiten Kontos'),
  ]
  ..messages['!neu'] = [message('1', 'Hallo du', sender: 'Clara')];

Future<TestApp> open(
  WidgetTester tester, {
  required MemorySettingsStore settings,
  FakeCore? core,
  MemorySecretStore? second,
  ExamplePlugin? plugin,
}) {
  tester.view
    ..physicalSize = const Size(1200, 1000)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return pumpApp(
    tester,
    core: core ?? twoAccounts(),
    secrets: MemorySecretStore(value: savedAnna),
    settings: settings,
    plugins: [plugin ?? ExamplePlugin()],
    areaSecrets: {'brett': second ?? MemorySecretStore()},
  );
}

Finder key(String value) => find.byKey(Key(value));

Future<void> tap(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

Future<void> openAccount(WidgetTester tester) async {
  await tap(tester, 'place-brett');
  await tap(tester, 'area-settings');
  await tap(tester, 'area-account');
}

Future<void> signIn(WidgetTester tester, String password) async {
  await tester.enterText(key('username'), 'zweit');
  await tester.enterText(key('password'), password);
  await tester.tap(key('login-button'));
  await settleWithIo(tester);
}

void main() {
  testWidgets('Ohne eigenes Konto nennt der Bereich die private Adresse', (
    tester,
  ) async {
    await open(tester, settings: settings());
    await openAccount(tester);
    expect(find.textContaining('@anna:matrix.test'), findsOneWidget);
    expect(find.text('http://127.0.0.1:6167'), findsOneWidget);
  });

  testWidgets('Nach dem Anmelden gilt im Bereich nur das eigene Konto', (
    tester,
  ) async {
    final core = twoAccounts();
    final store = MemorySecretStore();
    final plugin = ExamplePlugin();
    await open(
      tester,
      core: core,
      settings: settings(),
      second: store,
      plugin: plugin,
    );
    expect(plugin.host!.me.id, '@anna:matrix.test');
    await openAccount(tester);
    await signIn(tester, 'richtig');

    expect(
      tester.widget<SelectableText>(key('area-address')).data,
      '@zweit:matrix.test',
    );
    expect(store.value, contains('sitzung-zweit'));
    expect(plugin.host!.me.id, '@zweit:matrix.test');
    expect(plugin.log, ['start', 'stop', 'start']);
    await tester.tap(find.text('Fertig').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fertig').last);
    await tester.pumpAndSettle();
    await tap(tester, 'section-inbox');
    expect(find.text('Vom eigenen Konto'), findsOneWidget);
    expect(find.text('Vom privaten Konto'), findsNothing);
    expect(find.text('Privates des zweiten Kontos'), findsNothing);
  });

  testWidgets('Ein falsches Passwort ändert nichts', (tester) async {
    final core = twoAccounts();
    final store = MemorySecretStore();
    await open(tester, core: core, settings: settings(), second: store);
    await openAccount(tester);
    await signIn(tester, 'falsch');
    expect(find.text('Benutzername oder Passwort falsch'), findsOneWidget);
    expect(store.value, isNull);
    expect(core.runningAreas, isEmpty);
  });

  testWidgets('Beim Start kommt das eigene Konto wieder', (tester) async {
    final core = twoAccounts();
    await open(
      tester,
      core: core,
      settings: settings(own: true),
      second: MemorySecretStore(value: savedSecond),
    );
    expect(core.reservedAreas, {'brett'});
    expect(core.runningAreas, {'brett'});
    // Was das zweite Konto außerhalb des Bereichs hat, steht nirgends.
    expect(find.text('Bert'), findsWidgets);
    expect(find.text('Privates des zweiten Kontos'), findsNothing);
  });

  testWidgets('Fehlt die Anmeldung, springt nie das private Konto ein', (
    tester,
  ) async {
    final core = twoAccounts();
    final plugin = ExamplePlugin();
    await open(
      tester,
      core: core,
      settings: settings(own: true),
      plugin: plugin,
    );
    expect(plugin.log, isEmpty);
    await tap(tester, 'place-brett');
    expect(
      find.text('Das Konto dieses Bereichs ist nicht angemeldet'),
      findsOneWidget,
    );
    expect(find.text('Vom privaten Konto'), findsNothing);
    expect(core.reservedAreas, {'brett'});
  });

  testWidgets('Ausschalten beendet das eigene Konto, einschalten holt es', (
    tester,
  ) async {
    final core = twoAccounts();
    await open(
      tester,
      core: core,
      settings: settings(own: true),
      second: MemorySecretStore(value: savedSecond),
    );
    await tap(tester, 'main-menu');
    await tap(tester, 'areas-button');
    await tap(tester, 'area-switch-brett');
    expect(core.runningAreas, isEmpty);
    expect(core.reservedAreas, {'brett'});
    await tap(tester, 'area-switch-brett');
    await tap(tester, 'area-enable');
    expect(core.runningAreas, {'brett'});
  });

  testWidgets('Abmelden führt zum privaten Konto zurück', (tester) async {
    final core = twoAccounts();
    final store = MemorySecretStore(value: savedSecond);
    final plugin = ExamplePlugin();
    await open(
      tester,
      core: core,
      settings: settings(own: true),
      second: store,
      plugin: plugin,
    );
    await openAccount(tester);
    await tap(tester, 'area-logout');
    await tester.tap(key('area-logout-confirm'));
    await settleWithIo(tester);
    expect(store.value, isNull);
    expect(core.runningAreas, isEmpty);
    expect(core.reservedAreas, isEmpty);
    expect(core.loggedOut, isFalse);
    expect(plugin.host!.me.id, '@anna:matrix.test');
  });

  testWidgets('Wer sich ganz abmeldet, meldet auch die Bereiche ab', (
    tester,
  ) async {
    final core = twoAccounts();
    final store = MemorySecretStore(value: savedSecond);
    await open(
      tester,
      core: core,
      settings: settings(own: true),
      second: store,
    );
    await tap(tester, 'main-menu');
    await tester.tap(key('logout-button'));
    await tester.pumpAndSettle();
    await tester.tap(key('dialog-confirm'));
    await settleWithIo(tester);
    expect(store.value, isNull);
    expect(core.loggedOut, isTrue);
    expect(core.runningAreas, isEmpty);
  });

  testWidgets('Meldungen kommen nur vom Konto des Bereichs', (tester) async {
    final core = twoAccounts();
    final app = await open(
      tester,
      core: core,
      settings: settings(own: true),
      second: MemorySecretStore(value: savedSecond),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    HintInfo hint(String id, String? area) => HintInfo(
      roomId: id,
      roomName: id,
      senderName: 'Clara',
      body: 'Hallo',
      isInvite: false,
      area: area,
    );
    core.hints.add(hint('!alt', 'brett'));
    core.areaHints.add(hint('!fremd', null));
    core.areaHints.add(hint('!neu', 'brett'));
    await tester.pump(const Duration(seconds: 1));
    expect([for (final shown in app.notifier.shown) shown.$1], ['!neu']);
  });

  testWidgets('In Gesprächen eines Bereichs gibt es kein Weiterleiten', (
    tester,
  ) async {
    await open(
      tester,
      settings: settings(own: true),
      second: MemorySecretStore(value: savedSecond),
    );
    await tap(tester, 'place-brett');
    await tap(tester, 'section-inbox');
    await tester.tap(find.text('Vom eigenen Konto'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Hallo du'));
    await tester.pumpAndSettle();
    expect(find.text('Antworten'), findsWidgets);
    expect(find.text('Weiterleiten'), findsNothing);
  });
}
