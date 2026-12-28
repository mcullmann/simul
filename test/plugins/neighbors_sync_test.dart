import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/neighbors/check.dart';
import 'package:messenger/src/plugins/neighbors/note.dart';
import 'package:messenger/src/plugins/neighbors/store.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';

Future<void> settle([int ms = 5]) =>
    Future<void>.delayed(Duration(milliseconds: ms));
DateTime ago(int d) => DateTime.now().subtract(Duration(days: d));
Note mkn(NoteType t, String s, {int days = 5}) => Note(
  type: t,
  title: s,
  until: DateTime.now().add(Duration(days: days)),
);

/// Wie am echten Server: Entferntes und Neues kommen erst verzoegert an.
class SlowHost extends FakePluginHost {
  int removes = 0, posts = 0, edits = 0;
  Duration postLag = const Duration(milliseconds: 80);
  @override
  Future<void> remove(String r, String c) async {
    removes++;
    await settle(1);
    unawaited(
      Future<void>.delayed(
        const Duration(milliseconds: 80),
        () => super.remove(r, c),
      ).catchError((_) {}),
    );
  }

  @override
  Future<void> post(String r, CardDraft d) async {
    posts++;
    await settle(1);
    unawaited(Future<void>.delayed(postLag, () => super.post(r, d)));
  }

  @override
  Future<void> edit(String r, String c, CardDraft d) {
    edits++;
    return super.edit(r, c, d);
  }
}

/// Von der Prüfung beigesteuert: was bei langsamem Server und auf mehreren
/// eigenen Geräten passiert.
void main() {
  late SlowHost h;
  setUp(
    () => h = SlowHost()
      ..clock = DateTime.now
      ..joined = [testBoard()],
  );
  tearDown(() => NeighborStore.slot.close(h));

  test('T1 Aufraeumen entfernt jede Karte nur einmal, auch wenn die Antwort dauert', () async {
    h
      ..addCard(
        testCard(
          noteKind,
          mkn(NoteType.need, 'alt', days: -3).toData(),
          sender: anna,
          at: ago(10),
        ),
      )
      ..addCard(testCard(noteKind, mkn(NoteType.ask, 'neu').toData()));
    final s = NeighborStore.of(h);
    await settle();
    await s.tidy();
    await settle(200);
    expect(h.removes, 1);
  });
  test(
    'T2 Erneuern sendet nur einmal, auch wenn die neue Karte lange braucht',
    () async {
      h.postLag = const Duration(seconds: 7);
      h
        ..addCard(
          testCard(
            factKind,
            const Fact(type: FactType.contact, title: 'H').toData(),
            sender: anna,
            at: ago(100),
          ),
        )
        ..addCard(testCard(noteKind, mkn(NoteType.ask, 'neu').toData()));
      final s = NeighborStore.of(h);
      await settle();
      unawaited(s.tidy());
      await settle(12000);
      expect(h.posts, 1);
    },
    timeout: const Timeout(Duration(seconds: 40)),
  );
  test('T3 ein zweites Geraet ohne den Verleih im Speicher aendert das Regal nicht', () async {
    h.addCard(
      testCard(
        shelfKind,
        const Shelf(['Leiter'], {'Leiter'}).toData(),
        sender: anna,
      ),
    );
    NeighborStore.of(h);
    await settle(50);
    expect(h.edits, 0);
  });
  test('T4 Zustimmung gilt nicht fuer ein ausgetauschtes Bild', () async {
    final a = testCard(
      noteKind,
      mkn(NoteType.idea, 'Fest').toData(),
      images: const [PluginImage('a')],
    );
    h.addCard(a);
    final s = NeighborStore.of(h);
    await settle();
    await s.echo(s.open.single, 'x');
    await settle(150);
    expect(s.echoes(s.open.single), hasLength(1));
    h.cardsIn[boardId]![0] = PluginCard(
      id: a.id,
      roomId: a.roomId,
      kind: a.kind,
      data: a.data,
      text: '',
      sender: a.sender,
      at: a.at,
      edited: true,
      images: const [PluginImage('b')],
    );
    h.changed();
    await settle();
    expect(s.echoes(s.open.single), isEmpty);
  });
  test('T5 Abwesenheit: Treffer', () {
    final missed = [
      for (final t in [
        'Wir sind bis Sonntag weg',
        'Sind ab morgen nicht da',
        'Wer gießt vom 3. bis 10. meine Blumen?',
        'Wir sind zwei Wochen nicht zu Hause',
        'Wir sind im Skiurlaub',
      ])
        if (!soundsAway(t)) t,
    ];
    expect(missed, isEmpty);
  });
  test('T6 Abwesenheit: keine Fehlalarme', () {
    final wrong = [
      for (final t in [
        'Der Müll ist weg',
        'Mein Fahrrad ist weg',
        'Ist noch jemand da?',
        'Hat jemand eine Leiter da?',
        'Das Paket ist noch nicht da',
      ])
        if (soundsAway(t)) t,
    ];
    expect(wrong, isEmpty);
  });
}
