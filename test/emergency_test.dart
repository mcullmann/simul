import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/file_service.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/settings/settings.dart';

import 'support/fake_emergency.dart';
import 'support/fakes.dart';
import 'support/shots.dart' show loadShotFonts, takeScreen, tapKey;

const bertRoom = '!bert:matrix.test';
const claraRoom = '!clara:matrix.test';
const bertId = '@bert:matrix.test';

ReadinessInfo ready(String room, List<String> users, {int people = 1}) =>
    ReadinessInfo(roomId: room, ready: users, people: people);

/// Zeigt die ganze Seite auf einmal.
const tall = Size(420, 2300);

const familyRoom = '!familie:matrix.test';

/// Der Server ist weg, zwei Geräte sind im WLAN.
EmergencyStatusInfo outage() => emergencyStatus(
  online: false,
  running: true,
  ways: const [
    EmergencyWayInfo(
      way: EmergencyWay.lan,
      state: EmergencyWayState.ready,
      devices: 2,
    ),
    EmergencyWayInfo(
      way: EmergencyWay.lora,
      state: EmergencyWayState.ready,
      devices: 0,
    ),
  ],
  addresses: const ['192.168.1.20'],
  foreign: 3,
  rooms: [
    ready(bertRoom, [bertId]),
    ready(familyRoom, [bertId, '@clara:matrix.test'], people: 3),
    ready(claraRoom, const []),
  ],
);

MemorySettingsStore stored(EmergencySettings emergency) =>
    MemorySettingsStore(jsonEncode(AppSettings(emergency: emergency).toJson()));

Future<TestApp> open(
  WidgetTester tester, {
  EmergencyStatusInfo? status,
  EmergencySettings? emergency,
  Size size = const Size(420, 900),
}) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  return pumpApp(
    tester,
    core: FakeCore()
      ..rooms = [
        room(bertRoom, 'Bert', peer: bertId),
        room(familyRoom, 'Familie', direct: false),
        room(claraRoom, 'Clara', peer: '@clara:matrix.test'),
      ]
      ..emergency = status ?? emergencyStatus(),
    secrets: MemorySecretStore(value: savedAnna),
    settings: stored(emergency ?? const EmergencySettings(enabled: true)),
  );
}

Future<void> openPage(WidgetTester tester) async {
  await tapKey(tester, 'main-menu');
  await tapKey(tester, 'emergency-button');
}

