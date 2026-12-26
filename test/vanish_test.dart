import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/vanish/vanish.dart';

import 'support/fakes.dart';

const chat = '!chat:matrix.test';
const day = 24 * 60 * 60 * 1000;

Future<void> tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<FakeCore> openInfo(
  WidgetTester tester, {
  int? vanishMs,
  bool allowed = true,
}) async {
  final core = FakeCore()
    ..rooms = [room(chat, 'Bert', vanishMs: vanishMs)]
    ..roomPeople = PeopleInfo(
      people: const [],
      canInvite: false,
      canRename: false,
      canSetPicture: false,
      canSetVanishing: allowed,
    );
  await pumpApp(
    tester,
    core: core,
    secrets: MemorySecretStore(value: savedAnna),
  );
  await tap(tester, 'room-$chat');
  await tap(tester, 'chat-menu');
  await tap(tester, 'room-info');
  return core;
}

void main() {
  test('Dauer in Worten', () {
    expect(
      [for (final ms in vanishChoices.nonNulls) vanishAfter(ms)],
      [
        'nach 1 Stunde',
        'nach 1 Tag',
        'nach 7 Tagen',
        'nach 30 Tagen',
        'nach 90 Tagen',
      ],
    );
    expect(vanishLength(2 * 60 * 60 * 1000), '2 Stunden');
    expect(vanishLength(1000), '1 Minute');
  });

  testWidgets('einschalten warnt vor dem Verlust', (tester) async {
    final core = await openInfo(tester);
    expect(find.text('Nachrichten verschwinden: aus'), findsOneWidget);
    await tap(tester, 'room-vanish');
    expect(find.byKey(const Key('vanish-warning')), findsNothing);
    await tap(tester, 'vanish-${7 * day}');
    expect(find.textContaining('mehr als 7 Tagen'), findsOneWidget);

    core.peopleError = 'Kein Netz';
    await tap(tester, 'vanish-submit');
    expect(find.text('Kein Netz'), findsOneWidget);
    core.peopleError = null;
    await tap(tester, 'vanish-submit');
    expect(core.peopleLog, ['vanish ${7 * day}']);
    expect(find.text('Verschwindende Nachrichten'), findsNothing);
  });

  testWidgets('ausschalten, auch bei fremder Dauer', (tester) async {
    final core = await openInfo(tester, vanishMs: 3 * day);
    expect(find.text('3 Tage'), findsOneWidget);
    expect(find.text('Nachrichten verschwinden nach 3 Tagen'), findsOneWidget);
    await tap(tester, 'room-vanish');
    expect(find.byKey(const Key('vanish-${3 * day}')), findsOneWidget);
    await tap(tester, 'vanish-off');
    expect(find.byKey(const Key('vanish-warning')), findsNothing);
    await tap(tester, 'vanish-submit');
    expect(core.peopleLog, ['vanish null']);
  });

  testWidgets('ohne Recht nur ansehen', (tester) async {
    await openInfo(tester, vanishMs: day, allowed: false);
    final button = tester.widget<TextButton>(
      find.byKey(const Key('room-vanish')),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('räumt regelmäßig auf, solange jemand angemeldet ist', (
    tester,
  ) async {
    final core = await openInfo(tester);
    final before = core.sweeps;
    await tester.pump(const Duration(seconds: 31));
    expect(core.sweeps, before + 1);
  });
}
