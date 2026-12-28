import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/tandem/chat_parts.dart';
import 'package:messenger/src/plugins/tandem/language.dart';
import 'package:messenger/src/plugins/tandem/profile.dart';
import 'package:messenger/src/plugins/tandem/session.dart';
import 'package:messenger/src/plugins/tandem/store.dart';
import 'package:messenger/src/plugins/tandem/tandem_plugin.dart';
import 'package:messenger/src/plugins/tandem/tasks.dart';
import 'package:messenger/src/plugins/tandem/words.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/shots.dart';

const _plugin = TandemPlugin();
final _until = DateTime.now().add(const Duration(days: 30));

final _offset = DateTime.now().timeZoneOffset.inMinutes;

final _me = Profile(
  speaks: const {'de': Level.native, 'en': Level.b2},
  learns: const {'tr': Level.a2},
  goals: const {Goal.talk, Goal.travel},
  ways: const {Way.text, Way.call},
  slots: const {Slot.weekEvening, Slot.endDay},
  offset: _offset,
  about: 'Ich lerne Türkisch, um mit den Nachbarn zu reden.',
  until: _until,
);
final _bert = Profile(
  speaks: const {'tr': Level.native},
  learns: const {'de': Level.b1},
  goals: const {Goal.talk, Goal.work},
  ways: const {Way.text, Way.call, Way.video},
  slots: const {Slot.weekEvening},
  offset: _offset,
  about: 'Ich arbeite in der Pflege und übe Deutsch für den Beruf.',
  until: _until,
);
final _cem = Profile(
  speaks: const {'tr': Level.native, 'de': Level.c2},
  learns: const {'fr': Level.a1},
  ways: const {Way.text},
  until: _until,
);

FakePluginHost _host({bool open = false}) => FakePluginHost(me: anna)
  ..clock = DateTime.now
  ..joined.add(
    testBoard(
      name: 'Deutsch und Türkisch',
      access: open ? BoardAccess.open : BoardAccess.closed,
    ),
  );

PluginCard _card(Profile profile, PluginUser who) =>
    testCard(profileKind, profile.toData(), sender: who, key: 'me');

PluginCard _session(DateTime start, {int minutes = 10}) => testCard(
  Session.kind,
  {
    'first': 'tr',
    'second': 'de',
    'minutes': minutes,
    'start': start.millisecondsSinceEpoch,
  },
  at: start,
  room: '!g:matrix.test',
);

