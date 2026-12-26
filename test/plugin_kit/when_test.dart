import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';

import '../support/example_plugin.dart';
import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/shots.dart';

const _chat = '!g:matrix.test';
const _proposals = Proposals(ways: {'call': 'Anruf', 'meet': 'Vor Ort'});

PluginCard _slot(
  DateTime start, {
  PluginUser sender = bert,
  String key = 's1',
  int minutesAgo = 10,
  bool edited = false,
  String? id,
}) => testCard(
  id: id,
  Proposals.kind,
  {'start': start.millisecondsSinceEpoch, 'way': 'meet', 'place': 'Café'},
  sender: sender,
  key: key,
  room: _chat,
  edited: edited,
  at: DateTime.now().subtract(Duration(minutes: minutesAgo)),
);

PluginCard _answer(
  bool yes, {
  required PluginUser sender,
  PluginUser owner = bert,
  String key = 's1',
  int minutesAgo = 5,
  bool edited = false,
  String? card,
}) => testCard(
  Proposals.answerKind,
  {'for': key, 'owner': owner.id, 'yes': yes, 'card': ?card},
  id: '\$a-${sender.name}-$minutesAgo',
  sender: sender,
  room: _chat,
  edited: edited,
  at: DateTime.now().subtract(Duration(minutes: minutesAgo)),
);

/// Zeigt alle Karten eines Gesprächs untereinander.
class _Cards extends StatelessWidget {
  const _Cards(this.host);

  final FakePluginHost host;

  @override
  Widget build(BuildContext context) => ChatCards(
    host: host,
    chatId: _chat,
    builder: (context, cards) => ListView(
      children: [for (final card in cards) ?_proposals.card(host, card)],
    ),
  );
}

