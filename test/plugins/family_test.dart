import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/circle/circle.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugins/family/family_plugin.dart';
import 'package:messenger/src/plugins/family/store.dart';
import 'package:messenger/src/plugins/family/things.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/rounds.dart';
import '../support/shots.dart';

const _plugin = FamilyPlugin();

PluginCard _event(Occasion o, String key) =>
    testCard(occasionKind, o.toData(), key: key);

PluginCard _item(
  String title, {
  String list = shopList,
  String amount = '',
  String who = '',
  DateTime? due,
  DateTime? done,
}) => testCard(
  itemKind,
  Item(
    list: list,
    title: title,
    amount: amount,
    who: who,
    due: due,
    done: done,
  ).toData(),
  key: title.replaceAll(' ', ''),
);

FakePluginHost _host() {
  final today = dayOf(DateTime.now());
  return roundHost(
      board: testBoard(
        name: 'Familie Berg',
        members: 3,
        canModerate: true,
        data: {'v': 1, 'chat': '!chat'},
      ),
    )
    ..chatList = const [
      PluginChat(
        id: '!chat',
        name: 'Familie Berg',
        isGroup: true,
        members: 3,
        lastText: 'Bin um sechs da',
      ),
    ]
    ..membersIn[boardId] = const [
      PluginMember(user: anna, isOwn: true, moderates: true),
      PluginMember(user: bert),
      PluginMember(user: cem),
    ]
    ..cardsIn[boardId] = [
      _event(
        Occasion(
          title: 'Oma',
          type: 'birthday',
          day: DateTime(1947, today.month, today.day),
          repeat: Repeat.yearly,
          born: 1947,
        ),
        'oma',
      ),
      _event(
        Occasion(
          title: 'Kinderarzt',
          type: 'health',
          day: addDays(today, 1),
          minutes: 9 * 60 + 15,
          length: 30,
          place: 'Praxis Dr. Lange',
          groups: [cem.id],
        ),
        'arzt',
      ),
      _event(
        Occasion(
          title: 'Fußball',
          type: 'sport',
          day: addDays(today, 2),
          minutes: 17 * 60,
          length: 90,
          repeat: Repeat.weekly,
          groups: [anna.id, cem.id],
          asks: true,
        ),
        'ball',
      ),
      _item('Milch', amount: '2 l'),
      _item('Brot'),
      _item('Kaffee', done: DateTime.now().subtract(const Duration(hours: 5))),
      _item(
        'Rauchmelder prüfen',
        list: todoList,
        who: anna.id,
        due: addDays(today, -1),
      ),
      _item('Geschenk für Oma', list: todoList, who: bert.id),
      testCard(mealKind, {
        'title': 'Kartoffelsuppe',
        'things': ['1 kg Kartoffeln', 'Milch'],
      }, key: Meal.keyOf(today)),
      testCard(infoKind, {
        'type': 'sizes',
        'title': 'Schuhe Mia',
        'text': '31, breit',
      }, key: 'i1'),
      testCard(
        photoKind,
        {'title': 'Steinhuder Meer'},
        key: 'p1',
        images: [for (var i = 0; i < 5; i++) PluginImage('bild-$i')],
      ),
    ];
}

