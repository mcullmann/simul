import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/rounds/rounds.dart';
import 'package:messenger/src/plugins/meetups/area.dart';
import 'package:messenger/src/plugins/meetups/meetups_plugin.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/rounds.dart';

const area = MeetupArea();
RoundStore open(FakePluginHost h) => area.storeOf(h);
PluginCard mine(Round r) => roundCardOf(r, sender: anna, key: 'mine');

void main() {
  test('A fremde Gruppe bekommt den Treffpunkt nicht', () async {
    final h = roundHost()
      ..stored['rounds.own'] = '{"mine":{"spot":"GEHEIM 5","note":""}}'
      ..stored['rounds.asked'] =
          '{"@bert:matrix.test r1":{"state":"sent","at":1,"title":"x"}}'
      ..cardsIn[boardId] = [
        roundCardOf(testRound()),
        mine(testRound(title: 'Meins')),
      ]
      ..chatList = [
        const PluginChat(
          id: '!falle:x',
          name: 'x',
          peer: '@bert:matrix.test',
          about: {'about': 'mine', 'owner': '@anna:matrix.test'},
          isGroup: true,
          isRequest: true,
        ),
      ]
      ..signalList = [
        testSignal('ask', {'round': 'mine'}, from: cem),
      ];
    final s = open(h);
    await settle();
    await s.accept(s.requests.single);
    await settle();
    expect(
      '${h.cardsIn['!falle:x']?.map((c) => c.data)}',
      isNot(contains('GEHEIM')),
    );
  });
  test('B Absage erreicht Anfragende', () async {
    final h = roundHost()
      ..cardsIn[boardId] = [mine(testRound())]
      ..signalList = [
        testSignal('ask', {'round': 'mine'}),
      ];
    final s = open(h);
    await settle();
    await s.cancel(s.mine.single, text: 'x');
    await settle();
    expect(h.sentSignals.map((x) => x.$2), contains('no'));
  });
  testWidgets('C geschlossen, aber bevorstehend, steht unter Du bist dabei', (
    t,
  ) async {
    final h = roundHost()
      ..cardsIn[boardId] = [roundCardOf(testRound().copyWith(closed: true))]
      ..chatList = [
        const PluginChat(
          id: '!g:x',
          name: 'Zusammen kochen',
          isGroup: true,
          about: {'about': 'r1', 'owner': '@bert:matrix.test'},
        ),
      ];
    const p = MeetupsPlugin();
    await t.pumpWidget(pluginApp(p, h, section: 'mine'));
    await t.pumpAndSettle();
    final past = find.text('Frühere und feste Gruppen').evaluate().length;
    p.stop(h);
    await t.pumpWidget(pluginApp(p, roundHost()));
    expect(past, 0);
  });
  for (final (name, closed, members) in [
    ('D Ausgeschlossene kommen nicht von selbst zurück', false, true),
    ('E Geschlossen heißt geschlossen, auch für Eingeladene', true, false),
  ]) {
    test(name, () async {
      final h = roundHost()
        ..stored['rounds.own'] =
            '{"mine":{"spot":"GEHEIM 5","invited":["@bert:matrix.test"]${members ? ',"seats":{"@bert:matrix.test":1}' : ''}}}'
        ..cardsIn[boardId] = [mine(testRound().copyWith(closed: closed))]
        ..chatList = [
          if (members)
            const PluginChat(
              id: '!g:x',
              name: 'x',
              isGroup: true,
              about: {'about': 'mine', 'owner': '@anna:matrix.test'},
            ),
        ]
        ..signalList = [
          testSignal('ask', {'round': 'mine'}),
        ];
      open(h);
      await settle();
      expect(h.invited, isEmpty);
    });
  }
  test('F Entfernen sagt Anfragenden und Gruppe Bescheid', () async {
    final h = roundHost()
      ..cardsIn[boardId] = [mine(testRound())]
      ..chatList = [
        const PluginChat(
          id: '!g:x',
          name: 'x',
          isGroup: true,
          about: {'about': 'mine', 'owner': '@anna:matrix.test'},
        ),
      ]
      ..signalList = [
        testSignal('ask', {'round': 'mine'}),
      ];
    final s = open(h);
    await settle();
    await h.remove(boardId, s.mine.single.card.id); // wie CardMenu._remove
    await settle();
    expect(h.sentSignals, isNotEmpty);
    expect(h.cardsIn['!g:x'], isNotNull);
  });
  test('G wer nicht (mehr) auf der Tafel ist, kann nicht anfragen', () async {
    final h = roundHost()
      ..membersIn[boardId] = const [PluginMember(user: anna, isOwn: true)]
      ..cardsIn[boardId] = [mine(testRound())]
      ..signalList = [
        testSignal('ask', {'round': 'mine'}),
      ];
    final s = open(h);
    await settle();
    expect(s.requests, isEmpty);
  });
}
