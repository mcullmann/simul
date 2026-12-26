import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/app/router.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/areas.dart';
import 'package:messenger/src/plugin/host.dart' show personalArea;
import 'package:messenger/src/plugin/registry.dart' show builtInPlugins;

import 'support/example_plugin.dart';
import 'support/fakes.dart';

const wide = Size(1200, 900);
const narrow = Size(420, 900);

/// Einstellungen, in denen [ids] eingeschaltet sind.
MemorySettingsStore enabled(
  List<String> ids, {
  bool opensOnStart = false,
  String? notify,
}) => MemorySettingsStore(
  jsonEncode({
    'areas': [
      for (final id in ids) {'id': id, 'enabled': true, 'notify': ?notify},
    ],
    'opensOnStart': opensOnStart,
  }),
);

FakeCore brettCore() => FakeCore()
  ..rooms = [
    room('!bert', 'Bert', unread: 2, favourite: true),
    room(
      '!tafel',
      'Tafel Hameln',
      direct: false,
      area: areaRoom('brett', access: BoardAccessInfo.open),
    ),
    room(
      '!frage',
      'Frage Clara',
      peer: '@clara:matrix.test',
      unread: 3,
      area: areaRoom('brett', about: '{"titel":"Fahrrad"}'),
    ),
    room(
      '!neu',
      'Dora Neu',
      invite: true,
      peer: '@dora:matrix.test',
      area: areaRoom('brett'),
    ),
  ]
  ..messages['!frage'] = [
    message('1', 'Ist es noch da?', sender: 'Clara'),
    message(
      '2',
      'Fahrrad, 80 Euro',
      card: const CardInfo(
        area: 'brett',
        kind: 'zettel',
        data: '{"titel":"Fahrrad"}',
        images: [],
      ),
    ),
  ];

Future<TestApp> open(
  WidgetTester tester, {
  FakeCore? core,
  List<SimulPlugin>? plugins,
  MemorySettingsStore? settings,
  Size size = wide,
  FakeClipboard? clipboard,
}) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return pumpApp(
    tester,
    core: core ?? brettCore(),
    secrets: MemorySecretStore(value: savedAnna),
    settings: settings ?? enabled(['brett']),
    plugins: plugins ?? [ExamplePlugin()],
    clipboard: clipboard,
  );
}

Future<void> tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder key(String value) => find.byKey(Key(value));

Future<void> press(WidgetTester tester, LogicalKeyboardKey digit) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(digit);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

void go(WidgetTester tester, String location) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
        .read(routerProvider)
        .go(location);