void main() {
  setUpAll(loadShotFonts);

  test('Ein Tandem passt nur, wenn beide lernen', () {
    final both = Match.of(_me, _bert)!;
    expect(both.isMutual, isTrue);
    expect(both.iLearn, ['tr']);
    expect(both.theyLearn, ['de']);
    expect(both.ways, {Way.text, Way.call});
    expect(both.slots, {Slot.weekEvening});
    expect(both.goals, {Goal.talk});

    final one = Match.of(_me, _cem)!;
    expect(one.isMutual, isFalse);
    expect(one.iLearn, ['tr']);
    expect(Match.compare(both, one), isNegative);
  });

  test('Wer eine Sprache kaum besser kann, bringt sie nicht bei', () {
    expect(Level.b1.canTeach(Level.a1), isFalse);
    expect(Level.b2.canTeach(Level.a2), isTrue);
    expect(Level.b2.canTeach(Level.b1), isFalse);
    expect(Level.c1.canTeach(Level.c1), isTrue);
  });

  test('Treffen zählt nur in der Nähe', () {
    PluginPlace at(double lat) => PluginPlace(
      postcode: '1',
      name: 'Ort',
      country: 'DE',
      lat: lat,
      lon: 9,
    );
    Profile meets(Profile p, double lat) =>
        p.copyWith(ways: {Way.meet}, place: () => at(lat));
    expect(Match.of(meets(_me, 52), meets(_bert, 52.1))!.ways, {Way.meet});
    expect(Match.of(meets(_me, 52), meets(_bert, 48)), isNull);
  });

  test('Fremde Angaben werden geprüft', () {
    final data = _bert.toData()
      ..['speaks'] = {'tr': 'native', 'klingonisch': 'c2', 'en': 'z9'}
      ..['until'] = DateTime(2090).millisecondsSinceEpoch;
    final card = testCard(profileKind, data);
    final read = Profile.of(card)!;
    expect(read.speaks.keys, ['tr']);
    expect(read.until.isBefore(DateTime(2090)), isTrue);
    expect(Profile.of(testCard(profileKind, {'speaks': 3})), isNull);
  });

  test('Ohne Ortsangabe geht kein Ort hinaus', () {
    const place = PluginPlace(
      postcode: '31785',
      name: 'Hameln',
      country: 'DE',
      lat: 52,
      lon: 9,
    );
    final data = _me.copyWith(place: () => place).toData();
    expect(data.containsKey('place'), isFalse);
  });

  test('Die Übungszeit wird gerecht geteilt', () {
    final start = DateTime.now();
    final session = Session.of(_session(start))!;
    final (first, left) = session.at(
      session.start.add(const Duration(minutes: 4)),
    )!;
    expect((first, left.inMinutes), ('tr', 6));
    expect(
      session.at(session.start.add(const Duration(minutes: 11)))!.$1,
      'de',
    );
    expect(session.at(session.end), isNull);
  });

  test('Eine Übungszeit aus der Zukunft zählt nicht', () {
    final card = testCard(Session.kind, {
      'first': 'tr',
      'second': 'de',
      'minutes': 10,
      'start': DateTime(2090).millisecondsSinceEpoch,
    });
    expect(Session.of(card), isNull);
  });

  test('Verbesserte Sätze zeigen, was sich geändert hat', () {
    expect(diffWords('Ich habe gestern gegangen', 'Ich bin gestern gegangen'), [
      (Change.same, 'Ich'),
      (Change.gone, 'habe'),
      (Change.added, 'bin'),
      (Change.same, 'gestern'),
      (Change.same, 'gegangen'),
    ]);
    expect(diffWords('', 'Ja'), [(Change.added, 'Ja')]);
  });

  test('Gewusstes kommt später wieder, Vergessenes bald', () {
    final now = DateTime(2026, 12, 24, 18);
    var word = Word(word: 'ev', meaning: 'Haus', due: now);
    word = word.answered(knew: true, now: now);
    expect(word.due, DateTime(2026, 12, 25));
    word = word.answered(knew: true, now: word.due);
    expect(word.due, DateTime(2026, 12, 28));
    word = word.answered(knew: false, now: word.due);
    expect(word.box, 0);
    expect(word.isDue(word.due), isTrue);
    expect(Word.fromJson(word.toJson())!.meaning, 'Haus');
  });

  testWidgets('Finden, mit Gründen, und anschreiben', (tester) async {
    final host = _host()
      ..addCard(_card(_bert, bert))
      ..addCard(_card(_cem, cem));
    await host.write('profile', _me.toData());
    await showPlugin(tester, _plugin, host, size: const Size(390, 1100));
    expect(find.text('Passt in beide Richtungen'), findsOneWidget);
    expect(find.byKey(const Key('way-in')), findsNWidgets(2));
    expect(
      find.text('Deutsch B1 für Bert', findRichText: true),
      findsOneWidget,
    );
    await takeShot(tester, 'tandem-people');
    await tapKey(tester, 'write-${bert.id}');
    await typeInto(tester, 'kit-text', 'Merhaba!');
    await tapKey(tester, 'kit-text-ok');
    final chat = host.openedChats.single;
    final hello = host.cardsIn[chat]!.single;
    expect(hello.kind, helloKind);
    expect(hello.data['learns'], ['tr']);
    expect(hello.data['text'], 'Merhaba!');
  });

  testWidgets('Profil anlegen, zeigen und zurückziehen', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'tandem-begin');
    await tapKey(tester, 'learns-add');
    await typeInto(tester, 'language-search', 'türk');
    await tapKey(tester, 'language-tr');
    // Ohne die Bestätigung geht nichts hinaus.
    await tapKey(tester, 'form-save');
    expect(host.cardsIn[boardId] ?? const [], isEmpty);
    await tapKey(tester, 'tandem-adult');
    await takeShot(tester, 'tandem-edit');
    await tapKey(tester, 'form-save');
    final card = host.cardsIn[boardId]!.single;
    expect(card.data['learns'], {'tr': 'a2'});
    expect(card.data.containsKey('place'), isFalse);

    final store = TandemStore.of(host);
    await store.setPaused(true);
    await tester.pumpAndSettle();
    expect(host.cardsIn[boardId], isEmpty);
    await store.setPaused(false);
    await tester.pumpAndSettle();
    expect(host.cardsIn[boardId], hasLength(1));
    await store.saveProfile(store.profile!.copyWith(about: 'Neu'));
    await tester.pumpAndSettle();
    expect(host.cardsIn[boardId]!.single.data['about'], 'Neu');
    await store.deleteProfile();
    await tester.pumpAndSettle();
    expect(host.cardsIn[boardId], isEmpty);
    expect(host.stored.containsKey('profile'), isFalse);
  });

  testWidgets('Auf offen lesbare Tafeln kommt kein Profil', (tester) async {
    final host = _host(open: true);
    await showPlugin(tester, _plugin, host);
    await TandemStore.of(host).saveProfile(_me);
    await tester.pumpAndSettle();
    expect(host.cardsIn[boardId] ?? const [], isEmpty);
  });

  testWidgets('Das eigene Profil', (tester) async {
    final host = _host();
    await host.write('profile', _me.toData());
    await showPlugin(tester, _plugin, host, section: 'me');
    expect(find.text('Türkisch A2'), findsOneWidget);
    await takeShot(tester, 'tandem-me');
  });

  testWidgets('Wörter wiederholen, bis nichts mehr übrig ist', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host, section: 'words');
    await tapKey(tester, 'word-new');
    await typeInto(tester, 'pair-first', 'komşu');
    await typeInto(tester, 'pair-second', 'Nachbar');
    await tapKey(tester, 'pair-ok');
    expect(find.text('1 Wort zum Wiederholen'), findsOneWidget);
    await tapKey(tester, 'word-card');
    await takeShot(tester, 'tandem-words');
    await tapKey(tester, 'word-known');
    expect(find.text('Für heute ist alles wiederholt.'), findsOneWidget);
  });

  testWidgets('Karten im Gespräch', (tester) async {
    final host = _host();
    final start = DateTime.now().subtract(const Duration(minutes: 3));
    const chat = PluginChat(
      id: '!g:matrix.test',
      peer: '@bert:matrix.test',
      name: 'Bert',
    );
    final cards = [
      testCard(helloKind, {
        'learns': ['de'],
        'teaches': ['tr'],
        'text': 'Hallo, wollen wir donnerstags telefonieren?',
      }, room: chat.id),
      testCard(fixKind, {
        'before': 'Ich habe gestern nach Hause gegangen.',
        'after': 'Ich bin gestern nach Hause gegangen.',
      }, room: chat.id),
      testCard(wordKind, {
        'word': 'komşu',
        'meaning': 'Nachbar',
      }, room: chat.id),
      testCard(starterKind, {
        'task': tasks.first.id,
        'languages': ['tr', 'de'],
      }, room: chat.id),
      _session(start),
    ];
    cards.forEach(host.addCard);
    await showPlugin(
      tester,
      _plugin,
      host,
      body: ListView(
        children: [
          Builder(
            builder: (context) => _plugin.buildChatHeader(context, host, chat)!,
          ),
          for (final card in cards)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Builder(
                builder: (context) => tandemCard(context, host, card)!,
              ),
            ),
        ],
      ),
    );
    expect(find.text('Jetzt Türkisch'), findsOneWidget);
    await takeShot(tester, 'tandem-chat');
    await tapKey(tester, 'learn-${cards[2].id}');
    expect(TandemStore.of(host).words.single.word, 'komşu');
    // Der Takt der laufenden Übungszeit endet mit der Seite.
    await tester.pumpWidget(const SizedBox());
  });
}
