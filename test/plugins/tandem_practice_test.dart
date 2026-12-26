import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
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
const _chat = PluginChat(
  id: '!g:matrix.test',
  peer: '@bert:matrix.test',
  name: 'Bert',
  lastText: 'Ich habe gegangen.',
);

final _offset = DateTime.now().timeZoneOffset.inMinutes;

Profile _profile({
  Map<String, Level> speaks = const {'de': Level.native},
  Map<String, Level> learns = const {'tr': Level.a2},
  Set<Way> ways = const {Way.text, Way.call},
  int? offset,
  bool adult = true,
  DateTime? until,
}) => Profile(
  speaks: speaks,
  learns: learns,
  ways: ways,
  slots: const {Slot.weekEvening},
  offset: offset ?? _offset,
  adult: adult,
  until: until ?? DateTime.now().add(const Duration(days: 30)),
);

Profile _partner({
  Map<String, Level> speaks = const {'tr': Level.native},
  Set<Way> ways = const {Way.text, Way.call},
  int? offset,
  bool adult = true,
}) => _profile(
  speaks: speaks,
  learns: const {'de': Level.b1},
  ways: ways,
  offset: offset,
  adult: adult,
);

FakePluginHost _host() => FakePluginHost(me: anna)
  ..clock = DateTime.now
  ..chatList.add(_chat)
  ..joined.add(testBoard(name: 'Deutsch und Türkisch'));

PluginCard _session(
  DateTime start, {
  String key = 'u1',
  int minutes = 10,
  bool edited = false,
}) => testCard(
  Session.kind,
  {
    'first': 'tr',
    'second': 'de',
    'minutes': minutes,
    'start': start.millisecondsSinceEpoch,
  },
  key: key,
  at: start,
  room: _chat.id,
  edited: edited,
);

PluginCard _stop(DateTime at, {String owner = '@bert:matrix.test'}) => testCard(
  Session.stopKind,
  {'for': 'u1', 'owner': owner},
  key: 'stop',
  sender: anna,
  at: at,
  room: _chat.id,
);

Future<void> _open(
  WidgetTester tester,
  FakePluginHost host,
  Widget Function(BuildContext context) build,
) => showPlugin(tester, _plugin, host, body: Builder(builder: build));

Future<void> _run(
  WidgetTester tester,
  FakePluginHost host,
  List<PluginChatAction> actions,
  String id,
) async {
  await _open(
    tester,
    host,
    (context) => TextButton(
      key: const Key('go'),
      onPressed: () => actions.firstWhere((a) => a.id == id).run(context),
      child: const Text('los'),
    ),
  );
  await tapKey(tester, 'go');
}

