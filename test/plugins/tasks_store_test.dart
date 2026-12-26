import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugin/kit/vikunja.dart';
import 'package:messenger/src/plugins/tasks/remote.dart' show OpKind;
import 'package:messenger/src/plugins/tasks/rule.dart';
import 'package:messenger/src/plugins/tasks/store.dart';
import 'package:messenger/src/plugins/tasks/task.dart';

import '../support/fake_plugin_host.dart';
import '../support/fake_vikunja.dart';
import '../support/people.dart';
import '../support/rounds.dart';

/// Eine Karte mit Angaben und deren Zeitpunkt.
PluginCard _card(
  Fields fields,
  DateTime at, {
  String key = 'k1',
  String kind = taskKind,
  PluginUser sender = bert,
  String? id,
  String room = boardId,
  DateTime? stamp,
}) => testCard(
  kind,
  {
    'f': {
      for (final MapEntry(:key, :value) in fields.entries)
        key: [(stamp ?? at).millisecondsSinceEpoch, value],
    },
  },
  key: key,
  sender: sender,
  at: at,
  id: id ?? '\$${sender.name}-$key-${at.millisecondsSinceEpoch}',
  room: room,
);

/// Meldet neue Tafeln erst, wenn [list] kommt, wie nach dem nächsten Abgleich.
class _SlowHost extends FakePluginHost {
  final _made = <PluginBoard>[];
  int created = 0;
  bool _quiet = false;

  @override
  void changed() {
    if (!_quiet) super.changed();
  }

  @override
  Future<String> createBoard(
    String name, {
    String about = '',
    Map<String, dynamic> data = const {},
    BoardAccess access = BoardAccess.open,
    String? kind,
    bool membersInvite = true,
  }) async {
    created++;
    _quiet = true;
    final id = await super.createBoard(
      name,
      about: about,
      data: data,
      access: access,
      kind: kind,
      membersInvite: membersInvite,
    );
    _made.addAll(joined.where((b) => b.id == id));
    joined.removeWhere((b) => b.id == id);
    _quiet = false;
    return id;
  }

  void list() {
    joined.addAll(_made);
    _made.clear();
    changed();
  }
}

