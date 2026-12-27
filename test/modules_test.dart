import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/settings/settings.dart';
import 'package:messenger/src/skin/skin.dart';
import 'package:messenger/src/ui/modules.dart';
import 'package:messenger/src/ui/parts.dart';

import 'support/fakes.dart';

const bertRoom = '!bert:matrix.test';
const vereinRoom = '!verein:matrix.test';

Skin skinWith(Map<String, dynamic> layout) => Skin.fromJson({
  'format': 1,
  'id': 'test',
  'name': 'Test',
  'layout': layout,
});

FakeCore coreWithChats() => FakeCore()
  ..rooms = [
    room(bertRoom, 'Bert', unread: 3, call: true),
    room(vereinRoom, 'Verein', direct: false),
  ]
  ..messages[bertRoom] = [
    message('1', 'Hallo Anna'),
    message('2', 'Hallo Bert', own: true, minute: 5),
  ]
  ..messages[vereinRoom] = [message('3', 'Training fällt aus', sender: 'Cara')];

/// Startet die App angemeldet mit einem Skin, der [layout] vorgibt.
Future<TestApp> pumpWithLayout(
  WidgetTester tester,
  Map<String, dynamic> layout, {
  FakeCore? core,
  UiModules? modules,
}) => pumpApp(
  tester,
  core: core ?? coreWithChats(),
  secrets: MemorySecretStore(value: savedAnna),
  settings: MemorySettingsStore('{"skin":"test"}'),
  userSkins: [UserSkinFile('test.json', skin: skinWith(layout))],
  modules: modules,
);

Future<void> openRoom(WidgetTester tester, String roomId) async {
  await tester.tap(find.byKey(Key('room-$roomId')));
  await tester.pumpAndSettle();
}

Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('main-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('settings-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('settings-appearance')));
  await tester.pumpAndSettle();
}

