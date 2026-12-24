import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';

import 'support/fakes.dart';

const bertRoom = '!bert:matrix.test';
const claraRoom = '!clara:matrix.test';
const bertId = '@bert:matrix.test';
const claraId = '@clara:matrix.test';
final now = DateTime(2027, 1, 2, 18);

BigInt ms(DateTime time) => BigInt.from(time.millisecondsSinceEpoch);

Future<void> tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder.first);
  await tester.pumpAndSettle();
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
}

Future<TestApp> open(
  WidgetTester tester, {
  DoorsInfo doors = const DoorsInfo(others: []),
  MemorySettingsStore? settings,
}) => pumpApp(
  tester,
  core: FakeCore()
    ..rooms = [
      room(bertRoom, 'Bert', peer: bertId),
      room(claraRoom, 'Clara', peer: claraId),
      room('!verein:matrix.test', 'Verein', direct: false),
    ]
    ..doors = doors,
  secrets: MemorySecretStore(value: savedAnna),
  settings: settings,
  clock: () => now,
);

void main() {
  testWidgets('eine offene Tür steht über den Chats, ein Tipp ruft an', (
    tester,
  ) async {
    final app = await open(
      tester,
      doors: DoorsInfo(
        others: [
          DoorInfo(
            userId: bertId,
            untilMs: ms(now.add(const Duration(hours: 1))),
            note: 'beim Kochen',
          ),
          // Schon vorbei.
          DoorInfo(userId: claraId, untilMs: ms(now), note: ''),
          // Ohne gemeinsamen Chat.
          DoorInfo(
            userId: '@fremd:matrix.test',
            untilMs: ms(now.add(const Duration(hours: 1))),
            note: '',
          ),
        ],
      ),
    );
    expect(find.text('Bert redet gerade gern'), findsOneWidget);
    expect(find.text('beim Kochen, bis 19:00 Uhr'), findsOneWidget);
    expect(find.textContaining('redet gerade gern'), findsOneWidget);
    await tap(tester, 'door-call-$bertId');
    expect(app.core.joinedCalls, [bertRoom]);
  });

  testWidgets('ohne offene Tür steht dort nichts', (tester) async {
    await open(tester);
    expect(find.textContaining('Tür'), findsNothing);
  });

  testWidgets('öffnen für einen Kreis, sehen und schließen', (tester) async {
    final settings = MemorySettingsStore();
    final app = await open(tester, settings: settings);
    await tap(tester, 'main-menu');
    await tap(tester, 'door-button');
    final button = find.byKey(const Key('door-open'));
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    // Nur Menschen, mit denen es einen Chat zu zweit gibt.
    expect(find.text('Verein'), findsOneWidget);
    await tap(tester, 'door-person-$bertId');
    await tap(tester, 'door-person-$claraId');
    await tap(tester, 'door-save-circle');
    await tester.enterText(find.byKey(const Key('kit-text')), 'Familie');
    await tester.pump();
    await tap(tester, 'kit-text-ok');
    expect(settings.value, contains('"name":"Familie"'));
    expect(find.byKey(const Key('door-circle-Familie')), findsOneWidget);
    await tap(tester, 'door-person-$claraId');
    await tap(tester, 'door-minutes-120');
    await tester.enterText(find.byKey(const Key('door-note')), 'Spaziergang');
    app.core.unreached = [bertId];
    await tap(tester, 'door-open');

    final (users, until, note) = app.core.openedDoors.single;
    expect(users, [bertId]);
    expect(until, now.add(const Duration(hours: 2)));
    expect(note, 'Spaziergang');
    expect(find.text('Nicht erreichbar: Bert'), findsOneWidget);
    expect(find.text('Deine Tür ist offen'), findsOneWidget);
    expect(find.text('Für eine Person bis 20:00 Uhr'), findsOneWidget);
    await tap(tester, 'door-close');
    expect(app.core.closedDoors, 1);
    expect(find.text('Deine Tür ist offen'), findsNothing);
  });

  testWidgets('ein Anruf schließt die eigene Tür', (tester) async {
    final app = await open(
      tester,
      doors: DoorsInfo(
        own: OwnDoorInfo(
          untilMs: ms(now.add(const Duration(hours: 1))),
          note: '',
          users: const [bertId, claraId],
        ),
        others: [
          DoorInfo(
            userId: bertId,
            untilMs: ms(now.add(const Duration(hours: 1))),
            note: '',
          ),
        ],
      ),
    );
    expect(find.text('Für 2 Personen bis 19:00 Uhr'), findsOneWidget);
    await tap(tester, 'door-call-$bertId');
    expect(app.core.closedDoors, 1);
  });
}
