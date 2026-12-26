import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';

import '../support/example_plugin.dart';
import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/shots.dart';

class _Store extends AreaStore {
  _Store(super.host);

  Object? value;

  @override
  Future<void> restore() async => value = await host.read('wert');

  @override
  bool keepsAlive(PluginCard card) => card.kind == 'note';

  List<Entry<String>> get notes => entries('note', (card) {
    final text = card.data.text('text');
    return text.isEmpty ? null : text;
  });
}

/// Sendet erst, wenn [gate] offen ist, wie eine langsame Leitung.
class _SlowHost extends FakePluginHost {
  Completer<void>? gate;

  @override
  Future<void> post(String roomId, CardDraft draft) async {
    await gate?.future;
    await super.post(roomId, draft);
  }
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  group('Fremde Angaben', () {
    test('werden geprüft und begrenzt', () {
      final data = <String, dynamic>{
        'text': '  ${'ä' * 300} ',
        'list': ['a', 3, ' a ', '', 'b'],
        'n': 7,
        'big': 900,
        'way': 'call',
        'time': 5,
      };
      expect(data.text('text', 10), 'ä' * 10);
      expect(data.text('n'), '');
      expect(data.texts('list'), ['a', 'b']);
      expect(data.whole('n', max: 9), 7);
      expect(data.whole('big', max: 9), isNull);
      expect(data.time('time'), isNull);
      expect(data.child('text'), isEmpty);
    });

    test('ein Ort ohne gültige Lage gilt nicht', () {
      expect(placeFrom({'name': 'X', 'lat': 200, 'lon': 1}), isNull);
      expect(placeFrom({'name': 'X', 'lat': double.nan, 'lon': 1}), isNull);
      expect(placeFrom({'name': 'X', 'lat': 50, 'lon': 9})!.name, 'X');
    });
  });

  group('Blockieren', () {
    for (final report in [true, false]) {
      testWidgets(report ? 'nach dem Melden' : 'ohne Melden', (tester) async {
        final host = FakePluginHost(me: anna);
        final card = testCard('note', const {'text': 'Hallo'});
        host.cardsIn[boardId] = [card];
        await showPlugin(
          tester,
          ExamplePlugin(),
          host,
          body: CardMenu(host: host, card: card),
        );
        await tapKey(tester, 'card-menu-${card.id}');
        await tester.tap(find.text('Person blockieren'));
        await tester.pumpAndSettle();
        await tapKey(tester, report ? 'block-report' : 'block-only');
        if (report) {
          expect(host.blocked, isEmpty);
          await typeInto(tester, 'kit-text', 'Beleidigung');
          await tapKey(tester, 'kit-text-ok');
        }
        expect(host.reports, hasLength(report ? 1 : 0));
        expect(host.blocked, [bert.id]);
      });
    }
  });

  group('Schutzhinweise', () {
    test('erkennen bekannte Maschen', () {
      expect(risksIn('Hallo Oma, das ist meine neue Handynummer'), [
        Risk.emergency,
      ]);
      expect(risksIn('Schick mir bitte den SMS-Code'), [Risk.code]);
      expect(risksIn('Installier mal AnyDesk'), [Risk.remote]);
      expect(
        risksIn('Überweis die Kaution vorab, Schlüssel kommt per Post'),
        contains(Risk.deposit),
      );
      expect(risksIn('Schick mir ein Foto vom Ausweis'), [Risk.papers]);
    });

    test('lassen Alltägliches in Ruhe', () {
      for (final text in [
        'Ich habe eine Bohrmaschine, komm gern vorbei',
        'Das Krankenhaus ist gleich um die Ecke',
        'Wann passt dir die Besichtigung?',
        'Meine Spinat-Lasagne ist fertig',
      ]) {
        expect(risksIn(text), isEmpty, reason: text);
      }
    });

    test('finden persönliche Angaben', () {
      expect(tooPersonal('Ruf an: 0170 1234567, Lindenstraße 5'), [
        'eine Telefonnummer',
        'eine genaue Adresse',
      ]);
      expect(tooPersonal('Baujahr 1998, 3 Zimmer'), isEmpty);
    });
  });

  test('Zeitangaben', () {
    final now = DateTime(2026, 12, 24, 1);
    expect(showAgo(now, now: now), 'gerade eben');
    expect(showAgo(DateTime(2026, 12, 23, 22), now: now), 'gestern');
    expect(showAgo(DateTime(2026, 12, 20, 9), now: now), 'vor 4 Tagen');
    expect(showDay(DateTime(2027, 1, 2), now: now), 'Sa 2.1.2027');
  });

