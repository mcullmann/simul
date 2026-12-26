import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';

import 'support/fakes.dart';

const verein = '!verein:matrix.test';

Future<void> tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<FakeCore> open(
  WidgetTester tester, [
  List<MessageInfo> messages = const [],
]) async {
  final core = FakeCore()
    ..rooms = [room(verein, 'Verein', direct: false)]
    ..messages[verein] = [...messages];
  await pumpApp(
    tester,
    core: core,
    secrets: MemorySecretStore(value: savedAnna),
  );
  await tap(tester, 'room-$verein');
  return core;
}

void main() {
  testWidgets('eine Helferliste entsteht und nimmt Einträge an', (
    tester,
  ) async {
    final core = await open(tester, [message('1', 'Moin')]);
    await tap(tester, 'attach-button');
    await tap(tester, 'attach-helpers');

    await tap(tester, 'helpers-submit');
    expect(find.text('Der Anlass fehlt'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('helpers-title')), 'Fest');
    await tap(tester, 'helpers-submit');
    expect(find.text('Es braucht mindestens eine Aufgabe'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('helpers-task-0')), 'Grill');
    await tester.enterText(find.byKey(const Key('helpers-wanted-0')), '0');
    await tap(tester, 'helpers-submit');
    expect(find.textContaining('mindestens eine Person'), findsOneWidget);
    await tap(tester, 'helpers-wanted-0');
    await tester.enterText(find.byKey(const Key('helpers-wanted-0')), '2');
    await tester.enterText(find.byKey(const Key('helpers-task-1')), 'Kuchen');
    await tester.pump();
    // Ein leeres Feld kommt nach und zählt nicht.
    expect(find.byKey(const Key('helpers-task-2')), findsOneWidget);
    await tap(tester, 'helpers-submit');

    final list = core.messages[verein]!.last.helpers!;
    expect(
      [for (final t in list.tasks) (t.name, t.wanted)],
      [('Grill', 2), ('Kuchen', 1)],
    );
    expect(find.textContaining('0 von 3 Plätzen'), findsOneWidget);

    await tap(tester, 'helper-1-helfer');
    expect(core.messages[verein]!.last.reactions.single.key, '2️⃣');
    expect(find.text('Dabei ✓'), findsOneWidget);
    expect(find.textContaining('1 von 3 Plätzen'), findsOneWidget);
    // Der Eintrag steht in der Karte und nicht noch einmal darunter.
    expect(find.byKey(const Key('reaction-helfer-2️⃣')), findsNothing);

    await tap(tester, 'helper-1-helfer');
    expect(core.messages[verein]!.last.reactions, isEmpty);
  });

  testWidgets('volle Aufgaben sind gesperrt, austragen geht', (tester) async {
    ReactionInfo taken(String key, List<String> who) => ReactionInfo(
      key: key,
      count: BigInt.from(who.length),
      mine: who.contains('@anna:matrix.test'),
      senders: who,
    );
    await open(tester, [
      message(
        '1',
        'Helferliste: Fest',
        kind: MessageKind.helpers,
        helpers: const HelperListInfo(
          title: 'Fest',
          note: 'Samstag',
          tasks: [
            HelperTaskInfo(key: '1️⃣', name: 'Grill', wanted: 1),
            HelperTaskInfo(key: '2️⃣', name: 'Kasse', wanted: 1),
          ],
        ),
        reactions: [
          // Zwei waren gleichzeitig: Alle bleiben sichtbar.
          taken('1️⃣', ['@bert:matrix.test', '@clara:matrix.test']),
          taken('2️⃣', ['@anna:matrix.test']),
          taken('👍', ['@bert:matrix.test']),
        ],
      ),
    ]);
    OutlinedButton button(int i) =>
        tester.widget(find.byKey(Key('helper-$i-1')));
    expect(button(0).onPressed, isNull);
    expect(button(1).onPressed, isNotNull);
    expect(find.text('Voll'), findsOneWidget);
    expect(find.textContaining('alle Plätze besetzt'), findsOneWidget);
    expect(find.textContaining('2 von 1'), findsOneWidget);
    expect(find.byKey(const Key('reaction-1-👍')), findsOneWidget);
  });
}