void main() {
  setUpAll(loadShotFonts);

  group('Zeiten', () {
    test('gelten über Zeitzonen hinweg', () {
      final here = Match.of(_profile(offset: 60), _partner(offset: 60))!;
      expect(here.slots, {Slot.weekEvening});
      final far = Match.of(_profile(offset: 60), _partner(offset: 60 + 480))!;
      expect(far.slots, isEmpty);
      expect(far.shift, 480);
    });

    test('werden ohne Zeitzone nicht behauptet', () {
      final data = _partner().toData()..remove('offset');
      final them = Profile.of(testCard(profileKind, data))!;
      final match = Match.of(_profile(), them)!;
      expect(match.shift, isNull);
      expect(match.slots, isEmpty);
    });
  });

  group('Übungszeit', () {
    final start = DateTime.now().subtract(const Duration(minutes: 14));

    test('endet für beide, wenn einer sie beendet', () {
      final session = Session.latest([
        _session(start),
        _stop(start.add(const Duration(minutes: 12))),
      ])!;
      expect(session.at(DateTime.now()), isNull);
      expect(session.spent, {'tr': 10, 'de': 2});
    });

    test('endet nicht durch den Verweis auf eine fremde', () {
      final session = Session.latest([
        _session(start),
        _stop(start, owner: '@cem:matrix.test'),
      ])!;
      expect(session.stopped, isNull);
    });

    test('lässt sich nicht nachträglich verschieben', () {
      expect(Session.latest([_session(start, edited: true)]), isNull);
    });

    testWidgets('meldet Wechsel und Ende, bis sie beendet wird', (
      tester,
    ) async {
      final start = DateTime.now().subtract(const Duration(minutes: 3));
      final host = _host()..addCard(_session(start));
      await _open(
        tester,
        host,
        (context) => _plugin.buildChatHeader(context, host, _chat)!,
      );
      expect(host.reminders, hasLength(2));
      await tapKey(tester, 'session-stop');
      expect(host.cardsIn[_chat.id]!.last.kind, Session.stopKind);
      expect(host.reminders, isEmpty);
      expect(find.text('Jetzt Türkisch'), findsNothing);

      await tapKey(tester, 'session-note');
      await typeInto(tester, 'kit-text', 'Über den Urlaub geredet');
      await tapKey(tester, 'kit-text-ok');
      final log = TandemStore.of(host).log.single;
      expect(log.minutes['tr'], 3);
      expect(log.note, 'Über den Urlaub geredet');
      // Die Notiz geht niemanden sonst etwas an.
      expect(host.cardsIn[_chat.id], hasLength(2));
      expect(find.byKey(const Key('session-note')), findsNothing);
    });

    testWidgets('nimmt Meldungen auch nach einem Neustart zurück', (
      tester,
    ) async {
      final host = _host();
      final session = Session.of(_session(DateTime.now()))!;
      final store = TandemStore.of(host);
      await tester.pumpAndSettle();
      store.follow(_chat.id, session);
      await tester.pumpAndSettle();
      expect(host.reminders, hasLength(2));
      TandemStore.slot.close(host);
      final next = TandemStore.of(host);
      await tester.pumpAndSettle();
      // Solange keine Übungszeit geladen ist, bleibt alles stehen.
      next.follow(_chat.id, null);
      await tester.pumpAndSettle();
      expect(host.reminders, hasLength(2));
      await next.setAnnounces(false);
      expect(host.reminders, isEmpty);
      expect(host.stored.containsKey('planned'), isFalse);
    });

    testWidgets('meldet nichts, wenn es abgestellt ist', (tester) async {
      final host = _host()..addCard(_session(DateTime.now()));
      await host.write('quiet', true);
      TandemStore.of(host);
      await tester.pump();
      await _open(
        tester,
        host,
        (context) => _plugin.buildChatHeader(context, host, _chat)!,
      );
      expect(host.reminders, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Gespräch', () {
    testWidgets('Verbessern beginnt mit dem letzten Satz des anderen', (
      tester,
    ) async {
      final host = _host();
      await _run(tester, host, _plugin.chatActions(host, _chat), 'fix');
      expect(find.text('Ich habe gegangen.'), findsNWidgets(2));
      await typeInto(tester, 'pair-second', 'Ich bin gegangen.');
      await typeInto(tester, 'fix-note', 'Bewegung: mit „sein“');
      await takeScreen(tester, 'tandem-fix');
      await tapKey(tester, 'pair-ok');
      final card = host.cardsIn[_chat.id]!.single;
      expect(card.data['before'], 'Ich habe gegangen.');
      expect(card.data['after'], 'Ich bin gegangen.');
      expect(card.data['note'], 'Bewegung: mit „sein“');
    });

    testWidgets('Ein Bild ist kein Satz zum Verbessern', (tester) async {
      final host = _host();
      const chat = PluginChat(
        id: '!g:matrix.test',
        peer: '@bert:matrix.test',
        name: 'Bert',
        lastText: 'Bild',
        lastIsText: false,
      );
      await _run(tester, host, _plugin.chatActions(host, chat), 'fix');
      expect(find.text('Bild'), findsNothing);
    });

    testWidgets('An der eigenen Nachricht gibt es kein Verbessern', (
      tester,
    ) async {
      final host = _host();
      List<String> ids({required bool own}) => [
        for (final action in _plugin.messageActions(
          host,
          _chat,
          PluginMessage(text: 'Hallo', at: DateTime.now(), isOwn: own),
        ))
          action.id,
      ];
      expect(ids(own: true), ['keep']);
      expect(ids(own: false), ['fix', 'keep']);
    });

    testWidgets('Ein Wort aus einer Nachricht merken, ohne es zu senden', (
      tester,
    ) async {
      final host = _host();
      await host.write('profile', _profile().toData());
      final message = PluginMessage(
        text: 'Komşum çok iyi.',
        at: DateTime.now(),
      );
      await _run(
        tester,
        host,
        _plugin.messageActions(host, _chat, message),
        'keep',
      );
      await tapKey(tester, 'word-part-0');
      await typeInto(tester, 'pair-second', 'mein Nachbar');
      await takeScreen(tester, 'tandem-keep');
      await tapKey(tester, 'pair-ok');
      final word = TandemStore.of(host).words.single;
      expect(word.word, 'Komşum');
      expect(word.lang, 'tr');
      expect(word.example, 'Komşum çok iyi.');
      expect(host.cardsIn[_chat.id] ?? const [], isEmpty);
    });

    testWidgets('Eine Aufgabe reist als Kennung, nicht als Text', (
      tester,
    ) async {
      final host = _host();
      await host.write('profile', _profile().toData());
      await _run(tester, host, _plugin.chatActions(host, _chat), 'more');
      await takeScreen(tester, 'tandem-more');
      await tapKey(tester, 'task-${tasks.first.id}');
      final card = host.cardsIn[_chat.id]!.single;
      expect(card.kind, starterKind);
      expect(card.data['task'], tasks.first.id);
      expect(card.data.containsKey('lines'), isFalse);
    });

    testWidgets('Eine Verbesserung kommt in die Wiederholung', (tester) async {
      final host = _host();
      final card = testCard(fixKind, {
        'before': 'Ich habe gegangen.',
        'after': 'Ich bin gegangen.',
        'note': 'mit „sein“',
      }, room: _chat.id);
      await _open(
        tester,
        host,
        (context) => _plugin.buildCard(context, host, card)!,
      );
      await tapKey(tester, 'learn-${card.id}');
      expect(find.text('Gemerkt'), findsOneWidget);
      final word = TandemStore.of(host).words.single;
      expect((word.isFix, word.word), (true, 'Ich bin gegangen.'));
    });
  });

  group('Wörter', () {
    test('überstehen Ausgabe und Einlesen', () {
      final words = [
        for (final (word, meaning) in [
          ('ev', 'Haus'),
          ('"komşu"', 'Nachbar, "Nebenan"'),
          ('#etiket', 'Schlagwort; Zeichen'),
        ])
          Word(
            word: word,
            meaning: meaning,
            lang: 'tr',
            example: 'Ein Satz.',
            due: DateTime.now(),
          ),
      ];
      final back = wordsFromText(wordsAsText(words));
      expect(
        [for (final w in back) (w.word, w.meaning, w.lang)],
        [for (final w in words) (w.word, w.meaning, w.lang)],
      );
      expect(back.first.example, 'Ein Satz.');
    });

    test('kommen aus Anki ohne Auszeichnung, Ton und Kennung', () {
      final found = wordsFromText(
        '#separator:tab\n#html:true\n#guid column:1\n'
        'x7\t<b>ev</b>[sound:ev.mp3]\tHaus<br>Heim\n',
        lang: 'tr',
      );
      expect(found.single.word, 'ev');
      expect(found.single.meaning, 'Haus Heim');
      expect(found.single.lang, 'tr');
    });

    test('Eine kürzere Bedeutung geht nicht in einer längeren unter', () {
      expect(includesMeaning('Haushalt', 'Haus'), isFalse);
      expect(includesMeaning('Haus; Heim', 'heim, Haus'), isTrue);
    });

    test('Eine fremde Datei hält die App nicht an', () {
      final watch = Stopwatch()..start();
      for (final part in ['<', '[sound:', '<br ', '<a']) {
        wordsFromText('#html:true\n#separator:tab\n${part * 200000}\tb');
      }
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
    }, timeout: const Timeout(Duration(seconds: 25)));

    test('lassen sich tippen, ohne an Kleinigkeiten zu scheitern', () {
      expect(isRight(' Komşu. ', 'komşu'), isTrue);
      expect(isRight('hane', 'ev, hane'), isTrue);
      expect(isRight('komsu', 'komşu'), isFalse);
      expect(isRight('', 'komşu'), isFalse);
      expect(isRight('Nein', 'Nein, danke.', whole: true), isFalse);
    });

    testWidgets('schreibend wiederholen', (tester) async {
      final host = _host();
      await host.write('words', [
        {'word': 'komşu', 'meaning': 'Nachbar', 'lang': 'tr'},
      ]);
      await showPlugin(tester, _plugin, host, section: 'words');
      await tapKey(tester, 'drill-write');
      expect(find.text('Auf Türkisch'), findsOneWidget);
      await typeInto(tester, 'drill-typed', 'Komşu');
      await tapKey(tester, 'drill-check');
      expect(find.text('Richtig'), findsOneWidget);
      await takeScreen(tester, 'tandem-write');
      await tapKey(tester, 'word-known');
      expect(TandemStore.of(host).words.single.box, 1);
    });

    testWidgets('aus einer Datei übernehmen, Bekanntes bleibt', (tester) async {
      final host = _host()
        ..file = PluginFile(
          'woerter.csv',
          utf8.encode('komşu;Nachbar\ngöl;See\nev;Haus'),
        );
      await host.write('words', [
        {'word': 'komşu', 'meaning': 'Nachbar', 'box': 3},
      ]);
      await showPlugin(tester, _plugin, host, section: 'words');
      await tapKey(tester, 'words-menu');
      await tapKey(tester, 'words-import');
      await tapKey(tester, 'import-file');
      expect(find.text('3 Wörter übernehmen'), findsOneWidget);
      await takeScreen(tester, 'tandem-import');
      await tapKey(tester, 'form-save');
      final words = TandemStore.of(host).words;
      expect(words, hasLength(3));
      expect(words.firstWhere((w) => w.word == 'komşu').box, 3);
    });
  });

  group('Finden', () {
    testWidgets('eingrenzen und wieder alle zeigen', (tester) async {
      final host = _host()
        ..addCard(testCard(profileKind, _partner().toData(), key: 'me'))
        ..addCard(
          testCard(
            profileKind,
            _partner(ways: const {Way.text}, offset: _offset + 480).toData(),
            sender: cem,
            key: 'me',
          ),
        );
      await host.write('profile', _profile().toData());
      await showPlugin(tester, _plugin, host, size: const Size(390, 1500));
      expect(find.byType(CardMenu), findsNWidgets(2));
      await takeScreen(tester, 'tandem-filter');
      await tapKey(tester, 'only-time');
      expect(find.byKey(Key('person-${bert.id}')), findsOneWidget);
      expect(find.byKey(Key('person-${cem.id}')), findsNothing);
    });

    testWidgets('zeigt niemanden, der nicht volljährig ist', (tester) async {
      final host = _host()
        ..addCard(
          testCard(profileKind, _partner(adult: false).toData(), key: 'me'),
        );
      await host.write('profile', _profile().toData());
      await showPlugin(tester, _plugin, host);
      expect(find.byKey(Key('person-${bert.id}')), findsNothing);
    });

    testWidgets('sagt, wenn das eigene Profil verborgen ist', (tester) async {
      final host = _host();
      await host.write('profile', _profile().toData());
      await host.write('paused', true);
      await showPlugin(tester, _plugin, host);
      expect(host.cardsIn[boardId] ?? const [], isEmpty);
      await tapKey(tester, 'tandem-show');
      expect(host.cardsIn[boardId], hasLength(1));
      expect(find.byKey(const Key('tandem-show')), findsNothing);
    });

    testWidgets('sagt, wenn ein anderes eigenes Gerät es zeigt', (
      tester,
    ) async {
      final host = _host();
      await host.write('profile', _profile().toData());
      await host.write('paused', true);
      await host.write('version', 3);
      host.addCard(
        testCard(
          profileKind,
          {..._profile().toData(), 'version': 4},
          sender: anna,
          key: 'me',
        ),
      );
      await showPlugin(tester, _plugin, host);
      await takeScreen(tester, 'tandem-elsewhere');
      await tapKey(tester, 'tandem-withdraw');
      expect(host.cardsIn[boardId], isEmpty);
      expect(find.byKey(const Key('tandem-elsewhere')), findsNothing);
      expect(find.byKey(const Key('tandem-show')), findsOneWidget);
    });

    testWidgets('sagt, wenn ein anderes eigenes Gerät es entfernt hat', (
      tester,
    ) async {
      final host = _host();
      await showPlugin(tester, _plugin, host);
      await TandemStore.of(host).saveProfile(_profile());
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tandem-missing')), findsNothing);
      await host.remove(boardId, host.cardsIn[boardId]!.single.id);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tandem-missing')), findsOneWidget);
      // Es kommt nicht von selbst zurück.
      expect(host.cardsIn[boardId], isEmpty);
    });

    testWidgets('Ein entferntes eigenes Profil gilt überall als verborgen', (
      tester,
    ) async {
      final host = _host()
        ..joined.add(testBoard(id: '!zwei:matrix.test', name: 'Zweite'));
      await showPlugin(tester, _plugin, host);
      final store = TandemStore.of(host);
      await store.saveProfile(_profile());
      await tester.pumpAndSettle();
      await store.removeCard(host.cardsIn[boardId]!.single);
      await tester.pumpAndSettle();
      expect(host.cardsIn[boardId], isEmpty);
      expect(host.cardsIn['!zwei:matrix.test'], isEmpty);
      expect(store.isShown, isFalse);
    });
  });
}
