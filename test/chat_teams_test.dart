import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/chat/mentions.dart';
import 'package:messenger/src/core/messenger_core.dart';

import 'support/fakes.dart';

const team = '!team:matrix.test';
const input = Key('message-input');

FakeCore teamCore({
  List<MessageInfo>? messages,
  List<String> pinned = const [],
}) => FakeCore()
  ..rooms = [room(team, 'Team', direct: false, pinned: pinned)]
  ..members = [
    MemberInfo(userId: anna.userId, name: 'Anna', isOwn: true),
    const MemberInfo(userId: '@bert:matrix.test', name: 'Bert', isOwn: false),
    const MemberInfo(userId: '@cara:matrix.test', name: 'Cara', isOwn: false),
  ]
  ..messages[team] = messages ?? [message('1', 'Moin')];

Future<TestApp> open(
  WidgetTester tester,
  FakeCore core, {
  MemorySettingsStore? settings,
}) async {
  final app = await pumpApp(
    tester,
    core: core,
    secrets: MemorySecretStore(value: savedAnna),
    settings: settings,
  );
  await tester.tap(find.byKey(const Key('room-$team')));
  await tester.pumpAndSettle();
  return app;
}

String typed(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(input)).controller!.text;

Future<void> menu(WidgetTester tester, String id, String action) async {
  await tester.longPress(find.byKey(Key('bubble-$id')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(action)));
  await tester.pumpAndSettle();
}

/// Texte der Hinweise, die beim Überfahren erscheinen.
List<String?> tooltips(WidgetTester tester) => tester
    .widgetList<Tooltip>(find.byType(Tooltip))
    .map((t) => t.message)
    .toList();

