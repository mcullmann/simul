import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/home/phone_apps.dart';
import 'package:messenger/src/lock/device_unlock.dart';

import 'support/example_plugin.dart';
import 'support/fakes.dart';

class FakePhone implements PhoneHome {
  FakePhone({this.home = false, this.available = true});

  bool home;
  @override
  final bool available;

  /// Was das System auf die Nachfrage antwortet.
  bool agrees = true;
  final List<String> opened = [];
  final List<String> infos = [];
  List<PhoneApp> installed = [
    PhoneApp(id: 'b/b', name: 'Wetter', icon: png),
    PhoneApp(id: 'a/a', name: 'Kamera', icon: png),
  ];
  final _changes = StreamController<void>.broadcast();
  final _pressed = StreamController<void>.broadcast();

  void press() => _pressed.add(null);
  void change() => _changes.add(null);

  @override
  Stream<void> get changes => _changes.stream;
  @override
  Stream<void> get pressed => _pressed.stream;
  @override
  Future<bool> isHome() async => home;
  @override
  Future<void> use() async {
    home = agrees;
    change();
  }

  @override
  Future<void> leave() async {
    home = false;
    change();
  }

  @override
  Future<List<PhoneApp>> apps() async => [...installed];
  @override
  Future<bool> open(String id) async {
    if (installed.every((app) => app.id != id)) return false;
    opened.add(id);
    return true;
  }

  @override
  Future<void> info(String id) async => infos.add(id);
}

Finder key(String value) => find.byKey(Key(value));

Future<TestApp> start(
  WidgetTester tester,
  FakePhone phone, {
  MemorySettingsStore? settings,
  FakeUnlock? unlock,
}) {
  tester.view
    ..physicalSize = const Size(420, 1100)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return pumpApp(
    tester,
    core: FakeCore()..rooms = [room('!bert', 'Bert')],
    secrets: MemorySecretStore(value: savedAnna),
    settings: settings ?? MemorySettingsStore('{"opensOnStart":true}'),
    plugins: [ExamplePlugin()],
    phone: phone,
    unlock: unlock,
  );
}

Future<void> tap(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('die App-Sperre lässt die Apps des Telefons erreichbar', (
    tester,
  ) async {
    final phone = FakePhone(home: true);
    await start(
      tester,
      phone,
      settings: MemorySettingsStore('{"lockAfter":0}'),
      unlock: FakeUnlock()..answer = Unlock.refused,
    );
    await tester.pumpAndSettle();
    expect(key('lock-screen'), findsOneWidget);
    await tap(tester, 'lock-apps');
    await tester.longPress(key('app-b/b'));
    await tester.pumpAndSettle();
    expect(key('app-info'), findsNothing);
    phone.opened.clear();
    await tap(tester, 'app-a/a');
    expect(phone.opened, ['a/a']);
    expect(key('lock-screen'), findsOneWidget);
  });

  testWidgets('sonst zeigt die Sperre keine Apps', (tester) async {
    await start(
      tester,
      FakePhone(),
      settings: MemorySettingsStore('{"lockAfter":0}'),
      unlock: FakeUnlock()..answer = Unlock.refused,
    );
    await tester.pumpAndSettle();
    expect(key('lock-screen'), findsOneWidget);
    expect(key('lock-apps'), findsNothing);
  });

  testWidgets('Ohne Android gibt es nichts davon', (tester) async {
    await start(tester, FakePhone(available: false));
    expect(key('all-apps'), findsNothing);
    await tap(tester, 'start-areas');
    expect(key('phone-home'), findsNothing);
  });

  testWidgets('Simul wird erst nach der Zustimmung zum Startbildschirm', (
    tester,
  ) async {
    final phone = FakePhone()..agrees = false;
    final settings = MemorySettingsStore();
    await start(tester, phone, settings: settings);
    await tap(tester, 'main-menu');
    await tap(tester, 'areas-button');
    bool on() => tester.widget<SwitchListTile>(key('phone-home')).value;
    await tap(tester, 'phone-home');
    expect(on(), isFalse);
    expect(settings.value, isNot(contains('"opensOnStart":true')));

    phone.agrees = true;
    await tap(tester, 'phone-home');
    expect(on(), isTrue);
    expect(settings.value, contains('"opensOnStart":true'));
    await tap(tester, 'phone-home');
    expect(phone.home, isFalse);
  });

  testWidgets(
    'Alle Apps lassen sich suchen, öffnen und auf die Startseite legen',
    (tester) async {
      final phone = FakePhone(home: true);
      final settings = MemorySettingsStore('{"opensOnStart":true}');
      await start(tester, phone, settings: settings);
      expect(key('app-a/a'), findsNothing);
      await tap(tester, 'all-apps');
      expect(
        tester.getTopLeft(key('app-a/a')).dx,
        lessThan(tester.getTopLeft(key('app-b/b')).dx),
      );
      await tester.longPress(key('app-b/b'));
      await tester.pumpAndSettle();
      await tap(tester, 'app-on-start');
      expect(settings.value, contains('"homeApps":["b/b"]'));

      await tester.enterText(key('apps-search'), 'kam');
      await tester.pumpAndSettle();
      expect(key('app-b/b').hitTestable(), findsNothing);
      await tap(tester, 'app-a/a');
      expect(phone.opened, ['a/a']);

      await tap(tester, 'app-b/b');
      expect(phone.opened, ['a/a', 'b/b']);
      await tester.longPress(key('app-b/b'));
      await tester.pumpAndSettle();
      await tap(tester, 'app-on-start');
      expect(key('app-b/b'), findsNothing);
    },
  );

  testWidgets('Die Suche der Startseite findet Apps', (tester) async {
    final phone = FakePhone(home: true);
    await start(tester, phone);
    await tester.enterText(key('start-search'), 'wett');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(phone.opened, ['b/b']);
  });

  testWidgets('Entfernte Apps verschwinden', (tester) async {
    final phone = FakePhone(home: true);
    await start(
      tester,
      phone,
      settings: MemorySettingsStore('{"opensOnStart":true,"homeApps":["b/b"]}'),
    );
    expect(key('app-b/b'), findsOneWidget);
    phone
      ..installed = [phone.installed.last]
      ..change();
    await tester.pumpAndSettle();
    expect(key('app-b/b'), findsNothing);
  });

  testWidgets('Starttaste und Zurück führen zur Startseite', (tester) async {
    final phone = FakePhone(home: true);
    await start(tester, phone);
    for (final back in [false, true, false]) {
      await tap(tester, 'place-chats');
      expect(key('start-page'), findsNothing);
      if (back) {
        await tester.binding.handlePopRoute();
      } else {
        phone.press();
      }
      await tester.pumpAndSettle();
      expect(key('start-page'), findsOneWidget);
    }
    // Auch über einem offenen Fenster.
    await tap(tester, 'start-areas');
    phone.press();
    await tester.pumpAndSettle();
    expect(key('phone-home'), findsNothing);
    // Von dort geht es nicht weiter zurück.
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(key('start-page'), findsOneWidget);
  });
}
