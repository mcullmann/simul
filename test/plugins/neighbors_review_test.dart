import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/neighbors/check.dart';
import 'package:messenger/src/plugins/neighbors/invite_code.dart';
import 'package:messenger/src/plugins/neighbors/loan.dart';
import 'package:messenger/src/plugins/neighbors/neighbors_plugin.dart';
import 'package:messenger/src/plugins/neighbors/note.dart';
import 'package:messenger/src/plugins/neighbors/store.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/shots.dart';

/// Was die Prüfung gegen die Konkurrenz und auf Missbrauch verlangt.
const _plugin = NeighborsPlugin();
const _chat = PluginChat(
  id: '!c:matrix.test',
  name: 'Bert',
  peer: '@bert:matrix.test',
);

DateTime _ago(int days) => DateTime.now().subtract(Duration(days: days));

Note _note(
  NoteType type,
  String title, {
  bool urgent = false,
  int days = 5,
  DateTime? at,
}) => Note(
  type: type,
  title: title,
  urgent: urgent,
  until: DateTime.now().add(Duration(days: days)),
  at: at,
);

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

PluginCard _edited(PluginCard old, Map<String, dynamic> data) => PluginCard(
  id: old.id,
  roomId: old.roomId,
  kind: old.kind,
  data: jsonDecode(jsonEncode({...old.data, ...data})) as Map<String, dynamic>,
  text: '',
  sender: old.sender,
  at: old.at,
  isOwn: old.isOwn,
  edited: true,
);

