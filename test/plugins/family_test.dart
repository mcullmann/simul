import 'dart:convert';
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
import '../support/fake_vikunja.dart';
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

  testWidgets('Kalenderdatei: erst zeigen, dann für alle eintragen', (
    tester,
  ) async {
    final day = addDays(dayOf(DateTime.now()), 4);
    final code = dayCode(day).replaceAll('-', '');
    String event(String uid, String title) =>
        'BEGIN:VEVENT\r\nUID:$uid\r\nSUMMARY:$title\r\n'
        'DESCRIPTION:PIN 1234\r\nDTSTART;VALUE=DATE:$code\r\nEND:VEVENT\r\n';
    PluginFile file(String title) => PluginFile(
      'schule.ics',
      utf8.encode(
        'BEGIN:VCALENDAR\r\nVERSION:2.0\r\n${event('a', title)}'
        '${event('b', 'Wandertag')}END:VCALENDAR\r\n',
      ),
    );
    final host = _host()..file = file('Elternabend');
    final before = host.cardsIn[boardId]!.length;
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'calendar',
      size: const Size(390, 1300),
    );
    await tapKey(tester, 'calendar-menu');
    await tapKey(tester, 'calendar-import');
    expect(host.cardsIn[boardId], hasLength(before));
    await takeShot(tester, 'familie-einlesen');
    await tapKey(tester, 'import-${icsKey('b')}');
    await tapKey(tester, 'form-save');
    final made = Occasion.of(host.cardsIn[boardId]!.last.data)!;
    expect(host.cardsIn[boardId], hasLength(before + 1));
    expect((made.title, made.day, made.note), ('Elternabend', day, ''));

    // Dieselbe Datei noch einmal: Bekanntes ist nicht vorgewählt, Geändertes
    // ersetzt den Termin.
    host.file = file('Elternabend in der Aula');
    await tapKey(tester, 'calendar-menu');
    await tapKey(tester, 'calendar-import');
    expect(find.textContaining('geändert'), findsOneWidget);
    await tapKey(tester, 'import-${icsKey('b')}');
    await tapKey(tester, 'form-save');
    expect(
      FamilyStore.of(host).on(day).map((h) => h.title),
      contains('Elternabend in der Aula'),
    );
    expect(
      FamilyStore.of(host).on(day).map((h) => h.title),
      isNot(contains('Elternabend')),
    );

    await tapKey(tester, 'calendar-menu');
    await tapKey(tester, 'calendar-export');
    expect(find.textContaining('nicht verschlüsselt'), findsOneWidget);
    await tapKey(tester, 'kit-confirm');
    final saved = utf8.decode(host.savedFiles.single.$2);
    expect(saved, contains('Kinderarzt'));
    expect(saved, isNot(contains(cem.id)));
    _plugin.stop(host);
  });

  testWidgets('Eigener Kalender einbinden', (tester) async {
    final code = dayCode(addDays(dayOf(DateTime.now()), 1)).replaceAll('-', '');
    final host = _host()
      ..connects = const PluginService(
        id: 'muell',
        kind: ServiceKind.ics,
        name: 'Müllabfuhr',
      )
      ..answer = (_) async => ServiceAnswer(
        200,
        utf8.encode(
          'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:m\r\n'
          'SUMMARY:Papiertonne\r\nDTSTART;VALUE=DATE:$code\r\nEND:VEVENT\r\n'
          'END:VCALENDAR\r\n',
        ),
      );
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'calendar',
      size: const Size(390, 1300),
    );
    await tapKey(tester, 'calendar-menu');
    await tapKey(tester, 'calendar-feeds');
    await tapKey(tester, 'connect-ics');
    expect(find.textContaining('1 Termin'), findsOneWidget);
    await takeShot(tester, 'familie-eigene-kalender');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Papiertonne'), findsWidgets);
    await takeShot(tester, 'familie-kalender-fremd');
    expect(
      host.cardsIn[boardId]!.map((c) => '${c.data}').join(),
      isNot(contains('Papiertonne')),
    );
    _plugin.stop(host);
  });

  testWidgets('Aus Vikunja übernehmen und dorthin kopieren', (tester) async {
    final vikunja = FakeVikunja();
    final project = vikunja.addProject('Haus');
    final task = vikunja.addTask(project, 'Dachrinne reinigen');
    vikunja.addTask(project, 'Überraschung für Bert');
    final host = _host()
      ..serviceList = const [
        PluginService(
          id: 'v',
          kind: ServiceKind.vikunja,
          name: 'Vikunja',
          canWrite: true,
        ),
      ]
      ..answer = vikunja.serve;
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'lists',
      size: const Size(390, 1300),
    );
    await tapKey(tester, 'list-todo');
    await tapKey(tester, 'from-vikunja');
    await tapKey(tester, 'vikunja-project');
    await tester.tap(find.text('Haus').last);
    await tester.pumpAndSettle();
    await tapKey(tester, 'vikunja-task-$task');
    await tapKey(tester, 'vikunja-finish');
    await takeShot(tester, 'familie-vikunja');
    await tapKey(tester, 'vikunja-take');
    expect(find.text('Dachrinne reinigen'), findsOneWidget);
    expect(vikunja.tasks[task]!['done'], isTrue);
    expect(
      host.cardsIn[boardId]!.map((c) => '${c.data}').join(),
      isNot(contains('Überraschung')),
    );

    await tapKey(tester, 'item-GeschenkfürOma');
    await tapKey(tester, 'item-to-vikunja');
    await tapKey(tester, 'to-project-$project');
    expect(
      vikunja.tasks.values.map((t) => t['title']),
      contains('Geschenk für Oma'),
    );
    _plugin.stop(host);
  });

  testWidgets('Fotos in die eigene Immich', (tester) async {
    final host = _host()
      ..imageBytes = Uint8List(4)
      ..serviceList = const [
        PluginService(
          id: 'i',
          kind: ServiceKind.immich,
          name: 'Immich',
          canWrite: true,
        ),
      ]
      ..answer = (request) async => ServiceAnswer(
        201,
        utf8.encode('{"id":"0a1b2c3d-0000-4000-8000-000000000001"}'),
      );
    await showPlugin(tester, _plugin, host, section: 'photos');
    await tapKey(tester, 'album-menu-p1');
    await tapKey(tester, 'album-immich');
    expect(host.requests, isEmpty, reason: 'erst nach der Bestätigung');
    await tapKey(tester, 'kit-confirm');
    final paths = [for (final (_, r) in host.requests) '${r.method} ${r.path}'];
    expect(paths.last, 'POST albums');
    expect(paths.toSet(), {'POST assets', 'POST albums'});
    final upload = latin1.decode(host.requests.first.$2.body!);
    expect(upload, contains('name="assetData"'));
    expect(upload, isNot(contains('anna')));
    _plugin.stop(host);
  });

  testWidgets('Einladen fragt über die eigenen Kontakte', (tester) async {
    final host = _host()
      ..picked = const PluginUser(id: '@dora:x.test', name: 'Dora');
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'circle-bar');
    await tapKey(tester, 'circle-invite');
    expect(host.pickNote, contains('sieht alles in Familie Berg'));
    expect(find.textContaining('@dora:x.test'), findsWidgets);
    _plugin.stop(host);
  });

  testWidgets('Abteilungen in eigener Reihenfolge', (tester) async {
    final host = _host();
    final store = FamilyStore.of(host);
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'lists',
      size: const Size(390, 1300),
    );
    await tapKey(tester, 'aisle-order');
    await takeShot(tester, 'familie-abteilungen');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    final before = [for (final i in store.open(shopList)) i.value.title];
    await store.setAisles([...store.aisles.reversed]);
    await tester.pumpAndSettle();
    expect(
      [for (final i in store.open(shopList)) i.value.shelf].first,
      isNot(store.aisles.last),
    );
    expect([
      for (final i in store.open(shopList)) i.value.title,
    ], isNot(before));
    _plugin.stop(host);
  });

  testWidgets('Wartendes trägt nach kurzer Zeit ein Zeichen', (tester) async {
    final semantics = tester.ensureSemantics();
    final host = _host();
    final now = DateTime.now();
    void put({required bool pending}) {
      host.cardsIn[boardId]!.removeWhere((c) => c.id.startsWith('w-'));
      host.cardsIn[boardId]!.addAll([
        for (final (key, list, done) in [
          ('w-salz', shopList, false),
          ('w-mehl', shopList, true),
          ('w-dach', todoList, false),
        ])
          testCard(
            itemKind,
            Item(list: list, title: key, done: done ? now : null).toData(),
            id: key,
            key: key,
            sender: anna,
            at: now,
            pending: pending,
          ),
        testCard(
          occasionKind,
          Occasion(title: 'Zahnarzt', day: addDays(dayOf(now), 1)).toData(),
          id: 'w-zahn',
          key: 'w-zahn',
          sender: anna,
          at: now,
          pending: pending,
        ),
      ]);
      host.changed();
    }

    put(pending: true);
    final marks = find.bySemanticsLabel(RegExp(UnsentMark.label));
    final icons = find.byIcon(Icons.schedule);
    for (final (section, more, count) in [
      ('lists', null, 2),
      ('lists', 'list-todo', 1),
      ('calendar', null, 1),
    ]) {
      await showPlugin(
        tester,
        _plugin,
        host,
        section: section,
        size: const Size(390, 1300),
      );
      if (more != null) await tapKey(tester, more);
      await tester.pump(UnsentMark.patience);
      await tester.pumpAndSettle();
      expect(icons, findsNWidgets(count), reason: '$section $more');
      expect(marks, findsWidgets);
      if (section == 'lists') {
        await takeShot(tester, 'familie-wartend-${more ?? 'einkauf'}');
      }
      put(pending: false);
      await tester.pumpAndSettle();
      expect(icons, findsNothing);
      // Bei gutem Netz blitzt nichts auf.
      put(pending: true);
      await tester.pump(const Duration(seconds: 1));
      expect(icons, findsNothing);
      put(pending: false);
      await tester.pump(UnsentMark.patience);
      expect(icons, findsNothing);
      put(pending: true);
      await tester.pumpWidget(const SizedBox());
    }
    semantics.dispose();
    _plugin.stop(host);
  });
}
