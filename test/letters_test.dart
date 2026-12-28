import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/letter/letters.dart';

import 'support/fakes.dart';

const chat = '!bert:matrix.test';
const bertId = '@bert:matrix.test';
final today = DateTime(2027, 1, 2, 15);

BigInt ms(DateTime time) => BigInt.from(time.millisecondsSinceEpoch);

Future<void> tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder.first);
  await tester.pumpAndSettle();
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
}

TogetherInfo card(String kind, String title, DateTime opens, String text) =>
    TogetherInfo(
      kind: kind,
      title: title,
      data: LetterText(text).toJson(),
      opensMs: ms(opens),
    );

/// Die Karte, wie sie versiegelt im Verlauf steht.
MessageInfo sealed(TogetherInfo card, {bool own = false}) => message(
  'brief',
  card.title,
  own: own,
  kind: MessageKind.together,
  together: TogetherInfo(
    kind: card.kind,
    title: card.title,
    opensMs: card.opensMs,
  ),
);

LetterInfo stored(String event, TogetherInfo card, {bool own = false}) =>
    LetterInfo(
      roomId: chat,
      eventId: event,
      sender: own ? '@anna:matrix.test' : bertId,
      isOwn: own,
      sentMs: ms(DateTime(2026, 12, 20)),
      card: card,
    );