  group('Einträge', () {
    late FakePluginHost host;
    late _Store store;

    Future<void> open({
      int members = 3,
      BoardAccess? access,
      FakePluginHost? on,
    }) async {
      host = (on ?? FakePluginHost())
        ..joined = [
          testBoard(members: members, access: access ?? BoardAccess.closed),
        ];
      store = _Store(host);
      await _settle();
      await _settle();
    }

    tearDown(() => store.dispose());

    test(
      'zählen je Absender und Kennung einmal, die jüngste Fassung',
      () async {
        await open();
        final now = DateTime.now();
        host
          ..addCard(testCard('note', {'text': 'alt'}, id: 'a'))
          ..addCard(testCard('note', {'text': 'neu'}, id: 'b', at: now))
          ..addCard(testCard('note', {'text': 'fremd'}, sender: cem))
          ..addCard(testCard('note', {}, key: 'k2'))
          ..addCard(testCard('other', {'text': 'x'}, key: 'k3'));
        await _settle();
        expect({for (final n in store.notes) n.value}, {'neu', 'fremd'});
      },
    );

    test('ein vorgetäuschter Beginn in der Zukunft zählt nicht', () async {
      await open();
      final at = DateTime(2026, 12, 1);
      host.addCard(
        testCard('note', {
          'text': 'x',
          'since': DateTime(2050).millisecondsSinceEpoch,
        }, at: DateTime.now()),
      );
      await _settle();
      expect(store.notes.single.since.isAfter(DateTime.now()), isFalse);
      expect(at.isBefore(store.notes.single.since), isTrue);
    });

    test('Neues hält das Erneuern von Älterem nicht auf', () async {
      await open();
      await store.publish(boardId, 'note', {'text': 'alt'}, text: 'alt');
      await _settle();
      host
        ..joined = [testBoard(members: 4)]
        ..changed();
      await _settle();
      await store.publish(boardId, 'note', {'text': 'neu'}, text: 'neu');
      await _settle();
      // Drei konnten das Ältere lesen, das Vierte noch nicht.
      expect(host.stored['kit.shared'], contains('"members":3'));
    });

    test('behalten beim Ändern Kennung und Beginn', () async {
      await open();
      await store.publish(boardId, 'note', {'text': 'eins'}, text: 'eins');
      await _settle();
      final before = store.notes.single;
      await store.revise(before, {'text': 'zwei'}, text: 'zwei');
      await _settle();
      final after = store.notes.single;
      expect(after.value, 'zwei');
      expect(after.id, before.id);
      expect(after.since, before.since);
    });

    test(
      'werden für neue Mitglieder erneuert, ohne nach oben zu rutschen',
      () async {
        await open();
        await store.publish(boardId, 'note', {'text': 'eins'}, text: 'eins');
        await store.publish(boardId, 'other', {'text': 'nein'}, text: 'nein');
        await _settle();
        final before = store.notes.single;
        await store.renew(boardId);
        await _settle();
        final after = store.notes.single;
        expect(after.card.id, isNot(before.card.id));
        expect(after.since, before.since);
        expect(host.cardsIn[boardId], hasLength(2));
      },
    );

    test('lassen sich auch während des Erneuerns entfernen', () async {
      final slow = _SlowHost();
      await open(on: slow);
      await store.publish(boardId, 'note', {'text': 'eins'}, text: 'eins');
      await _settle();
      final entry = store.notes.single;
      slow.gate = Completer();
      final renewing = store.renew(boardId);
      final removing = store.removeEntry(entry);
      await _settle();
      slow.gate!.complete();
      await Future.wait([renewing, removing]);
      await _settle();
      expect(host.cardsIn[boardId], isEmpty);
    });

    test('lassen sich auch während des Erneuerns ändern', () async {
      final slow = _SlowHost();
      await open(on: slow);
      await store.publish(boardId, 'note', {'text': 'eins'}, text: 'eins');
      await _settle();
      final entry = store.notes.single;
      slow.gate = Completer();
      final renewing = store.renew(boardId);
      final revising = store.revise(entry, {'text': 'zwei'}, text: 'zwei');
      await _settle();
      slow.gate!.complete();
      await Future.wait([renewing, revising]);
      await _settle();
      expect(host.cardsIn[boardId], hasLength(1));
      expect(store.notes.single.value, 'zwei');
    });

    test('Nach einem Lesefehler liest der Speicher noch einmal', () async {
      final broken = FakePluginHost()
        ..stored['wert'] = '"alt"'
        ..unreadable = true;
      await open(on: broken);
      expect((store.restored, store.value), (true, null));
      broken.unreadable = false;
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      expect(store.value, 'alt');
    });

    test('Eigenes geht vor dem Verlassen ganz, auch Älteres', () async {
      await open();
      host
        ..addCard(testCard('note', {'text': 'eins'}, id: 'a', sender: anna))
        ..addCard(testCard('note', {'text': 'zwei'}, id: 'b', sender: anna))
        ..addCard(testCard('andere', {}, id: 'c', sender: anna))
        ..addCard(testCard('note', {'text': 'fremd'}, id: 'd'));
      await store.removeOwn(boardId);
      expect([for (final c in host.cardsIn[boardId]!) c.id], ['d']);
    });

    test('verschwinden mit der Tafel', () async {
      await open();
      host.addCard(testCard('note', {'text': 'x'}));
      await _settle();
      expect(store.notes, hasLength(1));
      await host.leaveBoard(boardId);
      await _settle();
      expect(store.notes, isEmpty);
    });
  });

  test('Ein Gespräch zeigt nur auf Einträge der Beteiligten', () {
    PluginChat chat(String owner) => PluginChat(
      id: 'c',
      name: 'Bert',
      peer: bert.id,
      about: {'about': 'k1', 'owner': owner},
    );
    expect(entryOf(chat(bert.id), anna.id), entryId(bert.id, 'k1'));
    expect(entryOf(chat(anna.id), anna.id), entryId(anna.id, 'k1'));
    expect(entryOf(chat(cem.id), anna.id), isNull);
  });
}
