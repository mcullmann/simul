import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugin/kit/vikunja.dart';
import 'package:messenger/src/plugins/tasks/remote.dart';
import 'package:messenger/src/plugins/tasks/rule.dart';
import 'package:messenger/src/plugins/tasks/task.dart';

import '../support/fake_plugin_host.dart';
import '../support/fake_vikunja.dart';

const _offline = VikunjaFault(VikunjaTrouble.offline, 'Kein Netz');

RemoteTasks _connect(FakeVikunja server, FakePluginHost host) => RemoteTasks(
  id: 's1',
  name: 'Zuhause',
  canWrite: true,
  host: host,
  send: server.send,
  onChange: () {},
);

final _now = DateTime.now().millisecondsSinceEpoch;

Task _only(RemoteTasks remote) => remote.tasks.single;

String _due(DateTime day, [int? minutes]) =>
    vikunjaTime(vikunjaDue(day, minutes))!;

/// Tests von Flutter sperren das Netz sonst.
class _Direct extends HttpOverrides {}

void main() {
  late FakeVikunja server;
  late FakePluginHost host;
  late RemoteTasks remote;
  late int home;

  setUp(() {
    server = FakeVikunja();
    home = server.addProject('Haus');
    host = FakePluginHost();
    remote = _connect(server, host);
  });
  tearDown(() => remote.close());

  final tomorrow = addDays(dayOf(DateTime.now()), 1);

  group('Lesen', () {
    test('alle Seiten, auch wenn der Server kürzer blättert', () async {
      server.perPage = 7;
      for (var i = 0; i < 30; i++) {
        server.addTask(home, 'Aufgabe $i');
      }
      await remote.refresh();
      expect(remote.tasks, hasLength(30));
      expect(remote.fault, isNull);
    });

    test(
      'Projekte verschachtelt, Archiviertes fehlt, Kreise schaden nicht',
      () async {
        final child = server.addProject('Garten', parent: home);
        final old = server.addProject('Alt');
        server.projects[old]!['is_archived'] = true;
        final read = server.addProject('Fremd', permission: 0);
        server.addTask(old, 'Unsichtbar');
        server.addTask(read, 'Nur lesen');
        await remote.refresh();
        expect(
          [for (final l in remote.lists) (l.name, l.depth, l.canWrite)],
          [('Haus', 0, true), ('Garten', 1, true), ('Fremd', 0, false)],
        );
        expect(_only(remote).title, 'Nur lesen');
        server.projects[home]!['parent_project_id'] = child;
        await remote.refresh();
        expect(remote.lists.map((l) => l.name), contains('Fremd'));
      },
    );

    test('Angaben', () async {
      final parent = server.addTask(home, 'Oben');
      server.addTask(home, 'Unten', {
        'description':
            '<p>Ein <b>Text</b></p><img src="https://x.example/z.png">',
        'due_date': _due(tomorrow, 18 * 60 + 30),
        'reminders': [
          {'reminder': _due(tomorrow, 18 * 60)},
        ],
        'priority': 4,
        'repeat_after': 14 * 86400,
        'labels': [
          {'id': 1, 'title': 'wichtig'},
        ],
        'assignees': [
          {'id': 1, 'username': 'bert', 'name': ''},
        ],
        'related_tasks': {
          'parenttask': [
            {'id': parent},
          ],
        },
      });
      await remote.refresh();
      final task = remote.tasks.last;
      expect(task.note, 'Ein Text');
      expect(task.styledNote, isTrue);
      expect((task.day, task.minutes), (tomorrow, 18 * 60 + 30));
      expect(task.remind, 30);
      expect(task.priority, 4);
      expect(task.rule, const Rule(Unit.week, every: 2));
      expect(task.tags, ['wichtig']);
      expect(task.assigned, ['bert']);
      expect(task.parent, '$parent');
    });

    test('Unsinn vom Server stürzt nicht ab', () async {
      server.tasks[900] = {
        'id': 900,
        'project_id': home,
        'title': 7,
        'due_date': 'gestern',
        'reminders': ['x', 3],
        'labels': 'viele',
        'priority': 99,
        'repeat_after': -4,
        'related_tasks': [],
        'done': false,
      };
      server.tasks[901] = {'id': 'x', 'done': false};
      await remote.refresh();
      expect(_only(remote).title, '');
      expect(_only(remote).due, isNull);
      server.instead = const VikunjaAnswer(200, json: ['kein', 'Vikunja']);
      await remote.refresh();
      expect(remote.fault!.trouble, VikunjaTrouble.refused);
      expect(remote.tasks, hasLength(1));
    });

    test(
      'ohne Netz bleibt der letzte Stand, auch nach einem Neustart',
      () async {
        server.addTask(home, 'Bleibt', {'due_date': _due(tomorrow)});
        await remote.refresh();
        server.down = _offline;
        final next = _connect(server, host);
        addTearDown(next.close);
        await next.restore();
        await next.refresh();
        expect(next.fault!.trouble, VikunjaTrouble.offline);
        expect(_only(next).title, 'Bleibt');
        expect((_only(next).day, _only(next).minutes), (tomorrow, null));
        expect(next.loadedAt, isNotNull);
      },
    );
  });

  group('Ändern', () {
    test('sendet nur, was sich geändert hat', () async {
      final id = server.addTask(home, 'Alt', {
        'description': '<p><b>fett</b></p>',
        'hex_color': 'ff0000',
        'due_date': _due(tomorrow),
      });
      await remote.refresh();
      await remote.change('$id', {F.title: 'Neu', F.priority: 0});
      await remote.flush();
      final i = server.calls.indexOf('PATCH tasks/$id');
      expect(server.bodies[i], {'title': 'Neu'});
      expect(server.tasks[id]!['description'], '<p><b>fett</b></p>');
      expect(_only(remote).waiting, isFalse);
      expect(server.calls.where((c) => c.startsWith('PUT')), isEmpty);
    });

    test('gilt sofort und wartet ohne Netz', () async {
      final id = server.addTask(home, 'Alt');
      await remote.refresh();
      server.down = _offline;
      await remote.change('$id', {F.title: 'Neu'});
      expect(_only(remote).title, 'Neu');
      expect(_only(remote).waiting, isTrue);
      await remote.flush();
      expect(remote.waiting, 1);

      // Auch über einen Neustart hinweg.
      final next = _connect(server, host);
      addTearDown(next.close);
      await next.restore();
      expect(_only(next).title, 'Neu');
      server.down = null;
      await next.refresh();
      expect(server.tasks[id]!['title'], 'Neu');
      expect(next.waiting, 0);
    });

    test('hin und zurück ohne Netz sendet nichts', () async {
      final id = server.addTask(home, 'Alt');
      await remote.refresh();
      server.down = _offline;
      await remote.change('$id', {F.done: _now});
      await remote.change('$id', {F.done: null});
      expect(remote.ops.where((op) => op.set.isNotEmpty), isEmpty);
      await remote.change('$id', {F.gone: _now});
      expect(_only(remote).isOpen, isFalse);
      await remote.flush();
      server.down = null;
      await remote.refresh();
      expect(server.calls.where((c) => c.startsWith('PATCH')), isEmpty);
    });

    test('überschreibt nicht, was sich inzwischen geändert hat', () async {
      final id = server.addTask(home, 'Alt', {'priority': 1});
      await remote.refresh();
      server.tasks[id]!['title'] = 'Von Bert';
      server.tasks[id]!['priority'] = 3;
      await remote.change('$id', {F.title: 'Von mir'});
      await remote.flush();
      expect(server.tasks[id]!['title'], 'Von Bert');
      final op = remote.problems.single;
      expect(op.conflict, isTrue);
      // Ein anderes Feld stört nicht.
      await remote.insist(op);
      expect(server.tasks[id]!['title'], 'Von mir');
      expect(server.tasks[id]!['priority'], 3);
      expect(remote.problems, isEmpty);
    });

    test('Verwerfen nimmt den Stand des Servers', () async {
      final id = server.addTask(home, 'Alt');
      await remote.refresh();
      server.tasks[id]!['title'] = 'Von Bert';
      await remote.change('$id', {F.title: 'Von mir'});
      await remote.flush();
      await remote.discard(remote.problems.single);
      expect(_only(remote).title, 'Von Bert');
    });

    test('ein abgelaufenes Token hält die Warteschlange an', () async {
      final id = server.addTask(home, 'Alt');
      await remote.refresh();
      server.locked = true;
      await remote.change('$id', {F.title: 'Neu'});
      await remote.flush();
      expect(remote.fault!.trouble, VikunjaTrouble.signedOut);
      expect(remote.problems, isEmpty);
      expect(remote.waiting, 1);
      server.locked = false;
      await remote.refresh();
      expect(server.tasks[id]!['title'], 'Neu');
    });

    test(
      'fehlendes Recht und Verschwundenes warten auf eine Entscheidung',
      () async {
        final id = server.addTask(home, 'Alt');
        final other = server.addTask(home, 'Anderes');
        await remote.refresh();
        server.tasks.remove(id);
        await remote.change('$id', {F.title: 'Neu'});
        await remote.change('$other', {F.title: 'Geht'});
        await remote.flush();
        expect(remote.problems.single.key, '$id');
        expect(server.tasks[other]!['title'], 'Geht');
      },
    );

    test(
      'Schlagwörter: vorhandene benutzen, neue anlegen, alte lösen',
      () async {
        server.labels[70] = 'Wichtig';
        server.labels[71] = 'Alt';
        final id = server.addTask(home, 'A', {
          'labels': [
            {'id': 71, 'title': 'Alt'},
          ],
        });
        await remote.refresh();
        await remote.change('$id', {
          F.tags: ['wichtig', 'neu'],
        });
        await remote.flush();
        expect(server.labels.values, ['Wichtig', 'Alt', 'neu']);
        expect(_only(remote).tags, ['Wichtig', 'neu']);
      },
    );

    test('Fälligkeit und Erinnerung bleiben beisammen', () async {
      final id = server.addTask(home, 'A');
      await remote.refresh();
      await remote.change('$id', {
        ...whenFields(tomorrow, 9 * 60),
        F.remind: 15,
      });
      await remote.flush();
      expect(_only(remote).remind, 15);
      await remote.change('$id', whenFields(addDays(tomorrow, 1), 9 * 60));
      await remote.flush();
      expect(_only(remote).remind, 15);
      expect(_only(remote).remindAt, timeOn(addDays(tomorrow, 1), 9 * 60 - 15));
      await remote.change('$id', whenFields(null, null));
      await remote.flush();
      expect(_only(remote).day, isNull);
    });

    test('unbekannte Wiederholungen lehnt Simul vorher ab', () async {
      final id = server.addTask(home, 'A');
      await remote.refresh();
      expect(
        () => remote.change('$id', {
          F.rule: const Rule(Unit.month, nth: 2, weekdays: {2}).toJson(),
        }),
        throwsA(isA<PluginException>()),
      );
    });
  });

  group('Abhaken', () {
    test('und zurücknehmen', () async {
      final id = server.addTask(home, 'A');
      await remote.refresh();
      await remote.change('$id', {F.done: _now});
      expect(_only(remote).isOpen, isFalse);
      await remote.flush();
      expect(server.tasks[id]!['done'], isTrue);
      await remote.change('$id', {F.done: null}, force: true);
      await remote.flush();
      expect(server.tasks[id]!['done'], isFalse);
    });

    test(
      'Wiederkehrendes verschiebt der Server, zurück geht es auch',
      () async {
        final id = server.addTask(home, 'A', {
          'due_date': _due(tomorrow),
          'repeat_after': 86400 * 7,
        });
        await remote.refresh();
        final before = _only(remote);
        await remote.change('$id', {F.done: _now});
        await remote.flush();
        expect(_only(remote).isOpen, isTrue);
        expect(
          (_only(remote).day, _only(remote).minutes),
          (addDays(tomorrow, 7), null),
        );
        await remote.change('$id', {
          F.done: null,
          ...whenFields(before.day, before.minutes),
        }, force: true);
        await remote.flush();
        expect(_only(remote).day, tomorrow);
      },
    );

    test('ab dem Erledigen bleibt ein Tag ein Tag', () async {
      final id = server.addTask(home, 'A', {
        'due_date': _due(tomorrow),
        'repeat_after': 86400 * 3,
        'repeat_mode': 2,
      });
      await remote.refresh();
      await remote.change('$id', {F.done: _now});
      await remote.flush();
      expect(_only(remote).day, addDays(dayOf(DateTime.now()), 3));
      expect(_only(remote).minutes, isNull);
    });

    test('eine verlorene Antwort hakt nicht zweimal ab', () async {
      final id = server.addTask(home, 'A', {
        'due_date': _due(tomorrow),
        'repeat_after': 86400 * 7,
      });
      await remote.refresh();
      server.dropAnswer = true;
      await remote.change('$id', {F.done: _now});
      await remote.flush();
      await remote.refresh();
      expect(_only(remote).day, addDays(tomorrow, 7));
      expect(remote.problems, isEmpty);
      expect(remote.waiting, 0);
    });
  });

  group('Anlegen und Löschen', () {
    test('ohne Netz, dann ändern, dann senden', () async {
      await remote.refresh();
      server.down = _offline;
      final key = await remote.add(remote.lists.first, {F.title: 'Neu'});
      final step = await remote.add(remote.lists.first, {
        F.title: 'Schritt',
        F.parent: key,
      });
      await remote.change(key, {F.priority: 3});
      expect(remote.tasks, hasLength(2));
      server.down = null;
      await remote.refresh();
      expect(remote.waiting, 0);
      expect(remote.find(key)!.priority, 3);
      expect(remote.find(step)!.parent, remote.keyNow(key));
      expect(server.tasks, hasLength(2));
    });

    test('eine verlorene Antwort legt nicht doppelt an', () async {
      server.addTask(home, 'Milch');
      await remote.refresh();
      server.dropAnswer = true;
      await remote.add(remote.lists.first, {F.title: 'Milch', F.priority: 2});
      await remote.flush();
      await remote.refresh();
      expect(server.tasks.values.where((t) => t['title'] == 'Milch').length, 2);
      expect(remote.tasks, hasLength(2));
    });

    test('Löschen geht in den Papierkorb und zurück', () async {
      final id = server.addTask(home, 'A');
      await remote.refresh();
      await remote.change('$id', {F.gone: _now});
      await remote.flush();
      expect(server.trash, contains(id));
      expect(remote.tasks, isEmpty);
      await remote.undelete('$id');
      await remote.flush();
      expect(_only(remote).title, 'A');
      expect(server.calls.where((c) => c.contains('permanent')), isEmpty);
    });

    test('Vergessen entfernt Stand und Warteschlange', () async {
      server.addTask(home, 'A');
      await remote.refresh();
      expect(host.stored, isNotEmpty);
      await remote.forget();
      expect(host.stored, isEmpty);
    });
  });

  group('HTML', () {
    test('wird Text', () {
      expect(
        htmlToText(
          '<h1>Titel</h1><p>Ein&nbsp;&lt;b&gt; <a href="https://a.example/x">Link'
          '</a></p><ul><li>eins</li><li>zwei</li></ul><script>böse()</script>'
          '<img src=x onerror=alert(1)>',
        ),
        'Titel\nEin <b> Link (https://a.example/x)\n\n- eins\n- zwei',
      );
      expect(htmlToText('<a href="javascript:x()">klick</a>'), 'klick');
      expect(htmlToText('&#x110000; &#55296; &unbekannt;'), '&unbekannt;');
      expect(htmlToText('offen <script>nie zu'), 'offen');
    });

    test('hin und zurück', () {
      const text = 'Zeile <1>\nzwei & drei\n\nAbsatz';
      expect(htmlToText(textToHtml(text)), text);
      expect(isStyledHtml(textToHtml(text)), isFalse);
      expect(textToHtml(''), '');
    });
  });

  test('Zeitumstellung: Mittag und eine Sekunde bleiben derselbe Tag', () {
    final due = vikunjaDue(DateTime(2027, 3, 27), null);
    for (final shift in const [-1, 0, 1]) {
      final (day, minutes) = readVikunjaDue(due.add(Duration(hours: shift)));
      expect((day, minutes), (DateTime(2027, 3, 27), null));
    }
    expect(readVikunjaDue(DateTime(2027, 3, 27, 12)).$2, 720);
  });

  // Dieselben Wege gegen eine echte Vikunja auf diesem Rechner.
  group('echte Vikunja', skip: realVikunja == null, () {
    test('von Anfang bis Ende', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final send = realSend();
        final api = Vikunja(send);
        final project = await send(
          'POST',
          'projects',
          body: {'title': 'Prüfung'},
        );
        final id = (project.json! as Map)['id']! as int;
        final real = RemoteTasks(
          id: 'r',
          name: 'Echt',
          canWrite: true,
          host: host,
          send: send,
          onChange: () {},
        );
        addTearDown(real.close);
        Future<void> sync() async {
          await real.refresh();
          expect(real.fault?.message, isNull);
          expect(real.problems.map((op) => op.problem), isEmpty);
        }

        await sync();
        final list = real.lists.firstWhere((l) => l.key == '$id');
        final key = await real.add(list, {
          F.title: 'Blumen',
          F.note: 'Zeile 1\nZeile 2',
          ...whenFields(tomorrow, null),
          F.priority: 3,
          F.tags: ['balkon'],
          F.remind: 0,
          F.rule: const Rule(Unit.week).toJson(),
        });
        final step = await real.add(list, {F.title: 'Kanne', F.parent: key});
        await sync();
        var task = real.find(key)!;
        expect(task.title, 'Blumen');
        expect(task.note, 'Zeile 1\nZeile 2');
        expect((task.day, task.minutes, task.remind), (tomorrow, null, 0));
        expect(task.tags, ['balkon']);
        expect(task.rule, const Rule(Unit.week));
        expect(real.find(step)!.parent, real.keyNow(key));

        await real.change(key, {F.done: _now});
        await sync();
        task = real.find(key)!;
        expect((task.day, task.minutes), (addDays(tomorrow, 7), null));
        expect(task.remindAt, timeOn(addDays(tomorrow, 7), 9 * 60));
        await real.change(key, {
          F.done: null,
          ...whenFields(tomorrow, null),
        }, force: true);
        await sync();
        expect(real.find(key)!.day, tomorrow);
        expect(real.find(key)!.remindAt, timeOn(tomorrow, 9 * 60));

        await real.change(key, {
          F.rule: const Rule(Unit.day, every: 3, afterDone: true).toJson(),
        });
        await sync();
        await real.change(key, {F.done: _now});
        await sync();
        task = real.find(key)!;
        expect(task.day, addDays(dayOf(DateTime.now()), 3));
        expect(task.minutes, isNull);

        await real.change(key, {F.rule: null, ...whenFields(null, null)});
        await sync();
        expect(real.find(key)!.day, isNull);
        expect(real.find(key)!.rule, isNull);
        await real.change(key, {F.done: _now});
        await sync();
        expect(real.find(key)!.done, isNotNull);

        final number = int.parse(real.keyNow(key));
        expect((await api.created(id, 'Blumen', number - 1))!.id, number);
        expect(await api.created(id, 'Blumen', number), isNull);
        await real.change(key, {F.gone: _now});
        await sync();
        expect(real.find(key), isNull);
        await real.undelete(key);
        await sync();
        expect(real.find(key)!.title, 'Blumen');
      }, _Direct());
    });
  });
}