void main() {
  late FakePluginHost host;
  late TaskStore store;
  var now = DateTime(2026, 12, 28, 10);
  final today = DateTime(2026, 12, 28);

  Future<TaskStore> open(FakePluginHost host) async {
    final store = TaskStore(host, clock: () => now);
    await settle();
    return store;
  }

  setUp(() async {
    now = DateTime(2026, 12, 28, 10);
    // Am Server liegt immer etwas Zeit zwischen zwei Karten.
    var ticks = 0;
    host = FakePluginHost()
      ..clock = () => now.add(Duration(milliseconds: ++ticks));
    store = await open(host);
  });
  tearDown(() => store.dispose());

  Future<Task> add(Fields fields, [TaskList? list]) async {
    final id = await store.add(list ?? store.inbox, fields);
    await settle();
    return store.task(id)!;
  }

  group('Eigene Aufgaben', () {
    test('brauchen keine Einrichtung und verraten dem Server nichts', () async {
      expect(store.lists.single.name, 'Eingang');
      await store.addList('Scheidung');
      await add({F.title: 'Anwalt'});
      await settle();
      final board = host.joined.single;
      expect(board.access, BoardAccess.closed);
      expect('${board.name} ${board.about} ${board.data}', 'Aufgaben  {v: 1}');
      expect(store.lists.map((l) => l.name), ['Eingang', 'Scheidung']);
    });

    test('zwei schnelle Einträge legen nur eine Tafel an', () async {
      await Future.wait([
        store.add(store.inbox, {F.title: 'A'}),
        store.add(store.inbox, {F.title: 'B'}),
      ]);
      expect(host.joined, hasLength(1));
      expect(store.tasks, hasLength(2));
    });

    test('Heute, Überfälliges und Demnächst', () async {
      await add({F.title: 'Spät', ...whenFields(today, 18 * 60)});
      await add({F.title: 'Früh', ...whenFields(today, 8 * 60)});
      await add({F.title: 'Irgendwann heute', ...whenFields(today, null)});
      await add({
        F.title: 'Wichtig',
        ...whenFields(today, null),
        F.priority: 3,
      });
      await add({F.title: 'Alt', ...whenFields(addDays(today, -2), null)});
      await add({F.title: 'Morgen', ...whenFields(addDays(today, 1), null)});
      await add({F.title: 'Ohne'});
      expect(store.today.map((t) => t.title), [
        'Früh',
        'Spät',
        'Wichtig',
        'Irgendwann heute',
      ]);
      expect(store.late.single.title, 'Alt');
      expect(store.upcoming.single.title, 'Morgen');
      final undo = await store.lateToToday();
      expect(store.late, isEmpty);
      await undo.run();
      expect(store.late, hasLength(1));
    });

    test('Abhaken, Löschen und Verschieben lassen sich zurücknehmen', () async {
      final list = store.list(await store.addList('Haus'))!;
      final task = await add({F.title: 'A', ...whenFields(today, 600)});
      final step = await add({F.title: 'Schritt', F.parent: task.key});
      Future<void> check(
        Future<Undo> Function() act,
        bool Function() is_,
      ) async {
        final undo = await act();
        expect(is_(), isTrue);
        await undo.run();
        expect(is_(), isFalse);
      }

      Task it() => store.task(task.id)!;
      await check(() => store.tick(it()), () => it().done != null);
      await check(() => store.drop(it()), () => it().gone != null);
      expect(store.steps(it()).single.title, 'Schritt');
      await check(() => store.plan(it(), null), () => it().day == null);
      expect(it().minutes, 600);
      await check(() => store.move(it(), list), () => it().list.name == 'Haus');
      await check(
        () => store.dropList(store.list(list.id)!),
        () => store.list(list.id) == null,
      );
      expect(store.task(step.id)!.parent, task.key);
    });

    test('Wiederkehrendes rückt vor und öffnet seine Schritte', () async {
      final task = await add({
        F.title: 'Putzen',
        ...whenFields(addDays(today, -20), 600),
        F.rule: const Rule(Unit.week).toJson(),
      });
      final step = await add({
        F.title: 'Bad',
        F.parent: task.key,
        F.done: now.millisecondsSinceEpoch,
      });
      final undo = await store.tick(task);
      expect(store.task(task.id)!.isOpen, isTrue);
      expect(store.task(task.id)!.day, addDays(today, 1));
      expect(store.task(step.id)!.isOpen, isTrue);
      await undo.run();
      expect(store.task(task.id)!.day, addDays(today, -20));
      expect(store.task(step.id)!.isOpen, isFalse);
    });

    test('eigene Reihenfolge', () async {
      final a = await add({F.title: 'A'});
      final b = await add({F.title: 'B'});
      final c = await add({F.title: 'C'});
      await store.place(c, after: a, before: b);
      await store.place(a, after: b);
      expect(store.open(store.inbox).map((t) => t.title), ['C', 'B', 'A']);
    });

    test('Suche über Titel, Notiz, Liste und Schlagwort', () async {
      await add({
        F.title: 'Milch',
        F.note: 'Hafer',
        F.tags: ['laden'],
      });
      await add({F.title: 'Hafen'});
      expect(store.search('haf').length, 2);
      expect(store.search('milch hafer #laden eingang').single.title, 'Milch');
      expect(store.search('  '), isEmpty);
    });

    test('Scheitert das Senden, gilt wieder der alte Stand', () async {
      final task = await add({F.title: 'A'});
      host.error = 'Kein Netz';
      await expectLater(
        store.change(task, {F.title: 'B'}),
        throwsA(isA<PluginException>()),
      );
      expect(store.task(task.id)!.title, 'A');
    });
  });

  test('Bis die neue Tafel gemeldet ist, entsteht keine zweite', () async {
    final slow = _SlowHost();
    final store = TaskStore(slow);
    addTearDown(store.dispose);
    await settle();
    await store.add(store.inbox, {F.title: 'A'});
    await store.add(store.inbox, {F.title: 'B'});
    await settle();
    expect(slow.created, 1);
    expect(store.tasks.map((t) => t.list.id).toSet(), {store.inbox.id});
    slow.list();
    await settle();
    await store.add(store.inbox, {F.title: 'C'});
    await settle();
    expect(slow.created, 1);
    expect(store.tasks.map((t) => t.title).toSet(), {'A', 'B', 'C'});
  });

  test('Eine fremde Tafel der Art „own“ ist keine eigene', () async {
    const foreign = PluginBoard(
      id: '!aaa:fremd.example',
      name: 'Aufgaben',
      kind: 'own',
      access: BoardAccess.closed,
      invited: true,
    );
    host.joined = [foreign];
    host.changed();
    await settle();
    expect(store.invitations, isEmpty);
    await host.joinBoard(foreign);
    await settle();
    await add({F.title: 'Geheim'});
    expect(host.cardsIn[foreign.id] ?? const <PluginCard>[], isEmpty);
    expect(store.lists.last.origin, Origin.shared);
  });

  test('Ist auf der eigenen Tafel jemand, schreibt Simul nicht', () async {
    host.joined = [
      testBoard(members: 2, canModerate: true, isFounder: true, kind: 'own'),
    ];
    host.changed();
    await settle();
    await expectLater(
      store.add(store.inbox, {F.title: 'Geheim'}),
      throwsA(isA<PluginException>()),
    );
    expect(host.cardsIn[boardId] ?? const <PluginCard>[], isEmpty);
  });

  group('Zusammenführen', () {
    setUp(() async {
      host.joined = [
        testBoard(
          name: 'Aufgaben',
          members: 1,
          canModerate: true,
          isFounder: true,
          kind: 'own',
        ),
      ];
      host.changed();
      await settle();
    });

    test('Titel hier, Haken dort: beides bleibt', () async {
      final at = now.subtract(const Duration(hours: 2));
      final base = {F.title: 'Alt', F.note: 'Notiz'};
      PluginCard later(Fields change, int minutes, String id) {
        final time = at.add(Duration(minutes: minutes));
        return testCard(
          taskKind,
          {
            'f': {
              for (final MapEntry(:key, :value) in base.entries)
                key: [at.millisecondsSinceEpoch, value],
              for (final MapEntry(:key, :value) in change.entries)
                key: [time.millisecondsSinceEpoch, value],
            },
          },
          sender: anna,
          at: time,
          id: id,
        );
      }

      host.cardsIn[boardId] = [
        later({F.title: 'Neu'}, 1, r'$a'),
        later({F.done: at.millisecondsSinceEpoch}, 2, r'$b'),
      ];
      host.changed();
      await settle();
      final task = store.tasks.single;
      expect((task.title, task.note, task.isOpen), ('Neu', 'Notiz', false));
      // Danach steht alles auf einer Karte.
      await settle();
      expect(host.cardsIn[boardId], hasLength(1));
      expect(store.tasks.single.title, 'Neu');
    });

    test('von zwei gleichen Karten bleibt eine', () async {
      final fields = {F.title: 'A'};
      host.cardsIn[boardId] = [
        _card(fields, now, sender: anna, id: r'$a'),
        _card(fields, now, sender: anna, id: r'$b'),
      ];
      host.changed();
      await settle();
      expect(host.cardsIn[boardId]!.single.id, r'$b');
    });

    test('eine Uhr in der Zukunft hält nichts fest', () async {
      host.cardsIn[boardId] = [
        _card(
          {F.title: 'Zukunft'},
          now.subtract(const Duration(hours: 1)),
          sender: anna,
          stamp: DateTime(2090),
        ),
      ];
      host.changed();
      await settle();
      await store.change(store.tasks.single, {F.title: 'Jetzt'});
      await settle();
      expect(store.tasks.single.title, 'Jetzt');
    });

    test('Unsinn auf Karten zählt nicht', () async {
      host.cardsIn[boardId] = [
        testCard(taskKind, {'f': 'x'}, key: 'a'),
        testCard(taskKind, {
          'f': {F.title: 'ohne Zeit'},
        }, key: 'b'),
        testCard(taskKind, {
          'f': {
            F.title: [1, 'Gut'],
            F.day: [1, '20261341'],
            F.rule: [1, 7],
            F.tags: [1, 'x'],
            F.priority: [1, 77],
            F.order: [1, 'x'],
          },
        }, key: 'c'),
      ];
      host.changed();
      await settle();
      final task = store.tasks.single;
      expect((task.title, task.day, task.rule), ('Gut', null, null));
      expect(task.tags, isEmpty);
      expect((task.priority, task.order), (0, 0.0));
    });

    test('der Papierkorb leert sich nach 30 Tagen', () async {
      final task = await add({F.title: 'A'});
      await store.drop(task);
      await settle();
      expect(store.trash.single.title, 'A');
      now = now.add(const Duration(days: 29));
      host.changed();
      await settle();
      expect(store.trash, hasLength(1));
      now = now.add(const Duration(days: 2));
      host.changed();
      await settle();
      expect(host.cardsIn[boardId], isEmpty);
    });

    test('endgültig entfernen lässt nichts zurück', () async {
      final task = await add({F.title: 'Geheim'});
      await store.drop(task);
      await settle();
      await store.emptyTrash();
      expect(host.cardsIn[boardId], isEmpty);
      expect(store.tasks, isEmpty);
    });

    test('Fremdes entfernen lässt nur eine leere Karte zurück', () async {
      host.joined = [testBoard(name: 'x', members: 2, canModerate: false)];
      host.cardsIn[boardId] = [
        _card({F.title: 'Geheim', F.gone: 1}, now),
      ];
      host.changed();
      await settle();
      final item = store.tasks.single;
      await store.purge(item);
      await settle();
      final own = host.cardsIn[boardId]!.where((c) => c.isOwn).single;
      expect('${own.data}${own.text}', isNot(contains('Geheim')));
      expect(store.tasks, isEmpty);
    });
  });

  group('Teilen', () {
    test('zieht auf eine eigene Tafel um', () async {
      final list = store.list(await store.addList('Urlaub'))!;
      await add({F.title: 'Privat'});
      final task = await add({F.title: 'Zelt'}, list);
      await add({F.title: 'Heringe', F.parent: task.key}, list);
      final shared = store.list(await store.share(list))!;
      await settle();
      expect((shared.name, shared.origin), ('Urlaub', Origin.shared));
      expect(store.lists.map((l) => l.name), ['Eingang', 'Urlaub']);
      final board = host.joined.last;
      expect(board.name, 'Gemeinsame Liste');
      expect(
        '${host.cardsIn[board.id]!.map((c) => c.text)}',
        isNot(contains('Privat')),
      );
      final zelt = store.open(shared).single;
      expect(store.steps(zelt).single.title, 'Heringe');
      await store.invite(shared, bert.id);
      expect(host.invited, [(board.id, bert.id)]);
    });

    test('ohne Karte mit Namen erscheint die Liste trotzdem', () async {
      host.joined = [
        const PluginBoard(
          id: '!neu:matrix.test',
          name: 'Gemeinsame Liste',
          kind: 'shared',
          access: BoardAccess.closed,
        ),
      ];
      host.changed();
      await settle();
      expect(store.lists.last.name, 'Gemeinsame Liste');
      final task = await add({F.title: 'A'}, store.lists.last);
      expect(task.list.origin, Origin.shared);
    });
  });

  group('Erinnern', () {
    Future<Task> soon() =>
        add({F.title: 'Geheim', ...whenFields(today, 11 * 60), F.remind: 30});
    final at = DateTime(2026, 12, 28, 10, 30);

    test('wird geplant, ohne Titel, solange nicht anders gewünscht', () async {
      final task = await soon();
      expect(host.reminders[task.id], (at, 'Eine Aufgabe steht an'));
      await store.setNames(true);
      await settle();
      expect(host.reminders[task.id], (at, 'Geheim'));
      await store.plan(task, today, 12 * 60);
      await settle();
      expect(host.reminders[task.id]!.$1, DateTime(2026, 12, 28, 11, 30));
      await store.tick(task);
      await settle();
      expect(host.reminders, isEmpty);
    });

    test('kommt nach einem Neustart nicht noch einmal', () async {
      await soon();
      now = DateTime(2026, 12, 28, 10, 31);
      host.changed();
      await settle();
      final again = await open(host);
      addTearDown(again.dispose);
      await settle();
      expect(host.notes, isEmpty, reason: 'das stellt das System zu');
    });

    test('meldet, was erst danach von einem anderen Gerät kam', () async {
      await soon();
      now = DateTime(2026, 12, 28, 10, 31);
      final late = await add({
        F.title: 'Offen',
        ...whenFields(today, 10 * 60 + 31),
        F.remind: 0,
      });
      host.changed();
      await settle();
      expect(host.notes, ['Eine Aufgabe steht an']);
      expect(host.reminders.keys, isNot(contains(late.id)));
    });
  });

  group('Mit Vikunja', () {
    late FakeVikunja server;
    late int home;

    Future<void> grant({bool any = true, bool canWrite = true}) async {
      host
        ..answer = server.serve
        ..serviceList = [
          if (any)
            PluginService(
              id: 's1',
              kind: ServiceKind.vikunja,
              name: 'Zuhause',
              canWrite: canWrite,
            ),
        ]
        ..changed();
      await settle();
      await settle();
      await settle();
    }

    setUp(() async {
      server = FakeVikunja();
      home = server.addProject('Haus');
      server.addTask(home, 'Heizung', {
        'due_date': vikunjaTime(vikunjaDue(today, null)),
      });
      await grant();
      await settle();
    });

    test('Heute zeigt beides', () async {
      await add({F.title: 'Eigenes', ...whenFields(today, null)});
      expect(store.today.map((t) => t.title), ['Eigenes', 'Heizung']);
      expect(store.search('haus').single.title, 'Heizung');
    });

    test('nichts wandert von selbst von einem zum anderen', () async {
      await add({F.title: 'Eigenes'});
      await store.refresh();
      expect(server.calls.where((c) => !c.startsWith('GET')), isEmpty);
      expect(
        '${host.cardsIn.values.expand((c) => c).map((c) => c.text)}',
        isNot(contains('Heizung')),
      );
    });

    test('Verschieben kopiert mit Schritten, zurück geht es auch', () async {
      final task = await add({
        F.title: 'A',
        F.tags: ['x'],
      });
      await add({F.title: 'B', F.parent: task.key});
      final undo = await store.move(task, store.lists.last);
      for (final remote in store.remotes) {
        await remote.flush();
      }
      await store.refresh();
      final moved = store.open(store.lists.last);
      expect(moved.map((t) => t.title), ['Heizung', 'A']);
      expect(store.steps(moved.last).single.title, 'B');
      expect(store.open(store.inbox), isEmpty);
      await undo.run();
      await store.refresh();
      expect(store.open(store.inbox).single.title, 'A');
      expect(server.tasks.values.map((t) => t['title']), ['Heizung']);
    });

    test('nur lesen heißt nur lesen', () async {
      await grant(canWrite: false);
      final task = store.tasks.single;
      expect(task.list.canWrite, isFalse);
      await expectLater(store.tick(task), throwsA(isA<PluginException>()));
      expect(server.calls.where((c) => !c.startsWith('GET')), isEmpty);
    });

    test('Entziehen löscht den Zwischenspeicher', () async {
      await settle();
      expect(host.stored.keys, contains('vikunja.s1'));
      await grant(any: false);
      expect(host.stored.keys, isNot(contains('vikunja.s1')));
      expect(store.tasks, isEmpty);
    });

    test('Entziehen, während Simul nicht lief', () async {
      store.dispose();
      host.serviceList = [];
      store = await open(host);
      await grant(any: false);
      expect(host.stored.keys, isNot(contains('vikunja.s1')));
    });

    test('Ungesendetes übersteht einen gesperrten Schlüsselbund', () async {
      server.down = const VikunjaFault(VikunjaTrouble.offline, 'Kein Netz');
      await store.change(store.tasks.single, {F.title: 'Neu'});
      await settle();
      store.dispose();
      host.serviceList = [];
      store = await open(host);
      await settle();
      server.down = null;
      await grant();
      expect(store.tasks.single.title, 'Neu');
      await store.refresh();
      expect(server.tasks.values.single['title'], 'Neu');
    });

    test('Löschen ist kein endgültiges Löschen', () async {
      final undo = await store.drop(store.tasks.single);
      await store.refresh();
      expect(server.trash, hasLength(1));
      expect(store.trash, isEmpty);
      await undo.run();
      await store.refresh();
      expect(store.tasks.single.title, 'Heizung');
      expect(OpKind.values, hasLength(4));
    });
  });
}
