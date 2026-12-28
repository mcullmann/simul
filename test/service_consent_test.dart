import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/picked_file.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/services/service_dialogs.dart';
import 'package:messenger/src/services/service_setup.dart';
import 'package:messenger/src/services/services.dart';

import 'support/example_plugin.dart';
import 'support/fakes.dart';

const _token = 'tk_geheim';

Finder key(String value) => find.byKey(Key(value));

Future<void> tap(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

Future<TestApp> open(WidgetTester tester, List<SimulPlugin> plugins) async {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final app = await pumpApp(
    tester,
    core: FakeCore(),
    secrets: MemorySecretStore(value: savedAnna),
    plugins: plugins,
    settings: MemorySettingsStore(
      jsonEncode({
        'areas': [
          for (final plugin in plugins) {'id': plugin.id, 'enabled': true},
        ],
        'opensOnStart': true,
      }),
    ),
  );
  return app;
}

/// Füllt den Dialog zum Verbinden aus.
Future<void> enter(WidgetTester tester) async {
  await tester.enterText(key('service-address'), 'todo.example.org');
  await tester.enterText(key('service-secret'), _token);
  await tap(tester, 'service-next');
}

Future<void> openArea(WidgetTester tester, String id) async {
  await tap(tester, 'start-areas');
  await tap(tester, 'area-row-$id');
}

void main() {
  testWidgets('Verbinden, freigeben, zurücknehmen', (tester) async {
    final brett = ExamplePlugin();
    final other = ExamplePlugin(id: 'zwei', name: 'Zwei');
    final app = await open(tester, [brett, other]);
    final seen = <List<PluginService>>[];
    final others = <List<PluginService>>[];
    brett.host!.services().listen(seen.add);
    other.host!.services().listen(others.add);

    await openArea(tester, 'brett');
    await tap(tester, 'area-service-add-vikunja');
    expect(find.text('Zeigt deine Aufgaben auf dem Brett.'), findsOneWidget);
    await tap(tester, 'consent-new');
    await enter(tester);

    expect(
      '${app.serviceSetup.verified.single.address}',
      'https://todo.example.org/api/v2/',
    );
    // Verbunden heißt noch nicht freigegeben.
    expect(seen.last, isEmpty);
    await tap(tester, 'consent-allow');
    final service = seen.last.single;
    expect((service.name, service.canWrite), ('Vikunja', false));
    expect(others.last, isEmpty);
    await expectLater(
      other.host!.request(service.id, const ServiceRequest('tasks')),
      throwsA(
        isA<ServiceException>().having(
          (e) => e.reason,
          'reason',
          ServiceTrouble.revoked,
        ),
      ),
    );

    // Das Verzeichnis kennt nur den Server, der Rest liegt für sich.
    expect(app.serviceStores['services']!.value, isNot(contains(_token)));
    expect(app.serviceStores['services']!.value, isNot(contains('api/v2')));
    expect(app.settings.value, isNot(contains('todo.example.org')));

    await tap(tester, 'area-service-write-${service.id}');
    expect(seen.last.single.canWrite, isTrue);
    await tap(tester, 'area-service-revoke-${service.id}');
    expect(seen.last, isEmpty);
    expect(app.serviceStores['service-${service.id}']!.value, isNotNull);
  });

  testWidgets(
    'Übliche Adresse nur beim Verbinden, Erneuern behält die eigene',
    (tester) async {
      final app = await open(tester, [ExamplePlugin()]);
      final context = tester.element(key('start-areas'));
      unawaited(showServiceSetup(context, ServiceKind.lichess));
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: key('service-address'),
        matching: find.byType(EditableText),
        matchRoot: true,
      );
      expect(
        tester.widget<EditableText>(field).controller.text,
        'https://lichess.org',
      );
      await tester.enterText(key('service-address'), 'schach.example.org');
      await tap(tester, 'service-next');
      expect(
        app.serviceSetup.verified.single.address.host,
        'schach.example.org',
      );

      final own = ServiceConnection.read(
        (jsonDecode(app.serviceStores['services']!.value!) as List).single,
      )!;
      unawaited(showServiceSetup(context, own.kind, renew: own));
      await tester.pumpAndSettle();
      expect(key('service-address'), findsNothing);
      expect(find.text('https://lichess.org'), findsNothing);
      await tap(tester, 'service-next');
      expect(app.serviceSetup.verified, hasLength(2));
      expect(app.serviceSetup.verified.last.address.host, 'schach.example.org');
    },
  );

  testWidgets('Ausschalten nimmt die Freigabe zurück', (tester) async {
    final brett = ExamplePlugin();
    final app = await open(tester, [brett]);
    await openArea(tester, 'brett');
    await tap(tester, 'area-service-add-vikunja');
    await tap(tester, 'consent-new');
    await enter(tester);
    await tap(tester, 'consent-write');
    await tap(tester, 'consent-allow');
    expect(app.serviceStores['services']!.value, contains('"brett":true'));
    await tester.tap(find.text('Fertig').last);
    await tester.pumpAndSettle();
    await tap(tester, 'area-switch-brett');
    expect(app.serviceStores['services']!.value, isNot(contains('brett')));
  });

  testWidgets('Ungesendetes geht nicht ohne Nachfrage verloren', (
    tester,
  ) async {
    final brett = ExamplePlugin()..waiting = '3 Änderungen';
    final app = await open(tester, [brett]);
    await openArea(tester, 'brett');
    await tap(tester, 'area-service-add-vikunja');
    await tap(tester, 'consent-new');
    await enter(tester);
    await tap(tester, 'consent-allow');
    final id = (await brett.host!.services().first).single.id;
    String stored() => app.serviceStores['services']!.value!;

    await tap(tester, 'area-service-revoke-$id');
    expect(find.textContaining('Brett: 3 Änderungen'), findsOneWidget);
    await tester.tap(find.text('Abbrechen').last);
    await tester.pumpAndSettle();
    expect(stored(), contains('brett'));
    expect(brett.log, isNot(contains('forget $id')));

    await tap(tester, 'area-service-revoke-$id');
    await tap(tester, 'service-sure');
    expect(brett.log, contains('forget $id'));
    expect(stored(), isNot(contains('brett')));
  });

  testWidgets('Ein hängender Bereich hält den Entzug nicht auf', (
    tester,
  ) async {
    final brett = ExamplePlugin()..hangs = true;
    final app = await open(tester, [brett]);
    await openArea(tester, 'brett');
    await tap(tester, 'area-service-add-vikunja');
    await tap(tester, 'consent-new');
    await enter(tester);
    await tap(tester, 'consent-allow');
    final id = (await brett.host!.services().first).single.id;
    expect(app.serviceStores['services']!.value, contains('brett'));

    await tap(tester, 'area-service-revoke-$id');
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(brett.log, contains('forget $id'));
    expect(app.serviceStores['services']!.value, isNot(contains('brett')));
  });

  testWidgets('Trennen und Abmelden löschen die Zugangsdaten', (tester) async {
    final app = await open(tester, [ExamplePlugin()]);
    await tap(tester, 'start-settings');
    await tap(tester, 'settings-services');
    await tap(tester, 'services-setting');
    for (var i = 0; i < 2; i++) {
      await tap(tester, 'service-add-vikunja');
      await enter(tester);
    }
    final ids = [
      for (final name in app.serviceStores.keys)
        if (name.startsWith('service-')) name.substring('service-'.length),
    ];
    expect(ids, hasLength(2));
    await tap(tester, 'service-menu-${ids.first}');
    await tap(tester, 'service-remove');
    await tap(tester, 'service-sure');
    expect(app.serviceStores['service-${ids.first}']!.value, isNull);
    expect(app.serviceStores['service-${ids.last}']!.value, isNotNull);

    await tester.tap(find.text('Fertig').last);
    await tester.pumpAndSettle();
    await tap(tester, 'settings-close');
    await tap(tester, 'place-chats');
    await tap(tester, 'main-menu');
    await tap(tester, 'logout-button');
    await tap(tester, 'dialog-confirm');
    expect(app.serviceStores['service-${ids.last}']!.value, isNull);
    expect(app.serviceStores['services']!.value, '[]');
  });

  testWidgets('Heimnetz und eigenes Zertifikat sind zu bestätigen', (
    tester,
  ) async {
    final app = await open(tester, [ExamplePlugin()]);
    app.serviceSetup.findings = ServiceFindings(
      isPrivate: true,
      certificate: UnknownCertificate(
        fingerprint: 'AB:CD',
        subject: '/CN=nas',
        until: DateTime(2030),
      ),
    );
    await tap(tester, 'start-settings');
    await tap(tester, 'settings-services');
    await tap(tester, 'services-setting');
    await tap(tester, 'service-add-vikunja');
    await enter(tester);
    expect(find.text('AB:CD'), findsOneWidget);
    expect(app.serviceSetup.verified, isEmpty);

    app.serviceSetup.error = const ServiceException(
      ServiceTrouble.unauthorized,
      'Der Dienst nimmt diese Zugangsdaten nicht an',
    );
    await tap(tester, 'service-next');
    expect(key('service-error'), findsOneWidget);
    expect(app.serviceStores.keys, ['services']);

    app.serviceSetup.error = null;
    await tap(tester, 'service-next');
    expect(app.serviceSetup.verified.single.certificate, 'AB:CD');
    expect(key('service-next'), findsNothing);
  });

  testWidgets('Nur angemeldete Arten und nur mit Bedarf', (tester) async {
    final brett = ExamplePlugin();
    final still = ExamplePlugin(
      id: 'zwei',
      name: 'Zwei',
      needs: const {PluginNeed.boards},
    );
    await open(tester, [brett, still]);
    final context = tester.element(find.byType(Scaffold).first);
    await expectLater(
      brett.host!.connectService(context, ServiceKind.immich),
      throwsA(isA<PluginException>()),
    );
    expect(() => still.host!.services(), throwsA(isA<PluginException>()));
  });

  testWidgets('Dateien, Karte und Telefon', (tester) async {
    final brett = ExamplePlugin();
    final app = await open(tester, [brett]);
    final host = brett.host!;
    final dir = Directory.systemTemp.createTempSync('simul-datei');
    addTearDown(() => dir.deleteSync(recursive: true));

    app.files.saveTarget = '${dir.path}/termine.ics';
    final text = utf8.encode('BEGIN:VCALENDAR');
    expect(
      await tester.runAsync(() => host.saveFile('termine.ics', text)),
      app.files.saveTarget,
    );
    app.files.toPick = [PickedFile(path: app.files.saveTarget!)];
    final file = await tester.runAsync(() => host.pickFile(['ics']));
    expect(file!.name, 'termine.ics');
    expect(file.bytes, text);
    await expectLater(host.pickFile(['csv']), throwsA(isA<PluginException>()));
    app.files.saveTarget = null;
    expect(await host.saveFile('a.ics', text), isNull);

    await host.openMap('Osterstraße 1 & 2, Hameln');
    expect(
      Uri.parse(app.openedLinks.single).queryParameters['query'],
      'Osterstraße 1 & 2, Hameln',
    );

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    // Am Rechner gibt es keine Telefon-App.
    expect(await host.dial('0800 111 0 111'), isFalse);
    expect(copied, '08001110111');
    expect(app.openedLinks, hasLength(1));
  });

  testWidgets('Bilder aus Immich gehen einzeln an den Bereich', (tester) async {
    final brett = ExamplePlugin();
    final app = await open(tester, [brett]);
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwAD'
      'hgGAWjR9awAAAABJRU5ErkJggg==',
    );
    Map<String, Object?> asset(String id, {String type = 'IMAGE'}) => {
      'id': id,
      'type': type,
      'originalFileName': '$id.jpg',
    };
    app.serviceAnswer = (request) {
      if (request.path.endsWith('/thumbnail')) return ServiceAnswer(200, png);
      final Object json = switch (request.path) {
        'albums' => [
          {'id': 'al', 'albumName': 'Garten'},
        ],
        _ => {
          'assets': {
            'items': [
              asset('eins'),
              asset('film', type: 'VIDEO'),
              asset('zwei'),
            ],
            'nextPage': null,
          },
        },
      };
      return ServiceAnswer(200, utf8.encode(jsonEncode(json)));
    };

    await tap(tester, 'start-settings');
    await tap(tester, 'settings-services');
    await tap(tester, 'services-setting');
    await tap(tester, 'service-add-immich');
    await enter(tester);
    await tester.tap(find.text('Fertig').last);
    await tester.pumpAndSettle();
    await tap(tester, 'settings-close');
    final id = app.serviceStores.keys
        .firstWhere((k) => k.startsWith('service-'))
        .substring('service-'.length);

    var picked = brett.host!.pickImages();
    await tester.pumpAndSettle();
    await tap(tester, 'pictures-$id');
    expect(key('immich-eins'), findsOneWidget);
    expect(key('immich-film'), findsNothing);
    await tester.enterText(key('immich-search'), 'Rose');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    final asked = app.serviceRequests.lastWhere(
      (r) => r.path == 'search/smart',
    );
    expect(jsonDecode(utf8.decode(asked.body!)), {
      'type': 'IMAGE',
      'visibility': 'timeline',
      'page': 1,
      'size': 60,
      'query': 'Rose',
    });
    await tap(tester, 'immich-zwei');
    await tester.runAsync(() async {
      await tester.tap(key('immich-take'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    final image = (await picked).single;
    expect(image.bytes, png);
    expect((image.width, image.height), (1, 1));
    expect(app.serviceRequests.last.path, 'assets/zwei/thumbnail');
    expect(app.serviceRequests.last.query, {'size': 'preview'});
    // Der Bereich selbst hat keine Freigabe bekommen.
    expect(app.serviceStores['services']!.value, isNot(contains('brett')));

    picked = brett.host!.pickImages();
    await tester.pumpAndSettle();
    await tap(tester, 'pictures-$id');
    await tester.tap(find.text('Abbrechen').last);
    await tester.pumpAndSettle();
    expect(await picked, isEmpty);
  });
}