void main() {
  setUpAll(loadShotFonts);

  testWidgets('anlegen', (tester) async {
    final host = FakePluginHost()..clock = DateTime.now;
    await showPlugin(tester, _plugin, host);
    await takeShot(tester, 'familie-anfang');
    await tapKey(tester, 'circle-found');
    await typeInto(tester, 'kit-text', 'Familie Berg');
    await tapKey(tester, 'kit-text-ok');
    expect(host.joined.single.access, BoardAccess.closed);
    expect(find.text('Familie Berg'), findsOneWidget);
    _plugin.stop(host);
  });

  testWidgets('Heute', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host, size: const Size(390, 1300));
    final year = DateTime.now().year;
    expect(find.text('Oma wird ${year - 1947}'), findsOneWidget);
    expect(find.text('Kinderarzt'), findsOneWidget);
    expect(find.text('Rauchmelder prüfen'), findsOneWidget);
    expect(find.text('Geschenk für Oma'), findsNothing);
    await takeShot(tester, 'familie-heute');
    await tapKey(tester, 'tick-Rauchmelderprüfen');
    expect(find.text('Rauchmelder prüfen'), findsNothing);
    await tapKey(tester, 'go-chat');
    expect(host.openedChats, ['!chat']);
    _plugin.stop(host);
  });

  testWidgets('Kalender: eintragen, zusagen, ausfallen lassen', (tester) async {
    final host = _host();
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'calendar',
      size: const Size(390, 1300),
    );
    await takeShot(tester, 'familie-kalender');
    final day = dayCode(soon());
    await tapKey(tester, 'quick-maybe-ball-$day');
    expect(find.byKey(Key('quick-maybe-ball-$day')), findsNothing);
    await tapKey(tester, 'event-ball-$day');
    await tapKey(tester, 'reply-yes');
    expect(find.text('Dabei (1)'), findsOneWidget);
    await takeShot(tester, 'familie-termin');
    await tapKey(tester, 'event-menu');
    await tapKey(tester, 'event-off');
    await typeInto(tester, 'kit-text', 'Halle gesperrt');
    await tapKey(tester, 'kit-text-ok');
    expect(find.text('Fällt aus'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Fällt aus: Halle gesperrt'), findsOneWidget);
    expect(FamilyStore.of(host).occasion('ball')!.value.repeat, Repeat.weekly);

    await tapKey(tester, 'event-new');
    await typeInto(tester, 'event-title', 'Elternabend');
    await tapKey(tester, 'event-time');
    await tapKey(tester, 'time-19');
    await tapKey(tester, 'event-group-${anna.id}');
    await takeShot(tester, 'familie-eintragen');
    await tapKey(tester, 'form-save');
    final made = Occasion.of(host.cardsIn[boardId]!.last.data)!;
    expect((made.title, made.minutes), ('Elternabend', 19 * 60));
    expect(made.groups, [anna.id]);
    _plugin.stop(host);
  });

  testWidgets('Woche, breiter Monat und große Schrift', (tester) async {
    for (final (name, size, scale) in [
      ('schmal', const Size(390, 1000), 1.0),
      ('breit', const Size(1200, 900), 1.0),
      ('gross', const Size(360, 740), 2.0),
    ]) {
      final host = _host();
      await showPlugin(
        tester,
        _plugin,
        host,
        section: 'calendar',
        size: size,
        textScale: scale,
      );
      expect(tester.takeException(), isNull, reason: name);
      if (name == 'breit') await takeShot(tester, 'familie-monat-breit');
      await tapKey(tester, 'view-week');
      expect(find.byKey(const Key('week-next')), findsOneWidget);
      expect(tester.takeException(), isNull, reason: name);
      await takeShot(tester, 'familie-woche-$name');
      _plugin.stop(host);
    }
  });

  testWidgets('Große Schrift läuft nirgends über', (tester) async {
    for (final section in ['today', 'calendar', 'lists', 'photos']) {
      final host = _host();
      await showPlugin(
        tester,
        _plugin,
        host,
        section: section,
        size: const Size(360, 740),
        textScale: 2,
      );
      expect(tester.takeException(), isNull, reason: section);
      _plugin.stop(host);
    }
  });

  testWidgets('Einkauf: eintragen, abhaken, wieder brauchen', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host, section: 'lists');
    await typeInto(tester, 'item-text', '6 Eier');
    await tapKey(tester, 'item-add');
    expect(find.text('Eier'), findsOneWidget);
    await tapKey(tester, 'again-Kaffee');
    expect(find.byKey(const Key('tick-Kaffee')), findsOneWidget);
    await tapKey(tester, 'tick-Milch');
    expect(find.byKey(const Key('again-Milch')), findsOneWidget);
    await takeShot(tester, 'familie-einkauf');
    await tapKey(tester, 'list-todo');
    await takeShot(tester, 'familie-aufgaben');
    await tapKey(tester, 'item-GeschenkfürOma');
    await tapKey(tester, 'who-${anna.id}');
    await tapKey(tester, 'item-save');
    expect(
      FamilyStore.of(host).dueBy(DateTime.now()).map((i) => i.value.title),
      contains('Geschenk für Oma'),
    );
    _plugin.stop(host);
  });

  testWidgets('Zutaten kommen auf den Zettel, was fehlt', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'go-meals');
    await takeShot(tester, 'familie-essen');
    await tapKey(tester, 'meals-shop');
    await tapKey(tester, 'shop-ok');
    final open = FamilyStore.of(host).open(shopList);
    expect(open.map((i) => i.value.title), contains('Kartoffeln'));
    expect(open.where((i) => i.value.title == 'Milch'), hasLength(1));
    _plugin.stop(host);
  });

  testWidgets('Passwörter gehören nicht hierher', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'go-infos');
    await takeShot(tester, 'familie-nachschlagen');
    await tapKey(tester, 'info-new');
    await typeInto(tester, 'info-title', 'WLAN Passwort');
    await tapKey(tester, 'form-save');
    expect(find.text('Steht hier ein Passwort?'), findsOneWidget);
    _plugin.stop(host);
  });

  testWidgets('Fotos', (tester) async {
    final host = _host()
      ..images = [NewImage(Uint8List(3)), NewImage(Uint8List(3))];
    await showPlugin(tester, _plugin, host, section: 'photos');
    await takeShot(tester, 'familie-fotos');
    await tapKey(tester, 'photo-new');
    await typeInto(tester, 'kit-text', 'Harz');
    await tapKey(tester, 'kit-text-ok');
    expect(host.cardsIn[boardId]!.last.images, hasLength(2));
    await tapKey(tester, 'photo-p1-0');
    await tapKey(tester, 'photo-next');
    expect(find.text('Steinhuder Meer · 2 von 5'), findsOneWidget);
    _plugin.stop(host);
  });
}
