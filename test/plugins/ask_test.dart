import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugins/ask/ask_plugin.dart';
import 'package:messenger/src/plugins/ask/question.dart';
import 'package:messenger/src/plugins/ask/store.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';

const _plugin = AskPlugin();

Question _question({
  String title = 'Drucker druckt nur leere Seiten',
  Topic topic = Topic.tech,
  Urgency urgency = Urgency.week,
  Set<Way> ways = const {Way.chat},
  PluginPlace? place,
  DateTime? until,
  bool solved = false,
  String solution = '',
}) => Question(
  title: title,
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

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  late FakePluginHost host;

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
      expect(store.solved('fertig').single.value.solution, 'So!');
      expect(store.solved('nichts'), isEmpty);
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
      expect(host.notes.single, contains('Drucker'));
    });

    test('beginnt ein Gespräch, das der Server nicht deuten kann', () async {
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
    });
  });

  testWidgets('Fragen, beantworten lassen und abschließen', (tester) async {
    tester.view
      ..physicalSize = const Size(400, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(pluginApp(_plugin, host));
    await tester.pumpAndSettle();
    expect(find.text('Gerade braucht niemand Hilfe'), findsOneWidget);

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