void main() {
  late DateTime now;
  setUp(() => now = today);

  Future<TestApp> open(
    WidgetTester tester,
    FakeCore core, {
    MemorySettingsStore? settings,
    bool enter = true,
    int? vanishMs,
  }) async {
    tester.view
      ..physicalSize = const Size(1200, 1100)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    core
      ..rooms = [room(chat, 'Bert', peer: bertId, vanishMs: vanishMs)]
      ..clock = () => now;
    final app = await pumpApp(
      tester,
      core: core,
      secrets: MemorySecretStore(value: savedAnna),
      settings: settings,
      clock: () => now,
    );
    if (enter) await tap(tester, 'room-$chat');
    return app;
  }

  test('fremde Inhalte werden geprüft', () {
    expect(LetterText.parse(null).isEmpty, isTrue);
    expect(LetterText.parse('[]').isEmpty, isTrue);
    final text = LetterText.parse(
      '{"text":7,"pictures":[{"source":"a","width":-1},{"width":3},5]}',
    );
    expect(text.text, '');
    expect(text.pictures.single.source, 'a');
    expect(text.pictures.single.width, isNull);
  });

  test('Abstände zählen Kalendertage', () {
    expect(daysUntil(DateTime(2027, 1, 2, 23), today), 'heute');
    expect(daysUntil(DateTime(2027, 1, 3, 1), today), 'morgen');
    expect(daysUntil(DateTime(2027, 1, 12), today), 'in 10 Tagen');
    expect(daysUntil(DateTime(2027, 7, 2), today), 'in 6 Monaten');
    expect(daysUntil(DateTime(2037, 1, 2), today), 'in 10 Jahren');
  });

  testWidgets('einen Brief schreiben', (tester) async {
    final app = await open(tester, FakeCore());
    await tap(tester, 'attach-button');
    await tap(tester, 'attach-together');
    await tap(tester, 'together-brief');
    await tap(tester, 'letter-send');
    expect(find.byKey(const Key('letter-error')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('letter-text')), 'Lieber Bert');
    await tap(tester, 'letter-when-month');
    await tap(tester, 'letter-hour-18');
    await tap(tester, 'letter-send');

    final (_, sent, fallback) = app.core.started.single;
    expect((sent.kind, sent.title), (letterKind, 'Brief'));
    expect(sent.opensMs, ms(DateTime(2027, 2, 2, 18)));
    expect(LetterText.parse(sent.data).text, 'Lieber Bert');
    // Andere Clients sehen, wann er kommt, aber nicht, was darin steht.
    expect(fallback, contains('2. Februar 2027'));
    expect(fallback, isNot(contains('Lieber')));
  });

  testWidgets('kein Brief, der vor der Ankunft verschwindet', (tester) async {
    final app = await open(
      tester,
      FakeCore(),
      vanishMs: const Duration(days: 7).inMilliseconds,
    );
    await tap(tester, 'attach-button');
    await tap(tester, 'attach-together');
    await tap(tester, 'together-brief');
    await tester.enterText(find.byKey(const Key('letter-text')), 'Hallo');
    await tap(tester, 'letter-when-month');
    await tap(tester, 'letter-send');
    expect(find.textContaining('verschwinden in diesem Chat'), findsOneWidget);
    expect(app.core.started, isEmpty);
    await tap(tester, 'letter-when-tomorrow');
    await tap(tester, 'letter-send');
    expect(app.core.started, hasLength(1));
  });

  testWidgets('ein Monat endet nicht im übernächsten', (tester) async {
    now = DateTime(2027, 1, 31, 9);
    final app = await open(tester, FakeCore());
    await tap(tester, 'attach-button');
    await tap(tester, 'attach-together');
    await tap(tester, 'together-brief');
    await tester.enterText(find.byKey(const Key('letter-text')), 'Hallo');
    await tap(tester, 'letter-when-month');
    await tap(tester, 'letter-send');
    expect(app.core.started.single.$2.opensMs, ms(DateTime(2027, 2, 28, 8)));
  });

  testWidgets('ein Brief ist zu, bis er ankommt', (tester) async {
    final letter = card(
      letterKind,
      'Brief',
      DateTime(2027, 1, 2, 18),
      'Geheim',
    );
    final core = FakeCore()
      ..cardsByEvent[r'$brief'] = letter
      ..messages[chat] = [sealed(letter)];
    await open(tester, core);
    expect(find.textContaining('Kommt an am Samstag'), findsOneWidget);
    expect(find.byKey(const Key('letter-read-brief')), findsNothing);

    now = DateTime(2027, 1, 2, 18, 0, 1);
    await tester.pump(const Duration(hours: 1));
    await tester.pumpAndSettle();
    await tap(tester, 'letter-read-brief');
    expect(find.text('Geheim'), findsOneWidget);
  });

  testWidgets('in eine Zeitkapsel legen alle etwas, offen ist sie später', (
    tester,
  ) async {
    final capsule = card(
      capsuleKind,
      'Silvester',
      DateTime(2027, 1, 2, 18),
      '',
    );
    final core = FakeCore()
      ..clock = (() => now)
      ..cardsByEvent[r'$brief'] = capsule
      ..messages[chat] = [sealed(capsule, own: true)]
      ..addMove(r'$brief', bertId, {'text': 'Von Bert'});
    await open(tester, core);
    expect(find.text('Etwas hineingelegt haben: Bert'), findsOneWidget);
    await tap(tester, 'capsule-add-brief');
    await tester.enterText(find.byKey(const Key('letter-text')), 'Von mir');
    await tap(tester, 'letter-send');
    expect(core.moves[r'$brief'], hasLength(2));
    expect(find.text('Etwas hineingelegt haben: Bert, du'), findsOneWidget);
    expect(find.textContaining('Von mir'), findsNothing);

    now = DateTime(2027, 1, 2, 18, 0, 1);
    await tester.pump(const Duration(hours: 1));
    await tester.pumpAndSettle();
    await tap(tester, 'letter-read-brief');
    expect(find.text('Von Bert'), findsOneWidget);
    expect(find.text('Von mir'), findsOneWidget);
  });

  testWidgets('die Übersicht trennt unterwegs und angekommen', (tester) async {
    final core = FakeCore()
      ..storedLetters = [
        stored('a', card(letterKind, 'Brief', DateTime(2027), 'Schon da')),
        stored(
          'b',
          card(capsuleKind, 'Silvester', DateTime(2028), ''),
          own: true,
        ),
      ];
    final arrived = core.storedLetters.first;
    core.cardsByEvent['a'] = arrived.card;
    await open(tester, core, enter: false);
    await tap(tester, 'main-menu');
    await tap(tester, 'letters-button');
    expect(find.text('Unterwegs'), findsOneWidget);
    expect(find.text('Angekommen'), findsOneWidget);
    await tap(tester, 'letter-a');
    expect(find.text('Schon da'), findsOneWidget);
  });

  testWidgets('meldet nur, was seit dem letzten Mal ankam', (tester) async {
    final settings = MemorySettingsStore(
      '{"lettersUntil":${ms(DateTime(2027, 1, 2, 7))}}',
    );
    final core = FakeCore()
      ..storedLetters = [
        stored('alt', card(letterKind, 'Brief', DateTime(2027), 'x')),
        stored('neu', card(letterKind, 'Brief', DateTime(2027, 1, 2, 8), 'x')),
        stored(
          'bald',
          card(capsuleKind, 'Silvester', DateTime(2027, 1, 2, 16), 'x'),
        ),
      ];
    final app = await open(tester, core, settings: settings, enter: false);
    expect(app.notifier.shown, [(chat, 'Bert', 'Ein Brief ist angekommen')]);
    now = DateTime(2027, 1, 2, 16, 0, 1);
    await tester.pump(const Duration(hours: 1));
    await tester.pumpAndSettle();
    expect(app.notifier.shown.last.$3, 'Die Zeitkapsel „Silvester“ ist offen');
    expect(app.notifier.shown, hasLength(2));
  });
}
