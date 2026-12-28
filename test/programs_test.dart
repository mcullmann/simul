import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/together/program.dart';
import 'package:messenger/src/together/programs/connect_four.dart';
import 'package:messenger/src/together/programs/quiz.dart';
import 'package:messenger/src/together/programs/quiz_questions.dart';
import 'package:messenger/src/together/programs/shopping_list.dart';
import 'package:messenger/src/together/programs/word_race.dart';
import 'package:messenger/src/together/together.dart';

import 'support/fakes.dart';

const chat = '!bert:matrix.test';
const annaId = '@anna:matrix.test';
const bertId = '@bert:matrix.test';
const claraId = '@clara:matrix.test';
final start = DateTime(2027, 1, 2, 20);

var _count = 0;
ProgramMove move(String by, Json data, {int second = 0}) => ProgramMove(
  id: 'm${_count++}',
  by: by,
  at: start.add(Duration(seconds: second)),
  data: data,
);

Future<void> tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder.first);
  await tester.pumpAndSettle();
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
}

MessageInfo cardMessage(
  String kind,
  String title,
  String data, {
  bool own = false,
}) => message(
  'karte',
  title,
  own: own,
  kind: MessageKind.together,
  together: TogetherInfo(kind: kind, title: title, data: data),
);

Future<TestApp> open(
  WidgetTester tester, {
  List<MessageInfo> messages = const [],
  FakeCore? core,
}) async {
  tester.view
    ..physicalSize = const Size(1200, 1000)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final app = await pumpApp(
    tester,
    core: (core ?? FakeCore())
      ..rooms = [room(chat, 'Bert', peer: bertId)]
      ..members = const [
        MemberInfo(userId: annaId, name: 'Anna', isOwn: true),
        MemberInfo(userId: bertId, name: 'Bert', isOwn: false),
      ]
      ..messages[chat] = [...messages],
    secrets: MemorySecretStore(value: savedAnna),
  );
  await tap(tester, 'room-$chat');
  return app;
}