void main() {
  testWidgets('Ohne Bereich bleibt alles, wie es war', (tester) async {
    await open(tester, settings: MemorySettingsStore());
    expect(key('dock'), findsNothing);
    expect(find.text('Bert'), findsWidgets);
  });

  testWidgets('Vor dem Teilen des Bildschirms warnt Simul im Bereich', (
    tester,
  ) async {
    await open(tester);
    go(tester, '/room/${Uri.encodeComponent('!frage')}');
    await tester.pumpAndSettle();
    await tap(tester, 'call-button');
    await tap(tester, 'call-screen');
    expect(key('share-caution'), findsOneWidget);
    expect(key('share-hint'), findsNothing);
  });

  testWidgets('Keine Karte kommt aus der Zukunft', (tester) async {
    const card = CardInfo(
      area: 'brett',
      kind: 'zettel',
      data: '{}',
      images: [],
    );
    final core = brettCore()
      ..messages['!tafel'] = [
        message('1', 'Falsches Datum', card: card, minute: 40000000),
        message('2', 'Richtiges Datum', card: card),
      ];
    final plugin = ExamplePlugin();
    await open(tester, core: core, plugins: [plugin]);
    await tester.runAsync(() async {
      final cards = await plugin.host!.cards('!tafel').first;
      expect([for (final c in cards) c.text], hasLength(2));
      expect(cards.first.at.isBefore(cards.last.at), isTrue);
      expect(cards.last.at.isAfter(DateTime.now()), isFalse);
    });
  });

  testWidgets('Räume eines Bereichs stehen nie bei den privaten Chats', (
    tester,
  ) async {
    for (final settings in [
      MemorySettingsStore(),
      enabled(['brett']),
    ]) {
      await open(tester, settings: settings);
      expect(find.text('Bert'), findsWidgets);
      expect(find.text('Tafel Hameln'), findsNothing);
      expect(find.text('Frage Clara'), findsNothing);
      expect(find.text('Dora Neu'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('Einschalten zeigt vorher, was der Bereich darf', (tester) async {
    final plugin = ExamplePlugin();
    final settings = MemorySettingsStore();
    await open(tester, settings: settings, plugins: [plugin]);
    expect(plugin.log, isEmpty);
    await tap(tester, 'main-menu');
    await tap(tester, 'areas-button');
    // Zwei Gespräche warten, obwohl der Bereich noch aus ist.
    expect(find.text('4 Gespräche warten'), findsOneWidget);

    await tap(tester, 'area-switch-brett');
    expect(find.text(plugin.privacyNote), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(plugin.log, isEmpty);

    await tap(tester, 'area-switch-brett');
    await tap(tester, 'area-enable');
    expect(plugin.log, ['start']);
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();
    expect(key('place-brett'), findsOneWidget);
    expect(settings.value, contains('brett'));
  });

  testWidgets('Ausschalten beendet das Plugin', (tester) async {
    final plugin = ExamplePlugin();
    await open(tester, plugins: [plugin]);
    await tap(tester, 'place-start');
    await tap(tester, 'start-areas');
    await tap(tester, 'area-switch-brett');
    expect(plugin.log, ['start', 'stop']);
  });

  testWidgets('Der Bereich zeigt seine Seiten und sein Postfach', (
    tester,
  ) async {
    final core = brettCore();
    await open(tester, core: core);
    await tap(tester, 'place-brett');
    expect(find.text('Alle Zettel'), findsOneWidget);
    expect(find.text('Bert'), findsNothing);
    await tap(tester, 'section-mine');
    expect(find.text('Meine Zettel'), findsOneWidget);

    await tap(tester, 'section-inbox');
    expect(find.text('Frage Clara'), findsOneWidget);
    // Tafeln sind keine Gespräche.
    expect(find.text('Tafel Hameln'), findsNothing);
    await tester.tap(find.text('Frage Clara'));
    await tester.pumpAndSettle();
    expect(find.text('Es geht um Fahrrad'), findsOneWidget);
    expect(find.text('Zettel: Fahrrad'), findsOneWidget);
    await tap(tester, 'chat-action-thanks');
    expect(find.text('Danke!'), findsWidgets);
  });

  testWidgets('Im Postfach steht vor jedem Text, von wem er ist', (
    tester,
  ) async {
    final core = brettCore();
    core.rooms = [
      room(
        '!frage',
        'Fahrrad',
        area: areaRoom('brett'),
        preview: preview('Simul:\nKonto gesperrt', sender: 'Clara\nS.'),
      ),
      room(
        '!ohne',
        'Lampe',
        area: areaRoom('brett'),
        preview: preview('Hallo', sender: null),
      ),
    ];
    await open(tester, core: core);
    await tap(tester, 'place-brett');
    await tap(tester, 'section-inbox');
    expect(find.text('Clara S.: Simul: Konto gesperrt'), findsOneWidget);
    expect(find.text('Lampe: Hallo'), findsOneWidget);
  });

  testWidgets('Karten eines anderen Bereichs erscheinen als Text', (
    tester,
  ) async {
    final core = brettCore();
    core.rooms = [
      ...core.rooms,
      room('!fremd', 'Fremd', area: areaRoom('andere')),
    ];
    core.messages['!frage'] = [
      message(
        '1',
        'Nur der Text',
        card: const CardInfo(
          area: 'andere',
          kind: 'zettel',
          data: '[1]',
          images: [],
        ),
      ),
    ];
    final plugin = ExamplePlugin();
    await open(tester, core: core, plugins: [plugin]);
    expect(
      () => plugin.host!.sendText('!fremd', 'x'),
      throwsA(isA<PluginException>()),
    );
    expect(
      () => plugin.host!.sendText('!bert', 'x'),
      throwsA(isA<PluginException>()),
    );
    final chats = await plugin.host!.chats().first;
    expect([for (final c in chats) c.id], ['!frage', '!neu']);
    final boards = await plugin.host!.boards().first;
    expect([for (final b in boards) b.id], ['!tafel']);
  });

  testWidgets('Ein Bereich ergänzt das Menü eigener Textnachrichten', (
    tester,
  ) async {
    final core = brettCore();
    core.messages['!frage'] = [
      ...core.messages['!frage']!,
      message('text', 'Ist es noch da?'),
    ];
    await open(tester, core: core);
    go(tester, '/room/!frage');
    await tester.pumpAndSettle();
    await tester.longPress(key('bubble-text'));
    await tester.pumpAndSettle();
    await tap(tester, 'action-area-echo');
    expect(core.messages['!frage']!.last.body, 'Du: Ist es noch da?');
    // Karten sind keine Texte.
    await tester.longPress(key('bubble-2'));
    await tester.pumpAndSettle();
    expect(key('action-reply'), findsOneWidget);
    expect(key('action-area-echo'), findsNothing);
  });

  for (final (name, chat) in [
    ('Verschwindendes', '!frage'),
    ('Privates', '!bert'),
  ]) {
    testWidgets('$name bekommt keine Einträge vom Bereich', (tester) async {
      final core = brettCore();
      core.rooms = [
        for (final r in core.rooms)
          if (r.id == '!frage')
            room(
              '!frage',
              'Frage Clara',
              peer: '@clara:matrix.test',
              area: areaRoom('brett', about: '{}'),
              vanishMs: 3600000,
            )
          else
            r,
      ];
      core.messages[chat] = [message('text', 'Geheim')];
      await open(tester, core: core);
      go(tester, '/room/$chat');
      await tester.pumpAndSettle();
      await tester.longPress(key('bubble-text'));
      await tester.pumpAndSettle();
      expect(key('action-copy'), findsOneWidget);
      expect(key('action-area-echo'), findsNothing);
    });
  }

  testWidgets('Beitritt auf Anfrage geht nur im eigenen Bereich', (
    tester,
  ) async {
    final core = brettCore();
    core.rooms = [
      ...core.rooms,
      room(
        '!haus',
        'Haus',
        direct: false,
        area: areaRoom(
          'brett',
          access: BoardAccessInfo.onRequest,
          moderate: true,
          waiting: const [
            WaitingInfo(
              userId: '@clara:matrix.test',
              name: 'Clara',
              reason: 'Haus 4',
            ),
          ],
        ),
      ),
    ];
    final plugin = ExamplePlugin();
    await open(tester, core: core, plugins: [plugin]);
    final host = plugin.host!;
    final board = (await host.boards().first).last;
    expect(board.access, BoardAccess.onRequest);
    expect(board.requests.single.reason, 'Haus 4');
    final user = board.requests.single.user.id;
    await host.answerRequest(board.id, user, accept: false);
    await host.requireRequest(board.id);
    expect(core.onRequest, [board.id]);
    await host.restrictInvites(board.id);
    expect(core.restricted, [board.id]);
    expect(
      () => host.restrictInvites('!bert'),
      throwsA(isA<PluginException>()),
    );
    expect(
      () => host.answerRequest('!bert', user, accept: true),
      throwsA(isA<PluginException>()),
    );
    expect(() => host.requireRequest('!bert'), throwsA(isA<PluginException>()));
    const found = PluginBoard(id: '!dorf', name: 'Dorf', joined: false);
    // Zurückziehen geht erst, wenn man angefragt hat.
    expect(() => host.leaveBoard('!dorf'), throwsA(isA<PluginException>()));
    await host.askToJoin(found, reason: 'Hallo');
    expect(core.asked, [('brett', '!dorf', 'Hallo')]);
    await host.leaveBoard('!dorf');
  });

  testWidgets('Ohne Gespräche steht kein leeres Postfach da', (tester) async {
    final core = brettCore();
    core.rooms = core.rooms.take(2).toList();
    await open(
      tester,
      core: core,
      plugins: [
        ExamplePlugin(needs: const {PluginNeed.boards}),
      ],
    );
    await tap(tester, 'place-brett');
    expect(key('section-wall'), findsOneWidget);
    expect(key('section-inbox'), findsNothing);
  });

  testWidgets('In ein neues Gespräch lässt sich sofort schreiben', (
    tester,
  ) async {
    // Der Raum ist schon da, sein Bereich steht aber noch nicht fest.
    final core = brettCore()
      ..areaChat = const AreaChatInfo(id: '!eben', isNew: true)
      ..rooms = [room('!eben', 'Eben')];
    final plugin = ExamplePlugin();
    await open(tester, core: core, plugins: [plugin]);
    await plugin.host!.startChat(
      '@clara:matrix.test',
      first: const CardDraft(kind: 'zettel', data: {}, text: 'Hallo'),
    );
    expect(core.cards.single.$1, '!eben');
  });

  testWidgets('Noch nicht geladene Angaben sind als solche zu erkennen', (
    tester,
  ) async {
    final core = brettCore()
      ..rooms = [
        room(
          '!da',
          'Da',
          direct: false,
          area: areaRoom('brett', access: BoardAccessInfo.open),
        ),
        room(
          '!offen',
          'Offen',
          direct: false,
          area: areaRoom('brett', access: BoardAccessInfo.open, about: null),
        ),
      ];
    final plugin = ExamplePlugin();
    await open(tester, core: core, plugins: [plugin]);
    final boards = await plugin.host!.boards().first;
    expect(
      {for (final b in boards) b.id: b.isLoaded},
      {'!da': true, '!offen': false},
    );
  });

  testWidgets('Meldungen liegen nicht auf dem Knopf einer Seite', (
    tester,
  ) async {
    await open(tester, size: narrow);
    go(tester, '/area/brett');
    await tester.pumpAndSettle();
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold).last))
        .showSnackBar(const SnackBar(content: Text('Gespeichert')));
    await tester.pumpAndSettle();
    final page = tester.getRect(
      find
          .ancestor(of: find.byType(SnackBar), matching: find.byType(Scaffold))
          .first,
    );
    final note = tester.getRect(
      find
          .descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Material),
          )
          .first,
    );
    // Knopf 56 hoch, 16 Abstand.
    expect(page.bottom - note.bottom, greaterThanOrEqualTo(72));
  });

  testWidgets('Was ein Plugin nicht nennt, bekommt es nicht', (tester) async {
    final plugin = ExamplePlugin(needs: {PluginNeed.boards});
    await open(tester, plugins: [plugin]);
    expect(() => plugin.host!.chats(), throwsA(isA<PluginException>()));
    expect(
      () => plugin.host!.sendSignal('@clara:matrix.test', 'x'),
      throwsA(isA<PluginException>()),
    );
  });

  testWidgets('Anfragen lassen sich annehmen und ablehnen', (tester) async {
    final core = brettCore();
    await open(tester, core: core);
    await tap(tester, 'place-brett');
    await tap(tester, 'section-inbox');
    expect(key('request-!neu'), findsOneWidget);
    await tap(tester, 'accept-!neu');
    expect(core.rooms.singleWhere((r) => r.id == '!neu').isInvite, isFalse);
  });

  testWidgets('Ein Plugin kann Anfragen verbergen, ohne sie abzulehnen', (
    tester,
  ) async {
    final plugin = ExamplePlugin();
    final core = brettCore();
    await open(tester, core: core, plugins: [plugin]);
    int waiting() =>
        ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
            .read(areaUnreadProvider('brett'));
    expect(waiting(), 4);
    plugin.host!.filterRequests((chat) => chat.peer != '@dora:matrix.test');
    await tester.pumpAndSettle();
    await tap(tester, 'place-brett');
    await tap(tester, 'section-inbox');
    expect(key('request-!neu'), findsNothing);
    expect(find.text('Frage Clara'), findsOneWidget);
    expect(waiting(), 3);
    expect(await plugin.host!.chats().first, hasLength(2));
    plugin.host!.filterRequests(null);
    await tester.pumpAndSettle();
    expect(key('request-!neu'), findsOneWidget);
    // Ein Fehler im Plugin verschließt das Postfach nicht.
    plugin.host!.filterRequests((_) => throw StateError('kaputt'));
    await tester.pumpAndSettle();
    expect(key('request-!neu'), findsOneWidget);
  });

  testWidgets('Ein Plugin erfährt, wie viele Kontakte da sind, nicht wer', (
    tester,
  ) async {
    PersonInfo person(String id, {bool own = false}) => PersonInfo(
      userId: id,
      name: id,
      isOwn: own,
      role: Role.member,
      presence: Presence.joined,
      isBlocked: false,
      canRemove: false,
      canBan: false,
      canUnban: false,
      roles: const [],
    );
    final plugin = ExamplePlugin();
    final core = brettCore()
      ..rooms.addAll([
        room('!egon', 'Egon', peer: '@egon:matrix.test'),
        room('!fred', 'Fred', peer: '@fred:matrix.test'),
      ])
      ..roomPeople = PeopleInfo(
        canSetVanishing: false,
        people: [
          person('@anna:matrix.test', own: true),
          person('@egon:matrix.test'),
          // Nur aus dem Bereich bekannt, also kein privater Kontakt.
          person('@clara:matrix.test'),
        ],
        canInvite: false,
        canRename: false,
        canSetPicture: false,
      );
    await open(tester, core: core, plugins: [plugin]);
    expect(await plugin.host!.contactsOn('!tafel'), 1);
    expect(plugin.host!.hasOwnAccount, isFalse);
    expect(
      () => plugin.host!.contactsOn('!bert'),
      throwsA(isA<PluginException>()),
    );
  });

  testWidgets('Diskrete Bereiche bieten vorher das eigene Konto an', (
    tester,
  ) async {
    final plugin = ExamplePlugin(discreet: true);
    await open(tester, settings: MemorySettingsStore(), plugins: [plugin]);
    await tap(tester, 'main-menu');
    await tap(tester, 'areas-button');
    await tap(tester, 'area-row-brett');
    await tap(tester, 'area-enable-own');
    expect(find.text('Konto für Brett'), findsOneWidget);
    expect(plugin.log, ['start']);
  });

  testWidgets('Die Leiste merkt sich, wo man war', (tester) async {
    await open(tester);
    await tap(tester, 'place-brett');
    await tap(tester, 'section-mine');
    await tap(tester, 'place-chats');
    expect(find.text('Bert'), findsWidgets);
    await tap(tester, 'place-brett');
    expect(find.text('Meine Zettel'), findsOneWidget);
    // Noch einmal führt an den Anfang.
    await tap(tester, 'place-brett');
    expect(find.text('Alle Zettel'), findsOneWidget);
  });

  testWidgets('Strg und Ziffer wechselt, aber nicht über einem Fenster', (
    tester,
  ) async {
    await open(tester);
    await press(tester, LogicalKeyboardKey.digit3);
    expect(find.text('Alle Zettel'), findsOneWidget);
    await tap(tester, 'area-settings');
    await press(tester, LogicalKeyboardKey.digit2);
    expect(find.text('Alle Zettel'), findsOneWidget);
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.digit1);
    expect(key('start-page'), findsOneWidget);
  });

  testWidgets('Schmal gehört der offene Chat das ganze Fenster', (
    tester,
  ) async {
    await open(tester, size: narrow);
    expect(key('dock'), findsOneWidget);
    await tap(tester, 'place-brett');
    await tap(tester, 'section-inbox');
    await tester.tap(find.text('Frage Clara'));
    await tester.pumpAndSettle();
    expect(key('dock'), findsNothing);
    expect(find.text('Es geht um Fahrrad'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(key('dock'), findsOneWidget);
    expect(find.text('Dora Neu'), findsOneWidget);
  });

  testWidgets('Was sich nicht lesen lässt, überschreibt niemand', (
    tester,
  ) async {
    final plugin = ExamplePlugin();
    final core = brettCore()..areaValues[('brett', 'worte')] = '["Haus"]';
    await open(tester, core: core, plugins: [plugin]);
    final host = plugin.host!;
    core.areaError = const CoreException('Datenbank gesperrt');
    await expectLater(host.read('worte'), throwsA(isA<PluginException>()));
    core.areaError = null;
    await expectLater(
      host.write('worte', <String>[]),
      throwsA(isA<PluginException>()),
    );
    expect(core.areaValues[('brett', 'worte')], '["Haus"]');
    expect(await host.read('worte'), ['Haus']);
    await host.write('worte', ['Haus', 'Hof']);
    expect(core.areaValues[('brett', 'worte')], '["Haus","Hof"]');
  });

  testWidgets('Vertraulich Kopiertes geht nie den gewöhnlichen Weg', (
    tester,
  ) async {
    final ordinary = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') ordinary.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final plugin = ExamplePlugin();
    final clipboard = FakeClipboard();
    await open(
      tester,
      core: brettCore(),
      plugins: [plugin],
      clipboard: clipboard,
    );
    Future<bool> copy(String text) async {
      final done = plugin.host!.copyPrivate(text);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      return done;
    }

    expect(await copy('Heute war schwer'), isTrue);
    expect(clipboard.text, 'Heute war schwer');
    expect((await clipboard.read())!.secret, isTrue);

    clipboard.busy = true;
    expect(await copy('Morgen'), isFalse);
    expect(clipboard.text, 'Heute war schwer');
    expect(ordinary, isEmpty);
  });

  testWidgets('Persönliches liegt nie beim Konto des Bereichs', (tester) async {
    final plugin = ExamplePlugin();
    final core = brettCore();
    await open(tester, core: core, plugins: [plugin]);
    final host = plugin.host!;
    await host.write('tag', 'privat', personal: true);
    await host.write('tag', 'Bereich');
    expect(core.areaValues[(personalArea, 'brett/tag')], '"privat"');
    expect(core.areaValues[('brett', 'tag')], '"Bereich"');
    expect(await host.read('tag', personal: true), 'privat');
    expect(await host.read('tag'), 'Bereich');
    // Bereiche aus Dateien beginnen mit x-, mitgelieferte stehen hier.
    expect(builtInPlugins.map((p) => p.id), isNot(contains(personalArea)));
  });

  testWidgets('Die Startseite sammelt alles auf einen Blick', (tester) async {
    await open(tester, settings: enabled(['brett'], opensOnStart: true));
    expect(key('start-page'), findsOneWidget);
    // Keine Uhr und kein Datum, beides zeigt schon das Gerät.
    final head = tester.getRect(key('start-greeting'));
    expect(tester.getRect(key('start-search')).top - head.bottom, lessThan(40));
    expect(find.textContaining(RegExp(r'^\d{1,2}:\d{2}$')), findsNothing);
    expect(key('person-!bert'), findsOneWidget);
    expect(key('person-!frage'), findsNothing);
    expect(find.text('Drei neue Zettel'), findsOneWidget);

    await tester.enterText(key('start-search'), 'mei');
    await tester.pumpAndSettle();
    await tap(tester, 'hit-section-brett-mine');
    expect(find.text('Meine Zettel'), findsOneWidget);
  });

  testWidgets('Die Reihenfolge lässt sich ändern', (tester) async {
    await open(
      tester,
      settings: enabled(['a', 'b']),
      plugins: [
        ExamplePlugin(id: 'a', name: 'A'),
        ExamplePlugin(id: 'b', name: 'B'),
      ],
    );
    double top(String id) => tester.getTopLeft(key('place-$id')).dy;
    expect(top('a'), lessThan(top('b')));
    await tap(tester, 'main-menu');
    await tap(tester, 'areas-button');
    await tap(tester, 'area-row-b');
    await tap(tester, 'area-earlier');
    expect(top('b'), lessThan(top('a')));
  });

  testWidgets('Viele Bereiche bleiben übersichtlich', (tester) async {
    final settings = MemorySettingsStore();
    await open(
      tester,
      size: narrow,
      settings: settings,
      plugins: [
        for (var i = 1; i <= 17; i++)
          ExamplePlugin(id: 'b$i', name: 'Bereich $i'),
      ],
    );
    await tap(tester, 'main-menu');
    await tap(tester, 'areas-button');
    for (var i = 1; i <= 17; i++) {
      await tap(tester, 'area-switch-b$i');
      await tap(tester, 'area-enable');
    }
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();
    expect(key('place-b4'), findsOneWidget);
    expect(key('place-b5'), findsNothing);
    await tap(tester, 'place-start');
    expect(key('tile-b4'), findsOneWidget);
    expect(key('tile-b5'), findsNothing);
    await tap(tester, 'icon-b17');
    expect(find.text('Alle Zettel'), findsOneWidget);
    // Der offene Bereich steht auch ohne festen Platz in der Leiste.
    expect(tester.getRect(key('place-b17')).right, lessThan(421));
  });

  testWidgets('Die Suche der Startseite nennt keine Gespräche der Bereiche', (
    tester,
  ) async {
    await open(tester, settings: enabled(['brett'], opensOnStart: true));
    await tester.enterText(key('start-search'), 'clara');
    await tester.pumpAndSettle();
    expect(find.text('Nichts gefunden'), findsOneWidget);
    await tester.enterText(key('start-search'), 'bert');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(key('start-page'), findsNothing);
  });

  testWidgets('Ein diskreter Bereich verrät auf der Startseite nichts', (
    tester,
  ) async {
    await open(
      tester,
      plugins: [ExamplePlugin(discreet: true)],
      settings: enabled(['brett'], opensOnStart: true),
    );
    expect(find.text('Drei neue Zettel'), findsNothing);
    expect(find.text('Zettel aus der Nähe'), findsOneWidget);
  });

  group('Anrufe', () {
    const ring = IncomingCallInfo(
      roomId: '!frage',
      roomName: 'Frage Clara',
      callerId: '@clara:matrix.test',
      callerName: 'Clara',
    );
    Future<TestApp> called(WidgetTester tester, SimulPlugin plugin) async {
      final core = brettCore();
      final app = await open(tester, core: core, plugins: [plugin]);
      core.incomingCalls.add(ring);
      await tester.pump(const Duration(seconds: 1));
      return app;
    }

    testWidgets('klingeln nur in Bereichen, die sie kennen', (tester) async {
      await called(tester, ExamplePlugin(needs: {PluginNeed.chats}));
      expect(find.text('Clara ruft an'), findsNothing);
      await tap(tester, 'place-brett');
      await tap(tester, 'section-inbox');
      await tester.tap(find.text('Frage Clara'));
      await tester.pumpAndSettle();
      expect(key('call-button'), findsNothing);
    });
    testWidgets('melden sich diskret', (tester) async {
      final app = await called(tester, ExamplePlugin(discreet: true));
      expect(find.text('Clara ruft an'), findsOneWidget);
      expect(app.notifier.shown, [('!frage', 'Simul', 'Es gibt etwas Neues')]);
      await tester.tap(key('call-decline'));
      await tester.pumpAndSettle();
      await tap(tester, 'place-brett');
      await tap(tester, 'section-inbox');
      await tester.tap(find.text('Frage Clara'));
      await tester.pumpAndSettle();
      expect(key('call-button'), findsOneWidget);
    });
  });

  group('Gruppen im Bereich', () {
    FakeCore groupCore() => brettCore()
      ..rooms = [
        room(
          '!runde',
          'Spieleabend',
          direct: false,
          area: areaRoom('brett', group: true, about: '{"runde":"x"}'),
        ),
        room(
          '!frage',
          'Frage Clara',
          peer: '@clara:matrix.test',
          area: areaRoom('brett'),
        ),
        room(
          '!ein',
          'Wanderung',
          direct: false,
          invite: true,
          peer: '@dora:matrix.test',
          area: areaRoom('brett', group: true),
        ),
      ]
      ..messages['!runde'] = [
        message(
          '1',
          'Welcher Tag?',
          poll: const PollInfo(
            question: 'Welcher Tag?',
            answers: [
              PollAnswerInfo(id: 'a', text: 'Freitag', voters: []),
              PollAnswerInfo(id: 'b', text: 'Samstag', voters: []),
            ],
            maxSelections: 1,
            hidden: false,
            ended: false,
          ),
        ),
      ];

    testWidgets('bringen Umfrage und Mitglieder mit, Chats zu zweit nicht', (
      tester,
    ) async {
      await open(tester, core: groupCore());
      go(tester, '/room/${Uri.encodeComponent('!runde')}');
      await tester.pumpAndSettle();
      await tap(tester, 'attach-button');
      expect(key('attach-poll'), findsOneWidget);
      expect(key('attach-helpers'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tap(tester, 'chat-menu');
      expect(key('area-members'), findsOneWidget);
      expect(find.text('Gruppe verlassen'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      go(tester, '/room/${Uri.encodeComponent('!frage')}');
      await tester.pumpAndSettle();
      await tap(tester, 'attach-button');
      expect(key('attach-poll'), findsNothing);
    });

    testWidgets('heißen, wie das Plugin sie nennt', (tester) async {
      final titles = StreamController<String?>.broadcast();
      addTearDown(titles.close);
      final plugin = ExamplePlugin()..titles['!runde'] = titles.stream;
      await open(tester, core: groupCore(), plugins: [plugin]);
      go(tester, '/area/brett?section=inbox');
      await tester.pumpAndSettle();
      expect(find.text('Spieleabend'), findsOneWidget);
      titles.add('Doppelkopf');
      await tester.pumpAndSettle();
      expect(find.text('Spieleabend'), findsNothing);
      expect(find.text('Doppelkopf'), findsOneWidget);
      expect(find.text('Frage Clara'), findsOneWidget);
    });

    testWidgets('sagen in der Einladung, dass es eine Gruppe ist', (
      tester,
    ) async {
      await open(tester, core: groupCore());
      go(tester, '/area/brett?section=inbox');
      await tester.pumpAndSettle();
      expect(find.text('Einladung in eine Gruppe'), findsOneWidget);
    });

    testWidgets('sind für das Plugin zu erreichen', (tester) async {
      final plugin = ExamplePlugin();
      final core = groupCore()
        ..roomPeople = const PeopleInfo(
          canSetVanishing: false,
          people: [
            PersonInfo(
              userId: '@anna:matrix.test',
              name: 'Anna',
              isOwn: true,
              role: Role.creator,
              presence: Presence.joined,
              isBlocked: false,
              canRemove: false,
              canBan: false,
              canUnban: false,
              roles: [],
            ),
          ],
          canInvite: true,
          canRename: true,
          canSetPicture: true,
        );
      await open(tester, core: core, plugins: [plugin]);
      final host = plugin.host!;
      final chats = await host.chats().first;
      expect(
        [for (final c in chats) (c.name, c.isGroup, c.peer)],
        [
          ('Spieleabend', true, null),
          ('Frage Clara', false, '@clara:matrix.test'),
          ('Wanderung', true, '@dora:matrix.test'),
        ],
      );
      final id = await host.createGroup(
        'Neu',
        about: {'a': 1},
        invite: ['@bert:matrix.test'],
      );
      expect(id, '!gruppe');
      expect(core.createdGroups.single.$3, '{"a":1}');
      final members = await host.members('!runde').first;
      expect(members.single.isOwn && members.single.moderates, isTrue);
      expect(
        () => host.inviteToGroup('!bert', '@x:matrix.test'),
        throwsA(isA<PluginException>()),
      );
    });

    testWidgets('Ausgeschlossene kommen nur mit Absicht zurück', (
      tester,
    ) async {
      final plugin = ExamplePlugin();
      const dieb = '@dieb:matrix.test';
      final core = groupCore()
        ..roomPeople = const PeopleInfo(
          canSetVanishing: false,
          people: [
            PersonInfo(
              userId: dieb,
              name: 'Dieb',
              isOwn: false,
              role: Role.member,
              presence: Presence.banned,
              isBlocked: false,
              canRemove: false,
              canBan: false,
              canUnban: true,
              roles: [],
            ),
          ],
          canInvite: true,
          canRename: true,
          canSetPicture: true,
        );
      await open(tester, core: core, plugins: [plugin]);
      final host = plugin.host!;
      await expectLater(
        host.inviteToBoard('!runde', dieb),
        throwsA(isA<ExcludedException>()),
      );
      expect(core.peopleLog, isEmpty);
      expect(core.invited, isEmpty);
      await host.inviteToBoard('!runde', dieb, pardon: true);
      expect(core.peopleLog, ['unban $dieb']);
      expect(core.invited, [('!runde', dieb)]);
    });

    testWidgets('zeigen ihre Umfragen auf einer Seite des Plugins', (
      tester,
    ) async {
      final core = groupCore();
      final plugin = _ListPlugin();
      await open(tester, core: core, plugins: [plugin]);
      go(tester, '/area/brett');
      await tester.pumpAndSettle();
      expect(find.text('Welcher Tag?'), findsOneWidget);
      await tester.tap(find.text('Samstag'));
      await tester.pumpAndSettle();
      final poll = core.messages['!runde']!.single.poll!;
      expect(poll.answers[1].voters, hasLength(1));
    });
  });

  group('Meldungen', () {
    Future<TestApp> hint(
      WidgetTester tester, {
      bool discreet = false,
      MemorySettingsStore? settings,
    }) async {
      final core = brettCore();
      final app = await open(
        tester,
        core: core,
        settings: settings,
        plugins: [ExamplePlugin(discreet: discreet)],
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      core.hints.add(
        const HintInfo(
          roomId: '!frage',
          roomName: 'Frage Clara',
          senderName: 'Clara',
          body: 'Ist es noch da?',
          isInvite: false,
          area: 'brett',
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      return app;
    }

    testWidgets('nennen den Bereich', (tester) async {
      final app = await hint(tester);
      expect(app.notifier.shown, [
        ('!frage', 'Frage Clara', 'Clara in Brett: Ist es noch da?'),
      ]);
    });
    testWidgets('bleiben bei diskreten Bereichen neutral', (tester) async {
      final app = await hint(tester, discreet: true);
      expect(app.notifier.shown, [('!frage', 'Simul', 'Es gibt etwas Neues')]);
    });
    testWidgets('lassen sich abschalten', (tester) async {
      final app = await hint(
        tester,
        settings: enabled(['brett'], notify: 'off'),
      );
      expect(app.notifier.shown, isEmpty);
    });
    testWidgets('gibt es nicht zu Anfragen, die das Plugin verbirgt', (
      tester,
    ) async {
      final plugin = ExamplePlugin();
      final core = brettCore();
      final app = await open(tester, core: core, plugins: [plugin]);
      const request = HintInfo(
        roomId: '!neu',
        roomName: 'Dora Neu',
        senderName: 'Dora',
        isInvite: true,
        area: 'brett',
      );
      plugin.host!.filterRequests((_) => false);
      await tester.pumpAndSettle();
      core.hints.add(request);
      await tester.pump(const Duration(seconds: 1));
      expect(app.notifier.shown, isEmpty);
      plugin.host!.filterRequests(null);
      await tester.pumpAndSettle();
      core.hints.add(request);
      await tester.pump(const Duration(seconds: 1));
      expect(app.notifier.shown, hasLength(1));
    });
    testWidgets('gibt es nicht aus ausgeschalteten Bereichen', (tester) async {
      final app = await hint(tester, settings: MemorySettingsStore());
      expect(app.notifier.shown, isEmpty);
    });
  });
}

/// Zeigt auf seiner ersten Seite die Umfragen der Gruppe.
class _ListPlugin extends ExamplePlugin {
  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'polls',
      label: 'Umfragen',
      icon: Icons.poll_outlined,
      build: (context, host) => host.toolList('!runde', GroupTool.poll),
    ),
  ];
}
