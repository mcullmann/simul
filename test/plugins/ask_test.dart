import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugins/ask/answer.dart';
import 'package:messenger/src/plugins/ask/ask_plugin.dart';
import 'package:messenger/src/plugins/ask/guess.dart';
import 'package:messenger/src/plugins/ask/pages.dart';
import 'package:messenger/src/plugins/ask/question.dart';
import 'package:messenger/src/plugins/ask/safety.dart';
import 'package:messenger/src/plugins/ask/search.dart';
import 'package:messenger/src/plugins/ask/sha256.dart';
import 'package:messenger/src/plugins/ask/store.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/shots.dart';

const _plugin = AskPlugin();

Question _question({
  String title = 'Drucker druckt nur leere Seiten',
  String text = '',
  Topic topic = Topic.tech,
  Urgency urgency = Urgency.week,
  Set<Way> ways = const {Way.chat},
  PluginPlace? place,
  DateTime? until,
  bool solved = false,
  String solution = '',
}) => Question(
  title: title,
  text: text,
  topic: topic,
  urgency: urgency,
  ways: ways,
  place: place,
  until: until ?? DateTime.now().add(const Duration(days: 2)),
  solved: solved,
  solution: solution,
);

PluginPlace _place(double lat) =>
    PluginPlace(postcode: '1', name: 'Ort', country: 'DE', lat: lat, lon: 9);

/// Eine fremde Antwort auf die Frage [key] von [owner].
PluginCard _answer(
  String text, {
  PluginUser owner = bert,
  String key = 'k1',
  PluginUser sender = cem,
  String tail = 'a',
  bool asks = false,
  bool edited = false,
  String? onto,
  Duration ago = const Duration(minutes: 5),
  DateTime? since,
  List<PluginImage> images = const [],
}) {
  final id = entryId(owner.id, key);
  final own = Answer.keyFor(id);
  final card = testCard(
    answerKind,
    {
      ...Answer(question: onto ?? id, text: text, asks: asks).toData(),
      'since': ?since?.millisecondsSinceEpoch,
    },
    key: '${own.substring(0, 17)}$tail',
    sender: sender,
    at: DateTime.now().subtract(ago),
    images: images,
  );
  return PluginCard(
    id: card.id,
    roomId: card.roomId,
    kind: card.kind,
    data: card.data,
    text: card.text,
    sender: card.sender,
    at: card.at,
    isOwn: card.isOwn,
    images: card.images,
    edited: edited,
  );
}

