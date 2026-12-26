import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/circle/circle.dart';
import 'package:messenger/src/plugins/club/club_plugin.dart';
import 'package:messenger/src/plugins/club/store.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/rounds.dart';
import '../support/shots.dart';

const _plugin = ClubPlugin();

/// Bert leitet den Verein. Mit [leads] tut es auch Anna, das eigene Konto.
FakePluginHost _host({bool leads = false}) =>
    roundHost(
        board: testBoard(
          name: 'Chor Klangwerk',
          members: 3,
          canModerate: leads,
          data: {'v': 1, 'chat': '!chat'},
        ),
      )
      ..chatList = const [
        PluginChat(id: '!chat', name: 'Chor', isGroup: true, members: 3),
      ]
      ..membersIn[boardId] = [
        PluginMember(user: anna, isOwn: true, moderates: leads),
        const PluginMember(user: bert, moderates: true),
        const PluginMember(user: cem),
      ]
      ..cardsIn[boardId] = [
        testCard(teamKind, {'name': 'Tenor'}, key: 't1'),
        testCard(teamKind, {'name': 'Alt'}, key: 't2'),
        testCard(
          selfKind,
          {
            'teams': ['t1'],
          },
          sender: cem,
          key: 'self',
        ),
        testCard(roleKind, {'user': bert.id, 'title': 'Vorsitz'}, key: 'r1'),
        testCard(
          occasionKind,
          Occasion(
            title: 'Chorprobe',
            type: 'training',
            day: soon(),
            minutes: 19 * 60 + 30,
            length: 120,
            repeat: Repeat.weekly,
            place: 'Gemeindehaus',
            asks: true,
          ).toData(),
          key: 'e1',
        ),
        testCard(
          occasionKind,
          Occasion(title: 'Falsch', day: soon(), minutes: 60).toData(),
          sender: cem,
          key: 'e2',
        ),
        testCard(newsKind, {
          'title': 'Neue Noten',
          'text':
              'Für das Sommerkonzert liegen die Noten im Gemeindehaus. Bitte bis '
              'zur nächsten Probe abholen.',
          'asks': true,
        }, key: 'n1'),
        testCard(newsKind, {'title': 'Unbefugt'}, sender: cem, key: 'n2'),
      ];

void main() {
  setUpAll(loadShotFonts);

  testWidgets('Aushang: nur die Aufsicht schreibt, alle bestätigen', (
    tester,
  ) async {
    final host = _host();
    await showPlugin(tester, _plugin, host);
    expect(find.text('Neue Noten'), findsOneWidget);
    expect(find.text('Unbefugt'), findsNothing);
    expect(find.byKey(const Key('news-new')), findsNothing);
    expect(find.text('Chorprobe'), findsWidgets);
    await takeShot(tester, 'verein');
    await tapKey(tester, 'news-n1');
    await tapKey(tester, 'news-ack');
    expect(find.byKey(const Key('news-ack')), findsNothing);
    expect(find.text('Bestätigt'), findsNothing, reason: 'nur die Aufsicht');
    expect(ClubStore.of(host).readers('n1'), {anna.id});
    _plugin.stop(host);
  });

  testWidgets('Mitteilung schreiben und sehen, wer sie kennt', (tester) async {
    final host = _host(leads: true)
      ..addCard(testCard(ackKind, {'to': 'n1'}, sender: cem, key: 'ack-n1'));
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'news-n1');
    expect(find.text('Cem'), findsOneWidget);
    await takeShot(tester, 'verein-mitteilung');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tapKey(tester, 'news-new');
    await typeInto(tester, 'news-title', 'Fest am Samstag');
    await tapKey(tester, 'form-save');
    expect(find.text('Fest am Samstag'), findsOneWidget);
    _plugin.stop(host);
  });

  testWidgets('Termine beantworten', (tester) async {
    final host = _host();
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'calendar',
      size: const Size(390, 1300),
    );
    expect(find.text('Falsch'), findsNothing);
    expect(find.byKey(const Key('event-new')), findsNothing);
    await tester.tap(find.text('Chorprobe').first);
    await tester.pumpAndSettle();
    await tapKey(tester, 'reply-yes');
    await tapKey(tester, 'reply-guest');
    expect(find.text('Dabei (2)'), findsOneWidget);
    expect(find.text('Bert, Cem'), findsOneWidget);
    await takeShot(tester, 'verein-termin');
    _plugin.stop(host);
  });

  testWidgets('Schichten, Abstimmungen, Kasse', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host, section: 'tasks');
    expect(find.byKey(const Key('tools-helpers')), findsOneWidget);
    await takeShot(tester, 'verein-mitmachen');
    await tapKey(tester, 'tasks-open');
    await tapKey(tester, 'tasks-votes');
    await tapKey(tester, 'tasks-open');
    await tapKey(tester, 'tasks-money');
    await tapKey(tester, 'tasks-open');
    expect(host.openedTools, const [
      ('!chat', GroupTool.helpers),
      ('!chat', GroupTool.poll),
      ('!chat', GroupTool.ledger),
    ]);
    _plugin.stop(host);
  });

  testWidgets('Mitglieder: Gruppen, Ämter, Aufsicht', (tester) async {
    final host = _host(leads: true);
    await showPlugin(tester, _plugin, host, section: 'members');
    expect(find.text('Vorsitz · Aufsicht'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(Key('member-${cem.id}')),
        matching: find.text('Tenor'),
      ),
      findsOneWidget,
    );
    await tapKey(tester, 'my-team-t2');
    expect(ClubStore.of(host).teamsOf(anna.id), ['t2']);
    await takeShot(tester, 'verein-mitglieder');
    await tapKey(tester, 'only-team-t1');
    expect(find.byKey(Key('member-${bert.id}')), findsNothing);
    await tapKey(tester, 'only-team-t1');

    // Berts Einträge gehen auf Anna über, sonst gälten sie nicht mehr.
    await tapKey(tester, 'member-menu-${bert.id}');
    await tester.tap(find.text('Aufsicht nehmen'));
    await tester.pumpAndSettle();
    expect(host.moderators.first, (boardId, bert.id, false));
    expect(ClubStore.of(host).newsItem('n1')!.by.id, anna.id);
    _plugin.stop(host);
  });

  test('Termine anderer Gruppen gehen einen nichts an', () async {
    final host = _host()
      ..addCard(
        testCard(
          selfKind,
          {
            'teams': ['t2'],
          },
          sender: anna,
          key: 'self',
        ),
      );
    final store = ClubStore.of(host);
    await settle();
    Occasion of(List<String> groups) =>
        Occasion(title: 'x', day: soon(), groups: groups);
    expect(store.concerns(of([])), isTrue);
    expect(store.concerns(of(['t2'])), isTrue);
    expect(store.concerns(of(['t1'])), isFalse);
    expect(store.concerns(of(['entfernt'])), isTrue);
    _plugin.stop(host);
  });
}
