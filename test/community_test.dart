import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/settings/settings.dart';
import 'package:messenger/src/skin/skin.dart';
import 'package:messenger/src/ui/modules.dart';

import 'support/fakes.dart';

const bertRoom = '!bert:matrix.test';
const verein = '!verein:matrix.test';
const allgemein = '!allgemein:matrix.test';
const jugend = '!jugend:matrix.test';
const training = '!training:matrix.test';
const fahrten = '!fahrten:matrix.test';

/// Ein Direktchat und eine Community mit einer Kategorie. Dem Kanal
/// „Fahrten“ ist Anna noch nicht beigetreten.
FakeCore coreWithCommunity({bool manage = false}) => FakeCore()
  ..rooms = [
    room(bertRoom, 'Bert', unread: 1),
    room(allgemein, 'Allgemein', direct: false, unread: 4),
    room(
      training,
      'Training',
      direct: false,
      preview: preview('Heute um acht', sender: 'Cara'),
    ),
  ]
  ..messages[allgemein] = [message('1', 'Willkommen im Verein')]
  ..communities = [
    community(
      verein,
      'Verein',
      manage: manage,
      rooms: [allgemein, training, fahrten],
    ),
  ]
  ..channels[verein] = [
    channelGroup(verein, null, [
      channel(allgemein, 'Allgemein'),
    ], manage: manage),
    channelGroup(jugend, 'Jugend', [
      channel(training, 'Training'),
      channel(fahrten, 'Fahrten', joined: false),
    ], manage: manage),
  ];

Future<TestApp> pump(
  WidgetTester tester,
  FakeCore core, {
  Map<String, dynamic> layout = const {},
  MemorySettingsStore? settings,
}) => pumpApp(
  tester,
  core: core,
  secrets: MemorySecretStore(value: savedAnna),
  settings: settings ?? MemorySettingsStore('{"skin":"test"}'),
  userSkins: [
    UserSkinFile(
      'test.json',
      skin: Skin.fromJson({
        'format': 1,
        'id': 'test',
        'name': 'Test',
        'layout': layout,
      }),
    ),
  ],
);

Finder byKey(String key) => find.byKey(Key(key));

Future<void> tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(byKey(key));
  await tester.tap(byKey(key));
  await tester.pumpAndSettle();
}

Future<void> submit(WidgetTester tester, String text) async {
  await tester.enterText(byKey('dialog-input'), text);
  await tap(tester, 'dialog-submit');
}

