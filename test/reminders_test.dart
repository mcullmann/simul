import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/auth/session_controller.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/settings/settings.dart';

import 'support/example_plugin.dart';
import 'support/fakes.dart';

const _on = '{"areas":[{"id":"brett","enabled":true}]}';
const _discreet =
    '{"areas":[{"id":"brett","enabled":true,"notify":"discreet"}]}';
const _off = '{"areas":[{"id":"brett","enabled":true,"notify":"off"}]}';

Future<(TestApp, ExamplePlugin)> _open(
  WidgetTester tester, {
  String settings = _on,
  FakeCore? core,
  bool plans = true,
}) async {
  final plugin = ExamplePlugin();
  final app = await pumpApp(
    tester,
    core: core ?? FakeCore(),
    secrets: MemorySecretStore(value: savedAnna),
    settings: MemorySettingsStore(settings),
    plugins: [plugin],
    notifier: FakeNotifier()..plans = plans,
  );
  return (app, plugin);
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));

Future<void> _lock(WidgetTester tester) {
  final container = _container(tester);
  return container
      .read(settingsProvider.notifier)
      .change(container.read(settingsProvider).copyWith(lockAfter: () => 5));
}

DateTime _in(Duration time) => DateTime.now().add(time);

void main() {
  testWidgets('Planen, ersetzen und absagen', (tester) async {
    final (app, plugin) = await _open(tester);
    final host = plugin.host!;
    final at = _in(const Duration(hours: 2));
    await host.remind('a', at, 'Müll raus');
    await host.remind('b', _in(const Duration(hours: 1)), 'Anrufen');
    expect(
      [for (final n in app.notifier.planned) (n.title, n.body)],
      [('Brett', 'Anrufen'), ('Brett', 'Müll raus')],
    );
    expect(
      app.notifier.planned.last.at.millisecondsSinceEpoch,
      at.millisecondsSinceEpoch,
    );
    await host.remind('a', at, 'Müll und Papier raus');
    expect(app.notifier.planned, hasLength(2));
    expect(app.notifier.planned.last.body, 'Müll und Papier raus');
    await host.cancelReminder('b');
    // Vergangenes ist dasselbe wie abgesagt.
    await host.remind('a', _in(const Duration(minutes: -1)), 'Müll raus');
    expect(app.notifier.planned, isEmpty);
    expect(app.core.areaValues, isEmpty);
  });

  testWidgets('Diskret steht der Text nicht beim System', (tester) async {
    final (app, plugin) = await _open(tester, settings: _discreet);
    await plugin.host!.remind('a', _in(const Duration(hours: 1)), 'Geheim');
    final note = app.notifier.planned.single;
    expect((note.title, note.body), ('Simul', 'Erinnerung'));
  });

  testWidgets('Mit App-Sperre steht der Text nicht beim System', (
    tester,
  ) async {
    final (app, plugin) = await _open(tester);
    await plugin.host!.remind('a', _in(const Duration(hours: 1)), 'Geheim');
    expect(app.notifier.planned.single.body, 'Geheim');
    await _lock(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(app.notifier.planned.single.body, 'Erinnerung');
  });

  testWidgets('Stumme Bereiche erinnern nicht', (tester) async {
    final (app, plugin) = await _open(tester, settings: _off);
    await plugin.host!.remind('a', _in(const Duration(hours: 1)), 'x');
    expect(app.notifier.planned, isEmpty);
    expect(app.core.areaValues, isNotEmpty);
  });

  testWidgets('Nach dem Abmelden bleibt nichts geplant', (tester) async {
    final (app, plugin) = await _open(tester);
    await plugin.host!.remind('a', _in(const Duration(hours: 1)), 'x');
    expect(app.notifier.planned, hasLength(1));
    final session = _container(tester).read(sessionProvider.notifier);
    await tester.runAsync(session.logout);
    await tester.pumpAndSettle();
    expect(app.notifier.planned, isEmpty);
  });

  testWidgets('Lässt sich der Bestand nicht lesen, bleibt das Geplante', (
    tester,
  ) async {
    final (app, plugin) = await _open(tester);
    await plugin.host!.remind('a', _in(const Duration(hours: 1)), 'x');
    app.core.areaError = const CoreException('kaputt');
    await _lock(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(app.notifier.planned, hasLength(1));
  });

  testWidgets('Ohne Hilfe des Systems holt Simul Verpasstes nach', (
    tester,
  ) async {
    int ago(Duration time) =>
        DateTime.now().subtract(time).millisecondsSinceEpoch;
    final core = FakeCore()
      ..areaValues[('brett', 'simul.reminders')] =
          '{"a":[${ago(const Duration(hours: 3))},"Müll raus"],'
          '"b":[${ago(const Duration(days: 3))},"Uralt"]}';
    final (app, _) = await _open(tester, core: core, plans: false);
    await tester.pumpAndSettle();
    expect(app.notifier.shown, [('area:brett', 'Brett', 'Brett: Müll raus')]);
    expect(core.areaValues, isEmpty);
  });
}