void main() {
  setUpAll(loadShotFonts);

  testWidgets('ohne Einschalten läuft nichts, mit Einschalten alles', (
    tester,
  ) async {
    final app = await open(
      tester,
      status: emergencyStatus(enabled: false),
      emergency: const EmergencySettings(),
    );
    expect(app.core.setups.single.enabled, isFalse);
    await openPage(tester);
    expect(find.byKey(const Key('emergency-lan')), findsNothing);
    await tapKey(tester, 'emergency-enabled');
    expect(app.bluetooth.asked, 1);
    expect(app.core.setups.last.enabled, isTrue);
    expect(app.core.setups.last.lan, isTrue);
    expect(app.core.setups.last.always, isFalse);
    expect(find.byKey(const Key('emergency-lan')), findsOneWidget);
    final saved = AppSettings.fromJson(
      jsonDecode(app.settings.value!) as Map<String, dynamic>,
    ).emergency;
    expect(saved.enabled, isTrue);
    expect(saved.bluetooth, isTrue);
  });

  testWidgets('ein eingeschaltetes Gerät meldet sich beim Start nicht ab', (
    tester,
  ) async {
    final app = await open(
      tester,
      emergency: const EmergencySettings(enabled: true, lora: '10.0.0.5'),
    );
    expect(app.core.setups, isNotEmpty);
    expect(app.core.setups.every((s) => s.enabled), isTrue);
    expect(app.core.setups.last.lora, '10.0.0.5');
  });

  testWidgets('ohne Erlaubnis bleibt Bluetooth aus', (tester) async {
    final app = await open(tester, emergency: const EmergencySettings());
    app.bluetooth.allowed = false;
    await openPage(tester);
    await tapKey(tester, 'emergency-enabled');
    final chosen = AppSettings.fromJson(
      jsonDecode(app.settings.value!) as Map<String, dynamic>,
    ).emergency;
    expect((chosen.enabled, chosen.bluetooth), (true, false));
  });

  testWidgets('fällt der Server aus, steht es über den Chats und im Chat', (
    tester,
  ) async {
    final app = await open(tester);
    expect(find.byKey(const Key('emergency-banner')), findsNothing);
    app.core.messages[bertRoom] = [
      message('1', 'Bist du zu Hause?', own: true),
      message(
        '2',
        'Hier ist auch der Strom weg.',
        emergency: const EmergencyInfo(
          urgency: Urgency.text,
          way: EmergencyWay.lan,
          pending: true,
          receivedBy: [],
        ),
        minute: 4,
      ),
      message(
        '3',
        'Ich komme zu dir.',
        own: true,
        state: SendState.sending,
        emergency: const EmergencyInfo(
          urgency: Urgency.text,
          pending: true,
          receivedBy: [bertId],
        ),
        minute: 5,
      ),
      message(
        '4',
        'Ich bin gestürzt und sitze im Keller.',
        emergency: const EmergencyInfo(
          urgency: Urgency.help,
          way: EmergencyWay.lora,
          pending: true,
          receivedBy: [],
        ),
        minute: 9,
      ),
      message(
        '5',
        'Bin gleich da.',
        own: true,
        state: SendState.sending,
        emergency: const EmergencyInfo(
          urgency: Urgency.text,
          pending: true,
          receivedBy: [],
        ),
        minute: 10,
      ),
    ];
    app.core.setEmergency(outage());
    await tester.pumpAndSettle();
    expect(
      find.text('Nachrichten gehen über WLAN (2), LoRa-Funk.'),
      findsOneWidget,
    );
    await takeScreen(tester, 'chatliste');

    await tester.tap(find.text('Bert').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('ohne Server über WLAN'), findsOneWidget);
    expect(find.textContaining('ohne Server angekommen'), findsOneWidget);
    expect(find.textContaining('ohne Server unterwegs'), findsOneWidget);
    expect(find.textContaining('wird gesendet'), findsNothing);
    expect(find.text('Hilferuf'), findsOneWidget);
    expect(find.textContaining('direkt von Gerät zu Gerät'), findsOneWidget);
    await takeScreen(tester, 'chat');

    await tester.enterText(find.byType(TextField).last, 'ä' * 301);
    await tester.pumpAndSettle();
    expect(find.textContaining('Zu lang für den Weg'), findsOneWidget);
  });

  testWidgets('wo niemand bereit ist, steht dass alles wartet', (tester) async {
    await open(tester, status: outage());
    await tester.tap(find.text('Clara').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Hier wartet alles'), findsOneWidget);
  });

  testWidgets('die Seite zeigt, wer und was erreichbar ist', (tester) async {
    final app = await open(
      tester,
      status: outage(),
      emergency: const EmergencySettings(enabled: true, lora: '192.168.1.50'),
      size: tall,
    );
    await openPage(tester);
    expect(find.text('bereit'), findsOneWidget);
    expect(find.text('2 von 3 bereit'), findsOneWidget);
    expect(find.textContaining('In einem weiteren Chat'), findsOneWidget);
    expect(find.text('Mit 2 Geräten verbunden.'), findsOneWidget);
    expect(find.text('Verbunden, 192.168.1.50'), findsOneWidget);
    expect(find.textContaining('Zurzeit trägst du 3.'), findsOneWidget);
    expect(find.textContaining('192.168.1.20'), findsOneWidget);
    await takeScreen(tester, 'seite');

    await tapKey(tester, 'emergency-peers');
    await tester.enterText(
      find.byKey(const Key('kit-text')),
      '10.0.0.7\n\n10.0.0.8:4000',
    );
    await tester.pumpAndSettle();
    await tapKey(tester, 'kit-text-ok');
    expect(app.core.setups.last.peers, ['10.0.0.7', '10.0.0.8:4000']);
    await tapKey(tester, 'emergency-modem');
    await tester.enterText(find.byKey(const Key('kit-text')), 'http://x');
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('kit-text-ok')))
          .onPressed,
      isNull,
    );
  });

  testWidgets('ein Hilferuf geht mit Standort an die Gewählten', (
    tester,
  ) async {
    final app = await open(tester, status: outage());
    await openPage(tester);
    await tapKey(tester, 'emergency-help');
    final send = find.byKey(const Key('urgent-send'));
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tapKey(tester, 'urgent-room-$bertRoom');
    expect(find.byKey(const Key('urgent-waiting')), findsNothing);
    await tapKey(tester, 'urgent-room-$claraRoom');
    expect(find.byKey(const Key('urgent-waiting')), findsOneWidget);
    await tapKey(tester, 'urgent-place');
    await takeScreen(tester, 'hilferuf');

    app.core.refusesUrgent.add(claraRoom);
    await tapKey(tester, 'urgent-send');
    const text =
        'Ich brauche Hilfe.\nStandort: 52.51628, 13.37770 (auf 20 m genau)';
    expect(app.core.urgent, [(bertRoom, text, Urgency.help)]);
    expect(find.text('Das ging nicht'), findsOneWidget);
    // Der zweite Versuch geht nur an den, der noch fehlt.
    app.core.refusesUrgent.clear();
    await tapKey(tester, 'urgent-send');
    expect(app.core.urgent.map((u) => u.$1), [bertRoom, claraRoom]);
    expect(find.byKey(const Key('urgent-send')), findsNothing);
  });

  testWidgets('die Auswahl vom letzten Mal steht schon da', (tester) async {
    final app = await open(
      tester,
      emergency: const EmergencySettings(contacts: [familyRoom, '!weg:x']),
    );
    await openPage(tester);
    await tapKey(tester, 'emergency-alive');
    await tapKey(tester, 'urgent-send');
    expect(app.core.urgent, [(familyRoom, 'Mir geht es gut.', Urgency.alive)]);
  });

  testWidgets('wartende Nachrichten gehen als QR-Code, Text und SMS', (
    tester,
  ) async {
    final app = await open(tester, status: outage(), size: tall);
    app.files.hasGallery = true;
    await openPage(tester);
    await tapKey(tester, 'emergency-show');
    expect(find.textContaining('keine eigene Nachricht'), findsOneWidget);
    app.core.waiting = ['simul:n:${'A' * 400}', 'simul:n:BBBB'];
    await tapKey(tester, 'emergency-show');
    expect(find.byKey(const Key('emergency-qr')), findsOneWidget);
    await takeScreen(tester, 'qr-code');
    await tapKey(tester, 'emergency-sms');
    expect(find.textContaining('so lang wie 3 SMS'), findsOneWidget);
    expect(app.openedLinks, isEmpty);
    await tapKey(tester, 'kit-confirm');
    expect(app.openedLinks.single, startsWith('sms:?body=simul%3An%3AAAA'));
    await tapKey(tester, 'emergency-next');
    expect(find.text('2 von 2'), findsOneWidget);
  });

  testWidgets('Dateien und Texte werden übernommen', (tester) async {
    final app = await open(tester, status: outage(), size: tall);
    await openPage(tester);
    app.core.waiting = ['simul:n:BBBB'];
    await tapKey(tester, 'emergency-export');
    expect(app.files.suggested, ['Notfall.simul']);
    expect(app.core.exported, ['/tmp/ziel']);
    expect(find.textContaining('Eine Nachricht gespeichert'), findsOneWidget);
    app.core.newPackets = 2;
    app.files.toPick = [const PickedFile(path: '/stick/a.simul')];
    await tapKey(tester, 'emergency-import');
    expect(app.core.imported, ['/stick/a.simul']);
    expect(find.text('2 neue Nachrichten übernommen'), findsOneWidget);
    await tapKey(tester, 'emergency-paste');
    await tester.enterText(find.byKey(const Key('kit-text')), 'simul:n:CC');
    await tester.pumpAndSettle();
    await tapKey(tester, 'kit-text-ok');
    expect(app.core.imported.last, 'simul:n:CC');
  });
}
