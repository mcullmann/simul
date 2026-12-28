import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/app/theme.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugin/kit/vikunja.dart';
import 'package:messenger/src/plugins/tasks/detail.dart';
import 'package:messenger/src/plugins/tasks/quick.dart';
import 'package:messenger/src/plugins/tasks/remote.dart';
import 'package:messenger/src/plugins/tasks/store.dart';
import 'package:messenger/src/plugins/tasks/task.dart';
import 'package:messenger/src/skin/skin.dart';

import '../support/fake_plugin_host.dart';
import '../support/fake_vikunja.dart';
import '../support/people.dart';
import '../support/slow_text.dart';

/// Fehler, die eine Gegenprüfung fand, und die nicht wiederkommen sollen.
const _service = PluginService(
  id: 's1',
  kind: ServiceKind.vikunja,
  name: 'Zuhause',
  canWrite: true,
);

Future<void> _wait() => Future<void>.delayed(const Duration(milliseconds: 30));

void main() {
  test('B1 Eine angenommene Einladung wird nie zur eigenen Tafel', () async {
    final host = FakePluginHost();
    final store = TaskStore(host);
    addTearDown(store.dispose);
    await _wait();
    await store.add(store.inbox, {F.title: 'Eigenes'});
    await _wait();
    const foreign = PluginBoard(
      id: '!aaa:boese.example',
      name: 'Aufgaben',
      kind: 'own',
      access: BoardAccess.closed,
      invited: true,
    );
    await host.joinBoard(foreign);
    await _wait();
    await store.add(store.inbox, {F.title: 'Geheim'});
    await _wait();
    expect(host.cardsIn[foreign.id] ?? const <PluginCard>[], isEmpty);
  });

  test('B2 Eine vorgehende Uhr überschreibt nichts von anderen', () async {
    var server = DateTime(2026, 12, 28, 10);
    final host = FakePluginHost()..clock = () => server;
    final store = TaskStore(
      host,
      clock: () => server.add(const Duration(minutes: 10)),
    );
    addTearDown(store.dispose);
    await _wait();
    await store.add(store.inbox, {F.title: 'Alt'});
    await _wait();
    final task = store.tasks.single;
    final board = host.joined.single.id;
    server = server.add(const Duration(minutes: 1));
    host.addCard(
      testCard(
        taskKind,
        {
          'f': {
            F.title: [server.millisecondsSinceEpoch, 'Neu'],
          },
        },
        key: task.key,
        sender: bert,
        at: server,
        id: r'$bert',
        room: board,
      ),
    );
    await _wait();
    expect(store.tasks.single.title, 'Neu', reason: 'nur Anzeige');
    server = server.add(const Duration(minutes: 1));
    await store.change(store.tasks.single, {F.note: 'x'});
    await _wait();
    final other = TaskStore(host, clock: () => server);
    addTearDown(other.dispose);
    await _wait();
    expect(other.tasks.single.title, 'Neu', reason: 'für alle verloren');
  });

  group('Vikunja', () {
    late FakeVikunja server;
    late FakePluginHost host;
    late int home;
    final tomorrow = addDays(dayOf(DateTime.now()), 1);

    setUp(() {
      server = FakeVikunja();
      home = server.addProject('Haus');
      host = FakePluginHost()
        ..clock = DateTime.now
        ..answer = server.serve
        ..serviceList = const [_service];
    });

    Future<TaskStore> open() async {
      final store = TaskStore(host);
      addTearDown(store.dispose);
      await _wait();
      await store.refresh();
      await _wait();
      return store;
    }

    test('B3 Rückgängig, während der Haken unterwegs ist', () async {
      final id = server.addTask(home, 'Müll', {
        'due_date': vikunjaTime(vikunjaDue(tomorrow, null)),
        'repeat_after': 86400 * 7,
      });
      final store = await open();
      final gate = Completer<void>();
      host.answer = (request) async {
        final answer = await server.serve(request);
        if (request.method == 'PATCH' && !gate.isCompleted) await gate.future;
        return answer;
      };
      final undo = await store.tick(store.tasks.single);
      await _wait();
      await undo.run();
      gate.complete();
      await _wait();
      await store.refresh();
      final due = DateTime.parse('${server.tasks[id]!['due_date']}').toLocal();
      expect(dayOf(due), tomorrow);
    });

    test('B10 Verlorene Antwort hakt nicht doppelt ab', () async {
      final id = server.addTask(home, 'Tablette', {
        'due_date': vikunjaTime(vikunjaDue(tomorrow, 8 * 60)),
        'repeat_after': 3600 * 36,
      });
      final store = await open();
      server.dropAnswer = true;
      await store.tick(store.tasks.single);
      await _wait();
      await store.refresh();
      final due = DateTime.parse('${server.tasks[id]!['due_date']}').toLocal();
      expect(due, vikunjaDue(tomorrow, 8 * 60).add(const Duration(hours: 36)));
    });

    test('B6 Entzogene Freigabe wirft Ungesendetes nicht still weg', () async {
      final store = await open();
      server.down = const VikunjaFault(VikunjaTrouble.offline, 'Kein Netz');
      final list = store.lists.firstWhere((l) => l.isRemote);
      await store.add(list, {F.title: 'Unterwegs notiert'});
      await _wait();
      host
        ..serviceList = const []
        ..changed();
      await _wait();
      expect(await RemoteTasks.isWaiting(host, 's1', DateTime.now()), isTrue);
    });

    test('B8 Was nicht geladen wurde, wird genannt', () async {
      server.perPage = 1;
      for (var i = 0; i < 61; i++) {
        server.addTask(home, 'Aufgabe $i');
      }
      final store = await open();
      expect(
        store.tasks.length == 61 || store.remotes.single.fault != null,
        isTrue,
        reason: '${store.tasks.length} von 61, ohne Hinweis',
      );
    });

    Future<TaskStore> page(WidgetTester tester) async {
      late TaskStore store;
      await tester.runAsync(() async {
        store = await open();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Skin.klar, Colors.indigo, Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  TaskDetail(store: store, taskId: store.tasks.single.id),
                  const TextField(key: Key('elsewhere')),
                ],
              ),
            ),
          ),
        ),
      );
      return store;
    }

    Future<void> flow(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    testWidgets('B4 Nur hineintippen setzt fremde Änderung nicht zurück', (
      tester,
    ) async {
      final id = server.addTask(home, 'A', {'description': '<p>Alt</p>'});
      final store = await page(tester);
      await tester.tap(find.byKey(const Key('detail-note')));
      await tester.pump();
      server.tasks[id]!['description'] = '<p>Neu von Bert</p>';
      await tester.runAsync(store.refresh);
      await flow(tester);
      await tester.tap(find.byKey(const Key('elsewhere')));
      await flow(tester);
      expect(server.tasks[id]!['description'], '<p>Neu von Bert</p>');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('B5 Lange Notiz wird beim Ändern nicht gekürzt', (
      tester,
    ) async {
      final long = '${'Wort ' * 1000}ENDE';
      final id = server.addTask(home, 'A', {'description': '<p>$long</p>'});
      await page(tester);
      final field = find.byKey(const Key('detail-note'));
      if (!tester.widget<TextField>(field).readOnly) {
        final now = tester.widget<TextField>(field).controller!.text;
        await tester.enterText(field, 'X${now.substring(1)}');
        await tester.pump(const Duration(seconds: 1));
        await flow(tester);
      }
      expect(server.tasks[id]!['description'], contains('ENDE'));
      await tester.pumpWidget(const SizedBox());
    });
  });

  for (final (name, html) in [
    ('offene Links', '<a ' * 20000),
    ('Links ohne Ende', '<a href="x">' * 5000),
    ('Kommentare', '<!--' * 15000),
    ('spitze Klammern', '<' * 60000),
    ('Leerraum', '< ' * 30000),
  ]) {
    test('B7 Fremdes HTML hält Simul nicht an: $name', () {
      expectWithin(const Duration(milliseconds: 200), () {
        htmlToText(html);
        isStyledHtml(html);
      });
    });
  }

  for (final (text, title, day, minutes) in [
    ('Kümmern um 3 Kinder', 'Kümmern um 3 Kinder', null, null),
    ('Bewerben um 2 Stellen', 'Bewerben um 2 Stellen', null, null),
    ('Treffen von 18 bis 20 Uhr', 'Treffen', 28, 18 * 60),
    ('Treffen 18-20 Uhr', 'Treffen', 28, 18 * 60),
    ('Laden bis 12.30 Uhr', 'Laden', 28, 12 * 60 + 30),
    ('Arzt morgen früh', 'Arzt', 29, 8 * 60),
    ('Wäsche heute Abend', 'Wäsche', 28, 19 * 60),
    ('Kino heute Abend um 8', 'Kino', 28, 20 * 60),
    ('Rechnung Ende des Monats', 'Rechnung', 31, null),
    ('Oma anrufen Do 15 Uhr', 'Oma anrufen', 31, 15 * 60),
    ('Oma, Do 31.12.', 'Oma', 31, null),
    ('So geht es nicht', 'So geht es nicht', null, null),
    ('Abend planen', 'Abend planen', null, null),
  ]) {
    test('B9, B13 Eingabe: $text', () {
      final quick = parseQuick(text, now: DateTime(2026, 12, 28, 10));
      expect(
        (quick.title, quick.day?.day, quick.minutes),
        (title, day, minutes),
      );
    });
  }
}
