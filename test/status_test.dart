import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';

import 'support/fakes.dart';

const bert = '!bert:matrix.test';
const bertId = '@bert:matrix.test';

FakeCore core() => FakeCore()
  ..rooms = [room(bert, 'Bert', peer: bertId)]
  ..messages[bert] = [message('1', 'Moin')];

Future<TestApp> start(
  WidgetTester tester,
  FakeCore core, {
  MemorySettingsStore? settings,
}) => pumpApp(
  tester,
  core: core,
  settings: settings,
  secrets: MemorySecretStore(value: savedAnna),
);

Future<void> tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('der Status des anderen steht in Liste und Chat', (tester) async {
    final fake = core()
      ..statuses[bertId] = const StatusInfo(emoji: '🌴', text: 'Urlaub');
    await start(tester, fake);
    expect(find.byKey(const Key('room-status-$bert')), findsOneWidget);
    expect(find.byTooltip('Urlaub'), findsOneWidget);
    await tap(tester, 'room-$bert');
    expect(find.text('🌴 Urlaub'), findsOneWidget);

    // Geht er weg, merkt Simul das von selbst.
    fake.statuses.clear();
    await tester.pump(const Duration(minutes: 5, seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('room-status-$bert')), findsNothing);
    expect(find.text('Ende-zu-Ende-verschlüsselt'), findsOneWidget);
  });

  testWidgets('setzen, ablaufen lassen, entfernen', (tester) async {
    final fake = core();
    final settings = MemorySettingsStore();
    await start(tester, fake, settings: settings);
    await tap(tester, 'main-menu');
    await tap(tester, 'status-button');
    expect(find.textContaining('jeder, der deine Matrix-ID'), findsOneWidget);
    expect(find.byKey(const Key('status-remove')), findsNothing);
    await tap(tester, 'status-preset-Unterwegs');
    await tap(tester, 'status-until');
    await tester.tap(find.text('Eine Stunde').last);
    await tester.pumpAndSettle();
    await tap(tester, 'status-submit');
    expect(fake.statuses[anna.userId]?.text, 'Unterwegs');
    expect(jsonDecode(settings.value!), contains('statusUntil'));

    await tester.pump(const Duration(minutes: 59));
    expect(fake.statuses, isNotEmpty);
    await tester.pump(const Duration(minutes: 2));
    await tester.pumpAndSettle();
    expect(fake.statuses, isEmpty);
    expect(jsonDecode(settings.value!), isNot(contains('statusUntil')));

    fake.statuses[anna.userId] = const StatusInfo(emoji: '', text: 'Weg');
    await tester.pump(const Duration(minutes: 6));
    await tester.pumpAndSettle();
    await tap(tester, 'main-menu');
    expect(find.text('Weg'), findsOneWidget);
    await tap(tester, 'status-button');
    await tap(tester, 'status-remove');
    expect(fake.statuses, isEmpty);
  });

  testWidgets('ein woanders gesetzter Status bleibt stehen', (tester) async {
    final fake = core();
    await start(tester, fake);
    await tap(tester, 'main-menu');
    await tap(tester, 'status-button');
    await tap(tester, 'status-preset-Krank');
    await tap(tester, 'status-until');
    await tester.tap(find.text('Eine Stunde').last);
    await tester.pumpAndSettle();
    await tap(tester, 'status-submit');
    fake.statuses[anna.userId] = const StatusInfo(emoji: '🌴', text: 'Urlaub');
    await tester.pump(const Duration(hours: 1, minutes: 1));
    await tester.pumpAndSettle();
    expect(fake.statuses[anna.userId]?.text, 'Urlaub');
  });

  testWidgets('kann der Server das nicht, steht das da', (tester) async {
    final fake = core()
      ..extrasError = 'Dein Server kann keinen Status speichern';
    await start(tester, fake);
    await tap(tester, 'main-menu');
    await tap(tester, 'status-button');
    await tap(tester, 'status-preset-Krank');
    await tap(tester, 'status-submit');
    expect(
      find.text('Dein Server kann keinen Status speichern'),
      findsOneWidget,
    );
  });
}