Future<void> _settle() async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late FakePluginHost host;

  setUpAll(loadShotFonts);
  setUp(
    () => host = FakePluginHost()
      ..clock = DateTime.now
      ..joined = [testBoard()],
  );
  tearDown(() => AskStore.slot.close(host));

  Future<AskStore> open() async {
    final store = AskStore.of(host);
    await _settle();
    await _settle();
    return store;
  }

  group('Fragen', () {
    test('Kaputtes wird übergangen, Fehlendes ergänzt', () {
      expect(Question.of(testCard(questionKind, {'title': 'x'})), isNull);
      final question = Question.of(
        testCard(questionKind, {
          'title': 'x',
          'topic': 'gibt es nicht',
          'until': DateTime(2090).millisecondsSinceEpoch,
        }),
      )!;
      expect(question.topic, Topic.advice);
      expect(question.ways, {Way.chat});
      // Länger als eine Woche bleibt nichts offen.
      expect(question.until.isBefore(DateTime(2089)), isTrue);
    });

    test('Eiliges steht oben, Abgelaufenes und Gelöstes fehlt', () async {
      final store = await open();
      void add(String key, Question question) =>
          host.addCard(testCard(questionKind, question.toData(), key: key));
      add('a', _question(title: 'gemütlich'));
      add('b', _question(title: 'eilig', urgency: Urgency.now));
      add('c', _question(title: 'weg', until: DateTime(2026)));
      add('d', _question(title: 'fertig', solved: true, solution: 'So!'));
      await _settle();
      expect(
        [for (final q in store.open) q.value.title],
        ['eilig', 'gemütlich'],
      );
      expect(store.archive(words: 'fertig').single.value.solution, 'So!');
      expect(store.archive(words: 'nichts'), isEmpty);
    });
  });

  group('Helfen', () {
    test('Vorbeikommen zählt nur in der Nähe', () {
      final helper = Helper(
        topics: const {Topic.tech},
        ways: const {Way.meet},
        home: _place(50),
      );
      Question at(double lat) =>
          _question(ways: const {Way.meet}, place: _place(lat));
      expect(helper.fits(at(50.01)), isTrue);
      expect(helper.fits(at(52)), isFalse);
      expect(helper.fits(_question()), isFalse);
    });

    test('Die Stunden gehen auch über Mitternacht', () {
      const night = Helper(from: 22, to: 6);
      expect(night.isAwake(DateTime(2026, 1, 1, 23)), isTrue);
      expect(night.isAwake(DateTime(2026, 1, 1, 5)), isTrue);
      expect(night.isAwake(DateTime(2026, 1, 1, 12)), isFalse);
    });

    test('Passendes wird einmal gemeldet, Vergebenes nicht', () async {
      final store = await open();
      await store.setHelper(
        const Helper(topics: {Topic.tech}, from: 0, to: 24),
      );
      host.addCard(testCard(questionKind, _question().toData()));
      await _settle();
      expect(host.notes, hasLength(1));
      host
        ..addCard(
          testCard(
            handKind,
            {'question': 'k2', 'owner': bert.id},
            key: 'h',
            sender: cem,
          ),
        )
        ..addCard(testCard(questionKind, _question().toData(), key: 'k2'));
      await _settle();
      expect(host.notes, hasLength(1));
      // Der Wortlaut steht nur auf Wunsch auf dem Sperrbildschirm.
      expect(host.notes.single, contains('Computer und Handy'));
      expect(host.notes.single, isNot(contains('Drucker')));
    });

    test('„Kümmert sich“ hält Meldungen nur kurz zurück', () async {
      final store = await open();
      await store.setHelper(
        const Helper(topics: {Topic.tech}, from: 0, to: 24),
      );
      host
        ..addCard(
          testCard(handKind, {'question': 'k1', 'owner': bert.id}, key: 'h'),
        )
        ..addCard(
          testCard(
            handKind,
            {'question': 'k1', 'owner': bert.id},
            key: 'h2',
            sender: cem,
            at: DateTime.now(),
          ),
        )
        ..addCard(
          testCard(
            questionKind,
            _question().toData(),
            at: DateTime.now().subtract(const Duration(minutes: 16)),
          ),
        );
      await _settle();
      expect(host.notes, hasLength(1));
    });

    test('Hilfe zurücknehmen entfernt den Hinweis', () async {
      final store = await open();
      host.addCard(testCard(questionKind, _question().toData()));
      await _settle();
      await store.help(store.open.single, message: 'Ich kenne den Drucker');
      await _settle();
      expect(host.sentTexts.single.$2, 'Ich kenne den Drucker');
      await store.letGo(store.open.single);
      await _settle();
      expect(host.cardsIn[boardId]!.where((c) => c.kind == handKind), isEmpty);
    });

    test(
      'beginnt ein Gespräch, in dem der Server nur den Bezug sieht',
      () async {
        final store = await open();
        host.addCard(testCard(questionKind, _question().toData()));
        await _settle();
        final chat = await store.help(store.open.single);
        await _settle();
        expect(host.chatList.single.about, {'about': 'k1', 'owner': bert.id});
        expect(host.cardsIn[chat]!.single.kind, introKind);
        expect(store.hands(store.open.single).single.isOwn, isTrue);
        // Noch einmal drücken führt ins selbe Gespräch.
        expect(await store.help(store.open.single), chat);
      },
    );
  });

  group('Antworten', () {
    test('stehen unter ihrer Frage, die hilfreiche zuerst', () async {
      final store = await open();
      host
        ..addCard(testCard(questionKind, _question().toData(), sender: anna))
        ..addCard(_answer('Neu starten', owner: anna, sender: bert))
        ..addCard(
          _answer(
            'Welches Modell?',
            owner: anna,
            asks: true,
            tail: 'b',
            ago: const Duration(minutes: 4),
          ),
        )
        ..addCard(
          _answer(
            'Patrone tauschen',
            owner: anna,
            tail: 'c',
            ago: const Duration(minutes: 3),
          ),
        );
      await _settle();
      var question = store.mine.single;
      expect(store.proposals(question), 2);
      await store.solve(question, by: store.answers(question).last);
      await _settle();
      question = store.archive().single;
      expect(store.helped(question)!.value.text, 'Patrone tauschen');
      expect(
        [for (final a in store.answers(question)) a.value.text],
        ['Patrone tauschen', 'Neu starten', 'Welches Modell?'],
      );
      // Kein Abschreiben: Wer seine Antwort entfernt, nimmt sie auch hier weg.
      expect(jsonEncode(question.card.data), isNot(contains('Patrone')));
    });

    for (final (what, change) in [
      ('anderer Text', _answer('Kauf bei mir', owner: anna, edited: true)),
      (
        'anderes Bild',
        _answer(
          'Patrone tauschen',
          owner: anna,
          images: const [PluginImage('anderes')],
        ),
      ),
      (
        'nur noch Rückfrage',
        _answer('Patrone tauschen', owner: anna, asks: true),
      ),
    ]) {
      test('Nach dem Markieren geändert ($what): gilt nicht mehr', () async {
        final store = await open();
        host
          ..addCard(testCard(questionKind, _question().toData(), sender: anna))
          ..addCard(_answer('Patrone tauschen', owner: anna));
        await _settle();
        await store.solve(
          store.mine.single,
          by: store.answers(store.mine.single).single,
        );
        await _settle();
        final question = store.questions.single;
        expect(store.helped(question), isNotNull);
        final cards = host.cardsIn[boardId]!;
        cards[cards.indexWhere((c) => c.kind == answerKind)] = change;
        host.changed();
        await _settle();
        expect(store.helped(question), isNull);
        expect(store.marked(question), isNotNull);
      });
    }

    test('Bearbeiten schiebt keine Antwort unter eine andere Frage', () async {
      final store = await open();
      host
        ..addCard(testCard(questionKind, _question().toData()))
        ..addCard(testCard(questionKind, _question().toData(), key: 'k2'))
        ..addCard(_answer('Ja', edited: true, onto: entryId(bert.id, 'k2')));
      await _settle();
      for (final question in store.open) {
        expect(store.answers(question), isEmpty);
      }
    });

    test('Bearbeiteter Dank und Hinweis zählen nicht', () async {
      final store = await open();
      host
        ..addCard(testCard(questionKind, _question().toData()))
        ..addCard(_answer('Ja'));
      await _settle();
      final question = store.open.single;
      final answer = store.answers(question).single;
      PluginCard edited(PluginCard c) => PluginCard(
        id: c.id,
        roomId: c.roomId,
        kind: c.kind,
        data: c.data,
        text: '',
        sender: anna,
        at: c.at,
        edited: true,
      );
      final thanks = testCard(thanksKind, {'answer': Mark.to(answer).toData()});
      final hand = testCard(handKind, {
        'question': 'k1',
        'owner': bert.id,
      }, sender: cem);
      host
        ..addCard(edited(thanks))
        ..addCard(edited(hand));
      await _settle();
      expect(store.thanks(answer), isEmpty);
      expect(store.hands(question), isEmpty);
      host
        ..addCard(thanks)
        ..addCard(hand);
      await _settle();
      expect(store.thanks(answer), {bert.id});
      expect(store.hands(question), hasLength(1));
    });

    test('Eine rückdatierte Antwort wird gemeldet und steht hinten', () async {
      final store = await open();
      host
        ..addCard(testCard(questionKind, _question().toData(), sender: anna))
        ..addCard(_answer('zuerst', owner: anna, sender: bert));
      await _settle();
      final late = _answer(
        'rückdatiert',
        owner: anna,
        tail: 'b',
        ago: const Duration(seconds: -5),
        since: DateTime.now().subtract(const Duration(days: 300)),
      );
      host.addCard(late);
      await _settle();
      final question = store.mine.single;
      expect(store.answers(question).last.value.text, 'rückdatiert');
      expect(store.unread(question), 1);
      expect(host.notes, ['Neue Antwort zu deiner Frage']);
    });

    test('Je Frage nur eine Meldung, bis jemand nachsieht', () async {
      final store = await open();
      host.addCard(testCard(questionKind, _question().toData(), sender: anna));
      await _settle();
      Future<void> next(String tail) async {
        host.addCard(
          _answer(
            tail,
            owner: anna,
            tail: tail,
            ago: const Duration(seconds: -5),
          ),
        );
        await _settle();
      }

      await next('a');
      await next('b');
      expect(host.notes, hasLength(1));
      await store.markRead(store.mine.single);
      await _settle();
      expect(store.unread(store.mine.single), 0);
      await next('c');
      expect(host.notes, hasLength(2));
      // Wer die Frage gerade offen hat, sieht sie selbst.
      await store.markRead(store.mine.single);
      store.viewing = store.mine.single.id;
      await next('d');
      expect(host.notes, hasLength(2));
    });

    test('Vormerken bleibt auf dem Gerät und meldet Neues', () async {
      final store = await open();
      host.addCard(testCard(questionKind, _question().toData()));
      await _settle();
      await store.watch(store.open.single, on: true);
      host.addCard(_answer('Ja', ago: const Duration(seconds: -5)));
      await _settle();
      expect(host.notes, ['Neue Antwort zu einer vorgemerkten Frage']);
      expect(host.cardsIn[boardId], hasLength(2));
    });

    test('Die Markierung übersteht das Erneuern', () async {
      final store = await open();
      host
        ..addCard(testCard(questionKind, _question().toData()))
        ..addCard(testCard(questionKind, _question().toData(), sender: anna));
      await _settle();
      host.images = [];
      final theirs = store.open.single;
      await store.answer(
        theirs,
        'Patrone tauschen',
        images: const [PluginImage('mein-bild')],
      );
      await _settle();
      final mine = store.answers(theirs).single;
      final cards = host.cardsIn[boardId]!;
      cards[cards.indexWhere((c) => c.id == theirs.card.id)] = testCard(
        questionKind,
        theirs.value.copyWith(solved: true, helped: Mark.to(mine)).toData(),
      );
      host.changed();
      await _settle();
      // Zwei eigene Geräte erneuern zugleich: Am Ende steht jede Karte einmal.
      final other = AskStore(host);
      await _settle();
      await Future.wait([store.renew(boardId), other.renew(boardId)]);
      await _settle();
      await store.renew(boardId);
      await _settle();
      final own = host.cardsIn[boardId]!.where((c) => c.isOwn);
      expect(own.where((c) => c.kind == answerKind), hasLength(1));
      expect(own.where((c) => c.kind == questionKind), hasLength(1));
      final question = store.question(theirs.id)!;
      expect(store.helped(question)!.card.id, isNot(mine.card.id));
      other.dispose();
    });

    test('Eine geänderte Frage zeigt, welche Antworten älter sind', () async {
      final store = await open();
      host.addCard(testCard(questionKind, _question().toData()));
      await _settle();
      await store.answer(store.open.single, 'Ja, das ist sicher');
      await _settle();
      var question = store.open.single;
      expect(
        store.isOutdated(question, store.answers(question).single),
        isFalse,
      );
      final cards = host.cardsIn[boardId]!;
      cards[0] = testCard(
        questionKind,
        _question(title: 'Darf ich das trinken?').toData(),
      );
      host.changed();
      await _settle();
      question = store.open.single;
      expect(
        store.isOutdated(question, store.answers(question).single),
        isTrue,
      );
    });
  });

  group('Abschließen', () {
    test('Ohne Text und ohne Antworten ist die Frage wirklich weg', () async {
      final store = await open();
      await store.ask(boardId, _question());
      await _settle();
      await store.solve(store.mine.single);
      await _settle();
      expect(host.cardsIn[boardId], isEmpty);
    });

    test('Wieder geöffnet ist die alte Markierung weg', () async {
      final store = await open();
      host
        ..addCard(testCard(questionKind, _question().toData(), sender: anna))
        ..addCard(_answer('Ja', owner: anna));
      await _settle();
      await store.solve(
        store.mine.single,
        by: store.answers(store.mine.single).single,
      );
      await _settle();
      await store.reopen(store.questions.single);
      await _settle();
      final question = store.mine.single;
      expect(question.value.isOpen(DateTime.now()), isTrue);
      expect(question.card.data.containsKey('helped'), isFalse);
    });

    test('Gelöstes bleibt ein Jahr, Beendetes zwei Monate', () async {
      final now = DateTime.now();
      DateTime ago(int days) => now.subtract(Duration(days: days));
      host
        ..addCard(
          testCard(
            questionKind,
            _question(solved: true, solution: 'So!').toData(),
            at: ago(300),
          ),
        )
        ..addCard(
          testCard(questionKind, _question().toData(), key: 'k2', at: ago(50)),
        )
        ..addCard(_answer('Ja', key: 'k2', ago: const Duration(days: 49)))
        ..addCard(
          testCard(questionKind, _question().toData(), key: 'k3', at: ago(80)),
        )
        ..addCard(_answer('Ja', key: 'k3', ago: const Duration(days: 79)));
      final store = await open();
      expect({for (final q in store.archive()) q.key}, {'k1', 'k2'});
    });
  });

  group('Aufräumen', () {
    PluginCard asked(String key, int days, {PluginUser sender = anna}) =>
        testCard(
          questionKind,
          _question(until: DateTime.now().subtract(Duration(days: days)))
              .toData(),
          key: key,
          sender: sender,
          at: DateTime.now().subtract(Duration(days: days + 2)),
        );

    test('trifft nur Eigenes, das lange abgelaufen und leer ist', () async {
      host
        ..addCard(asked('alt', 40))
        ..addCard(asked('beantwortet', 40))
        ..addCard(asked('frisch', 5))
        ..addCard(asked('fremd', 40, sender: bert))
        ..addCard(
          _answer(
            'Ja',
            owner: anna,
            key: 'beantwortet',
            ago: const Duration(days: 41),
          ),
        )
        ..addCard(testCard('anderes', {}, at: DateTime.now()));
      await open();
      await _settle();
      expect(
        {
          for (final c in host.cardsIn[boardId]!)
            if (c.kind == questionKind) c.data['key'],
        },
        {'beantwortet', 'frisch', 'fremd'},
      );
    });

    test('Geht die Uhr vor, bleibt Laufendes stehen', () async {
      host.addCard(testCard(questionKind, _question().toData(), sender: anna));
      final store = _Ahead(host);
      await _settle();
      store.notifyListeners();
      await _settle();
      expect(host.cardsIn[boardId], hasLength(1));
      store.dispose();
    });
  });

  group('Melden', () {
    test('geht verschlüsselt an die Aufsicht', () async {
      host.membersIn[boardId] = const [
        PluginMember(user: anna, isOwn: true),
        PluginMember(user: cem, moderates: true),
      ];
      final store = await open();
      host.addCard(testCard(questionKind, _question().toData()));
      await _settle();
      await store.report(store.open.single.card, 'Werbung');
      expect(host.sentSignals.single.$1, cem.id);
      expect(host.sentSignals.single.$3['reason'], 'Werbung');
      expect(host.reports, isEmpty);
    });

    test('über die Aufsicht selbst geht an den Betreiber', () async {
      host.membersIn[boardId] = const [
        PluginMember(user: anna, isOwn: true),
        PluginMember(user: bert, moderates: true),
      ];
      final store = await open();
      host.addCard(testCard(questionKind, _question().toData()));
      await _settle();
      await store.report(store.open.single.card, 'Werbung');
      expect(host.sentSignals, isEmpty);
      expect(host.reports, hasLength(1));
    });

    test('bleibt, auch wenn der Meldende geht', () async {
      host
        ..joined = [testBoard(canModerate: true)]
        ..signalList = [
          PluginSignal(
            id: 's1',
            from: '@weg:matrix.test',
            kind: 'report',
            data: const {'board': boardId, 'card': 'fort', 'reason': 'Betrug'},
            at: DateTime.now(),
          ),
        ];
      final store = await open();
      expect(store.reports.single.reason, 'Betrug');
      expect(store.reports.single.card, isNull);
      expect(host.notes, ['In einem deiner Kreise wurde etwas gemeldet']);
      await store.finishReport(store.reports.single);
      await _settle();
      expect(store.reports, isEmpty);
    });

    test('ergibt eine Mitteilung, bis jemand nachsieht', () async {
      host.joined = [testBoard(canModerate: true)];
      final store = await open();
      Future<void> signal(int i) async {
        host.signalList.add(
          PluginSignal(
            id: 's$i',
            from: '@fremd:woanders.test',
            kind: 'report',
            data: const {'board': boardId, 'card': 'x', 'reason': 'x'},
            at: DateTime.now(),
          ),
        );
        host.changed();
        await _settle();
      }

      for (var i = 0; i < 5; i++) {
        await signal(i);
      }
      expect(store.reports, hasLength(5));
      expect(host.notes, hasLength(1));
      await store.markReportsRead();
      await signal(5);
      expect(host.notes, hasLength(2));
    });
  });

  group('Der Stand zählt', () {
    test('Dank gilt nicht für eine umgeschriebene Antwort', () async {
      host
        ..addCard(testCard(questionKind, _question().toData()))
        ..addCard(_answer('Patrone tauschen'));
      final store = await open();
      Entry<Answer> answer() => store.answers(store.open.single).single;
      await store.thank(answer(), on: true);
      await _settle();
      expect(store.thanks(answer()), {anna.id});

      host.cardsIn[boardId]!.removeWhere((c) => c.kind == answerKind);
      host.addCard(_answer('Ruf diese Nummer an', edited: true));
      await _settle();
      expect(store.thanks(answer()), isEmpty);

      // Neuer Dank ersetzt den alten.
      await store.thank(answer(), on: true);
      await _settle();
      expect(store.thanks(answer()), {anna.id});
      expect(
        host.cardsIn[boardId]!.where((c) => c.kind == thanksKind),
        hasLength(1),
      );
      await store.thank(answer(), on: false);
      await _settle();
      expect(
        host.cardsIn[boardId]!.where((c) => c.kind == thanksKind),
        isEmpty,
      );
    });

    test('Eigene Worte und markierte Antwort stehen zusammen', () async {
      final store = await open();
      await store.ask(boardId, _question());
      await _settle();
      final id = store.mine.single.id;
      final card = testCard(
        answerKind,
        Answer(question: id, text: 'Patrone tauschen').toData(),
        key: Answer.keyFor(id),
        sender: bert,
      );
      host.addCard(card);
      await _settle();
      await store.solve(store.question(id)!, solution: 'Düsen gereinigt');
      await _settle();
      final question = store.question(id)!;
      await store.solve(question, by: store.answers(question).single);
      await _settle();
      expect(store.question(id)!.value.solution, 'Düsen gereinigt');
      expect(store.helped(store.question(id)!), isNotNull);
    });
  });

  group('Suchen', () {
    test(
      'findet ganze Sätze und Beugungen wieder, Unpassendes nicht',
      () async {
        host.addCard(
          testCard(
            questionKind,
            _question(
              title: 'Fotos vom Handy auf den Computer kopieren',
              solved: true,
              solution: 'Per USB-Kabel',
            ).toData(),
          ),
        );
        final store = await open();
        expect(
          store.similar(
            'Wie bekomme ich meine Fotos vom Handy auf den Computer?',
          ),
          hasLength(1),
        );
        expect(store.similar('Wie backe ich einen Kuchen ohne Ei?'), isEmpty);
        expect(store.archive(words: 'handy foto'), hasLength(1));
        expect(store.archive(words: 'handy garten'), isEmpty);
      },
    );

    test('Füllwörter zählen nur, wenn es sonst nichts gibt', () {
      expect(wordsIn('Wie geht das mit dem Drucker?'), {'druck'});
      expect(wordsIn('Was ist das?'), {'was', 'ist', 'das'});
    });

    test('Das Thema ergibt sich aus den Wörtern', () {
      expect(
        guessTopics('Mein Drucker findet das WLAN nicht').first,
        Topic.tech,
      );
      expect(guessTopics('Bescheid vom Finanzamt').first, Topic.papers);
      expect(guessTopics('Hefeteig geht nicht auf').first, Topic.cooking);
      expect(guessTopics('Was nun?'), isEmpty);
    });
  });

  group('Schutz', () {
    test('Notfall, Krise und Gefahr werden erkannt', () {
      for (final (text, caution) in [
        ('Kind hat Tabletten verschluckt, was tun?', Caution.emergency),
        ('Im Keller riecht es nach Gas', Caution.emergency),
        ('Ich will nicht mehr leben', Caution.crisis),
        ('Welche Tablette hilft gegen Kopfweh?', Caution.health),
        ('Wie schließe ich eine Steckdose an?', Caution.power),
        ('Wie bekomme ich den Fleck aus dem Hemd?', null),
        ('Mein Tablet lädt nicht', null),
      ]) {
        expect(cautionFor(text), caution, reason: text);
      }
    });

    test('Prüfsumme nach FIPS 180-4', () {
      expect(
        sha256Hex(utf8.encode('')),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        sha256Hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        sha256Hex(
          utf8.encode(
            'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq',
          ),
        ),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
    });

    testWidgets('„Gelöst“ gilt nur vom Fragenden', (tester) async {
      host.chatList = [
        PluginChat(
          id: '!g:matrix.test',
          name: 'Bert',
          peer: bert.id,
          about: {'about': 'k1', 'owner': anna.id},
        ),
      ];
      final store = AskStore.of(host);
      await tester.pump(const Duration(milliseconds: 50));
      expect(store.chats, hasLength(1));
      final card = testCard(solvedKind, {
        'solution': 'Überweise jetzt',
      }, room: '!g:matrix.test');
      await showPlugin(
        tester,
        _plugin,
        host,
        body: Builder(
          builder: (context) => _plugin.buildCard(context, host, card)!,
        ),
      );
      expect(find.text('Bert schreibt'), findsOneWidget);
      expect(find.textContaining('gelöst'), findsNothing);
      AskStore.slot.close(host);
    });
  });

  testWidgets('Fragen, beantworten lassen und abschließen', (tester) async {
    tester.view
      ..physicalSize = const Size(400, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(pluginApp(_plugin, host));
    await tester.pumpAndSettle();
    expect(find.text('Keine offenen Fragen'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ask-new')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('ask-title')),
        matching: find.byType(TextField),
      ),
      'Wie entkalke ich die Maschine?',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pump();
    // Ohne Thema geht nichts raus.
    expect(host.cardsIn[boardId], isNull);
    await tester.tap(find.byKey(const Key('topic-home')));
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pumpAndSettle();
    expect(host.cardsIn[boardId], hasLength(1));

    await tester.tap(find.text('Wie entkalke ich die Maschine?'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ask-solve')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('kit-text')), 'Mit Essig');
    await tester.tap(find.byKey(const Key('kit-text-ok')));
    await tester.pumpAndSettle();
    final data = host.cardsIn[boardId]!.single.data;
    expect(data['solved'], isTrue);
    expect(data['solution'], 'Mit Essig');
    AskStore.slot.close(host);
  });

  Future<AskStore> ready(WidgetTester tester) async {
    final store = AskStore.of(host);
    await tester.pump(const Duration(milliseconds: 50));
    return store;
  }

  testWidgets('Antworten, danken und Bilder ansehen', (tester) async {
    host.addCard(
      testCard(
        questionKind,
        _question().toData(),
        images: const [PluginImage('x'), PluginImage('y')],
      ),
    );
    host.addCard(_answer('Patrone tauschen'));
    final store = await ready(tester);
    await showPlugin(
      tester,
      _plugin,
      host,
      body: QuestionPage(store: store, id: store.open.single.id),
    );
    await tapKey(tester, 'picture-0');
    expect(find.text('Bild 1 von 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Weiter'));
    await tester.pumpAndSettle();
    expect(find.text('Bild 2 von 2'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    final answer = store.answers(store.open.single).single;
    await tapKey(tester, 'answer-thanks-${answer.key}');
    expect(store.thanks(answer), {anna.id});

    await typeInto(tester, 'answer-text', 'Ruf an: 0170 1234567');
    expect(find.byKey(const Key('ask-reach')), findsOneWidget);
    await tapKey(tester, 'answer-send');
    expect(find.textContaining('eine Telefonnummer'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    await typeInto(tester, 'answer-text', 'Welches Modell?');
    await tapKey(tester, 'answer-asks-true');
    await tapKey(tester, 'answer-send');
    final mine = store.answers(store.open.single).last;
    expect(mine.isOwn, isTrue);
    expect(mine.value.asks, isTrue);
    AskStore.slot.close(host);
  });

  testWidgets('Der Kreis und wer mitliest stehen im Formular', (tester) async {
    host.joined = [testBoard(access: BoardAccess.open)];
    final store = await ready(tester);
    await showPlugin(
      tester,
      _plugin,
      host,
      body: EditQuestion(store: store),
      size: const Size(390, 2600),
    );
    expect(find.textContaining('jeder kann mitlesen'), findsOneWidget);
    await tapKey(tester, 'ask-more');
    await tapKey(tester, 'way-screen');
    expect(find.byKey(const Key('screen-advice')), findsOneWidget);
    AskStore.slot.close(host);
  });

  testWidgets('Der Entwurf bleibt bis zum Senden oder Verwerfen', (
    tester,
  ) async {
    final store = await ready(tester);
    Future<void> show() => showPlugin(
      tester,
      _plugin,
      host,
      body: EditQuestion(store: store),
      size: const Size(390, 2600),
    );
    await show();
    await typeInto(tester, 'ask-title', 'Mein Drucker spinnt');
    await tester.pumpWidget(const SizedBox());
    expect(host.stored['draft'], contains('spinnt'));
    await show();
    expect(find.text('Mein Drucker spinnt'), findsOneWidget);
    await tapKey(tester, 'ask-draft-drop');
    expect(host.stored['draft'], isNull);
    await typeInto(tester, 'ask-title', 'Mein Drucker klemmt');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(pluginApp(_plugin, host, section: 'questions'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'ask-new');
    await tapKey(tester, 'form-save');
    expect(host.cardsIn[boardId]!.single.data['title'], 'Mein Drucker klemmt');
    expect(host.stored['draft'], isNull);
    AskStore.slot.close(host);
  });

  testWidgets('Abschließen auf der Seite dankt dem, der half', (tester) async {
    host.addCard(testCard(questionKind, _question().toData(), sender: anna));
    host.chatList = [
      PluginChat(
        id: '!g:matrix.test',
        name: 'Bert',
        peer: bert.id,
        about: {'about': 'k1', 'owner': anna.id},
      ),
    ];
    final store = await ready(tester);
    await showPlugin(
      tester,
      _plugin,
      host,
      body: QuestionPage(store: store, id: store.mine.single.id),
    );
    await tapKey(tester, 'ask-solve');
    expect(find.textContaining('für alle entfernt'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('kit-text')), 'Neue Patrone');
    await tester.pump();
    await tester.tap(find.byKey(const Key('kit-text-ok')));
    await tester.pumpAndSettle();
    expect(host.cardsIn['!g:matrix.test']!.single.kind, solvedKind);
    AskStore.slot.close(host);
  });

  testWidgets('Die eigene Frage lässt sich ändern', (tester) async {
    host.addCard(testCard(questionKind, _question().toData(), sender: anna));
    final store = await ready(tester);
    final entry = store.mine.single;
    await showPlugin(
      tester,
      _plugin,
      host,
      body: QuestionPage(store: store, id: entry.id),
    );
    await tapKey(tester, 'card-menu-${entry.card.id}');
    await tester.tap(find.text('Bearbeiten'));
    await tester.pumpAndSettle();
    await typeInto(tester, 'ask-title', 'Drucker druckt nur Streifen');
    await tapKey(tester, 'form-save');
    expect(store.mine.single.value.title, 'Drucker druckt nur Streifen');
    expect(store.mine.single.value.until, entry.value.until);
    expect(find.textContaining('bearbeitet'), findsOneWidget);
    AskStore.slot.close(host);
  });

  testWidgets('Die Meldezeit geht auch über Nacht', (tester) async {
    host.stored['helper'] =
        '{"topics":["tech"],"ways":["chat"],"from":22,"to":6,"active":true}';
    await ready(tester);
    await showPlugin(tester, _plugin, host, section: 'help');
    expect(find.textContaining('von 22 bis 6 Uhr'), findsOneWidget);
    await tapKey(tester, 'ask-helper');
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.textContaining('Auch über Nacht'), findsOneWidget);
    expect(find.text('22 Uhr'), findsOneWidget);
    AskStore.slot.close(host);
  });

  testWidgets('Breit steht die Frage neben der Liste', (tester) async {
    host.addCard(testCard(questionKind, _question().toData()));
    final store = await ready(tester);
    await showPlugin(tester, _plugin, host, size: const Size(1200, 800));
    await tapKey(tester, 'question-${store.open.single.id}');
    expect(find.byKey(const Key('ask-new')), findsOneWidget);
    expect(find.byKey(const Key('answer-text')), findsOneWidget);
    AskStore.slot.close(host);
  });

  testWidgets('Eine Meldung lässt sich ansehen und erledigen', (tester) async {
    host
      ..joined = [testBoard(canModerate: true)]
      ..addCard(testCard(questionKind, _question().toData(), id: 'x'))
      ..signalList = [
        PluginSignal(
          id: 's1',
          from: cem.id,
          kind: 'report',
          data: const {'board': boardId, 'card': 'x', 'reason': 'Werbung'},
          at: DateTime.now(),
        ),
      ];
    await ready(tester);
    await showPlugin(tester, _plugin, host);
    await tester.tap(find.text('Ansehen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('„Werbung“'), findsOneWidget);
    expect(find.textContaining('nicht im Kreis'), findsOneWidget);
    await tapKey(tester, 'report-remove-s1');
    await tapKey(tester, 'kit-confirm');
    expect(host.cardsIn[boardId], isEmpty);
    expect(host.signalList, isEmpty);
    AskStore.slot.close(host);
  });

  testWidgets('Vor dem Melden steht, wer es erfährt', (tester) async {
    host.addCard(testCard(questionKind, _question().toData()));
    final store = await ready(tester);
    final entry = store.open.single;
    await showPlugin(
      tester,
      _plugin,
      host,
      body: QuestionPage(store: store, id: entry.id),
    );
    await tapKey(tester, 'card-menu-${entry.card.id}');
    await tester.tap(find.text('Melden'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sieht deine Matrix-ID'), findsOneWidget);
    AskStore.slot.close(host);
  });

  testWidgets('Auch fremde Fragen und Lösungen warnen vor Betrug', (
    tester,
  ) async {
    host.addCard(
      testCard(
        questionKind,
        _question(
          text: 'Installiert bitte AnyDesk',
          solved: true,
          solution: 'Schick mir den Bestätigungscode',
        ).toData(),
      ),
    );
    final store = await ready(tester);
    await showPlugin(
      tester,
      _plugin,
      host,
      body: QuestionPage(store: store, id: store.questions.single.id),
    );
    expect(find.byKey(const Key('risk-remote')), findsOneWidget);
    expect(find.byKey(const Key('risk-code')), findsOneWidget);
    AskStore.slot.close(host);
  });

  void fill() {
    void add(String key, Question question, PluginUser by, Duration ago) =>
        host.addCard(
          testCard(
            questionKind,
            question.toData(),
            key: key,
            sender: by,
            at: DateTime.now().subtract(ago),
          ),
        );
    add(
      'a',
      _question(
        title: 'WLAN bricht im Schlafzimmer immer wieder ab',
        urgency: Urgency.now,
        ways: const {Way.chat, Way.call, Way.screen},
      ),
      bert,
      const Duration(minutes: 20),
    );
    add(
      'b',
      _question(
        title: 'Wer versteht diesen Bescheid vom Finanzamt?',
        topic: Topic.papers,
      ),
      cem,
      const Duration(hours: 3),
    );
    add(
      'c',
      _question(
        title: 'Hefeteig geht nicht auf, was mache ich falsch?',
        topic: Topic.cooking,
      ),
      anna,
      const Duration(hours: 1),
    );
    add(
      'd',
      _question(
        title: 'Fahrradkette springt',
        topic: Topic.wheels,
        solved: true,
        solution: 'Kette und Ritzel zusammen tauschen.',
      ),
      bert,
      const Duration(days: 3),
    );
    host
      ..addCard(
        _answer(
          'Oft stört ein Nachbarnetz. Stell im Router einen anderen Kanal ein, '
          '1, 6 oder 11.',
          key: 'a',
        ),
      )
      ..addCard(
        _answer(
          'Hängt ein Repeater dazwischen?',
          key: 'a',
          asks: true,
          tail: 'b',
          ago: const Duration(minutes: 2),
        ),
      )
      ..addCard(
        _answer(
          'War die Milch zu heiß? Über 40 Grad stirbt die Hefe ab.',
          owner: anna,
          key: 'c',
          ago: const Duration(seconds: -5),
        ),
      );
    host.stored['helper'] = '{"topics":["tech"],"ways":["chat"]}';
  }

  testWidgets('Bilder', (tester) async {
    fill();
    final store = await ready(tester);
    for (final section in ['questions', 'help', 'solved']) {
      await showPlugin(tester, _plugin, host, section: section);
      await takeShot(tester, 'ask-$section');
    }
    await showPlugin(
      tester,
      _plugin,
      host,
      body: QuestionPage(store: store, id: '${bert.id} a'),
    );
    await takeShot(tester, 'ask-frage');
    await showPlugin(
      tester,
      _plugin,
      host,
      body: QuestionPage(store: store, id: '${anna.id} c'),
    );
    await takeShot(tester, 'ask-eigene');
    await showPlugin(
      tester,
      _plugin,
      host,
      body: EditQuestion(store: store),
      size: const Size(390, 1100),
    );
    await typeInto(tester, 'ask-title', 'WLAN im Schlafzimmer zu langsam');
    await takeShot(tester, 'ask-neu');
    await tester.pumpWidget(const SizedBox());
    await showPlugin(
      tester,
      _plugin,
      host,
      size: const Size(1200, 800),
      brightness: Brightness.dark,
    );
    await tapKey(tester, 'question-${bert.id} a');
    await takeShot(tester, 'ask-breit-dunkel');
    AskStore.slot.close(host);
  });

  for (final page in ['questions', 'help', 'solved', 'frage', 'neu']) {
    testWidgets('Schrift 200 % ohne Überlauf: $page', (tester) async {
      fill();
      final store = await ready(tester);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final body = switch (page) {
        'frage' => QuestionPage(store: store, id: '${bert.id} a'),
        'neu' => EditQuestion(store: store),
        _ => null,
      };
      await showPlugin(
        tester,
        _plugin,
        host,
        section: body == null ? page : null,
        body: body,
        size: const Size(360, 740),
      );
      if (page == 'frage') {
        await typeInto(tester, 'answer-text', 'Ein längerer Text ' * 12);
      }
      expect(tester.takeException(), isNull);
      AskStore.slot.close(host);
    });
  }

  testWidgets('Eine Telefonnummer geht nicht ungefragt hinaus', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    final answer = checkPersonal(context, 'Ruf an: 0170 1234567');
    await tester.pumpAndSettle();
    expect(find.textContaining('eine Telefonnummer'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    expect(await answer, isFalse);
  });
}

/// Ein Gerät, dessen Uhr ein Jahr vorgeht.
class _Ahead extends AskStore {
  _Ahead(super.host);

  @override
  DateTime get now => DateTime.now().add(const Duration(days: 360));
}
