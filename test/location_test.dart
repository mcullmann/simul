import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/location/location_service.dart';
import 'package:messenger/src/location/place_text.dart';

import 'support/fakes.dart';

const chat = '!chat:matrix.test';

Future<void> tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String key, String text) async {
  await tester.enterText(find.byKey(Key(key)), text);
  await tester.pump();
}

Future<TestApp> open(
  WidgetTester tester, [
  List<MessageInfo> messages = const [],
]) async {
  final app = await pumpApp(
    tester,
    core: FakeCore()
      ..rooms = [room(chat, 'Bert')]
      ..messages[chat] = [...messages],
    secrets: MemorySecretStore(value: savedAnna),
  );
  await tap(tester, 'room-$chat');
  return app;
}

Future<void> openDialog(WidgetTester tester) async {
  await tap(tester, 'attach-button');
  await tap(tester, 'attach-location');
}

String shown(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

LocationInfo sent(TestApp app) => app.core.messages[chat]!.last.place!;

void main() {
  test('Orte aus Koordinaten und Links', () {
    const gate = (lat: 52.5163, lon: 13.3777);
    for (final text in [
      '52.5163, 13.3777',
      ' 52.5163 13.3777 ',
      '52,5163 13,3777',
      '52,5163; 13,3777',
      '52.5163° N, 13.3777° E',
      '52,5163° N, 13,3777° O',
      'geo:52.5163,13.3777;u=35',
      'geo:52.5163,13.3777?z=17',
      'https://www.openstreetmap.org/?mlat=52.5163&mlon=13.3777#map=16/1/2',
      'https://www.openstreetmap.org/#map=16/52.5163/13.3777',
      'https://www.google.com/maps/place/Tor/@1.5,2.5,17z/data=!3d52.5163!4d13.3777',
      'https://www.google.com/maps/@52.5163,13.3777,17z',
      'https://maps.google.com/?q=52.5163,13.3777',
      'https://www.google.com/maps/search/?api=1&query=52.5163%2C13.3777',
      'https://maps.apple.com/?ll=52.5163,13.3777&q=Tor',
      'https://www.google.com/maps/search/52.5163,+13.3777',
    ]) {
      expect(parsePlace(text), gate, reason: text);
    }
    expect(parsePlace('33.5 S 70.25 W'), (lat: -33.5, lon: -70.25));
    expect(parsePlace('-33.5, -70.25'), (lat: -33.5, lon: -70.25));
    final degrees = parsePlace('52°30\'36"N 13°22\'48"E')!;
    expect(degrees.lat, closeTo(52.51, 1e-9));
    expect(degrees.lon, closeTo(13.38, 1e-9));
  });

  test('kein Ort', () {
    for (final text in [
      '',
      'Berlin',
      '52.5',
      '91, 13',
      '52, 181',
      '1 2 3',
      'https://maps.app.goo.gl/AbCdEf',
      'https://example.org/2026/12',
      'javascript:1,2',
    ]) {
      expect(parsePlace(text), isNull, reason: text);
    }
  });

  test('Entfernungen und Kartenlink', () {
    expect(
      [
        for (final m in [20, 1000, 1500, 12400]) distance(m),
      ],
      ['20 m', '1 km', '1,5 km', '12 km'],
    );
    const place = LocationInfo(
      lat: 52.5,
      lon: -1.25,
      name: '',
      isPosition: false,
    );
    expect(
      mapLink(place),
      'https://www.openstreetmap.org/?mlat=52.500000&mlon=-1.250000'
      '#map=17/52.500000/-1.250000',
    );
    expect(parsePlace(mapLink(place)), (lat: 52.5, lon: -1.25));
  });

  testWidgets('den eigenen Standort senden und öffnen', (tester) async {
    final app = await open(tester);
    await openDialog(tester);
    await tap(tester, 'location-current');
    expect(shown(tester, 'location-result'), contains('auf 20 m genau'));
    await tap(tester, 'location-submit');

    final place = sent(app);
    expect((place.lat, place.lon), (52.516275, 13.377704));
    expect((place.accuracy, place.isPosition), (20, true));
    expect(find.text('Standort beim Senden'), findsOneWidget);
    expect(find.text('52.51628, 13.37770 · auf 20 m genau'), findsOneWidget);

    await tap(tester, 'location-open-ort');
    expect(app.openedLinks.single, contains('mlat=52.516275&mlon=13.377704'));
  });

  testWidgets('nur ungefähr: die genaue Lage geht nicht raus', (tester) async {
    final app = await open(tester);
    await openDialog(tester);
    await tap(tester, 'location-current');
    await tap(tester, 'location-rough');
    expect(
      shown(tester, 'location-result'),
      'Gesendet wird: 52.52000, 13.38000, auf 1 km genau',
    );
    await tap(tester, 'location-submit');
    final place = sent(app);
    expect((place.lat, place.lon, place.accuracy), (52.52, 13.38, 1000));
  });

  testWidgets('ein Ort aus einem Link, mit Bezeichnung', (tester) async {
    final app = await open(tester);
    await openDialog(tester);
    await tap(tester, 'location-submit');
    expect(find.text('Der Ort fehlt'), findsOneWidget);
    await type(tester, 'location-place', 'Berlin');
    await tap(tester, 'location-submit');
    expect(shown(tester, 'location-error'), contains('kein Ort'));

    // Wer nach der Ortung etwas anderes einträgt, sendet nicht den eigenen Ort.
    await tap(tester, 'location-current');
    await type(tester, 'location-place', 'geo:1.5,2.5');
    await type(tester, 'location-name', 'Treffpunkt');
    await tap(tester, 'location-submit');
    final place = sent(app);
    expect((place.lat, place.lon, place.accuracy), (1.5, 2.5, null));
    expect((place.name, place.isPosition), ('Treffpunkt', false));
    expect(find.text('Treffpunkt'), findsOneWidget);
  });

  testWidgets('ohne Ortung und bei Fehlern bleibt der Dialog offen', (
    tester,
  ) async {
    final app = await open(tester);
    app.location.error = const LocationException('Die Ortung ist aus');
    app.core.extrasError = 'Kein Netz';
    await openDialog(tester);
    await tap(tester, 'location-current');
    expect(find.text('Die Ortung ist aus'), findsOneWidget);
    await type(tester, 'location-place', '1.5, 2.5');
    await tap(tester, 'location-submit');
    expect(find.text('Kein Netz'), findsOneWidget);
    expect(app.core.messages[chat], isEmpty);
  });

  testWidgets('fremde Standorte: kopieren und weiterleiten', (tester) async {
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
    await open(tester, [
      message(
        '1',
        'Standort',
        kind: MessageKind.location,
        place: const LocationInfo(
          lat: -33.5,
          lon: 151.25,
          name: 'Oper',
          isPosition: false,
        ),
      ),
    ]);
    expect(find.text('Ort'), findsOneWidget);
    await tap(tester, 'location-copy-1');
    expect(copied, '-33.50000, 151.25000');
    await tester.longPress(find.text('Oper'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('action-forward')), findsOneWidget);
  });
}
