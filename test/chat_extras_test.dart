import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';

import 'support/fakes.dart';

const team = '!team:matrix.test';
const bert = '!bert:matrix.test';
const offen = '!offen:matrix.test';
const input = Key('message-input');

FakeCore twoChats() => FakeCore()
  ..rooms = [
    room(team, 'Team', direct: false),
    room(bert, 'Bert'),
    room(offen, 'Offene Runde', direct: false, encrypted: false),
    room('!neu:matrix.test', 'Einladung', invite: true),
  ]
  ..messages[team] = [message('1', 'Moin')];

Future<TestApp> start(WidgetTester tester, FakeCore core) => pumpApp(
  tester,
  core: core,
  secrets: MemorySecretStore(value: savedAnna),
);

Future<void> tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Future<void> enter(WidgetTester tester, String key, String text) async {
  await tester.enterText(find.byKey(Key(key)), text);
  await tester.pumpAndSettle();
}

PollInfo poll({
  List<List<String>> voters = const [[], []],
  int max = 1,
  bool hidden = false,
  bool ended = false,
}) => PollInfo(
  question: 'Essen?',
  answers: [
    for (final (i, text) in ['Pizza', 'Suppe', 'Salat'].indexed)
      if (i < voters.length)
        PollAnswerInfo(id: '$i', text: text, voters: voters[i]),
  ],
  maxSelections: max,
  hidden: hidden,
  ended: ended,
);

MessageInfo pollMessage(PollInfo info, {bool own = false}) =>
    message('p', 'Essen?', own: own, kind: MessageKind.poll, poll: info);

List<List<String>> votes(FakeCore core) =>
    core.messages[team]!.last.poll!.answers.map((a) => a.voters).toList();