void main() {
  group('Aufbau im Skin', () {
    test('ohne Angabe gilt der Aufbau des Standard-Skins', () {
      final skin = Skin.fromJson({'format': 1, 'id': 'meins', 'name': 'Meins'});
      expect(skin.layout.toJson(), const SkinLayout().toJson());
    });

    test('eine Datei nennt nur, was anders sein soll', () {
      final skin = skinWith({'message': 'flat', 'listSide': 'right'});
      expect(skin.layout.message, 'flat');
      expect(skin.layout.listSide, ListSide.right);
      expect(skin.layout.chatTile, const SkinLayout().chatTile);
      expect(skin.layout.listWidth, const SkinLayout().listWidth);
    });

    test('der Aufbau übersteht Schreiben und Lesen', () {
      final skin = skinWith({
        'shell': 'focus',
        'listSide': 'right',
        'listWidth': 300,
        'chatMaxWidth': 700,
        'chatTile': 'card',
        'message': 'flat',
        'composer': 'bar',
      });
      final back = Skin.fromJson(
        jsonDecode(jsonEncode(skin.toJson())) as Map<String, dynamic>,
      );
      expect(back.layout.toJson(), skin.layout.toJson());
    });

    test('fehlerhafte Angaben werden mit Grund abgelehnt', () {
      expect(() => skinWith({'listSide': 'oben'}), throwsFormatException);
      expect(() => skinWith({'listWidth': 20}), throwsFormatException);
      expect(() => skinWith({'chatMaxWidth': 'breit'}), throwsFormatException);
      expect(() => skinWith({'message': 12}), throwsFormatException);
      expect(
        () => Skin.fromJson({
          'format': 1,
          'id': 'test',
          'name': 'Test',
          'layout': 'flach',
        }),
        throwsFormatException,
      );
    });

    test('ein unbekannter Baustein fällt auf den Standard zurück', () {
      final skin = skinWith({'chatTile': 'gibt-es-noch-nicht'});
      expect(skin.layout.chatTile, 'gibt-es-noch-nicht');
      expect(
        UiModules.standard.chatTile(skin.layout.chatTile),
        same(UiModules.standard.chatTile('standard')),
      );
    });
  });

  group('Rahmen', () {
    testWidgets('die Chatliste steht links', (tester) async {
      await pumpWithLayout(tester, {});
      await openRoom(tester, bertRoom);
      expect(
        tester.getTopLeft(find.byKey(const Key('room-$bertRoom'))).dx,
        lessThan(tester.getTopLeft(find.byKey(const Key('message-list'))).dx),
      );
    });

    testWidgets('die Chatliste steht auf Wunsch rechts', (tester) async {
      await pumpWithLayout(tester, {'listSide': 'right'});
      await openRoom(tester, bertRoom);
      expect(
        tester.getTopLeft(find.byKey(const Key('room-$bertRoom'))).dx,
        greaterThan(
          tester.getTopLeft(find.byKey(const Key('message-list'))).dx,
        ),
      );
    });

    testWidgets('die Breite der Chatliste folgt dem Skin', (tester) async {
      await pumpWithLayout(tester, {'listWidth': 280});
      expect(tester.getSize(find.byKey(const Key('shell-list'))).width, 280);
    });

    testWidgets('im Rahmen „focus“ ist immer nur eine Seite zu sehen', (
      tester,
    ) async {
      await pumpWithLayout(tester, {'shell': 'focus'});
      expect(find.byKey(const Key('room-$bertRoom')), findsOneWidget);

      await openRoom(tester, bertRoom);
      expect(find.text('Hallo Anna'), findsOneWidget);
      expect(find.byKey(const Key('room-$bertRoom')), findsNothing);

      await tester.tap(find.byKey(const Key('chat-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('room-$bertRoom')), findsOneWidget);
    });

    testWidgets('der Chat wird auf breiten Fenstern nicht beliebig breit', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(2000, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpWithLayout(tester, {'chatMaxWidth': 700});
      await openRoom(tester, bertRoom);

      final input = tester.getRect(find.byKey(const Key('message-input')));
      final own = tester.getRect(find.byKey(const Key('bubble-2')));
      final other = tester.getRect(find.byKey(const Key('bubble-1')));
      expect(input.width, lessThanOrEqualTo(700));
      expect(own.right - other.left, lessThanOrEqualTo(700));
    });
  });

  group('Jede Variante erfüllt dieselbe Schnittstelle', () {
    for (final id in UiModules.standard.chatTiles.keys) {
      testWidgets('Chatlisten-Eintrag „$id“', (tester) async {
        final app = await pumpWithLayout(tester, {'chatTile': id});

        expect(find.text('Bert'), findsOneWidget);
        expect(find.text('3'), findsOneWidget);
        expect(find.byKey(const Key('room-call-$bertRoom')), findsOneWidget);
        expect(find.text('Verein'), findsOneWidget);

        await openRoom(tester, bertRoom);
        expect(find.text('Hallo Anna'), findsOneWidget);
        expect(app.core.markedRead, contains(bertRoom));
        expect(tester.takeException(), isNull);
      });
    }

    for (final id in UiModules.standard.chatTiles.keys) {
      testWidgets('Chatlisten-Eintrag „$id“ zeigt nicht Gesendetes an', (
        tester,
      ) async {
        final core = FakeCore()
          ..rooms = [
            room(
              bertRoom,
              'Bert',
              preview: preview('Moin', own: true, state: SendState.failed),
            ),
          ];
        await pumpWithLayout(tester, {'chatTile': id}, core: core);
        expect(find.byKey(const Key('room-failed-$bertRoom')), findsOneWidget);
      });
    }

    for (final id in UiModules.standard.chatTiles.keys) {
      testWidgets('Chatlisten-Eintrag „$id“ zeigt eigene Einstellungen', (
        tester,
      ) async {
        final core = FakeCore()
          ..rooms = [
            room(
              bertRoom,
              'Bert',
              favourite: true,
              markedUnread: true,
              notify: Notify.nothing,
            ),
          ];
        await pumpWithLayout(tester, {'chatTile': id}, core: core);
        for (final mark in ['favourite', 'unread', 'muted']) {
          expect(find.byKey(Key('room-$mark-$bertRoom')), findsOneWidget);
        }
        await tester.longPress(find.byKey(const Key('room-$bertRoom')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('notify-all')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    for (final id in UiModules.standard.messageFrames.keys) {
      testWidgets('Nachricht „$id“', (tester) async {
        final app = await pumpWithLayout(tester, {'message': id});
        await openRoom(tester, vereinRoom);
        expect(find.text('Training fällt aus'), findsOneWidget);
        expect(find.text('Cara'), findsOneWidget);

        await tester.longPress(find.byKey(const Key('bubble-3')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('action-reply')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('reply-bar')), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('message-input')),
          'Schade',
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('send-button')));
        await tester.pumpAndSettle();
        expect(find.text('Schade'), findsOneWidget);
        expect(app.core.messages[vereinRoom]!.last.replyTo, isNotNull);
        expect(tester.takeException(), isNull);
      });
    }

    for (final id in UiModules.standard.composers.keys) {
      testWidgets('Eingabefeld „$id“ nimmt auf', (tester) async {
        final app = await pumpWithLayout(tester, {'composer': id});
        await openRoom(tester, bertRoom);
        await tester.tap(find.byKey(const Key('record-button')));
        await tester.pumpAndSettle();
        app.voice.recorders.single.levels.add(0.5);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('recording-time')), findsOneWidget);
        expect(find.byKey(const Key('send-button')), findsOneWidget);
        expect(find.byKey(const Key('message-input')), findsNothing);
        await tester.tap(find.byKey(const Key('recording-cancel')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('message-input')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Eingabefeld „$id“', (tester) async {
        final app = await pumpWithLayout(tester, {'composer': id});
        await openRoom(tester, bertRoom);

        expect(find.byKey(const Key('attach-button')), findsOneWidget);
        await tester.enterText(find.byKey(const Key('message-input')), 'Moin');
        await tester.pump();
        await tester.tap(find.byKey(const Key('send-button')));
        await tester.pumpAndSettle();

        expect(app.core.messages[bertRoom]!.last.body, 'Moin');
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('message-input')))
              .controller!
              .text,
          isEmpty,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Nachrichten', () {
    testWidgets('als Sprechblase steht die eigene Nachricht rechts', (
      tester,
    ) async {
      await pumpWithLayout(tester, {'message': 'bubble'});
      await openRoom(tester, bertRoom);
      final list = tester.getRect(find.byKey(const Key('message-list')));
      expect(
        tester.getCenter(find.text('Hallo Bert')).dx,
        greaterThan(list.center.dx),
      );
      expect(
        tester.getCenter(find.text('Hallo Anna')).dx,
        lessThan(list.center.dx),
      );
    });

    testWidgets('flach stehen alle Nachrichten links, mit Namen', (
      tester,
    ) async {
      await pumpWithLayout(tester, {'message': 'flat'});
      await openRoom(tester, bertRoom);
      final list = tester.getRect(find.byKey(const Key('message-list')));
      expect(
        tester.getTopLeft(find.text('Hallo Bert')).dx,
        tester.getTopLeft(find.text('Hallo Anna')).dx,
      );
      expect(
        tester.getCenter(find.text('Hallo Bert')).dx,
        lessThan(list.center.dx),
      );
      // Auch im Direktchat und bei eigenen Nachrichten steht der Name dabei.
      expect(find.text('Anna'), findsOneWidget);
    });
  });

  group('Eigene Bausteine', () {
    testWidgets('ein neuer Baustein ist ein Eintrag im Verzeichnis', (
      tester,
    ) async {
      final modules = UiModules.standard.copyWith(
        chatTiles: {
          'schild': UiModule(
            label: 'Schild',
            build: (context, ChatTileData data) => TextButton(
              key: Key('room-${data.id}'),
              onPressed: data.onTap,
              child: Text('» ${data.name} «'),
            ),
          ),
        },
      );
      await pumpWithLayout(tester, {'chatTile': 'schild'}, modules: modules);

      expect(find.text('» Bert «'), findsOneWidget);
      await openRoom(tester, bertRoom);
      expect(find.text('Hallo Anna'), findsOneWidget);
    });
  });

  group('Aufbau in den Einstellungen', () {
    testWidgets('der Nutzer überstimmt den Skin und es bleibt gespeichert', (
      tester,
    ) async {
      final app = await pumpApp(
        tester,
        core: coreWithChats(),
        secrets: MemorySecretStore(value: savedAnna),
      );
      await openSettings(tester);
      await tester.ensureVisible(find.byKey(const Key('layout-message-flat')));
      await tester.tap(find.byKey(const Key('layout-message-flat')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-close')));
      await tester.pumpAndSettle();

      expect(jsonDecode(app.settings.value!)['layout'], {'message': 'flat'});
      await openRoom(tester, bertRoom);
      expect(
        tester.getTopLeft(find.text('Hallo Bert')).dx,
        tester.getTopLeft(find.text('Hallo Anna')).dx,
      );
    });

    testWidgets('gespeicherter Aufbau gilt beim Start, „wie im Skin“ hebt ihn '
        'auf', (tester) async {
      final app = await pumpApp(
        tester,
        core: coreWithChats(),
        secrets: MemorySecretStore(value: savedAnna),
        settings: MemorySettingsStore('{"layout":{"listSide":"right"}}'),
      );
      await openRoom(tester, bertRoom);
      expect(
        tester.getTopLeft(find.byKey(const Key('room-$bertRoom'))).dx,
        greaterThan(
          tester.getTopLeft(find.byKey(const Key('message-list'))).dx,
        ),
      );

      await openSettings(tester);
      await tester.ensureVisible(find.byKey(const Key('layout-listSide-skin')));
      await tester.tap(find.byKey(const Key('layout-listSide-skin')));
      await tester.pumpAndSettle();
      expect(jsonDecode(app.settings.value!)['layout'], isEmpty);
    });

    testWidgets('unlesbarer Aufbau in den Einstellungen wird übergangen', (
      tester,
    ) async {
      await pumpApp(
        tester,
        core: coreWithChats(),
        secrets: MemorySecretStore(value: savedAnna),
        settings: MemorySettingsStore('{"layout":{"listSide":"oben"}}'),
      );
      expect(find.text('Bert'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