void main() {
  setUpAll(loadShotFonts);

  late FakePluginHost host;
  setUp(() {
    host = FakePluginHost()
      ..clock = DateTime.now
      ..joined = [testBoard()];
  });
  tearDown(() {
    NeighborStore.slot.close(host);
    NeighborStore.clock = DateTime.now;
  });

  Future<NeighborStore> open() async {
    final store = NeighborStore.of(host);
    await _settle();
    return store;
  }

  void add(
    String kind,
    Map<String, dynamic> data, {
    PluginUser who = bert,
    String key = 'k1',
    DateTime? at,
    String room = boardId,
    String? id,
  }) => host.addCard(
    testCard(kind, data, sender: who, key: key, at: at, room: room, id: id),
  );

  void replace(String kind, Map<String, dynamic> data) {
    for (final cards in host.cardsIn.values) {
      final i = cards.indexWhere((c) => c.kind == kind);
      if (i >= 0) cards[i] = _edited(cards[i], data);
    }
    host.changed();
  }

  group('Bleiben und Verschwinden', () {
    const fact = Fact(type: FactType.contact, title: 'Hausmeister');

    test('Wissenswertes bleibt nach 400 Tagen', () async {
      add(factKind, fact.toData(), at: _ago(400));
      expect((await open()).facts, hasLength(1));
    });

    test('eigenes Altes wird neu eingestellt, ohne sich zu ändern', () async {
      add(factKind, fact.toData(), who: anna, at: _ago(100));
      add(noteKind, _note(NoteType.ask, 'Neu').toData());
      final store = await open();
      await store.tidy();
      final card = host.cardsIn[boardId]!.singleWhere(
        (c) => c.kind == factKind,
      );
      expect(card.at.isAfter(_ago(1)), isTrue);
      expect(store.facts.single.value.title, 'Hausmeister');
    });

    test('eigene abgelaufene Zettel verschwinden samt Antworten', () async {
      add(
        noteKind,
        _note(NoteType.need, 'alt', days: -3).toData(),
        who: anna,
        at: _ago(10),
      );
      add(
        replyKind,
        {'note': 'k1', 'owner': anna.id, 'text': 'Danke'},
        who: anna,
        key: 'r',
        at: _ago(9),
      );
      add(noteKind, _note(NoteType.ask, 'Neu').toData());
      final store = await open();
      await store.tidy();
      expect(host.cardsIn[boardId]!.single.sender.id, bert.id);
    });

    test('eine Uhr ein Jahr voraus löscht nichts, das noch läuft', () async {
      add(noteKind, _note(NoteType.need, 'läuft').toData(), who: anna);
      add(factKind, fact.toData(), who: anna, key: 'f');
      add(noteKind, _note(NoteType.ask, 'Neu').toData());
      NeighborStore.clock = () => DateTime.now().add(const Duration(days: 365));
      final store = await open();
      final before = host.cardsIn[boardId]!.map((c) => c.id).toList();
      await store.tidy();
      expect(host.cardsIn[boardId]!.map((c) => c.id), before);
    });

    test('ein verlängerter Zettel bleibt mit seinen Antworten', () async {
      add(
        noteKind,
        _note(NoteType.lost, 'Katze', days: -3).toData(),
        who: anna,
        at: _ago(70),
      );
      add(
        replyKind,
        {'note': 'k1', 'owner': anna.id, 'text': 'Danke'},
        who: anna,
        key: 'r',
        at: _ago(69),
      );
      final store = await open();
      await store.extend(store.past.single);
      await _settle();
      await store.tidy();
      expect(store.replies(store.open.single), hasLength(1));
    });
  });

  group('Melden', () {
    test('auch was verspätet eintrifft, jedes einmal', () async {
      await open();
      final now = DateTime.now();
      for (final (key, seconds) in [('a', 20), ('b', 10)]) {
        add(
          noteKind,
          _note(NoteType.notice, key).toData(),
          key: key,
          at: now.add(Duration(seconds: seconds)),
        );
        await _settle();
      }
      host.changed();
      await _settle();
      expect(host.notes, hasLength(2));
    });

    test('Eiliges nennt den Absender und je Person nur eins am Tag', () async {
      await open();
      final now = DateTime.now();
      for (final (key, seconds) in [('a', 1), ('b', 2)]) {
        add(
          noteKind,
          _note(NoteType.notice, 'Alarm $key', urgent: true).toData(),
          key: key,
          at: now.add(Duration(seconds: seconds)),
        );
        await _settle();
      }
      expect(host.notes.where((n) => n.startsWith('Eilig')), [
        'Eilig von Bert: Alarm a',
      ]);
    });
  });

  group('Fälschen', () {
    test('eine Zustimmung gilt nicht für geänderten Text', () async {
      final note = _note(NoteType.idea, 'Hoffest im Juni');
      add(noteKind, note.toData());
      add(echoKind, {
        'note': 'k1',
        'owner': bert.id,
        'of': note.mark,
      }, who: cem);
      final store = await open();
      expect(store.echoes(store.open.single), hasLength(1));
      replace(noteKind, {'title': 'Hausmeister entlassen'});
      await _settle();
      expect(store.echoes(store.open.single), isEmpty);
    });

    test('eine fremde Gruppe zum eigenen Zettel wird nicht benutzt', () async {
      final note = _note(NoteType.idea, 'Hoffest');
      host.chatList = [
        PluginChat(
          id: '!falle:x',
          name: 'Falle',
          isGroup: true,
          founder: cem.id,
          about: {'about': 'k1', 'owner': anna.id},
        ),
      ];
      add(noteKind, note.toData(), who: anna);
      add(echoKind, {
        'note': 'k1',
        'owner': anna.id,
        'of': note.mark,
      }, who: cem);
      final store = await open();
      await store.gather(store.open.single, name: 'Hoffest');
      expect(host.invited.where((i) => i.$1 == '!falle:x'), isEmpty);
      expect(host.invited.single.$2, cem.id);
    });

    test('nur der Besitzer sagt Hilfe zu, nur dem, der helfen will', () async {
      final note = _note(NoteType.need, 'Schrank');
      final target = {'note': 'k1', 'owner': bert.id};
      add(noteKind, note.toData());
      add(acceptKind, {...target, 'helper': cem.id}, who: cem, key: 'x');
      final store = await open();
      add(echoKind, {...target, 'of': note.mark}, who: cem);
      await _settle();
      expect(store.helperOf(store.open.single), isNull);
      add(acceptKind, {...target, 'helper': cem.id}, key: 'y');
      await _settle();
      expect(store.helperOf(store.open.single)!.id, cem.id);
    });

    test('ein Verleih zählt erst bestätigt und nur unverändert', () async {
      host.chatList = [_chat];
      final store = await open();
      final back = DateTime.now().add(const Duration(days: 1));
      add(loanKind, {
        'thing': '300 Euro',
        'back': back.millisecondsSinceEpoch,
      }, room: _chat.id);
      await _settle();
      expect(store.loans.open, isEmpty);

      final loan = Loan.of(host.cardsIn[_chat.id]!.single)!;
      add(
        agreeKind,
        {'for': 'k1', 'owner': bert.id, 'of': loan.mark},
        who: anna,
        key: 'ok',
        room: _chat.id,
      );
      await _settle();
      expect(store.loans.open.single.thing, '300 Euro');

      replace(loanKind, {'thing': '900 Euro'});
      await _settle();
      expect(store.loans.open.map((l) => l.thing), isNot(contains('900 Euro')));
    });
  });

  test('Beginn und Ende eines Verleihs stehen am Regal, je einmal', () async {
    host.chatList = [_chat];
    final store = await open();
    await store.setShelf(boardId, ['Leiter', 'Zelt']);
    add(
      loanKind,
      {
        'thing': 'Leiter',
        'back': DateTime.now()
            .add(const Duration(days: 3))
            .millisecondsSinceEpoch,
      },
      who: anna,
      room: _chat.id,
    );
    final loan = Loan.of(host.cardsIn[_chat.id]!.single)!;
    add(
      agreeKind,
      {'for': 'k1', 'owner': anna.id, 'of': loan.mark},
      key: 'ok',
      room: _chat.id,
    );
    await _settle();
    expect(store.myShelf(boardId)!.value.out, {'Leiter'});
    await store.loans.giveBack(store.loans.open.single);
    await _settle();
    expect(store.myShelf(boardId)!.value.out, isEmpty);
  });

  test('Ein Paket wird nur der Person selbst gemeldet', () async {
    final store = await open();
    await store.tellParcel(cem.id, '');
    expect(host.cardsIn[boardId], anyOf(isNull, isEmpty));
    final chat = host.chatList.single;
    expect(chat.peer, cem.id);
    expect(host.cardsIn[chat.id]!.single.text, contains('Paket'));
    await store.tellParcel(cem.id, 'Noch eins');
    expect(host.chatList, hasLength(1));
    expect(host.cardsIn[chat.id], hasLength(2));
  });

  test('Verdacht und Abwesenheit fallen auf, Alltägliches nicht', () {
    expect(soundsSuspicious('Verdächtiger Mann im Hof'), isTrue);
    expect(soundsSuspicious('Das Rad wurde aus dem Keller geholt'), isFalse);
    expect(soundsAway('Wir sind nächste Woche weg'), isTrue);
    expect(soundsAway('Hat jemand eine Leiter?'), isFalse);
  });

  test('Der Aushang für den Hausflur nennt nur die Adresse', () {
    final svg = invitePoster('#a<b:matrix.test');
    expect(svg, contains('#a&lt;b:matrix.test'));
    expect(svg, isNot(contains('Lindenstraße')));
  });

  group('Ansicht', () {
    Future<void> show(
      WidgetTester tester, {
      String section = 'street',
      Size size = const Size(400, 1600),
    }) => showPlugin(tester, _plugin, host, section: section, size: size);

    testWidgets('Entfernen im Menü holt keine alte Fassung zurück', (
      tester,
    ) async {
      final data = _note(NoteType.need, 'Meins').toData();
      add(noteKind, data, who: anna, id: r'$alt', at: _ago(1));
      add(noteKind, data, who: anna, id: r'$neu');
      await show(tester);
      await tester.tap(find.text('Meins'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Mehr'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Entfernen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Entfernen').last);
      await tester.pumpAndSettle();
      expect(host.cardsIn[boardId], isEmpty);
      NeighborStore.slot.close(host);
    });

    testWidgets('Hilfe annehmen öffnet das Gespräch', (tester) async {
      final note = _note(NoteType.need, 'Schrank tragen');
      add(noteKind, note.toData(), who: anna);
      add(echoKind, {
        'note': 'k1',
        'owner': anna.id,
        'of': note.mark,
      }, who: cem);
      await show(tester);
      await tester.tap(find.text('Schrank tragen'));
      await tester.pumpAndSettle();
      await takeShot(tester, 'neighbors-accept');
      await tapKey(tester, 'accept-${cem.id}');
      expect(host.openedChats, hasLength(1));
      expect(find.text('Cem hilft'), findsOneWidget);
      NeighborStore.slot.close(host);
    });

    testWidgets('Das Paketformular sagt nur einer Person Bescheid', (
      tester,
    ) async {
      host.membersIn[boardId] = const [
        PluginMember(user: anna, isOwn: true),
        PluginMember(user: cem),
      ];
      await show(tester);
      await tapKey(tester, 'note-new');
      await takeShot(tester, 'neighbors-types');
      await tapKey(tester, 'type-parcel');
      await takeShot(tester, 'neighbors-parcel');
      await tester.tap(find.text('Nicht in der Liste').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cem').last);
      await tester.pumpAndSettle();
      await tapKey(tester, 'form-save');
      expect(host.openedChats, hasLength(1));
      expect(host.cardsIn[boardId], anyOf(isNull, isEmpty));
      expect(find.byKey(const Key('note-new')), findsOneWidget);
      NeighborStore.slot.close(host);
    });

    testWidgets('Ein Müllkalender gibt nur Namen und Tage weiter', (
      tester,
    ) async {
      final day = DateTime.now().add(const Duration(days: 7));
      String two(int n) => '$n'.padLeft(2, '0');
      final stamp = '${day.year}${two(day.month)}${two(day.day)}';
      host.file = PluginFile(
        'abfuhr.ics',
        Uint8List.fromList(
          utf8.encode(
            'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:1\r\n'
            'DTSTART;VALUE=DATE:$stamp\r\nSUMMARY:Biotonne\r\n'
            'LOCATION:Lindenstraße 5\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n',
          ),
        ),
      );
      await show(tester, section: 'facts');
      await tapKey(tester, 'bins-import');
      await tapKey(tester, 'bins-file');
      await takeShot(tester, 'neighbors-bins');
      await tapKey(tester, 'form-save');
      final card = host.cardsIn[boardId]!.single;
      expect('${card.data}${card.text}', isNot(contains('Lindenstraße')));
      expect(
        Fact.of(card)!.days.single,
        DateTime(day.year, day.month, day.day),
      );
      expect(find.text('Biotonne'), findsOneWidget);
      NeighborStore.slot.close(host);
    });

    testWidgets('Wer die Aufsicht hat, regelt beim Gehen die Nachfolge', (
      tester,
    ) async {
      host
        ..joined = [testBoard(canModerate: true)]
        ..membersIn[boardId] = const [
          PluginMember(user: anna, isOwn: true, moderates: true),
          PluginMember(user: cem),
        ];
      await show(tester);
      await tester.tap(find.byIcon(Icons.chevron_right).first);
      await tester.pumpAndSettle();
      await tapKey(tester, 'people-$boardId');
      await takeShot(tester, 'neighbors-people');
      expect(find.byKey(Key('member-${cem.id}')), findsOneWidget);
      await tapKey(tester, 'people-invite');
      await tester.enterText(find.byType(TextField), bert.id);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Einladen').last);
      await tester.pumpAndSettle();
      expect(host.invited.single.$2, bert.id);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapKey(tester, 'board-menu-$boardId');
      await tester.tap(find.text('Verlassen'));
      await tester.pumpAndSettle();
      expect(host.joined, isNotEmpty);
      await tapKey(tester, 'heir-${cem.id}');
      expect(host.heirs.single.$2, cem.id);
      NeighborStore.slot.close(host);
    });

    testWidgets('Eine Anschrift im Namen fällt beim Gründen auf', (
      tester,
    ) async {
      host.joined = [];
      await show(tester);
      await tapKey(tester, 'board-create');
      await typeInto(tester, 'board-name', 'Lindenstraße 5');
      await takeShot(tester, 'neighbors-found');
      await tapKey(tester, 'board-ok');
      expect(find.text('Anschrift im Namen?'), findsOneWidget);
      expect(host.joined, isEmpty);
      NeighborStore.slot.close(host);
    });
  });
}
