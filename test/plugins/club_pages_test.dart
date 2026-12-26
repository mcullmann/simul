// Die Seiten des Vereins, auch schmal, breit, dunkel und mit großer Schrift.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/circle/circle.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugins/club/club_plugin.dart';
import 'package:messenger/src/plugins/club/desk.dart';
import 'package:messenger/src/plugins/club/desk_pages.dart';
import 'package:messenger/src/plugins/club/home.dart';
import 'package:messenger/src/plugins/club/store.dart';
import 'package:messenger/src/plugins/club/team_page.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/rounds.dart';
import '../support/shots.dart';

const _plugin = ClubPlugin();
const _dora = PluginUser(id: '@dora:matrix.test', name: 'Dora');
const _deskId = '!aufsicht';

final _training = Occasion(
  title: 'Training Jugend',
  type: 'training',
  day: dayOf(soon()),
  minutes: 17 * 60 + 30,
  length: 90,
  repeat: Repeat.weekly,
  place: 'Sportplatz Süd',
  groups: const ['t1'],
  asks: true,
  answerBy: 1440,
  meet: 15,
  places: 2,
  tasks: const ['Trikots waschen', 'Getränke mitbringen'],
  rides: true,
);

/// Anna ist im Verein und hat ein Kind in der Jugend. Cem leitet die Jugend,
/// Bert hat die Aufsicht, mit [leads] auch Anna.
FakePluginHost _host({bool leads = false, bool desk = false}) {
  Map<String, dynamic> kid(String id, String name) => {
    'id': id,
    'name': name,
    'teams': ['t1'],
  };
  PluginCard reply(
    PluginUser user,
    Reply reply,
    int minutes, {
    String who = '',
    List<String> tasks = const [],
    int seats = 0,
    bool ride = false,
  }) => testCard(
    answerKind,
    Answer(
      to: 'e1',
      day: _training.day,
      reply: reply,
      who: who,
      tasks: tasks,
      seats: seats,
      ride: ride,
    ).toData(),
    sender: user,
    key: Answer.keyOf('e1', _training.day, who),
    at: DateTime.now().subtract(Duration(minutes: minutes)),
  );
  final host =
      roundHost(
          board: testBoard(
            name: 'TSV Hameln',
            members: 4,
            canModerate: leads,
            isFounder: leads,
            data: {'v': 1, 'chat': '!chat'},
          ),
        )
        ..chatList = const [
          PluginChat(id: '!chat', name: 'TSV', isGroup: true, members: 4),
        ]
        ..membersIn[boardId] = [
          PluginMember(user: anna, isOwn: true, moderates: leads),
          const PluginMember(user: bert, moderates: true),
          const PluginMember(user: cem),
          const PluginMember(user: _dora),
        ]
        ..cardsIn[boardId] = [
          testCard(teamKind, {
            'name': 'Jugend',
            'leads': [cem.id],
          }, key: 't1'),
          testCard(teamKind, {'name': 'Herren'}, key: 't2'),
          testCard(
            selfKind,
            {
              'teams': ['t2'],
              'kids': [kid('k1', 'Mia')],
            },
            sender: anna,
            key: 'self',
          ),
          testCard(
            selfKind,
            {
              'teams': ['t1'],
            },
            sender: cem,
            key: 'self',
          ),
          testCard(
            selfKind,
            {
              'teams': ['t2'],
              'kids': [kid('k1', 'Ole'), kid('k2', 'Ida')],
            },
            sender: _dora,
            key: 'self',
          ),
          testCard(
            selfKind,
            {
              'teams': ['t2'],
            },
            sender: bert,
            key: 'self',
          ),
          testCard(occasionKind, _training.toData(), key: 'e1'),
          testCard(
            occasionKind,
            Occasion(
              title: 'Sommerfest',
              type: 'party',
              day: addDays(_training.day, 3),
              minutes: 15 * 60,
              length: 300,
              place: 'Vereinsheim',
              asks: true,
            ).toData(),
            key: 'e2',
          ),
          reply(cem, Reply.yes, 9, tasks: ['Trikots waschen'], seats: 3),
          reply(_dora, Reply.yes, 7, who: 'k1', ride: true),
          testCard(newsKind, {
            'title': 'Neue Hallenzeiten ab Januar',
            'text':
                'Ab dem 11. Januar trainieren wir dienstags und donnerstags in '
                'der Halle Nord. Der Eingang ist auf der Rückseite.',
            'asks': true,
            'pinned': true,
          }, key: 'n1'),
          testCard(
            newsKind,
            {
              'title': 'Fotos vom Turnier',
              'text': 'Danke an alle, die geholfen haben.',
              'groups': ['t1'],
            },
            sender: cem,
            key: 't1.n2',
            images: const [
              PluginImage('b1', width: 4, height: 3),
              PluginImage('b2', width: 4, height: 3),
            ],
          ),
        ];
  if (!desk) return host;
  final today = dayOf(DateTime.now());
  host
    ..joined.add(
      testBoard(
        id: _deskId,
        name: 'Aufsicht',
        kind: DeskStore.boardKind,
        canModerate: true,
      ),
    )
    ..membersIn[_deskId] = [
      const PluginMember(user: anna, isOwn: true, moderates: true),
      const PluginMember(user: bert, moderates: true),
    ]
    ..cardsIn[_deskId] = [
      for (var i = 1; i < 5; i++)
        testCard(
          presentKind,
          Attendance(
            to: 'e$i',
            day: addDays(today, -7 * i),
            title: 'Training Jugend',
            groups: const ['t1'],
            here: {cem.id, if (i.isOdd) '${_dora.id} k1'},
            all: {cem.id, '${_dora.id} k1', '${anna.id} k1'},
          ).toData(),
          room: _deskId,
          key: 'p$i',
        ),
      testCard(
        dueKind,
        Due(
          title: 'Mitgliedsbeitrag 2027',
          cents: 6000,
          until: addDays(today, 40),
        ).toData(),
        room: _deskId,
        key: 'd1',
      ),
      testCard(
        paidKind,
        {'due': 'd1', 'who': cem.id, 'state': 'paid', 'day': dayCode(today)},
        room: _deskId,
        key: 'x1',
      ),
    ]
    ..cardsIn[boardId]!.add(
      testCard(deskKind, {'board': _deskId}, key: 'desk'),
    );
  return host;
}

