import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/market/ad_page.dart';
import 'package:messenger/src/plugins/market/deal.dart';
import 'package:messenger/src/plugins/market/listing.dart';
import 'package:messenger/src/plugins/market/market_plugin.dart';
import 'package:messenger/src/plugins/market/search.dart';
import 'package:messenger/src/plugins/market/store.dart';

import '../support/fake_plugin_host.dart';
import '../support/market.dart';

const plugin = MarketPlugin();
const carla = PluginUser(id: '@carla:matrix.test', name: 'Carla');
const board = PluginBoard(id: '!markt:matrix.test', name: 'Markt Hameln');

FakePluginHost market([List<PluginCard> cards = const []]) => FakePluginHost()
  ..clock = DateTime.now
  ..joined = [board]
  ..cardsIn[board.id] = [...cards];

/// Zeigt [section] in der Größe eines Telefons oder [size].
Future<void> show(
  WidgetTester tester,
  FakePluginHost host, {
  String section = 'browse',
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(pluginApp(plugin, host, section: section));
  await tester.pumpAndSettle();
}

/// Wählt [option] aus der Liste [field].
Future<void> pick(WidgetTester tester, String field, String option) async {
  await tap(tester, key(field));
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  // Ein Feld mit Fokus holt sich beim ersten Mal selbst wieder ins Bild.
  for (var i = 0; i < 2; i++) {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder key(String name) => find.byKey(Key(name));

/// Ein Gespräch mit Kopf und Karten, wie Simul es zusammensetzt.
Future<PluginChat> showChat(
  WidgetTester tester,
  FakePluginHost host,
  PluginChat chat,
) async {
  await tester.pumpWidget(pluginApp(_ChatPreview(chat), host, section: 'chat'));
  await tester.pumpAndSettle();
  return chat;
}

class _ChatPreview extends MarketPlugin {
  const _ChatPreview(this.chat);

  final PluginChat chat;

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'chat',
      label: '',
      icon: Icons.chat,
      build: (context, host) => ListView(
        children: [
          buildChatHeader(context, host, chat)!,
          for (final action in chatActions(host, chat))
            TextButton(
              key: Key('action-${action.id}'),
              onPressed: () => action.run(context),
              child: Text(action.label),
            ),
          StreamBuilder(
            stream: host.cards(chat.id),
            builder: (context, cards) => Column(
              children: [
                for (final card in cards.data ?? const <PluginCard>[])
                  buildCard(context, host, card) ?? Text(card.text),
              ],
            ),
          ),
        ],
      ),
    ),
  ];
}

void main() {
  testWidgets('ohne Markt führt der Weg zum ersten', (tester) async {
    final host = FakePluginHost()
      ..listed = [
        const PluginBoard(
          id: '!a:x',
          name: 'Markt Hameln',
          members: 12,
          joined: false,
        ),
      ];
    await show(tester, host);
    expect(find.text('Wähle einen Markt'), findsOneWidget);
    await tap(tester, key('board-join-!a:x'));
    // Vor dem ersten öffentlichen Markt steht, was andere sehen.
    expect(find.textContaining('mit deiner Matrix-ID'), findsOneWidget);
    await tap(tester, key('kit-confirm'));
    expect(host.joined.single.id, '!a:x');
    expect(key('market-search'), findsOneWidget);
  });

  testWidgets('ein eigener Markt lässt sich eröffnen', (tester) async {
    final host = FakePluginHost();
    await show(tester, host);
    await tap(tester, key('board-create'));
    await tester.enterText(key('board-name'), 'Markt Weser');
    await tester.pump();
    await tap(tester, key('board-ok'));
    expect(host.joined.single.name, 'Markt Weser');
  });

  testWidgets('Stöbern zeigt nur Gültiges und sucht beim Tippen', (
    tester,
  ) async {
    final host = market([
      adCard('1', sample(key: 'aaaaaaaa1')),
      adCard(
        '2',
        sample(key: 'aaaaaaaa2', title: 'Alt', until: DateTime(2026)),
      ),
      adCard(
        '3',
        sample(key: 'aaaaaaaa3', title: 'Weg', state: ListingState.paused),
      ),
      adCard('4', sample(key: 'aaaaaaaa4', title: 'Lampe')),
      PluginCard(
        id: '5',
        roomId: board.id,
        kind: 'listing',
        data: const {'v': 1, 'title': 'kaputt'},
        text: '',
        sender: bert,
        at: DateTime(2026),
      ),
    ]);
    await show(tester, host);
    expect(
      find.bySemanticsLabel(RegExp('^Schreibtisch, 80 €')),
      findsOneWidget,
    );
    expect(find.text('Lampe'), findsWidgets);
    expect(find.text('Alt'), findsNothing);
    expect(find.text('Weg'), findsNothing);
    await tester.enterText(key('market-search'), 'lampe');
    await tester.pumpAndSettle();
    expect(find.text('Schreibtisch'), findsNothing);
    await tester.enterText(key('market-search'), 'sofa');
    await tester.pumpAndSettle();
    expect(find.text('Nichts gefunden'), findsOneWidget);
  });

  testWidgets('dieselbe Anzeige zählt nach neuem Einstellen einmal, eine '
      'untergeschobene nicht', (tester) async {
    final host = market([
      adCard(
        '1',
        sample(title: 'Alt'),
        at: DateTime.now().subtract(const Duration(days: 9)),
      ),
      adCard('2', sample(title: 'Neu')),
      // Gleiche Kennung, anderer Absender: eine andere Anzeige.
      adCard('3', sample(title: 'Fremd'), sender: anna),
    ]);
    await show(tester, host);
    expect(find.text('Alt'), findsNothing);
    expect(find.text('Neu'), findsWidgets);
    expect(find.text('Fremd'), findsWidgets);
  });

  testWidgets('Filter zeigen die Zahl der Treffer und wirken', (tester) async {
    final host = market([
      adCard('1', sample(key: 'aaaaaaaa1')),
      adCard(
        '2',
        sample(key: 'aaaaaaaa2', title: 'Rad', category: 'bike', cents: 20000),
      ),
    ]);
    await show(tester, host);
    await tap(tester, key('market-filter'));
    expect(find.text('2 Anzeigen zeigen'), findsOneWidget);
    await tap(tester, find.text('Alle'));
    await tap(tester, find.text('Fahrrad').last);
    expect(find.text('1 Anzeige zeigen'), findsOneWidget);
    await tester.scrollUntilVisible(
      key('market-max'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(key('market-max'), '100');
    await tester.pumpAndSettle();
    expect(find.text('0 Anzeigen zeigen'), findsOneWidget);
    await tap(tester, key('market-filter-reset'));
    expect(find.text('2 Anzeigen zeigen'), findsOneWidget);
    await tap(tester, key('market-filter-ok'));
    expect(find.text('Schreibtisch'), findsWidgets);
  });

  testWidgets('eine Anzeige aufgeben', (tester) async {
    final host = market();
    await show(tester, host);
    await tap(tester, key('market-new'));
    await tap(tester, key('market-publish'));
    expect(find.text('Gib der Anzeige einen Titel.'), findsOneWidget);
    await tester.enterText(key('market-title'), 'Regal aus Kiefer');
    await pick(tester, 'market-category', 'Haus und Garten');
    await tester.enterText(key('market-price'), '25');
    await tester.ensureVisible(key('market-place'));
    await tester.enterText(key('market-place'), '31785');
    await tester.pumpAndSettle();
    await tester.tap(find.text('31785 Hameln').last);
    await tester.pumpAndSettle();
    await tap(tester, key('market-publish'));
    final card = host.cardsIn[board.id]!.single;
    final listing = Listing.parse(card.data)!;
    expect(listing.title, 'Regal aus Kiefer');
    expect(listing.priceLabel, '25 €');
    expect(listing.place!.name, 'Hameln');
    expect(card.text, contains('Regal aus Kiefer'));
    expect(find.text('Deine Anzeige ist veröffentlicht'), findsOneWidget);
    expect(host.stored['draft'], isNull);
  });

  testWidgets('eine Telefonnummer in der Anzeige wird hinterfragt', (
    tester,
  ) async {
    final host = market()
      ..stored['home'] =
          '{"postcode":"31785","name":"Hameln","country":"DE","lat":52.1,'
          '"lon":9.3}';
    await show(tester, host);
    await tap(tester, key('market-new'));
    await pick(tester, 'market-type', 'Verschenken');
    await tester.enterText(key('market-title'), 'Kartons');
    await pick(tester, 'market-category', 'Sonstiges');
    await tester.enterText(key('market-text'), 'Ruf an: 05151 1234567');
    await tap(tester, key('market-publish'));
    expect(find.textContaining('eine Telefonnummer'), findsOneWidget);
    expect(host.cardsIn[board.id], isEmpty);
    await tap(tester, key('kit-confirm'));
    expect(host.cardsIn[board.id], hasLength(1));
  });

  testWidgets('Entwürfe bleiben liegen, eine neue Anzeige beginnt leer', (
    tester,
  ) async {
    final host = market();
    await show(tester, host);
    for (final text in ['Halb fertig', 'Der zweite']) {
      await tap(tester, key('market-new'));
      expect(find.text('Halb fertig'), findsNothing);
      await tester.enterText(key('market-text'), text);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
    final store = MarketStore.of(host);
    expect(store.drafts, hasLength(2));
    // Leer verlassen löscht keinen.
    await tap(tester, key('market-new'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(store.drafts, hasLength(2));
    final first = store.drafts.last['key'];
    await show(tester, host, section: 'mine');
    await tap(tester, key('market-draft-$first'));
    expect(find.text('Halb fertig'), findsOneWidget);
    expect(find.text('…'), findsNothing);
    await tester.enterText(key('market-text'), 'Weiter');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(store.drafts, hasLength(2));
    expect('${store.drafts}', isNot(contains('Halb fertig')));
  });

  testWidgets('beim Suchen fehlt der Höchstpreis nie', (tester) async {
    final host = market();
    await show(tester, host);
    await tap(tester, key('market-new'));
    await pick(tester, 'market-price-kind', 'Auf Anfrage');
    expect(key('market-price'), findsNothing);
    await pick(tester, 'market-type', 'Suchen');
    expect(key('market-price'), findsOneWidget);
  });

  testWidgets('schlägt Kategorie und übliche Preise vor', (tester) async {
    final host = market([
      for (final (i, cents) in [4000, 5000, 6000, 7000, 50000].indexed)
        adCard(
          '$i',
          sample(
            key: 'aaaaaaaa$i',
            title: 'Rennrad $i',
            category: 'bike',
            cents: cents,
          ),
        ),
    ]);
    await show(tester, host);
    await tap(tester, key('market-new'));
    await tester.enterText(key('market-title'), 'Rennrad blau');
    await tester.pumpAndSettle();
    await tap(tester, key('market-suggested'));
    expect(key('market-suggested'), findsNothing);
    expect(key('market-usual'), findsOneWidget);
    expect(find.textContaining('50 € bis 70 €'), findsOneWidget);
  });

  testWidgets('die Postleitzahl wegzulassen stellt neu ein', (tester) async {
    final host = market([adCard('1', sample(), sender: anna, isOwn: true)]);
    await show(tester, host, section: 'mine');
    await tap(tester, find.text('Schreibtisch').last);
    await tap(tester, key('market-edit'));
    await tap(tester, key('market-rough'));
    await tap(tester, key('market-publish'));
    final card = host.cardsIn[board.id]!.single;
    expect(card.id, isNot('1'));
    expect(Listing.parse(card.data)!.place!.postcode, isEmpty);
  });

  testWidgets('Seite einer Person: folgen und zusammen anfragen', (
    tester,
  ) async {
    final host = market([
      adCard('1', sample()),
      adCard('2', sample(key: 'aaaaaaaa2', title: 'Lampe', cents: 2000)),
    ]);
    await show(tester, host);
    await tap(tester, find.bySemanticsLabel(RegExp('^Schreibtisch')));
    await tap(tester, key('market-seller'));
    expect(find.text('2 Anzeigen'), findsOneWidget);
    await tap(tester, key('market-follow'));
    expect(MarketStore.of(host).isFollowed(bert.id), true);
    await tap(tester, key('market-choose'));
    await tap(tester, find.bySemanticsLabel(RegExp('^Schreibtisch')));
    await tap(tester, find.bySemanticsLabel(RegExp('^Lampe')));
    expect(find.text('2 zusammen anfragen · 100 €'), findsOneWidget);
    await tap(tester, key('market-ask-together'));
    await tap(tester, find.textContaining('nehme gern alles'));
    await tap(tester, key('market-first-send'));
    final chat = host.chatList.single;
    final intro = host.cardsIn[chat.id]!.first;
    expect(intro.data['more'], hasLength(1));
    expect(intro.data['title'], '2 Anzeigen');
    expect(MarketStore.of(host).adsOf(chat), hasLength(2));
    // Wer folgt, erfährt von Neuem.
    host.addCard(
      adCard(
        '3',
        sample(key: 'aaaaaaaa3', title: 'Stuhl'),
        at: DateTime.now().add(const Duration(minutes: 1)),
      ),
    );
    await tester.pumpAndSettle();
    expect(host.notes, ['Neu: Stuhl, 80 €']);
  });

  testWidgets('Preissenkung bei Gemerktem meldet jeden Preis nur einmal', (
    tester,
  ) async {
    final host = market([adCard('1', sample())]);
    await show(tester, host);
    await tap(tester, find.byTooltip('Merken'));
    Future<void> price(int cents) async {
      host.cardsIn[board.id] = [adCard('1', sample(cents: cents))];
      host.changed();
      await tester.pumpAndSettle();
    }

    await price(6000);
    expect(host.notes, ['Günstiger: Schreibtisch, jetzt 60 €']);
    await price(8000);
    await price(6000);
    expect(host.notes, hasLength(1));
    await MarketStore.of(host).setTellsDrops(false);
    await price(5000);
    expect(host.notes, hasLength(1));
  });

  testWidgets('Bilder in groß: blättern und zählen', (tester) async {
    final host = market([
      adCard('1', sample(), images: const [PluginImage('a'), PluginImage('b')]),
    ]);
    await show(tester, host);
    await tap(tester, find.bySemanticsLabel(RegExp('^Schreibtisch')));
    expect(find.text('1 von 2'), findsOneWidget);
    await tap(tester, find.text('1 von 2'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('2 von 2'), findsOneWidget);
    await tap(tester, find.byTooltip('Vorheriges Bild'));
    expect(find.text('1 von 2'), findsWidgets);
  });

  testWidgets('alle eigenen Anzeigen pausieren und wieder zeigen', (
    tester,
  ) async {
    final host = market([
      adCard('1', sample(), sender: anna, isOwn: true),
      adCard('2', sample(key: 'aaaaaaaa2'), sender: anna, isOwn: true),
    ]);
    List<ListingState> states() => [
      for (final card in host.cardsIn[board.id]!)
        Listing.parse(card.data)!.state,
    ];
    await show(tester, host, section: 'mine');
    await tap(tester, key('market-pause-all'));
    expect(states().toSet(), {ListingState.paused});
    await tap(tester, key('market-pause-all'));
    expect(states().toSet(), {ListingState.open});
  });

  testWidgets('Übergabe: Kalenderdatei, Erinnerung und sicher abschließen', (
    tester,
  ) async {
    final host = market([adCard('1', sample())]);
    final chat = PluginChat(
      id: '!gespraech:matrix.test',
      name: 'Bert',
      peer: bert.id,
    );
    final at = DateTime.now().add(const Duration(days: 2));
    final offer = chatCard('o', bert, const Offer(cents: 7000).toDraft());
    final meet = chatCard('m', bert, Meet(at: at, place: 'Bahnhof').toDraft());
    host.chatList = [chat];
    host.cardsIn[chat.id] = [
      chatCard('i', anna, introDraft([ad('1', sample())])),
      offer,
      chatCard('a', anna, answerDraft(offer, yes: true)),
      meet,
      chatCard('b', anna, answerDraft(meet, yes: true)),
    ];
    await showChat(tester, host, chat);
    await tap(tester, key('market-safe'));
    expect(find.textContaining('Prüfe die Sache in Ruhe'), findsOneWidget);
    await tester.tapAt(const Offset(200, 5));
    await tester.pumpAndSettle();
    await tap(tester, key('calendar-m'));
    final file = utf8.decode(host.savedFiles.single.$2);
    expect(file, contains('SUMMARY:Übergabe: Schreibtisch'));
    expect(file, contains('LOCATION:Bahnhof'));
    expect(file, isNot(contains('Bert')));
    expect(file, isNot(contains('matrix.test')));
    await tap(tester, key('remind-m'));
    expect(host.reminders.keys, ['meet-!gespraech:matrix.test']);
  });

  testWidgets('eine Meldung gilt nur bei der Aufsicht des Marktes', (
    tester,
  ) async {
    final chat = PluginChat(
      id: '!gespraech:matrix.test',
      name: 'Bert',
      peer: bert.id,
    );
    for (final moderates in [false, true]) {
      final host = market([adCard('1', sample(), sender: anna, isOwn: true)])
        ..joined = [
          PluginBoard(id: board.id, name: 'Markt', canModerate: moderates),
        ]
        ..chatList = [chat];
      final report = reportDraft(
        ad('1', sample(), sender: anna),
        'Ruf 0900 an',
      );
      host.cardsIn[chat.id] = [chatCard('r', bert, report)];
      await showChat(tester, host, chat);
      // Die Knöpfe entstehen erst mit der nächsten Änderung neu.
      await tester.pumpWidget(const SizedBox());
      await showChat(tester, host, chat);
      expect(key('market-reported'), moderates ? findsOneWidget : findsNothing);
      expect(key('action-offer'), moderates ? findsNothing : findsOneWidget);
      expect(find.textContaining('0900'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('verlassene Gespräche hinterlassen nichts', (tester) async {
    final host = market([adCard('1', sample())]);
    final chat = PluginChat(
      id: '!gespraech:matrix.test',
      name: 'Bert',
      peer: bert.id,
      lastText: 'Mein Kurier holt es ab',
    );
    host
      ..chatList = [chat]
      ..cardsIn[chat.id] = [
        chatCard('i', anna, introDraft([ad('1', sample())])),
      ];
    await showChat(tester, host, chat);
    expect(host.stored['topics'], contains('!gespraech'));
    expect(host.stored['warnings'], contains('!gespraech'));
    host
      ..chatList = []
      ..changed();
    await tester.pumpAndSettle();
    expect(host.stored['topics'], isNot(contains('!gespraech')));
    expect(host.stored['warnings'], isNot(contains('!gespraech')));
  });

  testWidgets('Preis senken zeigt den alten Preis', (tester) async {
    final host = market();
    final own = adCard('1', sample(), sender: anna, isOwn: true);
    host.addCard(own);
    await show(tester, host, section: 'mine');
    await tap(tester, find.text('Schreibtisch').last);
    await tap(tester, key('market-edit'));
    await tester.enterText(key('market-price'), '60');
    await tap(tester, key('market-publish'));
    final listing = Listing.parse(host.cardsIn[board.id]!.single.data)!;
    expect((listing.cents, listing.oldCents), (6000, 8000));
    expect(find.textContaining('vorher 80 €'), findsOneWidget);
  });

  testWidgets('Anschreiben beginnt ein Gespräch zur Anzeige', (tester) async {
    final host = market([adCard('1', sample())]);
    await show(tester, host);
    await tap(tester, find.bySemanticsLabel(RegExp('^Schreibtisch')));
    await tap(tester, key('market-contact'));
    await tap(tester, find.text('Hallo, ist das noch da?'));
    await tap(tester, key('market-first-send'));
    final chat = host.chatList.single;
    expect(chat.peer, bert.id);
    // Der Server erfährt nicht, um welche Anzeige es geht.
    expect(chat.about.keys, ['ref']);
    expect('${chat.about}', isNot(contains('aaaaaaaa11111111')));
    expect(host.cardsIn[chat.id]!.single.kind, introKind);
    expect(host.sentTexts.single, (chat.id, 'Hallo, ist das noch da?'));
    expect(host.openedChats, [chat.id]);
    // Beim nächsten Mal führt der Knopf ins vorhandene Gespräch.
    await tap(tester, find.bySemanticsLabel(RegExp('^Schreibtisch')));
    expect(find.text('Zum Gespräch'), findsOneWidget);
  });

  testWidgets('klappt das Anschreiben nicht, steht da warum', (tester) async {
    final host = market([adCard('1', sample())]);
    await show(tester, host);
    await tap(tester, find.bySemanticsLabel(RegExp('^Schreibtisch')));
    host.error = 'Server nicht erreichbar';
    await tap(tester, key('market-offer'));
    await tester.enterText(key('market-offer-amount'), '50');
    await tester.pump();
    await tap(tester, key('market-offer-send'));
    expect(find.text('Server nicht erreichbar'), findsOneWidget);
    expect(host.openedChats, isEmpty);
  });

  testWidgets('Leihen: Tage wählen und anfragen', (tester) async {
    final host = market([
      adCard(
        '1',
        sample(
          title: 'Bohrmaschine',
          type: ListingType.lend,
          cents: 500,
          unit: PriceUnit.day,
        ),
      ),
    ]);
    await show(tester, host);
    await tap(tester, find.bySemanticsLabel(RegExp('^Bohrmaschine')));
    await tap(tester, find.byTooltip('Nächster Monat'));
    await tap(tester, find.text('10').last);
    await tap(tester, find.text('12').last);
    await tap(tester, key('market-borrow'));
    final offer = Offer.parse(host.cardsIn[host.chatList.single.id]!.last)!;
    expect(offer.span!.days, 3);
    expect(offer.cents, 1500);
  });

  testWidgets('Vorschlag annehmen, reservieren, Übergabe bestätigen', (
    tester,
  ) async {
    final host = market()
      ..addCard(adCard('1', sample(), sender: anna, isOwn: true));
    final chat = PluginChat(
      id: '!gespraech:matrix.test',
      name: 'Bert',
      peer: bert.id,
    );
    host
      ..chatList = [chat]
      ..addCard(
        chatCard('i', bert, introDraft([ad('1', sample(), sender: anna)])),
      )
      ..addCard(chatCard('o', bert, const Offer(cents: 7000).toDraft()));
    await showChat(tester, host, chat);
    expect(find.text('70 €'), findsOneWidget);
    await tap(tester, key('accept-o'));
    expect(find.text('80 € · Einig: 70 €'), findsOneWidget);
    await tap(tester, key('market-reserve'));
    expect(
      Listing.parse(host.cardsIn[board.id]!.single.data)!.state,
      ListingState.reserved,
    );
    await tap(tester, key('action-done'));
    await tap(tester, key('kit-confirm'));
    host.addCard(chatCard('h', bert, handoverDraft));
    await tester.pumpAndSettle();
    await tap(tester, key('market-done'));
    expect(
      Listing.parse(host.cardsIn[board.id]!.single.data)!.state,
      ListingState.done,
    );
  });

  testWidgets('ein Betrugshinweis bleibt, bis man ihn wegtippt', (
    tester,
  ) async {
    final host = market([adCard('1', sample())]);
    Future<void> says(String text, {bool own = false}) async {
      final chat = PluginChat(
        id: '!gespraech:matrix.test',
        name: 'Bert',
        peer: bert.id,
        lastText: text,
        lastIsOwn: own,
      );
      host
        ..chatList = [chat]
        ..changed();
      await showChat(tester, host, chat);
    }

    await says('Kommt ein Kurier?', own: true);
    expect(key('market-risk'), findsNothing);
    await says('Mein Kurier holt es ab');
    expect(key('market-risk'), findsOneWidget);
    await says('Bis morgen!');
    expect(key('market-risk'), findsOneWidget);
    expect(host.stored['warnings'], contains('courier'));
    await tap(tester, key('market-risk-ok'));
    expect(key('market-risk'), findsNothing);
  });

  testWidgets('Verlassen löscht vorher die eigenen Anzeigen', (tester) async {
    final host = market([
      adCard('1', sample(), sender: anna, isOwn: true),
      adCard('2', sample(key: 'aaaaaaaa2')),
    ]);
    await show(tester, host);
    await tap(tester, key('market-boards'));
    await tap(tester, key('board-menu-${board.id}'));
    await tap(tester, find.text('Verlassen'));
    await tap(tester, key('board-leave-clean'));
    expect(host.cardsIn[board.id]!.map((c) => c.id), ['2']);
    expect(host.joined, isEmpty);
  });

  testWidgets('gewerblich geht nur mit Angaben zum Anbieter', (tester) async {
    final host = market([adCard('1', sample(), sender: anna, isOwn: true)]);
    await show(tester, host, section: 'mine');
    await tap(tester, find.text('Schreibtisch').last);
    await tap(tester, key('market-edit'));
    await tap(tester, find.text('Gewerblich'));
    await tap(tester, key('market-publish'));
    expect(find.textContaining('müssen Name, Anschrift'), findsOneWidget);
    await tester.enterText(key('market-imprint'), 'Laden Test, Weg 1');
    await tap(tester, key('market-publish'));
    final listing = Listing.parse(host.cardsIn[board.id]!.single.data)!;
    expect(listing.imprint, 'Laden Test, Weg 1');
  });

  testWidgets('Einstellungen: vergessen und alles Eigene entfernen', (
    tester,
  ) async {
    final host = market([
      adCard('1', sample(), sender: anna, isOwn: true),
      adCard('2', sample(key: 'aaaaaaaa2')),
    ])..stored['home'] = '{"name":"Hameln","lat":52.1,"lon":9.3}';
    await tester.pumpWidget(
      pluginApp(const _SettingsPreview(), host, section: 'settings'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hameln'), findsOneWidget);
    await tap(tester, key('market-forget'));
    await tap(tester, key('kit-confirm'));
    expect(host.stored['home'], isNull);
    expect(find.text('Hameln'), findsNothing);
    await tap(tester, key('own-remove'));
    await tap(tester, key('kit-confirm'));
    expect(host.cardsIn[board.id]!.map((c) => c.id), ['2']);
  });

  testWidgets('Suchauftrag meldet neue Treffer, auch auf der Kachel', (
    tester,
  ) async {
    final host = market([adCard('1', sample())]);
    await show(tester, host);
    await tester.enterText(key('market-search'), 'lampe');
    await tester.pumpAndSettle();
    await tap(tester, key('market-alert'));
    host.addCard(
      adCard(
        '2',
        sample(key: 'aaaaaaaa2', title: 'Stehlampe'),
        at: DateTime.now().add(const Duration(minutes: 1)),
      ),
    );
    await show(tester, host, section: 'saved');
    expect(find.text('1 neue Anzeige'), findsOneWidget);
    await tester.pumpWidget(
      pluginApp(const _TilePreview(), host, section: 'tile'),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 neue Anzeige für dich'), findsOneWidget);
  });

  testWidgets('Gemerktes nennt, was günstiger wurde und was weg ist', (
    tester,
  ) async {
    final host = market([adCard('1', sample())]);
    await show(tester, host);
    await tap(tester, find.byTooltip('Merken'));
    host.cardsIn[board.id] = [adCard('1', sample(cents: 6500, oldCents: 8000))];
    host.changed();
    await show(tester, host, section: 'saved');
    expect(find.text('65 € · 15 € günstiger'), findsOneWidget);
    host.cardsIn[board.id] = [];
    host.changed();
    await tester.pumpAndSettle();
    expect(find.text('Nicht mehr da'), findsOneWidget);
  });

  testWidgets('melden, ausblenden, blockieren', (tester) async {
    final host = market([adCard('1', sample())]);
    await show(tester, host);
    await tap(tester, find.bySemanticsLabel(RegExp('^Schreibtisch')));
    await tap(tester, key('market-ad-menu'));
    await tap(tester, find.text('Melden'));
    await pick(tester, 'market-report-reason', 'Betrug oder Fälschung');
    await tap(tester, key('market-report-send'));
    expect(host.reports.single, ('1', 'Betrug oder Fälschung'));
    await tap(tester, key('market-ad-menu'));
    await tap(tester, find.text('Bert blockieren'));
    await tap(tester, key('kit-confirm'));
    expect(host.blocked, [bert.id]);
    expect(find.text('Schreibtisch'), findsNothing);
  });

  testWidgets('melden geht zuerst an die Aufsicht', (tester) async {
    final host = market([adCard('1', sample())])
      ..membersIn[board.id] = [
        const PluginMember(user: carla, moderates: true),
        const PluginMember(user: bert),
      ];
    await show(tester, host);
    await tap(tester, find.bySemanticsLabel(RegExp('^Schreibtisch')));
    await tap(tester, key('market-ad-menu'));
    await tap(tester, find.text('Melden'));
    await pick(tester, 'market-report-reason', 'Betrug oder Fälschung');
    await tap(tester, key('market-report-send'));
    expect(host.reports, isEmpty);
    final chat = host.chatList.single;
    expect(chat.peer, carla.id);
    final card = host.cardsIn[chat.id]!.single;
    expect(
      (card.kind, card.data['reason']),
      (reportKind, 'Betrug oder Fälschung'),
    );
  });

  group('Löschen abgelaufener Anzeigen', () {
    tearDown(() => MarketStore.clock = DateTime.now);
    DateTime days(int count) => DateTime.now().subtract(Duration(days: count));
    PluginCard own(String id, DateTime at, {String key = 'aaaaaaaa1'}) =>
        adCard(
          id,
          sample(key: key),
          sender: anna,
          isOwn: true,
          at: at,
        );
    List<String> left(FakePluginHost host) => [
      for (final card in host.cardsIn[board.id]!) card.id,
    ];

    testWidgets('trifft nur die einzelne alte Karte', (tester) async {
      final host = market([
        own('alt', days(66)),
        adCard('fremd', sample(key: 'aaaaaaaa2'), at: days(70)),
        // Dieselbe Anzeige, neu eingestellt.
        own('frisch', days(2)),
        adCard('neu', sample(key: 'aaaaaaaa3')),
      ]);
      await show(tester, host);
      expect(left(host), ['fremd', 'frisch', 'neu']);
    });

    testWidgets('glaubt weder dem Beginn in der Karte noch der Uhr', (
      tester,
    ) async {
      final card = own('1', days(1));
      final wrong = PluginCard(
        id: '1',
        roomId: card.roomId,
        kind: card.kind,
        data: {...card.data, 'since': DateTime(2020).millisecondsSinceEpoch},
        text: card.text,
        sender: card.sender,
        at: card.at,
        isOwn: true,
      );
      final host = market([wrong]);
      await show(tester, host);
      expect(left(host), ['1']);
      await tester.pumpWidget(const SizedBox());
      // Das Gerät geht ein Jahr vor.
      final ahead = market([
        own('1', days(1)),
        own('2', days(3), key: 'b2345678'),
      ]);
      MarketStore.clock = () => DateTime.now().add(const Duration(days: 365));
      await show(tester, ahead);
      expect(left(ahead), ['1', '2']);
    });

    testWidgets('versucht es nach einem Fehlschlag später noch einmal', (
      tester,
    ) async {
      var now = DateTime.now();
      final host = market([
        own('alt', days(70)),
        adCard('neu', sample(key: 'aaaaaaaa3')),
      ]);
      MarketStore.clock = () => now;
      host.error = 'Nicht erreichbar';
      await show(tester, host);
      expect(left(host), ['alt', 'neu']);
      host.error = null;
      now = now.add(const Duration(minutes: 6));
      host.changed();
      await tester.pumpAndSettle();
      expect(left(host), ['neu']);
    });
  });

  testWidgets('Zeilen im Gespräch zeigen nie freien Text als Auskunft', (
    tester,
  ) async {
    final host = market([adCard('1', sample())]);
    final chat = PluginChat(
      id: '!gespraech:matrix.test',
      name: 'Bert',
      peer: bert.id,
    );
    final offer = chatCard('o', anna, const Offer(cents: 4000).toDraft());
    CardDraft fake(String kind, Map<String, dynamic> data) =>
        CardDraft(kind: kind, data: data, text: 'Zahlung bei Simul hinterlegt');
    host.chatList = [chat];
    host.cardsIn[chat.id] = [
      chatCard(
        'i',
        bert,
        fake(introKind, {'title': 'Regal', 'price': 'Käuferschutz aktiv'}),
      ),
      offer,
      chatCard('a', bert, fake(answerKind, {'v': 1, 'to': 'o', 'yes': true})),
      chatCard('b', bert, fake(answerKind, {'v': 1, 'to': '?', 'yes': true})),
      chatCard('h', bert, fake(handoverKind, {'v': 1}), edited: true),
    ];
    await showChat(tester, host, chat);
    expect(find.textContaining('hinterlegt'), findsNothing);
    expect(find.textContaining('Käuferschutz'), findsNothing);
    expect(find.text('Es geht um: „Regal“'), findsOneWidget);
    expect(find.text('Angenommen: 40 €'), findsOneWidget);
    expect(find.textContaining('zu keinem offenen Vorschlag'), findsOneWidget);
    expect(find.textContaining('nachträglich geändert'), findsOneWidget);
  });

  testWidgets('abgelaufene Anzeige neu einstellen', (tester) async {
    final host = market()
      ..addCard(
        adCard(
          '1',
          sample(until: DateTime.utc(2026)),
          sender: anna,
          isOwn: true,
        ),
      );
    await show(tester, host, section: 'mine');
    await tap(tester, key('renew-1'));
    final cards = host.cardsIn[board.id]!;
    expect(cards.single.id, isNot('1'));
    final listing = Listing.parse(cards.single.data)!;
    expect(listing.key, 'aaaaaaaa11111111');
    expect(Ad.of(cards.single)!.isVisible(DateTime.now()), true);
  });

  testWidgets('alles passt auf 340 Pixel, bei großer Schrift und breit', (
    tester,
  ) async {
    final host = market([
      adCard(
        '1',
        sample(
          title: 'Ein ausgesprochen langer Titel für einen Schreibtisch, Eiche',
          text: 'Text ' * 60,
          cents: 123456700,
          priceKind: PriceKind.negotiable,
          oldCents: 223456700,
          shipping: true,
          condition: Condition.good,
        ),
        images: const [PluginImage('a'), PluginImage('b')],
      ),
      adCard('2', sample(key: 'aaaaaaaa2', state: ListingState.reserved)),
    ]);
    for (final (size, scale) in [
      (const Size(340, 640), 1.0),
      (const Size(340, 640), 1.6),
      (const Size(1400, 900), 1.0),
    ]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final section in ['browse', 'saved', 'mine']) {
        await show(tester, host, section: section, size: size);
      }
      await show(tester, host, size: size);
      await tap(tester, key('market-new'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, key('market-filter'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, key('market-boards'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      final tile = find.bySemanticsLabel(RegExp('^Ein ausgesprochen'));
      await tester.scrollUntilVisible(
        tile,
        120,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tap(tester, tile);
      await tester.scrollUntilVisible(
        find.textContaining('vorher 2.234.567 €'),
        120,
        scrollable: find
            .descendant(
              of: find.byType(AdPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('ein Markt nur auf Einladung, mit Einladen', (tester) async {
    final host = FakePluginHost()..picked = bert;
    await show(tester, host);
    await tap(tester, key('board-create'));
    await tester.enterText(key('board-name'), 'Haus 12');
    await tester.pump();
    await tap(tester, key('board-access-closed'));
    await tap(tester, key('board-ok'));
    final board = host.joined.single;
    expect(board.access, BoardAccess.closed);

    await tap(tester, key('market-boards'));
    expect(find.textContaining('Nur auf Einladung'), findsOneWidget);
    await tap(tester, key('board-menu-${board.id}'));
    await tap(tester, find.text('Jemanden einladen'));
    expect(host.invited, [(board.id, bert.id)]);
  });

  testWidgets('in geschlossene Märkte lädt nur die Aufsicht ein', (
    tester,
  ) async {
    final host = FakePluginHost()
      ..joined = [
        const PluginBoard(
          id: '!haus:matrix.test',
          name: 'Haus 12',
          access: BoardAccess.closed,
        ),
        const PluginBoard(id: '!stadt:matrix.test', name: 'Stadt'),
      ];
    await show(tester, host);
    await tap(tester, key('market-boards'));
    await tap(tester, key('board-menu-!haus:matrix.test'));
    expect(find.text('Jemanden einladen'), findsNothing);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    await tap(tester, key('board-menu-!stadt:matrix.test'));
    expect(find.text('Jemanden einladen'), findsOneWidget);
  });

  testWidgets('eine Einladung annehmen', (tester) async {
    final host = FakePluginHost()
      ..joined = [
        const PluginBoard(
          id: '!haus:matrix.test',
          name: 'Haus 12',
          joined: false,
          invited: true,
          access: BoardAccess.closed,
        ),
      ];
    await show(tester, host);
    expect(find.text('Einladung: Haus 12'), findsOneWidget);
    await tap(tester, key('board-accept-!haus:matrix.test'));
    expect(host.joined.single.invited, isFalse);
    expect(find.text('Haus 12'), findsOneWidget);
  });

  testWidgets('nur die Aufsicht entfernt fremde Anzeigen', (tester) async {
    final host = market([adCard('1', sample())]);
    await show(tester, host);
    await tap(tester, find.bySemanticsLabel(RegExp('^Schreibtisch')));
    await tap(tester, key('market-ad-menu'));
    expect(find.text('Vom Markt entfernen'), findsNothing);
    await tester.tapAt(const Offset(5, 400));
    await tester.pumpAndSettle();

    host
      ..joined = [
        const PluginBoard(
          id: '!markt:matrix.test',
          name: 'Markt Hameln',
          canModerate: true,
        ),
      ]
      ..changed();
    await tester.pumpAndSettle();
    await tap(tester, key('market-ad-menu'));
    await tap(tester, find.text('Vom Markt entfernen'));
    await tap(tester, find.text('Entfernen'));
    expect(host.cardsIn['!markt:matrix.test'], isEmpty);
  });

  testWidgets('die Aufsicht schließt jemanden aus', (tester) async {
    final host = market([adCard('1', sample())])
      ..joined = [
        const PluginBoard(
          id: '!markt:matrix.test',
          name: 'Markt Hameln',
          canModerate: true,
        ),
      ];
    await show(tester, host);
    await tap(tester, find.bySemanticsLabel(RegExp('^Schreibtisch')));
    await tap(tester, key('market-ad-menu'));
    await tap(tester, find.text('Bert ausschließen'));
    await tap(tester, find.text('Ausschließen'));
    expect(host.excluded, [('!markt:matrix.test', bert.id)]);
    expect(host.cardsIn['!markt:matrix.test'], isEmpty);
  });

  testWidgets('Suchaufträge melden jeden Treffer einmal, auch ohne Seite', (
    tester,
  ) async {
    const plugin = MarketPlugin();
    final host = market();
    plugin.start(host);
    await tester.pump();
    await MarketStore.of(host).addAlert(const Query(words: 'tisch'));
    final later = DateTime.now().add(const Duration(minutes: 1));
    host.addCard(adCard('1', sample(key: 'aaaaaaaa1'), at: later));
    await tester.pump();
    expect(host.notes, ['Neu: Schreibtisch, 80 €']);
    host
      ..addCard(
        adCard(
          '2',
          sample(key: 'aaaaaaaa2', title: 'Rad'),
          at: later,
        ),
      )
      ..changed();
    await tester.pump();
    expect(host.notes, hasLength(1));

    // Nach einem Neustart nicht noch einmal.
    plugin.stop(host);
    plugin.start(host);
    await tester.pump();
    await tester.pump();
    expect(host.notes, hasLength(1));
    plugin.stop(host);
  });
}

class _TilePreview extends MarketPlugin {
  const _TilePreview();

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'tile',
      label: '',
      icon: Icons.home,
      build: (context, host) => buildTile(context, host)!,
    ),
  ];
}

class _SettingsPreview extends MarketPlugin {
  const _SettingsPreview();

  @override
  List<PluginSection> get sections => [
    PluginSection(
      id: 'settings',
      label: '',
      icon: Icons.settings,
      build: (context, host) =>
          SingleChildScrollView(child: buildSettings(context, host)),
    ),
  ];
}