void main() {
  group('Vier gewinnt', () {
    FourGame play(List<(String, int)> moves) => FourGame.read(annaId, [
      for (final (i, (by, column)) in moves.indexed)
        move(by, {'column': column, 'stone': i}),
    ]);

    test('wer zuerst setzt, spielt gegen den, der die Karte stellte', () {
      final game = play([(bertId, 3)]);
      expect(game.opponent, bertId);
      expect(game.turn, annaId);
      expect(game.mayPlay(claraId), isFalse);
      // Der Aufsteller fängt nicht selbst an.
      expect(play([(annaId, 3)]).stones, 0);
    });

    test('vier in einer Reihe gewinnen, in jeder Richtung', () {
      final upright = play([
        for (var i = 0; i < 3; i++) ...[(bertId, 0), (annaId, 1)],
        (bertId, 0),
      ]);
      expect(upright.winner, bertId);
      expect(upright.line, hasLength(4));
      expect(upright.turn, isNull);

      final level = play([
        for (var i = 0; i < 3; i++) ...[(bertId, i), (annaId, i)],
        (bertId, 3),
      ]);
      expect(level.winner, bertId);

      final slanted = play([
        (bertId, 0), (annaId, 1), (bertId, 1), (annaId, 2), //
        (bertId, 2), (annaId, 3), (bertId, 2), (annaId, 3),
        (bertId, 3), (annaId, 6), (bertId, 3),
      ]);
      expect(slanted.winner, bertId);
      expect(slanted.line.toSet(), {(0, 0), (1, 1), (2, 2), (3, 3)});
    });

    test('ungültige und doppelte Züge ändern nichts', () {
      final game = FourGame.read(annaId, [
        move(bertId, {'column': 3, 'stone': 0}),
        move(bertId, {'column': 4, 'stone': 1}),
        move(annaId, {'column': 4, 'stone': 1}),
        // Zweimal getippt.
        move(annaId, {'column': 4, 'stone': 1}),
        move(bertId, {'column': 9, 'stone': 2}),
        move(bertId, {'column': '3', 'stone': 2}),
        move(claraId, {'giveUp': true}),
      ]);
      expect(game.stones, 2);
      expect(game.turn, bertId);
      expect(game.over, isFalse);
    });

    test('eine volle Spalte nimmt nichts mehr, Aufgeben beendet', () {
      final moves = [
        for (var i = 0; i < 6; i++) (i.isEven ? bertId : annaId, 0),
      ];
      expect(play([...moves, (bertId, 0)]).stones, 6);
      final game = FourGame.read(annaId, [
        move(bertId, {'column': 0, 'stone': 0}),
        move(annaId, {'giveUp': true}),
        move(annaId, {'column': 0, 'stone': 1}),
      ]);
      expect((game.winner, game.givenUp, game.stones), (bertId, true, 1));
    });

    testWidgets('läuft im Chat und sagt dem anderen Bescheid', (tester) async {
      final app = await open(
        tester,
        messages: [cardMessage('vier-gewinnt', 'Vier gewinnt', '{}')],
      );
      expect(find.text('Setz den ersten Stein gegen Bert'), findsOneWidget);
      await tap(tester, 'four-column-3');
      expect(app.core.moves[r'$karte'], hasLength(1));
      expect(app.core.moveNotes.single.$1, [bertId]);
      expect(find.text('Bert ist dran'), findsOneWidget);
      // Bert ist dran, ein Tipp ändert nichts.
      await tap(tester, 'four-column-3');
      expect(app.core.moves[r'$karte'], hasLength(1));

      app.core.addMove(r'$karte', bertId, {'column': 3, 'stone': 1});
      await tester.pumpAndSettle();
      expect(find.text('Du bist dran'), findsOneWidget);
      app.core.addMove(r'$karte', bertId, {'giveUp': true});
      await tester.pumpAndSettle();
      expect(find.text('Du hast durch Aufgabe gewonnen'), findsOneWidget);
      await tap(tester, 'four-again');
      expect(app.core.started.single.$2.kind, 'vier-gewinnt');
    });
  });

  group('Einkaufsliste', () {
    test('ergänzen, abhaken und entfernen', () {
      final added = move(bertId, {
        'add': ['Brot', ' ', 7, 'Käse'],
      });
      final items = readShopping(
        {
          'items': ['Milch', '  2   Äpfel '],
        },
        [
          added,
          move(claraId, {'got': 'anfang-0', 'on': true}),
          move(claraId, {'got': 'gibt-es-nicht', 'on': true}),
          move(annaId, {'got': '${added.id}-0', 'on': true}),
          move(bertId, {'got': '${added.id}-0', 'on': false}),
          move(bertId, {
            'remove': ['anfang-1'],
          }),
        ],
      );
      expect(
        [for (final i in items) (i.text, i.by)],
        [('Milch', claraId), ('Brot', null), ('Käse', null)],
      );
    });

    test('Kommas trennen, außer in Zahlen', () {
      expect(splitItems('Milch, 1,5 kg Mehl\nEier;Salz,'), [
        'Milch',
        '1,5 kg Mehl',
        'Eier',
        'Salz',
      ]);
    });

    testWidgets('entsteht über „Miteinander“ und lässt sich abhaken', (
      tester,
    ) async {
      final app = await open(tester, messages: [message('1', 'Moin')]);
      await tap(tester, 'attach-button');
      await tap(tester, 'attach-together');
      await tap(tester, 'together-einkaufsliste');
      await tester.enterText(find.byKey(const Key('kit-text')), 'Milch, Brot');
      await tester.pump();
      await tap(tester, 'kit-text-ok');
      final (roomId, card, fallback) = app.core.started.single;
      expect(roomId, chat);
      expect(card.data, '{"items":["Milch","Brot"]}');
      expect(fallback, contains('• Milch'));

      app.core.addMessage(chat, cardMessage(card.kind, card.title, card.data!));
      await tester.pumpAndSettle();
      expect(find.text('0 von 2 besorgt'), findsOneWidget);
      await tap(tester, 'shopping-Milch');
      expect(find.text('1 von 2 besorgt'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('shopping-add')), 'Eier');
      await tap(tester, 'shopping-add-button');
      expect(find.byKey(const Key('shopping-Eier')), findsOneWidget);
      await tap(tester, 'shopping-clear');
      expect(find.byKey(const Key('shopping-Milch')), findsNothing);
      // Eine Liste braucht keine Meldungen.
      expect(app.core.moveNotes, isEmpty);
    });
  });

  group('Stadt, Land, Fluss', () {
    const data = <String, Object?>{
      'columns': ['Stadt', 'Land'],
      'rounds': 2,
      'seconds': 60,
    };
    final begin = [
      move(bertId, {'join': true}),
      move(claraId, {'join': true}),
      move(annaId, {'letter': 'B', 'round': 0}),
    ];
    ProgramMove answers(String by, List<String> texts, int second) =>
        move(by, {'round': 0, 'answers': texts}, second: second);
    WordRace read(List<ProgramMove> moves) =>
        WordRace.read(annaId, data, moves)!;
    DateTime at(int second) => start.add(Duration(seconds: second));

    test('Punkte: gleich, eigen, einzig, falsch', () {
      final game = read([
        ...begin,
        answers(annaId, ['Berlin', 'Belgien'], 20),
        answers(bertId, ['berlin!', ''], 22),
        answers(claraId, ['Bonn', 'Holland'], 25),
      ]);
      final round = game.played.single;
      expect(round.allDone, isTrue);
      expect(round.points(annaId, 2), [5, 20]);
      expect(round.points(bertId, 2), [5, 0]);
      expect(round.points(claraId, 2), [10, 0]);
      expect(game.total(annaId), 25);
    });

    test('wer fertig ist, setzt den anderen eine letzte Frist', () {
      final game = read([
        ...begin,
        answers(annaId, ['Berlin', 'Belgien'], 20),
        // Zu spät: Frist und Weg sind vorbei.
        answers(bertId, ['Bonn', 'Brasilien'], 43),
      ]);
      expect(game.played.single.end(game.time), at(30));
      expect(game.played.single.answers.keys, [annaId]);
      expect(game.isRunning(at(41)), isTrue);
      expect(game.isRunning(at(43)), isFalse);
    });

    test('eine Antwort zählt nicht, wenn die Mehrheit zweifelt', () {
      ProgramMove doubt(String by) => move(by, {
        'round': 0,
        'doubt': annaId,
        'column': 0,
        'on': true,
      }, second: 30);
      final done = [
        ...begin,
        answers(annaId, ['Bxyz', 'Belgien'], 20),
        answers(bertId, ['Bonn', ''], 22),
        answers(claraId, ['Bern', ''], 25),
      ];
      expect(read([...done, doubt(bertId)]).total(annaId), 30);
      expect(read([...done, doubt(bertId), doubt(annaId)]).total(annaId), 30);
      expect(read([...done, doubt(bertId), doubt(claraId)]).total(annaId), 20);
    });

    test('Runden folgen aufeinander und enden', () {
      final done = [
        ...begin,
        // Während die erste läuft, beginnt keine zweite.
        move(bertId, {'letter': 'C', 'round': 1}, second: 5),
        move(bertId, {'letter': 'B', 'round': 1}, second: 80),
        move(bertId, {'letter': 'C', 'round': 1}, second: 81),
        move(annaId, {'letter': 'D', 'round': 1}, second: 81),
      ];
      final game = read(done);
      expect([for (final r in game.played) r.letter], ['B', 'C']);
      expect(game.isOver(at(100)), isFalse);
      expect(game.isOver(at(200)), isTrue);
      expect(
        read([
          ...done,
          move(annaId, {'letter': 'E', 'round': 2}, second: 200),
        ]).played,
        hasLength(2),
      );
      // Allein geht es nicht.
      expect(read([begin.last]).played, isEmpty);
    });

    testWidgets('eine Runde vom Mitspielen bis zur Auflösung', (tester) async {
      final app = await open(
        tester,
        messages: [
          cardMessage(
            'stadt-land-fluss',
            'Stadt, Land, Fluss',
            '{"columns":["Stadt","Land"],"rounds":1,"seconds":60}',
          ),
        ],
      );
      await tap(tester, 'race-open');
      expect(find.text('So geht es'), findsOneWidget);
      app.core.addMove(r'$karte', bertId, {'letter': 'B', 'round': 0});
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('race-letter')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('race-field-0')), 'Berlin');
      await tap(tester, 'race-done');
      expect(find.text('Schreibt noch'), findsOneWidget);
      app.core.addMove(r'$karte', bertId, {
        'round': 0,
        'answers': ['Bonn', 'Brasilien'],
      });
      await tester.pumpAndSettle();
      expect(find.text('Endstand'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('race-total-$bertId'))).data,
        '30',
      );
      await tap(tester, 'race-answer-0-$bertId-1');
      expect(
        tester.widget<Text>(find.byKey(const Key('race-total-$bertId'))).data,
        '10',
      );
    });
  });

  group('Quiz', () {
    const questions = {
      'own': true,
      'questions': [
        {
          'text': 'Eins?',
          'answers': ['Ja', 'Nein'],
          'right': 0,
        },
        {
          'text': 'Zwei?',
          'answers': ['Ja', 'Nein'],
          'right': 1,
        },
      ],
    };

    test('die erste Antwort gilt, der Fragesteller spielt nicht mit', () {
      final game = QuizGame.read(annaId, questions, [
        move(annaId, {'question': 0, 'answer': 0}),
        move(bertId, {'question': 0, 'answer': 1}),
        move(bertId, {'question': 0, 'answer': 0}),
        move(bertId, {'question': 1, 'answer': 1}),
        move(claraId, {'question': 1, 'answer': 7}),
      ])!;
      expect(game.given.keys, [bertId]);
      expect(game.right(bertId), 1);
      expect(game.isDone(bertId), isTrue);
      expect(game.isDone(annaId), isTrue);
      expect(game.isDone(claraId), isFalse);
    });

    test('eine unvollständige Frage macht das Quiz unlesbar', () {
      expect(
        QuizGame.read(annaId, {
          'questions': [
            {
              'text': 'Eins?',
              'answers': ['Ja'],
              'right': 0,
            },
          ],
        }, const []),
        isNull,
      );
    });

    test('die fertigen Fragen sind vollständig', () {
      for (final MapEntry(:key, value: questions) in quizTopics.entries) {
        expect(questions.length, greaterThanOrEqualTo(10), reason: key);
        for (final question in questions) {
          expect(question.right, 0, reason: question.text);
          expect(question.answers.toSet().length, question.answers.length);
          expect(QuizQuestion.fromJson(question.toJson()), isNotNull);
        }
      }
    });

    testWidgets('spielen und das Ergebnis sehen', (tester) async {
      await open(
        tester,
        messages: [
          cardMessage(
            'quiz',
            'Quiz',
            '{"own":true,"questions":[{"text":"Eins?","answers":["Ja","Nein"],'
                '"right":0},{"text":"Zwei?","answers":["Ja","Nein"],"right":1}]}',
          ),
        ],
      );
      await tap(tester, 'quiz-open');
      await tap(tester, 'quiz-answer-0');
      expect(find.text('Richtig'), findsOneWidget);
      await tap(tester, 'quiz-next');
      await tap(tester, 'quiz-answer-0');
      expect(find.text('Leider falsch'), findsOneWidget);
      await tap(tester, 'quiz-next');
      expect(
        tester.widget<Text>(find.byKey(const Key('quiz-result-$annaId'))).data,
        '1 von 2',
      );
    });

    testWidgets('eigene Fragen schreiben', (tester) async {
      final app = await open(tester);
      await tap(tester, 'attach-button');
      await tap(tester, 'attach-together');
      await tap(tester, 'together-quiz');
      await tap(tester, 'quiz-own-true');
      final create = find.byKey(const Key('quiz-create'));
      expect(tester.widget<FilledButton>(create).onPressed, isNull);
      for (final (key, text) in const [
        ('quiz-text-0', 'Wie heißt mein Hund?'),
        ('quiz-option-0-0', 'Rex'),
        ('quiz-option-0-1', 'Bello'),
      ]) {
        await tester.enterText(find.byKey(Key(key)), text);
      }
      await tap(tester, 'quiz-right-0-1');
      await tap(tester, 'quiz-create');
      expect(
        app.core.started.single.$2.data,
        '{"own":true,"questions":[{"text":"Wie heißt mein Hund?",'
        '"answers":["Rex","Bello"],"right":1}]}',
      );
    });
  });

  testWidgets('eine unbekannte Karte erklärt sich', (tester) async {
    await open(tester, messages: [cardMessage('schach', 'Schach', '{}')]);
    expect(find.text('Schach'), findsOneWidget);
    expect(find.textContaining('noch nicht'), findsOneWidget);
  });

  test('Namen sind eindeutig', () {
    final names = {for (final program in chatPrograms) program.id};
    expect(names, hasLength(chatPrograms.length));
  });

  test('Programme sehen nur ihre Schnittstelle', () {
    final dir = Directory('lib/src/together/programs');
    final own = {for (final file in dir.listSync()) file.path.split('/').last};
    const allowed = {
      'dart:async',
      'dart:math',
      'dart:convert',
      'package:material_ui/material_ui.dart',
      '../program.dart',
    };
    for (final file in dir.listSync().whereType<File>()) {
      final imports = RegExp(
        r'''^\s*(?:import|export|part)\s+(?:of\s+)?['"]([^'"]+)['"]''',
        multiLine: true,
      ).allMatches(file.readAsStringSync()).map((m) => m[1]!);
      expect(
        imports.where((i) => !allowed.contains(i) && !own.contains(i)),
        isEmpty,
        reason: file.path,
      );
    }
  });
}