final _eventKey = 'event-e1-${dayCode(_training.day)}';

void main() {
  setUpAll(loadShotFonts);

  testWidgets('Antworten für ein Kind, mit einem Tipp vom Aushang', (
    tester,
  ) async {
    final host = _host();
    final store = ClubStore.of(host);
    await showPlugin(tester, _plugin, host, size: const Size(390, 1400));
    expect(find.text('Ist Mia dabei?'), findsOneWidget);
    await tapKey(tester, 'quick-yes-e1-${dayCode(_training.day)}');
    expect(store.myAnswer('e1', _training.day, 'k1')!.value.reply, Reply.yes);
    // Zwei Plätze sind schon weg.
    final item = store.occasion('e1')!;
    expect(store.waitingAt(Happening(item, _training.day), '${anna.id} k1'), 1);
    _plugin.stop(host);
  });

  testWidgets('Terminseite: Warteliste, Aufgaben, Fahrten', (tester) async {
    final host = _host();
    final store = ClubStore.of(host);
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'calendar',
      size: const Size(390, 2400),
    );
    await tapKey(tester, _eventKey);
    expect(find.text('Dabei (2 von 2)'), findsOneWidget);
    expect(find.byKey(const Key('reply-nudge')), findsNothing);
    await tapKey(tester, 'reply-yes-k1');
    expect(find.textContaining('Mia steht auf der Warteliste'), findsOneWidget);
    expect(find.text('1. Mia (Anna)'), findsOneWidget);
    await tapKey(tester, 'task-1');
    Answer mine() => store.myAnswer('e1', _training.day, 'k1')!.value;
    expect(mine().tasks, ['Getränke mitbringen']);
    await tapKey(tester, 'task-1');
    expect(mine().tasks, isEmpty);
    expect(find.text('Es ist für alle Platz.'), findsOneWidget);
    await tapKey(tester, 'ride-need');
    expect(mine().ride, isTrue);
    await tapKey(tester, 'ride-2');
    expect((mine().ride, mine().seats), (false, 2));
    _plugin.stop(host);
  });

  testWidgets('Säumige erinnern geht einmal am Tag', (tester) async {
    final host = _host(leads: true);
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'calendar',
      size: const Size(390, 2400),
    );
    await tapKey(tester, _eventKey);
    await tapKey(tester, 'reply-nudge');
    expect(find.byKey(const Key('reply-nudge')), findsNothing);
    final cards = host.cardsIn[boardId]!.where((c) => c.kind == nudgeKind);
    expect(cards, hasLength(1));
    expect('${cards.single.data}', isNot(contains('Dora')));
    _plugin.stop(host);
  });

  testWidgets('Termin mit Frist, Plätzen, Treffen und Aufgaben anlegen', (
    tester,
  ) async {
    final host = _host(leads: true);
    final store = ClubStore.of(host);
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'calendar',
      size: const Size(390, 3200),
    );
    await tapKey(tester, 'event-new');
    await typeInto(tester, 'event-title', 'Hallenturnier');
    await tapKey(tester, 'event-all-day');
    await tapKey(tester, 'answer-by-2880');
    await typeInto(tester, 'event-places', '12');
    await typeInto(tester, 'event-tasks', 'Kuchen\n\nKasse\nKuchen');
    await tapKey(tester, 'event-rides');
    await tapKey(tester, 'event-group-t2');
    await tapKey(tester, 'form-save');
    final made = store.occasions.firstWhere(
      (o) => o.value.title == 'Hallenturnier',
    );
    expect(made.key, startsWith('t2.'));
    expect(made.value.answerBy, 2880);
    expect(made.value.places, 12);
    expect(made.value.tasks, ['Kuchen', 'Kasse']);
    expect(made.value.rides, isTrue);
    _plugin.stop(host);
  });

  testWidgets('Gruppenleitung schreibt nur für ihre Gruppe', (tester) async {
    final host = _host();
    host.cardsIn[boardId]!.add(
      testCard(teamKind, {
        'name': 'Damen',
        'leads': [anna.id],
      }, key: 't3'),
    );
    final store = ClubStore.of(host);
    await showPlugin(tester, _plugin, host, size: const Size(390, 1800));
    await tapKey(tester, 'news-new');
    expect(find.byKey(const Key('news-group-t3')), findsOneWidget);
    expect(find.byKey(const Key('news-group-t1')), findsNothing);
    await typeInto(tester, 'news-title', 'Trikots sind da');
    await tapKey(tester, 'news-group-t3');
    await tapKey(tester, 'form-save');
    expect(find.text('Wähle eine Gruppe.'), findsWidgets);
    await tapKey(tester, 'news-group-t3');
    await tapKey(tester, 'form-save');
    final made = store.news.firstWhere(
      (n) => n.value.title == 'Trikots sind da',
    );
    expect(made.value.groups, ['t3']);
    expect(made.key, startsWith('t3.'));
    _plugin.stop(host);
  });

  testWidgets('Mitteilung mit Bildern, angeheftet, mit Antwort im Gespräch', (
    tester,
  ) async {
    final host = _host(leads: true);
    final store = ClubStore.of(host);
    await showPlugin(tester, _plugin, host, size: const Size(390, 1800));
    expect(find.byKey(const Key('news-t1.n2')), findsOneWidget);
    await tapKey(tester, 'news-t1.n2');
    expect(find.byKey(const Key('news-image-1')), findsOneWidget);
    await tapKey(tester, 'news-chat');
    expect(host.openedChats, ['!chat']);
    await tapKey(tester, 'news-menu');
    await tester.tap(find.text('Bearbeiten'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'news-image-gone-0');
    await tapKey(tester, 'news-pinned');
    await tapKey(tester, 'news-tells');
    await tapKey(tester, 'form-save');
    final news = store.newsItem('t1.n2')!.value;
    expect(news.images, hasLength(1));
    expect((news.pinned, news.edition), (true, 2));
    _plugin.stop(host);
  });

  testWidgets('Kind eintragen', (tester) async {
    final host = _host();
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'members',
      size: const Size(390, 1800),
    );
    expect(find.byKey(const Key('desk')), findsNothing);
    await tapKey(tester, 'kid-new');
    await typeInto(tester, 'kid-name', 'Tom');
    await tapKey(tester, 'kid-team-t2');
    await tapKey(tester, 'form-save');
    final kids = ClubStore.of(host).kidsOf(anna.id);
    expect(kids.map((k) => k.name), ['Mia', 'Tom']);
    expect(kids.last.teams, ['t2']);
    _plugin.stop(host);
  });

  testWidgets('Gruppe verwalten', (tester) async {
    final host = _host(leads: true);
    final store = ClubStore.of(host);
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'members',
      size: const Size(390, 1800),
    );
    expect(find.text('Leitung: Cem'), findsOneWidget);
    await tapKey(tester, 'team-t2');
    await tapKey(tester, 'team-lead-${bert.id}');
    expect(store.team('t2')!.leads, [bert.id]);
    await tapKey(tester, 'team-member-${cem.id}');
    expect(store.teamsOf(cem.id), ['t1', 't2']);
    await tapKey(tester, 'team-menu');
    await tapKey(tester, 'team-drop');
    await tester.tap(find.text('Entfernen').last);
    await tester.pumpAndSettle();
    expect(store.teams.keys, ['t1']);
    _plugin.stop(host);
  });

  testWidgets('Übertragen fragt, bevor Abgelehntes verschwindet', (
    tester,
  ) async {
    final host = _host(leads: true)
      ..addCard(
        testCard(
          newsKind,
          {'title': 'Untergeschoben'},
          id: 'u',
          sender: _dora,
          key: 'u',
        ),
      );
    final store = ClubStore.of(host);
    bool there() => host.cardsIn[boardId]!.any((c) => c.id == 'u');
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'members',
      size: const Size(390, 1800),
    );
    await tapKey(tester, 'team-t2');
    await tapKey(tester, 'team-lead-${_dora.id}');
    expect(find.text('Ein Eintrag von Dora wird entfernt'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(there(), isTrue);
    expect(store.team('t2')!.leads, isEmpty);
    await tapKey(tester, 'team-lead-${_dora.id}');
    await tester.tap(find.text('Entfernen und übertragen'));
    await tester.pumpAndSettle();
    expect((there(), store.team('t2')!.leads.single), (false, _dora.id));
    _plugin.stop(host);
  });

  testWidgets('Tafel der Aufsicht einrichten', (tester) async {
    final host = _host(leads: true);
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'members',
      size: const Size(390, 1800),
    );
    await tapKey(tester, 'desk');
    await tapKey(tester, 'desk-open');
    expect(find.byKey(const Key('desk-dues')), findsOneWidget);
    await tapKey(tester, 'desk-dues');
    await tapKey(tester, 'due-new');
    await typeInto(tester, 'due-title', 'Turniergebühr');
    await typeInto(tester, 'due-amount', '12,50');
    await tapKey(tester, 'due-group-t1');
    await tapKey(tester, 'form-save');
    expect(find.text('12,50 €'), findsOneWidget);
    expect(find.textContaining('4 offen'), findsOneWidget);
    await tester.tap(find.text('Turniergebühr'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'paid-${cem.id}');
    expect(find.text('37,50 €'), findsOneWidget);
    await tapKey(tester, 'paid-menu-${cem.id}');
    await tapKey(tester, 'paid-free-${cem.id}');
    expect(find.text('Befreit'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('3 offen'), findsOneWidget);
    _plugin.stop(host);
  });

  testWidgets('Anwesenheit am Termin erfassen', (tester) async {
    final host = _host(leads: true, desk: true);
    final today = dayOf(DateTime.now());
    host.cardsIn[boardId]!.add(
      testCard(
        occasionKind,
        Occasion(
          title: 'Spieltag',
          day: today,
          asks: true,
          groups: const ['t1'],
        ).toData(),
        key: 'h',
      ),
    );
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'calendar',
      size: const Size(390, 2400),
    );
    await tester.tap(find.text('Spieltag').last);
    await tester.pumpAndSettle();
    await tapKey(tester, 'presence');
    await tapKey(tester, 'here-${_dora.id} k2');
    await tapKey(tester, 'form-save');
    expect(find.text('Anwesend: 1 von 4'), findsOneWidget);
    final other = host.cardsIn[boardId]!.where((c) => c.kind == presentKind);
    expect(other, isEmpty, reason: 'nichts davon auf der Vereinstafel');
    _plugin.stop(host);
  });

  // Alle Seiten in jeder Größe. Ein Überlauf lässt den Test scheitern.
  for (final (name, size, dark, scale) in const [
    ('schmal', Size(390, 844), false, 1.0),
    ('dunkel', Size(390, 844), true, 1.0),
    ('breit', Size(1200, 800), false, 1.0),
    ('breit-dunkel', Size(1200, 800), true, 1.0),
    ('gross', Size(390, 844), false, 2.0),
    ('eng', Size(340, 700), false, 1.0),
  ]) {
    testWidgets('Alle Seiten: $name', (tester) async {
      Future<void> show(
        String page, {
        String? section,
        Widget Function(FakePluginHost host)? body,
        Future<void> Function()? then,
        bool leads = false,
      }) async {
        final host = _host(leads: leads, desk: leads);
        await showPlugin(
          tester,
          _plugin,
          host,
          section: section,
          body: body?.call(host),
          size: size,
          brightness: dark ? Brightness.dark : Brightness.light,
          textScale: scale,
        );
        await then?.call();
        await takeShot(tester, 'verein-$page-$name');
        await tester.pumpWidget(const SizedBox());
        _plugin.stop(host);
      }

      final day = _training.day;
      await show('aushang');
      await show('termine', section: 'calendar');
      await show('mitglieder', section: 'members', leads: true);
      await show(
        'termin',
        body: (host) => OccasionPage(
          store: ClubStore.of(host),
          words: clubCalendar,
          eventKey: 'e1',
          day: day,
        ),
      );
      await show(
        'termin-unten',
        leads: true,
        body: (host) => OccasionPage(
          store: ClubStore.of(host),
          words: clubCalendar,
          eventKey: 'e1',
          day: day,
        ),
        then: () async {
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -5000),
          );
          await tester.pumpAndSettle();
        },
      );
      await show(
        'termin-anlegen',
        leads: true,
        body: (host) =>
            EditOccasion(store: ClubStore.of(host), words: clubCalendar),
        then: () async {
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -900),
          );
          await tester.pumpAndSettle();
        },
      );
      await show(
        'mitteilung',
        leads: true,
        body: (host) => NewsPage(store: ClubStore.of(host), id: 't1.n2'),
      );
      await show(
        'mitteilung-schreiben',
        leads: true,
        body: (host) => EditNews(store: ClubStore.of(host)),
      );
      await show(
        'gruppe',
        leads: true,
        body: (host) => TeamPage(store: ClubStore.of(host), id: 't1'),
      );
      await show('kind', body: (host) => KidPage(store: ClubStore.of(host)));
      await show(
        'anwesenheit',
        leads: true,
        body: (host) => DeskPage(store: DeskStore.of(host)),
      );
      await show(
        'beitraege',
        leads: true,
        body: (host) => DeskPage(store: DeskStore.of(host)),
        then: () => tapKey(tester, 'desk-dues'),
      );
      await show(
        'beitrag',
        leads: true,
        body: (host) => DuePage(store: DeskStore.of(host), id: 'd1'),
      );
    });
  }
}