void main() {
  group('Erwähnen', () {
    testWidgets('Vorschlag mit Tastatur übernehmen und senden', (tester) async {
      final core = teamCore();
      await open(tester, core);
      await tester.enterText(find.byKey(input), 'Hallo @');
      await tester.pump();
      expect(
        find.byKey(const Key('mention-@bert:matrix.test')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('mention-@room')), findsOneWidget);
      expect(find.byKey(Key('mention-${anna.userId}')), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(typed(tester), 'Hallo @Cara ');
      expect(find.byKey(const Key('mention-list')), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(core.messages[team]!.last.body, 'Hallo @Cara');
      expect(core.mentioned, contains('Cara=@cara:matrix.test'));
    });

    testWidgets('Escape schließt die Vorschläge, Enter sendet dann', (
      tester,
    ) async {
      final core = teamCore();
      await open(tester, core);
      await tester.enterText(find.byKey(input), '@be');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('mention-list')), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(core.messages[team]!.last.body, '@be');
    });

    testWidgets('Antippen wählt, und eine Erwähnung fällt auf', (tester) async {
      final core = teamCore(
        messages: [
          message(
            '1',
            '@Anna komm',
            formatted: '<a href="https://matrix.to/#/@anna:matrix.test">@Anna</a> komm',
            mentionsMe: true,
          ),
        ],
      );
      await open(tester, core);
      expect(find.byKey(const Key('mentioned-1')), findsOneWidget);
      expect(find.text('@Anna komm'), findsOneWidget);
      await tester.enterText(find.byKey(input), '@al');
      await tester.pump();
      await tester.tap(find.byKey(const Key('mention-@room')));
      await tester.pumpAndSettle();
      expect(typed(tester), '@${everyone.name} ');
    });
  });

  group('Formatieren', () {
    testWidgets('Knöpfe und Kurzbefehle setzen Zeichen', (tester) async {
      await open(tester, teamCore());
      expect(find.byKey(const Key('format-bold')), findsNothing);
      await tester.tap(find.byKey(const Key('format-button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(input), 'wichtig');
      final field = tester.widget<TextField>(find.byKey(input)).controller!;
      field.selection = const TextSelection(baseOffset: 0, extentOffset: 7);
      await tester.tap(find.byKey(const Key('format-bold')));
      await tester.pumpAndSettle();
      expect(typed(tester), '**wichtig**');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pump();
      expect(typed(tester), 'wichtig');
    });

    testWidgets('eine formatierte Nachricht zeigt keine Zeichen', (
      tester,
    ) async {
      await open(
        tester,
        teamCore(
          messages: [
            message(
              '1',
              '**Plan**\n- eins\n```\nx\n```',
              formatted:
                  '<strong>Plan</strong><ul><li>eins</li></ul>'
                  '<pre><code>x\n</code></pre>',
            ),
          ],
        ),
      );
      expect(find.text('Plan'), findsOneWidget);
      expect(find.text('eins'), findsOneWidget);
      expect(find.byKey(const Key('code-block')), findsOneWidget);
      expect(find.textContaining('**'), findsNothing);

      await menu(tester, '1', 'action-reply');
      expect(find.text('Plan • eins x'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Gelesen und schreibt gerade', () {
    testWidgets('zeigt, wer bis hierher gelesen hat', (tester) async {
      await open(
        tester,
        teamCore(
          messages: [
            message(
              '1',
              'Moin',
              own: true,
              readBy: ['@bert:matrix.test', '@cara:matrix.test'],
            ),
          ],
        ),
      );
      expect(find.byKey(const Key('read-1')), findsOneWidget);
      expect(tooltips(tester), contains('Gelesen von Bert und Cara'));
    });

    testWidgets('sagt, wer schreibt', (tester) async {
      final core = teamCore();
      await open(tester, core);
      expect(find.byKey(const Key('typing')), findsNothing);
      core.typing.add(['@bert:matrix.test']);
      await tester.pumpAndSettle();
      expect(find.text('Bert schreibt …'), findsOneWidget);
      core.typing.add(['@bert:matrix.test', '@cara:matrix.test']);
      await tester.pumpAndSettle();
      expect(find.text('Bert und Cara schreiben …'), findsOneWidget);
      core.typing.add([]);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('typing')), findsNothing);
    });

    testWidgets('meldet das eigene Schreiben und dessen Ende', (tester) async {
      final core = teamCore();
      await open(tester, core);
      expect(core.toldRead, isTrue);
      await tester.enterText(find.byKey(input), 'Hal');
      await tester.enterText(find.byKey(input), 'Hallo');
      await tester.tap(find.byKey(const Key('send-button')));
      await tester.pumpAndSettle();
      expect(core.toldTyping, [true, true, false]);
    });

    testWidgets('beides lässt sich abschalten', (tester) async {
      final core = teamCore();
      await open(
        tester,
        core,
        settings: MemorySettingsStore(
          '{"readReceipts":false,"typingNotices":false}',
        ),
      );
      await tester.enterText(find.byKey(input), 'Hallo');
      await tester.pump();
      expect(core.markedRead, contains(team));
      expect(core.toldRead, isFalse);
      expect(core.toldTyping, isEmpty);
    });

    testWidgets('im Hintergrund gilt nichts als gelesen', (tester) async {
      final core = teamCore();
      await open(tester, core);
      core.markedRead.clear();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      core.addMessage(team, message('2', 'Noch da?'));
      await tester.pumpAndSettle();
      expect(core.markedRead, isEmpty);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(core.markedRead, [team]);
    });
  });

  group('Anheften', () {
    testWidgets('anheften, sehen, hinspringen, lösen', (tester) async {
      final core = teamCore(
        messages: [message('1', 'Treffpunkt'), message('2', 'Uhrzeit')],
      );
      await open(tester, core);
      expect(find.byKey(const Key('pinned-bar')), findsNothing);
      await menu(tester, '1', 'action-pin');
      expect(find.text('Bert: Treffpunkt'), findsOneWidget);
      expect(find.byKey(const Key('pin-1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('pinned-bar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('message-focused')), findsOneWidget);

      await menu(tester, '2', 'action-pin');
      expect(find.text('2 angeheftet'), findsOneWidget);
      await tester.tap(find.byKey(const Key('pinned-bar')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key(r'unpin-$1')));
      await tester.pumpAndSettle();
      expect(core.rooms.single.pinned, [r'$2']);
      expect(find.byKey(const Key(r'pinned-$1')), findsNothing);
    });

    testWidgets('ohne Recht erscheint der Grund', (tester) async {
      await open(tester, teamCore()..pinError = 'Nur Moderatoren');
      await menu(tester, '1', 'action-pin');
      expect(find.text('Nur Moderatoren'), findsOneWidget);
    });
  });

  testWidgets('eine Reaktion verrät, von wem sie ist', (tester) async {
    await open(
      tester,
      teamCore(
        messages: [
          message(
            '1',
            'Moin',
            reactions: [
              ReactionInfo(
                key: '👍',
                count: BigInt.two,
                mine: true,
                senders: [anna.userId, '@bert:matrix.test'],
              ),
            ],
          ),
        ],
      ),
    );
    expect(tooltips(tester), contains('Du und Bert'));
  });
}
