import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/neighbors/neighbors_plugin.dart';
import 'package:messenger/src/plugins/neighbors/note.dart';
import 'package:messenger/src/plugins/neighbors/store.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/shots.dart';

const _plugin = NeighborsPlugin();

Map<String, dynamic> _note(
  NoteType type,
  String title, {
  String text = '',
  int days = 5,
  bool done = false,
}) => Note(
  type: type,
  title: title,
  text: text,
  until: DateTime.now().add(Duration(days: days)),
  done: done,
).toData();

Map<String, dynamic> _echo(
  String key,
  PluginUser owner,
  String title, {
  NoteType type = NoteType.idea,
  String text = '',
}) => {
  'note': key,
  'owner': owner.id,
  'of': Note(type: type, title: title, text: text, until: DateTime(2026)).mark,
};

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  setUpAll(loadShotFonts);

  group('Termine', () {
    final bins = Fact(
      type: FactType.bins,
      title: 'Biotonne',
      first: DateTime(2026, 3, 2),
      weeks: 2,
    );

    test('wiederholen sich, auch über die Zeitumstellung', () {
      expect(bins.next(DateTime(2026, 3, 2, 18)), DateTime(2026, 3, 2));
      expect(bins.next(DateTime(2026, 3, 3)), DateTime(2026, 3, 16));
      expect(bins.next(DateTime(2026, 3, 29, 23)), DateTime(2026, 3, 30));
      expect(bins.next(DateTime(2026, 2, 1)), DateTime(2026, 3, 2));
    });

    test('ohne Wiederholung gibt es danach keinen mehr', () {
      final once = Fact(
        type: FactType.other,
        title: 'Ablesung',
        first: DateTime(2026, 3, 2),
      );
      expect(once.next(DateTime(2026, 3, 2)), DateTime(2026, 3, 2));
      expect(once.next(DateTime(2026, 3, 3)), isNull);
    });
  });

  test('Ein Zettel hängt nie länger als vorgesehen', () {
    final note = Note.of(
      testCard(noteKind, _note(NoteType.need, 'x', days: 900)),
    )!;
    expect(
      note.until.isBefore(DateTime.now().add(const Duration(days: 61))),
      isTrue,
    );
    expect(Note.of(testCard(noteKind, {'type': 'x', 'title': 'y'})), isNull);
  });

  group('Mit Nachbarn', () {
    late FakePluginHost host;
    late NeighborStore store;

    setUp(() async {
      host = FakePluginHost()
        ..clock = DateTime.now
        ..joined = [testBoard()];
      store = NeighborStore.of(host);
      await _settle();
      await _settle();
    });
    tearDown(() => NeighborStore.slot.close(host));

    test('anschließen und zurücknehmen, jeder zählt einmal', () async {
      host
        ..addCard(testCard(noteKind, _note(NoteType.idea, 'Hoffest')))
        ..addCard(testCard(echoKind, _echo('k1', bert, 'Hoffest'), sender: cem))
        ..addCard(
          testCard(
            echoKind,
            _echo('k1', bert, 'Hoffest'),
            key: 'nochmal',
            sender: cem,
          ),
        );
      await _settle();
      final note = store.open.single;
      expect(store.echoes(note), hasLength(1));
      await store.echo(note, 'Dabei');
      await _settle();
      expect(store.echoes(note), hasLength(2));
      await store.echo(note, 'Dabei');
      await _settle();
      expect(store.echoes(note).single.sender.name, 'Cem');
    });

    test('nur gewünschte Arten melden sich, jede einmal', () async {
      final at = DateTime.now().add(const Duration(seconds: 1));
      host
        ..addCard(testCard(noteKind, _note(NoteType.idea, 'Hoffest'), at: at))
        ..addCard(
          testCard(
            noteKind,
            _note(NoteType.parcel, 'Paket für Anna'),
            key: 'p',
            at: at,
          ),
        );
      await _settle();
      host.changed();
      await _settle();
      expect(host.notes, ['Bert, Paket angenommen: Paket für Anna']);
    });

    test(
      'das Regal wird geändert statt verdoppelt und lässt sich leeren',
      () async {
        await store.setShelf(boardId, ['Leiter']);
        await _settle();
        await store.setShelf(boardId, ['Leiter', 'Zelt']);
        await _settle();
        expect(store.myShelf(boardId)!.value.things, ['Leiter', 'Zelt']);
        expect(host.cardsIn[boardId], hasLength(1));
        await store.setShelf(boardId, []);
        await _settle();
        expect(store.shelves, isEmpty);
      },
    );
  });

  group('Ansicht', () {
    Future<FakePluginHost> fill(WidgetTester tester) async {
      final host = FakePluginHost()
        ..clock = DateTime.now
        ..joined = [testBoard(name: 'Lindenstraße 5', members: 14)];
      addTearDown(() => NeighborStore.slot.close(host));
      final now = DateTime.now();
      var n = 0;
      void add(String kind, Map<String, dynamic> data, PluginUser who) =>
          host.addCard(
            testCard(
              kind,
              data,
              key: 'k${n++}',
              sender: who,
              at: now.subtract(Duration(hours: n * 5)),
            ),
          );
      add(
        noteKind,
        _note(
          NoteType.notice,
          'Morgen von 9 bis 12 Uhr kein Wasser',
          text: 'Laut Aushang der Stadtwerke. Bitte vorher etwas abfüllen.',
        ),
        bert,
      );
      add(
        noteKind,
        _note(NoteType.parcel, 'Ich habe ein Paket angenommen'),
        cem,
      );
      add(
        noteKind,
        _note(NoteType.need, 'Kann jemand am Samstag beim Schrank anfassen?'),
        anna,
      );
      add(
        echoKind,
        _echo(
          'k0',
          bert,
          'Morgen von 9 bis 12 Uhr kein Wasser',
          type: NoteType.notice,
          text: 'Laut Aushang der Stadtwerke. Bitte vorher etwas abfüllen.',
        ),
        cem,
      );
      add(
        echoKind,
        _echo(
          'k2',
          anna,
          'Kann jemand am Samstag beim Schrank anfassen?',
          type: NoteType.need,
        ),
        bert,
      );
      add(shelfKind, {
        'things': ['Bohrmaschine', 'Leiter, 3 Meter', 'Raclette für 8'],
      }, bert);
      add(shelfKind, {
        'things': ['Zelt', 'Nähmaschine'],
      }, cem);
      add(
        factKind,
        Fact(
          type: FactType.bins,
          title: 'Biotonne',
          first: now.add(const Duration(days: 1)),
          weeks: 2,
        ).toData(),
        bert,
      );
      add(
        factKind,
        const Fact(
          type: FactType.contact,
          title: 'Hausmeister Herr Krüger',
          text: 'Montag bis Freitag, 8 bis 16 Uhr, 05151 123456',
        ).toData(),
        cem,
      );
      return host;
    }

    for (final section in ['street', 'shelf', 'facts']) {
      testWidgets('$section passt auf Telefon und Fenster', (tester) async {
        final host = await fill(tester);
        for (final size in const [
          Size(340, 700),
          Size(390, 844),
          Size(1200, 800),
        ]) {
          await showPlugin(tester, _plugin, host, section: section, size: size);
          expect(tester.takeException(), isNull);
          await takeShot(tester, 'neighbors-$section-${size.width.round()}');
        }
        NeighborStore.slot.close(host);
      });
    }

    testWidgets('dunkel', (tester) async {
      final host = await fill(tester);
      for (final section in ['street', 'shelf', 'facts']) {
        await showPlugin(
          tester,
          _plugin,
          host,
          section: section,
          brightness: Brightness.dark,
        );
        expect(tester.takeException(), isNull);
        await takeShot(tester, 'neighbors-$section-dark');
      }
      NeighborStore.slot.close(host);
    });

    testWidgets('Zettel aufhängen und beantworten', (tester) async {
      final host = await fill(tester);
      await showPlugin(tester, _plugin, host, size: const Size(400, 1600));
      await tapKey(tester, 'note-new');
      await tapKey(tester, 'type-borrow');
      await typeInto(tester, 'note-title', 'Hat jemand eine Säge?');
      await takeShot(tester, 'neighbors-new');
      await tapKey(tester, 'form-save');
      expect(find.text('Hat jemand eine Säge?'), findsOneWidget);

      await tester.tap(find.text('Morgen von 9 bis 12 Uhr kein Wasser'));
      await tester.pumpAndSettle();
      await takeShot(tester, 'neighbors-note');
      await tapKey(tester, 'note-echo');
      expect(find.textContaining('zurücknehmen'), findsOneWidget);
      await tapKey(tester, 'note-answer');
      expect(host.openedChats, hasLength(1));
      expect(host.chatList.single.about['owner'], bert.id);
      NeighborStore.slot.close(host);
    });

    testWidgets('Eine leere Wohnung wird nicht beiläufig gemeldet', (
      tester,
    ) async {
      final host = await fill(tester);
      await showPlugin(tester, _plugin, host, size: const Size(400, 1600));
      final before = host.cardsIn[boardId]!.length;
      await tapKey(tester, 'note-new');
      await tapKey(tester, 'type-need');
      await typeInto(tester, 'note-title', 'Wir sind im Urlaub, wer gießt?');
      await tapKey(tester, 'form-save');
      expect(find.text('Abwesenheit öffentlich machen?'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(host.cardsIn[boardId], hasLength(before));
      NeighborStore.slot.close(host);
    });

    /// Ein eigener Zettel in zwei Fassungen, wie nach dem Erneuern.
    FakePluginHost twice() => FakePluginHost()
      ..joined = [testBoard()]
      ..addCard(
        testCard(
          noteKind,
          _note(NoteType.need, 'Meins'),
          id: 'alt',
          sender: anna,
          at: DateTime.now().subtract(const Duration(hours: 2)),
        ),
      )
      ..addCard(
        testCard(
          noteKind,
          _note(NoteType.need, 'Meins'),
          id: 'neu',
          sender: anna,
        ),
      );

    testWidgets('Entfernen holt keine alte Fassung zurück', (tester) async {
      final host = twice();
      await showPlugin(tester, _plugin, host, size: const Size(400, 1200));
      await tester.tap(find.text('Meins'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'card-menu-neu');
      await tester.tap(find.text('Entfernen'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'kit-confirm');
      expect(host.cardsIn[boardId], isEmpty);
      NeighborStore.slot.close(host);
    });

    testWidgets('Beim Verlassen bleibt nichts zurück', (tester) async {
      final host = twice();
      await showPlugin(tester, _plugin, host, size: const Size(400, 1200));
      await tester.tap(find.byIcon(Icons.chevron_right).first);
      await tester.pumpAndSettle();
      await tapKey(tester, 'board-menu-$boardId');
      await tester.tap(find.text('Verlassen'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'board-leave-clean');
      expect(host.cardsIn[boardId], isEmpty);
      expect(host.joined, isEmpty);
      NeighborStore.slot.close(host);
    });

    testWidgets('Ohne Nachbarschaft beginnt es mit der Suche', (tester) async {
      final host = FakePluginHost()
        ..listed = [
          testBoard(id: '!dorf:x', name: 'Dorf', access: BoardAccess.sealed),
        ];
      await showPlugin(tester, _plugin, host);
      await takeShot(tester, 'neighbors-start');
      await tapKey(tester, 'board-create');
      await typeInto(tester, 'board-name', 'Haus am Lindenplatz');
      await tapKey(tester, 'board-ok');
      expect(host.joined.single.access, BoardAccess.closed);
      expect(find.byKey(const Key('note-new')), findsOneWidget);
      NeighborStore.slot.close(host);
    });
  });
}