void main() {
  group('Umfrage', () {
    testWidgets('anlegen, abstimmen, beenden', (tester) async {
      final core = twoChats();
      await start(tester, core);
      await tap(tester, 'room-$team');
      await tap(tester, 'attach-button');
      await tap(tester, 'attach-poll');

      await tap(tester, 'poll-submit');
      expect(find.text('Die Frage fehlt'), findsOneWidget);
      await enter(tester, 'poll-question', 'Wann?');
      await enter(tester, 'poll-answer-0', 'Montag');
      await tap(tester, 'poll-submit');
      expect(find.text('Es braucht mindestens zwei Antworten'), findsOneWidget);
      await enter(tester, 'poll-answer-1', 'Dienstag');
      // Für die dritte Antwort steht schon ein Feld bereit, es darf leer sein.
      expect(find.byKey(const Key('poll-answer-2')), findsOneWidget);
      await tap(tester, 'poll-submit');
      expect(find.byKey(const Key('poll-submit')), findsNothing);
      expect(find.text('Wann?'), findsWidgets);

      await tap(tester, 'poll-umfrage-1');
      expect(votes(core), [
        <String>[],
        [anna.userId],
      ]);
      await tap(tester, 'poll-umfrage-0');
      expect(votes(core), [
        [anna.userId],
        <String>[],
      ]);
      await tap(tester, 'poll-umfrage-0');
      expect(votes(core), [<String>[], <String>[]]);

      await tap(tester, 'poll-end-umfrage');
      await tap(tester, 'dialog-confirm');
      expect(find.textContaining('beendet'), findsOneWidget);
      await tap(tester, 'poll-umfrage-0');
      expect(votes(core), [<String>[], <String>[]]);
    });

    testWidgets('ein Fehler lässt die Eingabe stehen', (tester) async {
      final core = twoChats()..extrasError = 'Keine Verbindung';
      await start(tester, core);
      await tap(tester, 'room-$team');
      await tap(tester, 'attach-button');
      await tap(tester, 'attach-poll');
      await enter(tester, 'poll-question', 'Wann?');
      await enter(tester, 'poll-answer-0', 'a');
      await enter(tester, 'poll-answer-1', 'b');
      await tap(tester, 'poll-submit');
      expect(find.text('Keine Verbindung'), findsOneWidget);
      expect(find.text('Wann?'), findsOneWidget);
    });

    testWidgets('mehrere Antworten bis zur Grenze', (tester) async {
      final core = twoChats()
        ..messages[team] = [
          pollMessage(poll(voters: const [[], [], []], max: 2)),
        ];
      await start(tester, core);
      await tap(tester, 'room-$team');
      await tap(tester, 'poll-p-0');
      await tap(tester, 'poll-p-1');
      await tap(tester, 'poll-p-2');
      expect(votes(core), [
        [anna.userId],
        [anna.userId],
        <String>[],
      ]);
    });

    testWidgets('das geheime Ergebnis erscheint erst am Ende', (tester) async {
      const voters = [
        ['@bert:matrix.test'],
        <String>[],
      ];
      final core = twoChats()
        ..messages[team] = [pollMessage(poll(voters: voters, hidden: true))];
      await start(tester, core);
      await tap(tester, 'room-$team');
      expect(find.textContaining('Ergebnis erst am Ende'), findsOneWidget);
      expect(find.byKey(const Key('poll-count-p-0')), findsNothing);
      expect(find.byTooltip('Bert'), findsNothing);
      // Fremde Umfragen kann man nicht beenden.
      expect(find.byKey(const Key('poll-end-p')), findsNothing);

      await core.endPoll(team, r'$p');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('poll-count-p-0')), findsOneWidget);
      expect(find.byTooltip('Bert'), findsOneWidget);
    });
  });

  group('Weiterleiten', () {
    Future<void> open(WidgetTester tester) async {
      await tap(tester, 'room-$team');
      await tester.longPress(find.byKey(const Key('bubble-1')));
      await tester.pumpAndSettle();
      await tap(tester, 'action-forward');
    }

    testWidgets('in mehrere Chats, mit Warnung vor offenen', (tester) async {
      final core = twoChats();
      await start(tester, core);
      await open(tester);
      expect(find.byKey(const Key('forward-!neu:matrix.test')), findsNothing);
      expect(find.textContaining('Nicht verschlüsselt'), findsOneWidget);
      await tap(tester, 'forward-$bert');
      await tap(tester, 'forward-$offen');
      await tap(tester, 'forward-submit');
      expect(core.forwarded, [(r'$1', bert), (r'$1', offen)]);
      expect(find.text('In 2 Chats weitergeleitet'), findsOneWidget);
    });

    testWidgets('suchen, und ein Fehler bleibt sichtbar', (tester) async {
      final core = twoChats()..extrasError = 'Keine Verbindung';
      await start(tester, core);
      await open(tester);
      await enter(tester, 'forward-search', 'ber');
      expect(find.byKey(const Key('forward-$offen')), findsNothing);
      await tap(tester, 'forward-$bert');
      await tap(tester, 'forward-submit');
      expect(find.text('Keine Verbindung'), findsOneWidget);
      core.extrasError = null;
      await tap(tester, 'forward-submit');
      expect(core.forwarded, [(r'$1', bert)]);
    });

    testWidgets('Umfragen lassen sich nicht weiterleiten', (tester) async {
      final core = twoChats()..messages[team] = [pollMessage(poll())];
      await start(tester, core);
      await tap(tester, 'room-$team');
      await tester.tap(
        find.byKey(const Key('bubble-p')),
        buttons: kSecondaryButton,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('action-reply')), findsOneWidget);
      expect(find.byKey(const Key('action-forward')), findsNothing);
    });
  });

  group('Eigene Einstellungen eines Chats', () {
    testWidgets('Favorit, ungelesen und stumm über Rechtsklick', (
      tester,
    ) async {
      final core = twoChats();
      await start(tester, core);
      Future<void> pick(String key) async {
        await tester.tap(
          find.byKey(const Key('room-$bert')),
          buttons: kSecondaryButton,
        );
        await tester.pumpAndSettle();
        // Bei zu zweit gibt es nichts zwischen allem und stumm.
        expect(find.byKey(const Key('notify-mentions')), findsNothing);
        await tap(tester, key);
      }

      await pick('room-favourite');
      expect(find.byKey(const Key('room-favourite-$bert')), findsOneWidget);
      await pick('room-mark-unread');
      expect(find.byKey(const Key('room-unread-$bert')), findsOneWidget);
      await pick('notify-nothing');
      expect(find.byKey(const Key('room-muted-$bert')), findsOneWidget);
      await pick('notify-all');
      expect(find.byKey(const Key('room-muted-$bert')), findsNothing);
      // Das Menü öffnet den Chat nicht.
      expect(find.byKey(input), findsNothing);
    });

    testWidgets('auch im Chat selbst', (tester) async {
      final core = twoChats();
      await start(tester, core);
      await tap(tester, 'room-$team');
      await tap(tester, 'chat-menu');
      await tap(tester, 'notify-mentions');
      expect(core.rooms.first.notify, Notify.mentions);
    });
  });

  group('Entwurf', () {
    testWidgets('bleibt je Chat und geht beim Senden weg', (tester) async {
      final core = twoChats();
      await start(tester, core);
      await tap(tester, 'room-$team');
      await tester.enterText(find.byKey(input), 'Morgen bri');
      await tester.pump();
      // Schon vor Ablauf der Wartezeit gewechselt.
      await tap(tester, 'room-$bert');
      expect(core.drafts, {team: 'Morgen bri'});
      expect(find.text('Morgen bri'), findsNothing);

      core.toldTyping.clear();
      await tap(tester, 'room-$team');
      expect(find.text('Morgen bri'), findsOneWidget);
      expect(core.toldTyping, isEmpty);
      await tap(tester, 'send-button');
      await tester.pump(const Duration(seconds: 1));
      expect(core.messages[team]!.last.body, 'Morgen bri');
      expect(core.drafts, isEmpty);
    });

    testWidgets('Bearbeiten überschreibt ihn nicht', (tester) async {
      final core = twoChats()
        ..messages[team] = [message('1', 'Alt', own: true)];
      await start(tester, core);
      await tap(tester, 'room-$team');
      await tester.enterText(find.byKey(input), 'Mein Entwurf');
      await tester.pump(const Duration(seconds: 1));
      await tester.longPress(find.byKey(const Key('bubble-1')));
      await tester.pumpAndSettle();
      await tap(tester, 'action-edit');
      await tester.enterText(find.byKey(input), 'Alt und neu');
      await tester.pump(const Duration(seconds: 1));
      expect(core.drafts, {team: 'Mein Entwurf'});
    });
  });
}