void narrow(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('wer nur chattet, sieht nichts von Communities', (tester) async {
    await pump(tester, FakeCore()..rooms = [room(bertRoom, 'Bert')]);
    expect(byKey('community-home'), findsNothing);
    expect(byKey('community-add'), findsNothing);
    expect(
      tester.getSize(byKey('shell-list')).width,
      const SkinLayout().listWidth,
    );
  });

  testWidgets('Kanäle stehen in der Community, nicht in der Chatliste', (
    tester,
  ) async {
    final app = await pump(tester, coreWithCommunity());
    expect(byKey('room-$bertRoom'), findsOneWidget);
    expect(byKey('room-$allgemein'), findsNothing);

    await tap(tester, 'community-$verein');
    expect(byKey('community-title'), findsOneWidget);
    expect(byKey('room-$bertRoom'), findsNothing);
    expect(find.text('Jugend'), findsOneWidget);
    expect(byKey('channel-$training'), findsOneWidget);

    await tap(tester, 'channel-$allgemein');
    expect(find.text('Willkommen im Verein'), findsOneWidget);
    expect(app.core.markedRead, contains(allgemein));

    await tap(tester, 'community-home');
    expect(byKey('room-$bertRoom'), findsOneWidget);
  });

  testWidgets('die Leiste zählt Ungelesenes getrennt', (tester) async {
    await pump(tester, coreWithCommunity());
    Finder count(String key, String text) =>
        find.descendant(of: byKey(key), matching: find.text(text));
    expect(count('community-home', '1'), findsOneWidget);
    expect(count('community-$verein', '4'), findsOneWidget);
  });

  testWidgets('die Suche in der Chatliste findet auch Kanäle', (tester) async {
    await pump(tester, coreWithCommunity());
    await tester.enterText(byKey('room-search'), 'allg');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(byKey('room-$allgemein'), findsOneWidget);
    expect(byKey('room-$bertRoom'), findsNothing);
  });

  testWidgets('auf Wunsch stehen Kanäle auch in der Chatliste', (tester) async {
    final app = await pump(tester, coreWithCommunity());
    await tap(tester, 'main-menu');
    await tap(tester, 'settings-button');
    await tap(tester, 'settings-chats');
    await tap(tester, 'channels-in-chats-switch');
    await tap(tester, 'settings-close');
    expect(byKey('room-$allgemein'), findsOneWidget);
    expect(jsonDecode(app.settings.value!)['channelsInChats'], isTrue);
  });

  testWidgets('antippen tritt einem Kanal bei und öffnet ihn', (tester) async {
    final app = await pump(tester, coreWithCommunity());
    await tap(tester, 'community-$verein');
    expect(byKey('channel-join-$fahrten'), findsOneWidget);

    await tap(tester, 'channel-$fahrten');
    expect(app.core.joinedChannels, [(verein, fahrten)]);
    expect(byKey('message-input'), findsOneWidget);
    expect(byKey('channel-join-$fahrten'), findsNothing);
  });

  testWidgets('scheitert der Beitritt, steht da warum', (tester) async {
    const closed = '!zu:matrix.test';
    final core = coreWithCommunity()
      ..channels[verein] = [
        channelGroup(verein, null, [channel(closed, 'Zu', joined: false)]),
      ];
    await pump(tester, core);
    await tap(tester, 'community-$verein');
    await tap(tester, 'channel-$closed');
    expect(find.text('Kein Zutritt'), findsOneWidget);
    expect(byKey('message-input'), findsNothing);
    expect(byKey('channel-join-$closed'), findsOneWidget);
  });

  testWidgets('eine zugeklappte Kategorie zeigt nur noch Ungelesenes', (
    tester,
  ) async {
    final core = coreWithCommunity();
    await pump(tester, core);
    await tap(tester, 'community-$verein');
    await tap(tester, 'category-$jugend');
    expect(byKey('channel-$training'), findsNothing);
    expect(byKey('channel-$allgemein'), findsOneWidget);

    core.setRooms([room(training, 'Training', direct: false, unread: 2)]);
    await tester.pumpAndSettle();
    expect(byKey('channel-$training'), findsOneWidget);
  });

  testWidgets('eine Einladung lässt sich annehmen', (tester) async {
    final core = coreWithCommunity()
      ..communities = [community(verein, 'Verein', invite: true)];
    await pump(tester, core);
    await tap(tester, 'community-$verein');
    expect(byKey('channel-list'), findsNothing);
    expect(byKey('community-menu'), findsNothing);

    await tap(tester, 'community-accept');
    expect(byKey('channel-$allgemein'), findsOneWidget);
  });

  testWidgets('nach dem Ablehnen ist wieder die Chatliste da', (tester) async {
    final core = coreWithCommunity()
      ..communities = [community(verein, 'Verein', invite: true)];
    await pump(tester, core);
    await tap(tester, 'community-$verein');
    await tap(tester, 'community-decline');
    expect(byKey('community-home'), findsNothing);
    expect(byKey('room-$bertRoom'), findsOneWidget);
  });

  testWidgets('Community, Kategorie und Kanal anlegen, einladen', (
    tester,
  ) async {
    final app = await pump(tester, FakeCore());
    await tap(tester, 'main-menu');
    await tap(tester, 'new-community');
    await submit(tester, 'Nachbarn');
    const id = '!neue-community:matrix.test';
    expect(find.text('Noch keine Kanäle'), findsOneWidget);
    expect(find.text('Kanal anlegen'), findsOneWidget);

    await tap(tester, 'community-menu');
    await tap(tester, 'category-add');
    await submit(tester, 'Feste');
    const category = '!neue-kategorie:matrix.test';
    await tap(tester, 'channel-add-$category');
    await submit(tester, 'Sommerfest');
    expect(byKey('channel-!neuer-kanal:matrix.test'), findsOneWidget);
    expect(byKey('message-input'), findsOneWidget);

    await tap(tester, 'community-menu');
    await tap(tester, 'community-invite');
    await submit(tester, 'bert');
    expect(find.text('Ungültige Matrix-ID'), findsOneWidget);
    await submit(tester, '@bert:matrix.test');
    expect(app.core.invited, [(id, '@bert:matrix.test')]);
  });

  testWidgets('ohne Rechte gibt es nichts zu verwalten', (tester) async {
    await pump(tester, coreWithCommunity());
    await tap(tester, 'community-$verein');
    expect(byKey('channel-add-$jugend'), findsNothing);
    await tap(tester, 'community-menu');
    expect(byKey('channel-add'), findsNothing);
    expect(byKey('category-add'), findsNothing);
    expect(byKey('community-invite'), findsNothing);
    expect(byKey('community-leave'), findsOneWidget);
  });

  testWidgets('verlassen erst nach Rückfrage', (tester) async {
    final app = await pump(tester, coreWithCommunity());
    await tap(tester, 'community-$verein');
    await tap(tester, 'community-menu');
    await tap(tester, 'community-leave');
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(app.core.communities, hasLength(1));

    await tap(tester, 'community-menu');
    await tap(tester, 'community-leave');
    await tap(tester, 'dialog-confirm');
    expect(app.core.communities, isEmpty);
    expect(byKey('room-$bertRoom'), findsOneWidget);
  });

  testWidgets('eine Benachrichtigung öffnet den Kanal in seiner Community', (
    tester,
  ) async {
    narrow(tester);
    final app = await pump(tester, coreWithCommunity());
    app.notifier.onOpen!(allgemein);
    await tester.pumpAndSettle();
    expect(find.text('Willkommen im Verein'), findsOneWidget);

    await tap(tester, 'chat-back');
    expect(byKey('channel-$allgemein'), findsOneWidget);
  });

  testWidgets('die Benachrichtigung über eine Einladung öffnet sie', (
    tester,
  ) async {
    final app = await pump(
      tester,
      FakeCore()..communities = [community(verein, 'Verein', invite: true)],
    );
    app.notifier.onOpen!(verein);
    await tester.pumpAndSettle();
    expect(byKey('community-accept'), findsOneWidget);
    expect(byKey('message-input'), findsNothing);
  });

  testWidgets('steht die Liste rechts, steht die Leiste ganz außen', (
    tester,
  ) async {
    await pump(tester, coreWithCommunity(), layout: {'listSide': 'right'});
    expect(
      tester.getCenter(byKey('community-$verein')).dx,
      greaterThan(tester.getCenter(byKey('room-$bertRoom')).dx),
    );
  });

  group('Jede Variante erfüllt dieselbe Schnittstelle', () {
    for (final id in UiModules.standard.communityBars.keys) {
      for (final small in [false, true]) {
        testWidgets('Leiste „$id“${small ? ' auf dem Handy' : ''}', (
          tester,
        ) async {
          if (small) narrow(tester);
          await pump(tester, coreWithCommunity(), layout: {'communityBar': id});
          expect(byKey('community-home'), findsOneWidget);
          expect(byKey('community-add'), findsOneWidget);
          await tap(tester, 'community-$verein');
          await tap(tester, 'channel-$allgemein');
          expect(find.text('Willkommen im Verein'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }

    for (final id in UiModules.standard.channels.keys) {
      testWidgets('Kanal „$id“', (tester) async {
        final core = coreWithCommunity()
          ..rooms = [
            room(allgemein, 'Allgemein', direct: false, unread: 4, call: true),
          ];
        await pump(tester, core, layout: {'channel': id});
        await tap(tester, 'community-$verein');
        final tile = byKey('channel-$allgemein');
        expect(
          find.descendant(of: tile, matching: find.text('4')),
          findsOneWidget,
        );
        expect(byKey('channel-call-$allgemein'), findsOneWidget);
        expect(byKey('channel-join-$fahrten'), findsOneWidget);
        await tap(tester, 'channel-$fahrten');
        expect(core.joinedChannels, hasLength(1));
        expect(tester.takeException(), isNull);
      });
    }
  });
}