void main() {
  setUpAll(loadShotFonts);

  test('Uhrzeiten werden verstanden, wie man sie schreibt', () {
    expect(
      [
        for (final t in ['19', '19:30', '7.05', '1930', '19 Uhr']) parseTime(t),
      ],
      [1140, 1170, 425, 1170, 1140],
    );
    for (final odd in ['', '24', '12:60', '1:5', 'abends', '193']) {
      expect(parseTime(odd), isNull, reason: odd);
    }
  });

  test('Tage zählen auch über die Zeitumstellung', () {
    expect(daysBetween(DateTime(2027, 3, 27, 23), DateTime(2027, 3, 29)), 2);
    expect(addDays(DateTime(2027, 3, 27, 19), 1), DateTime(2027, 3, 28, 19));
    final now = DateTime(2026, 12, 24, 12);
    expect(showWhen(DateTime(2026, 12, 25, 9), now), 'morgen, 9:00');
    expect(showWhen(DateTime(2027, 1, 2, 9), now), 'Sa 2.1.2027, 9:00');
  });

  group('Terminvorschlag', () {
    final start = DateTime.now().add(const Duration(days: 2));

    test('zusagen kann nur der andere, absagen beide', () {
      final proposal = Proposal.of(_slot(start))!;
      ProposalState state(List<PluginCard> cards) => proposal.state(cards);
      expect(state([]), ProposalState.open);
      expect(state([_answer(true, sender: bert)]), ProposalState.open);
      final yes = _answer(true, sender: anna);
      expect(state([yes]), ProposalState.accepted);
      final no = _answer(false, sender: bert, minutesAgo: 1);
      expect(state([yes, no]), ProposalState.declined);
      // Eine Antwort auf den gleichnamigen Vorschlag eines anderen zählt nicht.
      expect(
        state([_answer(true, sender: anna, owner: anna)]),
        ProposalState.open,
      );
    });

    test('nachträglich Bearbeitetes gilt nicht als zugesagt', () {
      final yes = _answer(true, sender: anna);
      final changed = _slot(start, edited: true);
      expect(Proposal.of(changed)!.state([yes]), ProposalState.open);
      expect(_proposals.next([changed, yes], DateTime.now()), isNull);
      ProposalState state(PluginCard answer) =>
          Proposal.of(_slot(start))!.state([answer]);
      expect(
        state(_answer(true, sender: anna, edited: true)),
        ProposalState.open,
      );
      expect(
        state(_answer(false, sender: anna, edited: true)),
        ProposalState.declined,
      );
    });

    test('eine Zusage gilt nicht für eine neue Karte mit alter Kennung', () {
      final now = DateTime.now();
      final first = _slot(start);
      final second = _slot(
        start.add(const Duration(hours: 5)),
        id: r'$zwei',
        minutesAgo: 1,
      );
      for (final yes in [
        _answer(true, sender: anna, card: first.id),
        // So antworten ältere Fassungen.
        _answer(true, sender: anna),
      ]) {
        expect(_proposals.next([first, yes], now), isNotNull);
        expect(_proposals.next([first, yes, second], now), isNull);
        // Auch wenn die erste Karte entfernt wurde.
        expect(_proposals.next([yes, second], now), isNull);
      }
      final again = _answer(true, sender: anna, card: second.id, minutesAgo: 0);
      expect(_proposals.next([first, second, again], now)!.card.id, second.id);
      // Absagen gilt weiterhin immer.
      expect(
        Proposal.of(second)!.state([
          first,
          second,
          again,
          _answer(false, sender: bert, minutesAgo: 0),
        ]),
        ProposalState.declined,
      );
    });

    testWidgets('ein geänderter Vorschlag lässt sich nicht zusagen', (
      tester,
    ) async {
      final host = FakePluginHost(me: anna);
      host.cardsIn[_chat] = [_slot(start, edited: true)];
      await showPlugin(tester, ExamplePlugin(), host, body: _Cards(host));
      expect(find.byKey(const Key('slot-yes-s1')), findsNothing);
      expect(find.textContaining('Nachträglich geändert'), findsOneWidget);
    });

    test('der nächste Termin ist der jüngste zugesagte', () {
      final now = DateTime.now();
      final old = _slot(start);
      final yes = _answer(true, sender: anna);
      expect(_proposals.next([old, yes], now)!.key, 's1');
      final newer = _slot(start, sender: anna, key: 's2', minutesAgo: 1);
      expect(_proposals.next([old, yes, newer], now), isNull);
      final past = _slot(now.subtract(const Duration(days: 1)));
      expect(_proposals.next([past, yes], now), isNull);
    });

    testWidgets('senden und beantworten', (tester) async {
      final host = FakePluginHost(me: anna);
      host.cardsIn[_chat] = [_slot(start)];
      await showPlugin(tester, ExamplePlugin(), host, body: _Cards(host));
      expect(find.textContaining('Vor Ort · Café'), findsOneWidget);
      await tapKey(tester, 'slot-yes-s1');
      expect(find.text('Zugesagt'), findsOneWidget);
      expect(find.text('Du hast zugesagt'), findsOneWidget);
      await takeShot(tester, 'terminvorschlag');
    });

    testWidgets('mit einem Gegenvorschlag beantworten', (tester) async {
      final host = FakePluginHost(me: anna);
      host.cardsIn[_chat] = [_slot(start)];
      await showPlugin(tester, ExamplePlugin(), host, body: _Cards(host));
      await tapKey(tester, 'slot-other-s1');
      await tapKey(tester, 'slot-time');
      await tester.enterText(find.byKey(const Key('time-text')), '1945');
      await tester.pump();
      await tapKey(tester, 'time-ok');
      await tapKey(tester, 'slot-way-call');
      await takeShot(tester, 'terminvorschlag-blatt');
      await tapKey(tester, 'slot-send');
      final sent = Proposal.of(host.cardsIn[_chat]!.last)!;
      expect((sent.start.hour, sent.start.minute), (19, 45));
      expect(sent.way, 'call');
    });
  });

  testWidgets('Tag aus dem Monat wählen', (tester) async {
    DateTime? picked;
    final now = DateTime(2026, 12, 24, 12);
    await showPlugin(
      tester,
      ExamplePlugin(),
      FakePluginHost(),
      body: Builder(
        builder: (context) => TextButton(
          key: const Key('open'),
          onPressed: () async =>
              picked = await pickDay(context, now: now, first: now),
          child: const Text('x'),
        ),
      ),
    );
    await tapKey(tester, 'open');
    await tapKey(tester, 'day-2026-12-23');
    expect(find.byKey(const Key('month-name')), findsOneWidget);
    await tapKey(tester, 'month-next');
    expect(find.text('Januar 2027'), findsOneWidget);
    await takeShot(tester, 'tag-waehlen');
    await tapKey(tester, 'day-2027-1-31');
    expect(picked, DateTime(2027, 1, 31));
  });
}
