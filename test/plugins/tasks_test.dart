import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugin/kit/vikunja.dart';
import 'package:messenger/src/plugins/tasks/rule.dart';
import 'package:messenger/src/plugins/tasks/store.dart';
import 'package:messenger/src/plugins/tasks/task.dart';
import 'package:messenger/src/plugins/tasks/tasks_plugin.dart';

import '../support/fake_plugin_host.dart';
import '../support/fake_vikunja.dart';
import '../support/people.dart';
import '../support/shots.dart';

const _plugin = TasksPlugin();

final _today = dayOf(DateTime.now());

FakePluginHost _host() => FakePluginHost()..clock = DateTime.now;

/// Ein gefüllter Bereich mit eigener, geteilter und Vikunja-Liste.
Future<(FakePluginHost, FakeVikunja)> _filled(WidgetTester tester) async {
  final host = _host();
  final server = FakeVikunja();
  final house = server.addProject('Haus');
  server.addProject('Garten', parent: house);
  server
    ..addTask(house, 'Heizung entlüften', {
      'due_date': vikunjaTime(vikunjaDue(_today, null)),
      'priority': 3,
      'labels': [
        {'id': 90, 'title': 'winter'},
      ],
    })
    ..addTask(house, 'Rauchmelder prüfen', {
      'due_date': vikunjaTime(vikunjaDue(addDays(_today, 9), 10 * 60)),
      'repeat_after': 86400 * 14,
    });
  host
    ..answer = server.serve
    ..serviceList = const [
      PluginService(
        id: 's1',
        kind: ServiceKind.vikunja,
        name: 'Zuhause',
        canWrite: true,
      ),
    ];
  await tester.runAsync(() async {
    final store = TaskStore.of(host);
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 20));
    await settle();
    final shop = await store.addList('Einkauf');
    final trip = await store.addList('Urlaub');
    await settle();
    final inbox = store.inbox;
    await store.add(inbox, {
      F.title: 'Steuerunterlagen sortieren',
      ...whenFields(addDays(_today, -2), null),
    });
    await store.add(inbox, {
      F.title: 'Müll rausbringen',
      ...whenFields(_today, 18 * 60),
      F.rule: const Rule(Unit.week).toJson(),
      F.remind: 0,
    });
    final id = await store.add(inbox, {
      F.title: 'Geburtstag vorbereiten',
      ...whenFields(_today, null),
      F.note: 'Oma mag keine Sahne.',
      F.tags: ['familie'],
    });
    final party = store.task(id)!;
    for (final step in const ['Kuchen backen', 'Karte schreiben']) {
      await store.add(inbox, {F.title: step, F.parent: party.key});
    }
    await store.tick(store.steps(party).first);
    for (final title in const ['Milch', 'Brot', 'Äpfel']) {
      await store.add(store.list(shop)!, {F.title: title});
    }
    await store.add(store.list(trip)!, {
      F.title: 'Fähre buchen',
      ...whenFields(addDays(_today, 1), null),
      F.priority: 4,
    });
    await store.share(store.list(trip)!);
    await settle();
  });
  return (host, server);
}

