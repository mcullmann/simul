import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/lock/device_unlock.dart';

import 'support/fakes.dart';

const chat = '!chat:matrix.test';

Future<void> tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder get screen => find.byKey(const Key('lock-screen'));

DateTime now = DateTime(2026, 12, 24, 12);

Future<TestApp> start(
  WidgetTester tester, {
  int? after,
  FakeUnlock? unlock,
}) async {
  now = DateTime(2026, 12, 24, 12);
  addTearDown(
    () => tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    ),
  );
  final app = await pumpApp(
    tester,
    core: FakeCore()
      ..rooms = [room(chat, 'Bert')]
      ..messages[chat] = [message('1', 'geheim')],
    secrets: MemorySecretStore(value: savedAnna),
    settings: MemorySettingsStore(jsonEncode({'lockAfter': ?after})),
    unlock: unlock ?? FakeUnlock(),
    clock: () => now,
  );
  await tester.pumpAndSettle();
  return app;
}

Future<void> leave(WidgetTester tester) async {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  // Im Hintergrund zeichnet Flutter nicht.
  await tester.idle();
}

Future<void> comeBack(WidgetTester tester) async {
  for (final state in [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('ohne Sperre fragt niemand', (tester) async {
    final app = await start(tester);
    expect(screen, findsNothing);
    await leave(tester);
    now = now.add(const Duration(days: 1));
    await comeBack(tester);
    expect(app.unlock.asked, 0);
    expect(screen, findsNothing);
  });

  testWidgets('nach dem Start gesperrt, bis das Gerät entsperrt', (
    tester,
  ) async {
    final unlock = FakeUnlock()..answer = Unlock.refused;
    await start(tester, after: 60, unlock: unlock);
    expect((unlock.asked, unlock.hidden), (1, true));
    expect(screen, findsOneWidget);
    expect(find.text('Bert'), findsNothing);
    await tap(tester, 'unlock');
    expect(screen, findsOneWidget);
    unlock.answer = Unlock.done;
    await tap(tester, 'unlock');
    expect(screen, findsNothing);
    expect(find.text('Bert'), findsOneWidget);
  });

  testWidgets('sperrt sich erst nach der gewählten Zeit', (tester) async {
    final app = await start(tester, after: 60);
    expect(app.unlock.asked, 1);
    app.unlock.answer = Unlock.refused;

    await leave(tester);
    now = now.add(const Duration(seconds: 30));
    await comeBack(tester);
    expect(screen, findsNothing);

    await leave(tester);
    now = now.add(const Duration(seconds: 60));
    await comeBack(tester);
    expect(screen, findsOneWidget);
    expect(app.unlock.asked, 2);
  });

  testWidgets('eine zurückgestellte Uhr hilft nicht', (tester) async {
    final app = await start(tester, after: 3600);
    app.unlock.answer = Unlock.refused;
    await leave(tester);
    now = now.subtract(const Duration(minutes: 5));
    await comeBack(tester);
    expect(screen, findsOneWidget);
  });

  testWidgets('Meldungen verraten hinter der Sperre nichts', (tester) async {
    final app = await start(tester, after: 0);
    await leave(tester);
    app.core.hints.add(
      const HintInfo(
        roomId: chat,
        roomName: 'Bert',
        senderName: 'Bert',
        body: 'geheim',
        isInvite: false,
      ),
    );
    await tester.idle();
    expect(app.notifier.shown.single, (chat, 'Simul', 'Neue Nachricht'));
  });

  testWidgets('ein- und ausschalten braucht die Entsperrung', (tester) async {
    final unlock = FakeUnlock()..answer = Unlock.noDeviceLock;
    final app = await start(tester, unlock: unlock);
    await tap(tester, 'main-menu');
    await tap(tester, 'settings-button');
    await tap(tester, 'settings-privacy');
    await tap(tester, 'lock-switch');
    expect(find.textContaining('Richte zuerst'), findsOneWidget);
    expect(find.byKey(const Key('lock-60')), findsNothing);

    unlock.answer = Unlock.done;
    await tap(tester, 'lock-switch');
    await tap(tester, 'lock-300');
    expect(jsonDecode(app.settings.value!)['lockAfter'], 300);
    expect(unlock.hidden, isTrue);

    unlock.answer = Unlock.refused;
    await tap(tester, 'lock-switch');
    expect(jsonDecode(app.settings.value!)['lockAfter'], 300);
    unlock.answer = Unlock.done;
    await tap(tester, 'lock-switch');
    expect(jsonDecode(app.settings.value!)['lockAfter'], isNull);
    expect(unlock.hidden, isFalse);
  });

  testWidgets('ohne Sperre des Geräts bleibt niemand ausgesperrt', (
    tester,
  ) async {
    final unlock = FakeUnlock()..answer = Unlock.noDeviceLock;
    final app = await start(tester, after: 0, unlock: unlock);
    expect(screen, findsNothing);
    expect(jsonDecode(app.settings.value!)['lockAfter'], isNull);
  });
}
