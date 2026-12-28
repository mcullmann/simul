import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/dock/dock_state.dart';
import 'package:messenger/src/dock/dock_window.dart';
import 'package:messenger/src/settings/settings.dart';

import 'support/fakes.dart';

const chat = '!chat:matrix.test';

Future<void> tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Lässt das Fenster der Tests so breit werden, wie Simul es verlangt.
Future<void> follow(WidgetTester tester, FakeDockWindow dock) async {
  await tester.pumpAndSettle();
  tester.view.physicalSize = Size(dock.place?.total ?? 1280, 900);
  await tester.pumpAndSettle();
}

Future<TestApp> start(
  WidgetTester tester,
  FakeDockWindow dock, {
  Map<String, Object?>? settings,
  bool signedIn = true,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = const Size(1280, 900);
  addTearDown(tester.view.reset);
  final app = await pumpApp(
    tester,
    core: FakeCore()..rooms = [room(chat, 'Bert')],
    secrets: MemorySecretStore(value: signedIn ? savedAnna : null),
    settings: MemorySettingsStore(jsonEncode({'dock': ?settings})),
    dock: dock,
  );
  await follow(tester, dock);
  return app;
}

DockSettings saved(TestApp app) => AppSettings.fromJson(
  jsonDecode(app.settings.value!) as Map<String, dynamic>,
).dock;

const docked = {'enabled': true, 'edge': 'right', 'width': 320};

void main() {
  testWidgets('heftet sich über das Menü an und löst sich wieder', (
    tester,
  ) async {
    final dock = FakeDockWindow();
    final app = await start(tester, dock);
    expect(dock.place, isNull);
    expect(find.byKey(const Key('dock-bar')), findsNothing);

    await tap(tester, 'main-menu');
    await tap(tester, 'dock-button');
    await follow(tester, dock);
    expect(dock.place, (
      edge: DockEdge.right,
      reserve: true,
      list: 320,
      total: 320,
    ));
    expect(saved(app).enabled, isTrue);
    expect(find.byKey(const Key('room-$chat')), findsOneWidget);

    await tap(tester, 'dock-release');
    await follow(tester, dock);
    expect(dock.place, isNull);
    expect(find.byKey(const Key('dock-bar')), findsNothing);
    expect(saved(app).enabled, isFalse);
  });

  testWidgets('ein Chat klappt neben der Liste auf und wieder zu', (
    tester,
  ) async {
    final dock = FakeDockWindow();
    await start(tester, dock, settings: docked);
    final edge = dock.place!.total;
    expect(find.byKey(const Key('dock-collapse')), findsNothing);

    await tap(tester, 'room-$chat');
    await follow(tester, dock);
    expect(dock.place!.list, edge);
    expect(dock.place!.total, 880);
    expect(find.byKey(const Key('message-input')), findsOneWidget);
    // Die Liste bleibt am Rand stehen.
    final list = tester.getRect(find.byKey(const Key('shell-list')));
    expect(list.right, 880);
    expect(list.width, 320);

    await tap(tester, 'dock-collapse');
    await follow(tester, dock);
    expect(dock.place!.total, 320);
    expect(find.byKey(const Key('message-input')), findsNothing);
  });

  testWidgets('wechselt den Rand, und die Liste steht wieder außen', (
    tester,
  ) async {
    final dock = FakeDockWindow();
    await start(tester, dock, settings: docked);
    await tap(tester, 'dock-switch');
    expect(dock.place!.edge, DockEdge.left);
    await tap(tester, 'room-$chat');
    await follow(tester, dock);
    expect(tester.getRect(find.byKey(const Key('shell-list'))).left, 0);
  });

  testWidgets('die Community-Leiste bekommt eigenen Platz', (tester) async {
    final dock = FakeDockWindow();
    final app = await start(tester, dock, settings: docked);
    app.core.setCommunities([community('!c:matrix.test', 'Verein')]);
    await follow(tester, dock);
    expect(dock.place!.total, greaterThan(320));
    expect(dock.place!.total, dock.place!.list);
  });

  testWidgets('folgt der Maus: ziehen, breiter machen, wegziehen', (
    tester,
  ) async {
    final dock = FakeDockWindow();
    final app = await start(tester, dock);
    dock.move(DockEdge.left, 340);
    await follow(tester, dock);
    expect(dock.place!.edge, DockEdge.left);
    expect(dock.place!.total, 340);

    dock.move(DockEdge.left, 400);
    await follow(tester, dock);
    expect(saved(app).width, 400);

    await tap(tester, 'room-$chat');
    await follow(tester, dock);
    dock.move(DockEdge.left, 1000);
    await follow(tester, dock);
    expect(saved(app).width, 400);
    expect(saved(app).chatWidth, 600);
    expect(dock.place!.total, 1000);

    dock.move(null, 1000);
    await follow(tester, dock);
    expect(dock.place, isNull);
  });

  testWidgets('zu schmal gezogen springt es auf die kleinste Breite', (
    tester,
  ) async {
    final dock = FakeDockWindow();
    await start(tester, dock, settings: {...docked, 'width': 300});
    dock.place = null;
    dock.move(DockEdge.right, 100);
    await follow(tester, dock);
    expect(dock.place!.total, DockSettings.minWidth);
  });

  testWidgets('rastet nicht ein, wenn man das abgestellt hat', (tester) async {
    final dock = FakeDockWindow();
    await start(tester, dock, settings: {'snap': false});
    dock.move(DockEdge.left, 340);
    await follow(tester, dock);
    expect(dock.place, isNull);
  });

  testWidgets('vor der Anmeldung bleibt das Fenster frei', (tester) async {
    final dock = FakeDockWindow();
    await start(tester, dock, settings: docked, signedIn: false);
    expect(dock.place, isNull);
  });

  testWidgets('ohne Titelleiste gibt es Kreuz und Griff', (tester) async {
    final dock = FakeDockWindow();
    await start(tester, dock, settings: docked);
    await tap(tester, 'dock-close');
    expect(dock.closed, 1);
    await tester.tapAt(tester.getCenter(find.byKey(const Key('dock-grip'))));
    expect(dock.resizes, 1);
  });

  testWidgets('mit Titelleiste genügt die des Systems', (tester) async {
    final dock = FakeDockWindow(
      can: const DockAbilities(dock: true, framed: true),
    );
    await start(tester, dock, settings: docked);
    // Was das System nicht kann, wird auch nicht verlangt.
    expect(dock.place!.reserve, isFalse);
    expect(find.byKey(const Key('dock-close')), findsNothing);
    expect(find.byKey(const Key('dock-grip')), findsNothing);
  });

  testWidgets('die Einstellungen ändern Rand und Platz', (tester) async {
    final dock = FakeDockWindow();
    // Auch ganz schmal passt alles hinein.
    await start(tester, dock, settings: {...docked, 'width': 300});
    await tap(tester, 'main-menu');
    await tap(tester, 'settings-button');
    await tap(tester, 'settings-devices');
    await tap(tester, 'dock-reserve');
    expect(dock.place!.reserve, isFalse);
    await tester.ensureVisible(find.byKey(const Key('dock-edge')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('dock-edge')),
        matching: find.text('Links'),
      ),
    );
    await tester.pumpAndSettle();
    expect(dock.place!.edge, DockEdge.left);
    await tap(tester, 'dock-switch-setting');
    expect(dock.place, isNull);
  });

  testWidgets('unter Wayland steht da, woran es liegt', (tester) async {
    final dock = FakeDockWindow(can: const DockAbilities(wayland: true));
    await start(tester, dock, settings: docked);
    expect(dock.place, isNull);
    await tap(tester, 'main-menu');
    expect(find.byKey(const Key('dock-button')), findsNothing);
    await tap(tester, 'settings-button');
    await tap(tester, 'settings-devices');
    await tester.scrollUntilVisible(
      find.byKey(const Key('dock-impossible')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.textContaining('Wayland'), findsOneWidget);
  });

  testWidgets('auf dem Handy gibt es davon nichts', (tester) async {
    await start(tester, FakeDockWindow(supported: false));
    await tap(tester, 'main-menu');
    expect(find.byKey(const Key('dock-button')), findsNothing);
    await tap(tester, 'settings-button');
    await tap(tester, 'settings-devices');
    expect(find.text('AM BILDSCHIRMRAND'), findsNothing);
  });

  test('unsinnige Breiten aus der Datei schaden nicht', () {
    final dock = DockSettings.fromJson({'width': 5, 'chatWidth': 'x'});
    expect(dock.width, DockSettings.minWidth);
    expect(dock.chatWidth, 560);
    expect(DockSettings.fromJson(dock.toJson()), dock);
    expect(DockSettings.fromJson('kaputt'), const DockSettings());
  });

  testWidgets('spricht mit dem Fenster des Systems', (tester) async {
    const channel = MethodChannel('app.simul/dock');
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'abilities' => {'dock': true, 'reserve': true, 'framed': false},
        'dock' => true,
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const window = NativeDockWindow();
    expect((await window.abilities()).reserve, isTrue);
    expect(
      await window.dock(
        edge: DockEdge.right,
        reserve: true,
        listWidth: 320,
        totalWidth: 880,
      ),
      isTrue,
    );
    expect(calls.last.arguments, {
      'right': true,
      'reserve': true,
      'list': 320.0,
      'total': 880.0,
    });

    final moves = <(DockEdge?, double)>[];
    window.onMoved((edge, width) => moves.add((edge, width)));
    Future<void> tell(Object? edge) => messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('moved', {'edge': edge, 'width': 333.0}),
      ),
      (_) {},
    );
    await tell('left');
    await tell(null);
    expect(moves, [(DockEdge.left, 333.0), (null, 333.0)]);
  });
}