void main() {
  setUpAll(loadShotFonts);

  Future<void> end(WidgetTester tester, FakePluginHost host) async {
    await tester.pumpWidget(const SizedBox());
    _plugin.stop(host);
    await tester.pump(const Duration(minutes: 1));
  }

  /// Lässt die Warteschlange durchlaufen, die in beiden Zeitzonen hängt.
  Future<void> flow(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  testWidgets('leer: schreiben, Eingabe, fertig', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host);
    await takeShot(tester, 'aufgaben-leer');
    expect(find.text('Für heute ist nichts offen'), findsOneWidget);
    await tester.tap(find.byKey(const Key('quick-text')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('quick-text')),
      'Müll 23:59 jeden Tag !hoch #haus',
    );
    await tester.pumpAndSettle();
    await takeShot(tester, 'aufgaben-eingabe');
    expect(find.byKey(const Key('part-rule')), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Müll'), findsOneWidget);
    // Offen für die nächste, und die geht nach heute.
    await tester.enterText(find.byKey(const Key('quick-text')), 'Post');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final store = TaskStore.of(host);
    expect(store.today.map((t) => t.title), ['Müll', 'Post']);
    expect(store.today.first.priority, 3);
    await end(tester, host);
  });

  testWidgets('Erkanntes abwählen lässt es im Titel', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host);
    await typeInto(tester, 'quick-text', 'Buch Freitag lesen');
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('part-day')),
        matching: find.byIcon(Icons.clear),
      ),
    );
    await tester.pumpAndSettle();
    await tapKey(tester, 'quick-add');
    expect(TaskStore.of(host).today.single.title, 'Buch Freitag lesen');
    await end(tester, host);
  });

  testWidgets('Heute: abhaken, zurück, alle auf heute', (tester) async {
    final (host, _) = await _filled(tester);
    await showPlugin(tester, _plugin, host);
    await takeShot(tester, 'aufgaben-heute');
    expect(find.text('Überfällig'), findsOneWidget);
    expect(find.text('Heizung entlüften'), findsOneWidget);
    await tapKey(tester, 'tick-Geburtstag vorbereiten');
    expect(find.text('Geburtstag vorbereiten'), findsNothing);
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(find.text('Geburtstag vorbereiten'), findsOneWidget);
    await tapKey(tester, 'late-today');
    expect(find.text('Überfällig'), findsNothing);
    await end(tester, host);
  });

  testWidgets('Wischen: rechts erledigt, links verschieben', (tester) async {
    final (host, _) = await _filled(tester);
    await showPlugin(tester, _plugin, host);
    await tester.drag(
      find.byKey(const Key('task-Müll rausbringen')),
      const Offset(300, 0),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Erledigt, wieder'), findsOneWidget);
    await tester.drag(
      find.byKey(const Key('task-Steuerunterlagen sortieren')),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();
    await takeScreen(tester, 'aufgaben-wann');
    await tapKey(tester, 'when-Morgen');
    expect(find.text('Steuerunterlagen sortieren'), findsNothing);
    await end(tester, host);
  });

  testWidgets('Einzelheiten als Blatt', (tester) async {
    final (host, _) = await _filled(tester);
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'task-Geburtstag vorbereiten');
    await takeScreen(tester, 'aufgaben-einzelheiten');
    await typeInto(tester, 'step-text', 'Kerzen');
    await tapKey(tester, 'step-add');
    await tapKey(tester, 'add-priority');
    await tapKey(tester, 'priority-4');
    await tapKey(tester, 'add-rule');
    await takeScreen(tester, 'aufgaben-wiederholen');
    await tapKey(tester, 'rule-own');
    await tapKey(tester, 'after-done');
    await tapKey(tester, 'rule-ok');
    await typeInto(tester, 'detail-title', 'Geburtstag feiern');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    final store = TaskStore.of(host);
    final task = store.today.firstWhere((t) => t.title == 'Geburtstag feiern');
    expect(store.steps(task), hasLength(3));
    expect(task.priority, 4);
    expect(task.rule!.label, 'Alle 2 Tage nach dem Erledigen');
    await end(tester, host);
  });

  testWidgets('breit: Einzelheiten daneben, Tastatur', (tester) async {
    final (host, _) = await _filled(tester);
    await showPlugin(tester, _plugin, host, size: const Size(1200, 800));
    await tapKey(tester, 'task-Geburtstag vorbereiten');
    expect(find.byKey(const Key('task-side')), findsOneWidget);
    await takeShot(tester, 'aufgaben-breit');
    await tapKey(tester, 'detail-close');
    expect(find.byKey(const Key('task-side')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN, character: 'n');
    await tester.pumpAndSettle();
    // Im Feld ist „h“ ein Buchstabe und kein Befehl.
    final before = TaskStore.of(host).late.length;
    await tester.sendKeyEvent(LogicalKeyboardKey.keyH, character: 'h');
    await tester.pumpAndSettle();
    expect(TaskStore.of(host).late, hasLength(before));
    final field = tester.widget<TextField>(find.byKey(const Key('quick-text')));
    expect(field.focusNode!.hasFocus, isTrue);
    await end(tester, host);
  });

  testWidgets('Demnächst und dunkel', (tester) async {
    final (host, _) = await _filled(tester);
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'upcoming',
      brightness: Brightness.dark,
    );
    await takeShot(tester, 'aufgaben-demnaechst-dunkel');
    expect(find.text('Morgen'), findsWidgets);
    expect(find.text('Rauchmelder prüfen'), findsOneWidget);
    await showPlugin(
      tester,
      _plugin,
      host,
      brightness: Brightness.dark,
      size: const Size(1200, 800),
    );
    await takeShot(tester, 'aufgaben-heute-breit-dunkel');
    await end(tester, host);
  });

  testWidgets('Listen: anlegen, sortieren, teilen, löschen', (tester) async {
    final (host, _) = await _filled(tester);
    await showPlugin(tester, _plugin, host, section: 'lists');
    await takeShot(tester, 'aufgaben-listen');
    expect(find.text('Geteilt'), findsOneWidget);
    expect(find.text('Zuhause'), findsOneWidget);
    await tapKey(tester, 'list-Einkauf');
    await tapKey(tester, 'tick-Milch');
    await takeScreen(tester, 'aufgaben-liste');
    await tester.longPress(find.byKey(const Key('task-Äpfel')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nach oben'));
    await tester.pumpAndSettle();
    final store = TaskStore.of(host);
    final list = store.lists.firstWhere((l) => l.name == 'Einkauf');
    expect(store.open(list).map((t) => t.title), ['Äpfel', 'Brot']);
    await tester.timedDrag(
      find.byIcon(Icons.drag_indicator).first,
      const Offset(0, 80),
      const Duration(milliseconds: 500),
    );
    await tester.pumpAndSettle();
    expect(store.open(list).map((t) => t.title), ['Brot', 'Äpfel']);
    await tapKey(tester, 'list-menu');
    await tapKey(tester, 'list-share');
    await takeScreen(tester, 'aufgaben-teilen');
    await tapKey(tester, 'kit-confirm');
    await tapKey(tester, 'list-members');
    await tapKey(tester, 'member-invite');
    await typeInto(tester, 'kit-text', bert.id);
    await tapKey(tester, 'kit-text-ok');
    expect(host.invited.last.$2, bert.id);
    await end(tester, host);
  });

  testWidgets('Suchen und Papierkorb', (tester) async {
    final (host, _) = await _filled(tester);
    await showPlugin(tester, _plugin, host, section: 'lists');
    await tapKey(tester, 'task-search');
    await typeInto(tester, 'search-text', 'sahne');
    await takeScreen(tester, 'aufgaben-suche');
    expect(find.text('Geburtstag vorbereiten'), findsOneWidget);
    await tapKey(tester, 'task-Geburtstag vorbereiten');
    await tapKey(tester, 'detail-menu');
    await tapKey(tester, 'detail-drop');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tapKey(tester, 'trash');
    await tapKey(tester, 'restore-Geburtstag vorbereiten');
    expect(
      TaskStore.of(host).today.map((t) => t.title),
      contains('Geburtstag vorbereiten'),
    );
    await end(tester, host);
  });

  testWidgets('Vikunja: ohne Netz, Konflikt, abgelaufenes Token', (
    tester,
  ) async {
    final (host, server) = await _filled(tester);
    final store = TaskStore.of(host);
    await showPlugin(tester, _plugin, host);
    server.down = const VikunjaFault(VikunjaTrouble.offline, 'Kein Netz');
    await tapKey(tester, 'tick-Heizung entlüften');
    await flow(tester);
    expect(find.byKey(const Key('remote-offline')), findsOneWidget);
    expect(find.textContaining('Eine Änderung wartet'), findsOneWidget);
    await takeShot(tester, 'aufgaben-ohne-netz');
    server.down = null;
    unawaited(store.refresh());
    await flow(tester);
    expect(find.byKey(const Key('remote-offline')), findsNothing);

    final task = store.tasks.firstWhere((t) => t.title == 'Rauchmelder prüfen');
    server.tasks[int.parse(task.key)]!['title'] = 'Von Bert';
    unawaited(store.change(task, {F.title: 'Von mir'}));
    await flow(tester);
    await tapKey(tester, 'problems');
    await takeScreen(tester, 'aufgaben-konflikt');
    expect(find.text('Bei dir: Von mir'), findsOneWidget);
    expect(find.text('In Vikunja: Von Bert'), findsOneWidget);
    await tapKey(tester, 'problem-insist');
    await flow(tester);
    expect(server.tasks[int.parse(task.key)]!['title'], 'Von mir');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    server.locked = true;
    unawaited(store.refresh());
    await flow(tester);
    await takeShot(tester, 'aufgaben-token-abgelaufen');
    expect(find.byKey(const Key('remote-again')), findsOneWidget);
    await end(tester, host);
  });

  testWidgets('Verschieben nach Vikunja fragt vorher', (tester) async {
    final (host, server) = await _filled(tester);
    await showPlugin(tester, _plugin, host);
    await tester.longPress(find.byKey(const Key('task-Müll rausbringen')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('In andere Liste'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'pick-Garten');
    expect(find.textContaining('nicht Ende-zu-Ende'), findsOneWidget);
    expect(server.tasks, hasLength(2));
    await tapKey(tester, 'kit-confirm');
    unawaited(TaskStore.of(host).refresh());
    await flow(tester);
    expect(server.tasks, hasLength(3));
    await end(tester, host);
  });

  testWidgets('340 Pixel und doppelt so große Schrift', (tester) async {
    final (host, _) = await _filled(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final section in ['today', 'upcoming', 'lists']) {
      await showPlugin(
        tester,
        _plugin,
        host,
        section: section,
        size: const Size(340, 700),
      );
      await takeShot(tester, 'aufgaben-gross-$section');
    }
    await showPlugin(tester, _plugin, host, size: const Size(340, 700));
    await tapKey(tester, 'task-Geburtstag vorbereiten');
    await typeInto(tester, 'step-text', 'Noch ein Schritt');
    await end(tester, host);
  });

  testWidgets('Vorlesen nennt Aufgabe und Zustand', (tester) async {
    final handle = tester.ensureSemantics();
    final (host, _) = await _filled(tester);
    await showPlugin(tester, _plugin, host);
    expect(
      tester.getSemantics(find.byKey(const Key('tick-Müll rausbringen'))),
      isSemantics(
        label: 'Müll rausbringen',
        hasCheckedState: true,
        isChecked: false,
        hasTapAction: true,
      ),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
    await end(tester, host);
  });

  testWidgets('Kachel und Einstellungen', (tester) async {
    final (host, _) = await _filled(tester);
    await showPlugin(
      tester,
      _plugin,
      host,
      body: Builder(
        builder: (context) => PageList(
          children: [
            _plugin.buildTile(context, host)!,
            _plugin.buildSettings(context, host)!,
          ],
        ),
      ),
    );
    expect(find.text('4 für heute'), findsOneWidget);
    await tapKey(tester, 'names');
    expect(TaskStore.of(host).namesTasks, isTrue);
    await end(tester, host);
  });

  testWidgets('Ohne Vikunja: Weg zum Verbinden', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host, section: 'lists');
    await takeShot(tester, 'aufgaben-vikunja-verbinden');
    expect(find.byKey(const Key('connect-vikunja')), findsOneWidget);
    await end(tester, host);
  });

  testWidgets('Zugleich geänderte Notiz: beide Fassungen bleiben', (
    tester,
  ) async {
    final (host, _) = await _filled(tester);
    final store = TaskStore.of(host);
    await showPlugin(tester, _plugin, host);
    await tapKey(tester, 'task-Geburtstag vorbereiten');
    await tester.tap(find.byKey(const Key('detail-note')));
    await tester.enterText(find.byKey(const Key('detail-note')), 'Von mir');
    final task = store.today.firstWhere((t) => t.title.startsWith('Geburts'));
    unawaited(store.change(task, {F.note: 'Von Bert'}));
    await tester.pump(const Duration(seconds: 1));
    await flow(tester);
    expect(store.task(task.id)!.note, 'Von mir\n\nAndere Fassung:\nVon Bert');
    await end(tester, host);
  });

  testWidgets('Entzogener Zugang: Ungesendetes wird genannt', (tester) async {
    final (host, server) = await _filled(tester);
    await showPlugin(tester, _plugin, host);
    server.down = const VikunjaFault(VikunjaTrouble.offline, 'Kein Netz');
    await tapKey(tester, 'tick-Heizung entlüften');
    await flow(tester);
    expect(_plugin.unsent(host, 's1'), 'eine Änderung an deinen Aufgaben');
    host
      ..serviceList = const []
      ..changed();
    await flow(tester);
    await takeShot(tester, 'aufgaben-getrennt');
    await tapKey(tester, 'orphan-drop');
    await tapKey(tester, 'kit-confirm');
    await flow(tester);
    expect(find.byKey(const Key('orphan-drop')), findsNothing);
    expect(host.stored.keys.where((k) => k.startsWith('vikunja.')), isEmpty);
    await end(tester, host);
  });

  testWidgets('Entzogener Zugang: nur Ungesendetes bleibt liegen', (
    tester,
  ) async {
    final (host, server) = await _filled(tester);
    await showPlugin(tester, _plugin, host);
    server.down = const VikunjaFault(VikunjaTrouble.offline, 'Kein Netz');
    await tapKey(tester, 'tick-Heizung entlüften');
    await flow(tester);
    expect('${host.stored['vikunja.s1']}', contains('Rauchmelder'));
    host
      ..serviceList = const []
      ..changed();
    await flow(tester);
    final left = jsonDecode(host.stored['vikunja.s1']!) as Map;
    expect(left.keys, unorderedEquals(['name', 'ops', 'missing']));
    expect('$left', isNot(contains('Rauchmelder')));
    await end(tester, host);
  });

  testWidgets('Verworfen: vom Dienst bleibt nichts auf dem Gerät', (
    tester,
  ) async {
    final (host, server) = await _filled(tester);
    await showPlugin(tester, _plugin, host);
    server.down = const VikunjaFault(VikunjaTrouble.offline, 'Kein Netz');
    await tapKey(tester, 'tick-Heizung entlüften');
    await flow(tester);
    final gone = _plugin.forgetService(host, 's1');
    await flow(tester);
    await tester.runAsync(() => gone);
    expect(host.stored['vikunja.s1'], isNull);
    host
      ..serviceList = const []
      ..changed();
    await flow(tester);
    expect(host.stored['vikunja.s1'], isNull);
    expect(find.byKey(const Key('orphan-drop')), findsNothing);
    await end(tester, host);
  });

  /// Öffnet die Mitglieder der geteilten Liste „Urlaub“.
  Future<String> openMembers(
    WidgetTester tester,
    FakePluginHost host,
    List<PluginMember> others,
  ) async {
    final list = TaskStore.of(host).lists.firstWhere((l) => l.name == 'Urlaub');
    host.membersIn[list.place] = [
      PluginMember(user: host.me, isOwn: true, moderates: true),
      ...others,
    ];
    host.changed();
    await showPlugin(tester, _plugin, host, section: 'lists');
    await tapKey(tester, 'list-Urlaub');
    await tapKey(tester, 'list-members');
    await tapKey(tester, 'list-leave');
    return list.place;
  }

  testWidgets('Letzte Aufsicht gibt sie vor dem Verlassen weiter', (
    tester,
  ) async {
    final (host, _) = await _filled(tester);
    final place = await openMembers(tester, host, const [
      PluginMember(user: bert),
      PluginMember(user: cem, invited: true),
    ]);
    // Wer nur eingeladen ist, kann noch nichts übernehmen.
    expect(find.byKey(Key('heir-${cem.id}')), findsNothing);
    await takeScreen(tester, 'aufgaben-aufsicht');
    expect(host.joined.map((b) => b.id), contains(place));
    await tapKey(tester, 'heir-${bert.id}');
    expect(host.heirs, [(place, bert.id)]);
    expect(host.joined.map((b) => b.id), isNot(contains(place)));
    await end(tester, host);
  });

  testWidgets('Mit zweiter Aufsicht verlassen ändert keine Rechte', (
    tester,
  ) async {
    final (host, _) = await _filled(tester);
    final place = await openMembers(tester, host, const [
      PluginMember(user: bert, moderates: true),
    ]);
    await tapKey(tester, 'kit-confirm');
    expect(host.moderators, isEmpty);
    expect(host.joined.map((b) => b.id), isNot(contains(place)));
    await end(tester, host);
  });

  testWidgets('Ausgeschlossene wieder einladen fragt nach', (tester) async {
    final (host, _) = await _filled(tester);
    final list = TaskStore.of(host).lists.firstWhere((l) => l.name == 'Urlaub');
    host.excluded.add((list.place, bert.id));
    await showPlugin(tester, _plugin, host, section: 'lists');
    await tapKey(tester, 'list-Urlaub');
    await tapKey(tester, 'list-members');
    Future<void> invite() async {
      await tapKey(tester, 'member-invite');
      await typeInto(tester, 'kit-text', bert.id);
      await tapKey(tester, 'kit-text-ok');
    }

    await invite();
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(host.invited, isEmpty);
    expect(find.text('Eingeladen: ${bert.id}'), findsNothing);
    await invite();
    await tapKey(tester, 'kit-confirm');
    expect(host.invited, [(list.place, bert.id)]);
    expect(find.text('Eingeladen: ${bert.id}'), findsOneWidget);
    await end(tester, host);
  });

  testWidgets('Neu dabei: die leere Liste erklärt sich', (tester) async {
    final host = _host();
    host.joined.add(testBoard(kind: 'shared', data: const {'v': 1}));
    await showPlugin(tester, _plugin, host, section: 'lists');
    await tapKey(tester, 'list-Gemeinsame Liste');
    expect(find.textContaining('Bist du neu dabei?'), findsOneWidget);
    await takeScreen(tester, 'aufgaben-neu-dabei');
    await end(tester, host);
  });

  testWidgets('dunkel: Listen und Einzelheiten', (tester) async {
    final (host, _) = await _filled(tester);
    for (final (name, size) in const [
      ('', Size(390, 844)),
      ('-breit', Size(1200, 800)),
    ]) {
      await showPlugin(
        tester,
        _plugin,
        host,
        section: 'lists',
        brightness: Brightness.dark,
        size: size,
      );
      await takeShot(tester, 'aufgaben-listen$name-dunkel');
      await showPlugin(
        tester,
        _plugin,
        host,
        brightness: Brightness.dark,
        size: size,
      );
      await tapKey(tester, 'task-Geburtstag vorbereiten');
      await takeScreen(tester, 'aufgaben-einzelheiten$name-dunkel');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
    }
    await end(tester, host);
  });
}
