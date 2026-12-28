import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/support/meet.dart';
import 'package:messenger/src/plugins/support/post.dart';
import 'package:messenger/src/plugins/support/store.dart';
import 'package:messenger/src/plugins/support/support_plugin.dart';

import '../../support/fake_plugin_host.dart';
import '../../support/people.dart';
import '../../support/shots.dart';

const _plugin = SupportPlugin();
const _eve = PluginUser(id: '@eve:matrix.test', name: 'Eve');

/// Eine Gruppe mit Anna, Bert und Cem. Cem begleitet, außer es ist [lead].
FakePluginHost _host({
  PluginUser lead = cem,
  bool carried = true,
  BoardAccess access = BoardAccess.onRequest,
  List<BoardRequest> requests = const [],
}) => FakePluginHost(me: anna)
  ..clock = DateTime.now
  ..membersIn[boardId] = [
    PluginMember(user: anna, isOwn: true, moderates: lead == anna),
    const PluginMember(user: bert),
    PluginMember(user: cem, moderates: lead == cem),
  ]
  ..joined.add(
    testBoard(
      name: 'Donnerstagsrunde',
      access: access,
      canModerate: lead == anna,
      requests: requests,
      data: {
        'v': 1,
        if (carried)
          'carer': Carer(
            org: 'Kontaktstelle Hameln',
            contact: '05151 000000',
            people: [lead.id],
          ).toData(),
      },
    ),
  );

PluginCard _post(
  PluginUser who,
  String alias,
  String text, {
  String key = 'p',
  DateTime? at,
  Set<Topic> topics = const {},
}) => testCard(
  postKind,
  Post(alias: alias, text: text, topics: topics).toData(),
  sender: who,
  key: key,
  at: at,
);

PluginCard _reply(
  PluginUser who,
  String alias,
  String text,
  PluginCard to, {
  String key = 'r',
  DateTime? at,
}) => testCard(
  replyKind,
  {'alias': alias, 'text': text, 'post': to.data['key'], 'owner': to.sender.id},
  sender: who,
  key: key,
  at: at,
);

PluginCard _with(PluginCard card, {bool edited = false}) => PluginCard(
  id: card.id,
  roomId: card.roomId,
  kind: card.kind,
  data: card.data,
  text: card.text,
  sender: card.sender,
  at: card.at,
  isOwn: card.isOwn,
  edited: edited,
);

Meet _meet(DateTime day, {Rhythm rhythm = Rhythm.weekly, int hour = 18}) =>
    Meet(
      title: 'Gesprächsrunde',
      day: DateTime(day.year, day.month, day.day),
      minutes: hour * 60,
      rhythm: rhythm,
      place: 'Gemeindehaus, Raum 2',
    );

DateTime get _tomorrow {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + 1);
}

DateTime _ago(int days) => DateTime.now().subtract(Duration(days: days));

/// Lässt das Aufräumen nach dem Start laufen.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

class _LateStore extends SupportStore {
  _LateStore(super.host);

  @override
  DateTime get now => DateTime.now().add(const Duration(days: 365));
}

/// Endet, während jemand nach den Karten fragt.
class _EndingHost extends FakePluginHost {
  _EndingHost() : super(me: anna);

  /// Die laufende Ansicht bekommt noch Karten, danach endet der Strom leer.
  bool _watched = false;

  @override
  Stream<List<PluginCard>> cards(String roomId) {
    if (_watched) return const Stream.empty();
    _watched = true;
    return super.cards(roomId);
  }
}

void main() {
  setUpAll(loadShotFonts);

  group('Aufräumen', () {
    testWidgets('Endet der Bereich dabei, geht nichts schief', (tester) async {
      final host = _EndingHost()
        ..joined = _host().joined
        ..addCard(_post(anna, 'Möwe', 'Alt', key: 'alt', at: _ago(100)));
      final store = SupportStore.of(host);
      // Das Aufräumen nach dem Start läuft mit und darf nicht abstürzen.
      await _settle(tester);
      expect(tester.takeException(), isNull);
      // Wer alles entfernen will, erfährt, dass es nicht ging.
      await expectLater(
        store.removeMine(boardId),
        throwsA(isA<PluginException>()),
      );
      expect(host.cardsIn[boardId], hasLength(1));
    });

    testWidgets('Altes Eigenes ohne Antwort verschwindet vom Server', (
      tester,
    ) async {
      final old = _post(anna, 'Möwe', 'Alt', key: 'alt', at: _ago(100));
      final answered = _post(anna, 'Möwe', 'Rege', key: 'rege', at: _ago(100));
      final edited = testCard(
        postKind,
        {
          ...const Post(alias: 'Möwe', text: 'Geändert').toData(),
          'changed': _ago(20).millisecondsSinceEpoch,
        },
        sender: anna,
        key: 'neu',
        at: _ago(100),
      );
      final other = _post(bert, 'Kiesel', 'Fremd', key: 'f', at: _ago(100));
      final host = _host()
        ..addCard(old)
        ..addCard(answered)
        ..addCard(edited)
        ..addCard(other)
        ..addCard(_reply(anna, 'Möwe', 'Alte Antwort', other, at: _ago(95)))
        ..addCard(_reply(bert, 'Kiesel', 'Frisch', answered, at: _ago(3)));
      SupportStore.of(host);
      await _settle(tester);
      expect(
        [for (final card in host.cardsIn[boardId]!) card.data['text']],
        ['Rege', 'Geändert', 'Fremd', 'Frisch'],
      );
      SupportStore.slot.close(host);
    });

    testWidgets('Eine Uhr ein Jahr vor löscht nichts Laufendes', (
      tester,
    ) async {
      final host = _host()
        ..addCard(_post(anna, 'Möwe', 'Gestern', at: _ago(1)))
        ..addCard(
          testCard(meetKind, _meet(_tomorrow).toData(), sender: anna, key: 'm'),
        );
      final store = _LateStore(host);
      await _settle(tester);
      expect(await store.sweep(boardId), 0);
      expect(host.cardsIn[boardId], hasLength(2));
      store.dispose();
    });

    testWidgets('Abgeschaltet bleibt alles stehen', (tester) async {
      final host = _host()
        ..addCard(_post(anna, 'Möwe', 'Alt', at: _ago(100)))
        ..addCard(_post(bert, 'Kiesel', 'Neu'));
      await host.write('choices', {'sweeps': false});
      final store = SupportStore.of(host);
      await _settle(tester);
      expect(host.cardsIn[boardId], hasLength(2));
      // Eingeschaltet holt es das gleich nach.
      await store.choose(sweeps: true);
      await _settle(tester);
      expect(host.cardsIn[boardId], hasLength(1));
      SupportStore.slot.close(host);
    });

    testWidgets('Zwei eigene Geräte kommen beim Erneuern zur Ruhe', (
      tester,
    ) async {
      final host = _host(lead: anna)
        ..addCard(
          testCard(
            meetKind,
            _meet(_ago(100)).toData(),
            sender: anna,
            key: 'm',
            at: _ago(100),
          ),
        )
        ..addCard(_post(bert, 'Kiesel', 'Neu'));
      final (one, two) = (SupportStore(host), SupportStore(host));
      await _settle(tester);
      await tester.pump(const Duration(seconds: 1));
      final after = [for (final card in host.cardsIn[boardId]!) card.id];
      expect(one.meets(boardId), hasLength(1));
      one.dispose();
      two.dispose();
      for (var i = 0; i < 5; i++) {
        final (a, b) = (SupportStore(host), SupportStore(host));
        await _settle(tester);
        a.dispose();
        b.dispose();
      }
      expect([for (final card in host.cardsIn[boardId]!) card.id], after);
    });
  });

  group('Rechte', () {
    testWidgets('Treffen und Wissen zählen nur von der Begleitung', (
      tester,
    ) async {
      final good = testCard(meetKind, _meet(_tomorrow).toData(), sender: cem);
      final host = _host()
        ..addCard(good)
        ..addCard(testCard(meetKind, _meet(_tomorrow).toData(), key: 'falsch'))
        ..addCard(
          _with(
            testCard(
              infoKind,
              const Info(title: 'Umgeschrieben', text: '').toData(),
              sender: cem,
            ),
            edited: true,
          ),
        );
      final store = SupportStore.of(host);
      await _settle(tester);
      expect(store.meets(boardId).single.sender.id, cem.id);
      expect(store.infos(boardId), isEmpty);
      SupportStore.slot.close(host);
    });

    testWidgets('Meldungen und Zeichen nur von Mitgliedern', (tester) async {
      final own = _post(anna, 'Möwe', 'Hallo');
      final host = _host(lead: anna)..addCard(own);
      host.signalList.addAll([
        for (final from in [_eve.id, bert.id])
          PluginSignal(
            id: 's$from',
            from: from,
            kind: reportSignal,
            data: {'board': boardId, 'card': own.id, 'reason': 'x'},
            at: DateTime.now(),
          ),
        PluginSignal(
          id: 'n',
          from: _eve.id,
          kind: nearSignal,
          data: {'post': own.data['key']},
          at: DateTime.now(),
        ),
      ]);
      final store = SupportStore.of(host);
      await _settle(tester);
      expect(store.reports.single.signal.from, bert.id);
      expect(store.someoneNear(store.posts(boardId).single), isFalse);
      SupportStore.slot.close(host);
    });

    testWidgets('Ein Name nach Amt ist gesperrt und fällt bei anderen auf', (
      tester,
    ) async {
      final host = _host()
        ..addCard(_post(bert, 'Begleitung', 'Schickt mir eure Befunde'))
        ..addCard(_post(cem, 'Begleitung Brandt', 'Willkommen', key: 'q'));
      final store = SupportStore.of(host);
      await _settle(tester);
      expect(
        () => store.setAlias(boardId, 'Kontaktstelle Hameln'),
        throwsA(isA<PluginException>()),
      );
      expect(
        store.nameOf(boardId, bert.id, 'Begleitung'),
        'Begleitung (${markOf(bert.id)})',
      );
      expect(
        store.nameOf(boardId, cem.id, 'Begleitung Brandt'),
        'Begleitung Brandt',
      );
      SupportStore.slot.close(host);
    });

    testWidgets('„Aus deiner Gruppe“ steht nur bei bekannten Leuten', (
      tester,
    ) async {
      final host = _host()..addCard(_post(bert, 'Kiesel', 'Hallo'));
      PluginCard hello(PluginUser who, String alias) => testCard(helloKind, {
        'alias': alias,
        'text': 'Hallo du',
      }, sender: who);
      Future<void> show(PluginCard card) => showPlugin(
        tester,
        _plugin,
        host,
        body: Builder(
          builder: (context) => _plugin.buildCard(context, host, card)!,
        ),
      );
      await show(hello(bert, 'Kiesel'));
      expect(find.text('Kiesel aus deiner Gruppe'), findsOneWidget);
      await show(hello(_eve, 'Kiesel'));
      expect(find.textContaining('aus deiner Gruppe'), findsNothing);
      expect(find.textContaining('in keiner deiner Gruppen'), findsOneWidget);
      await show(hello(bert, 'Frau Brandt'));
      expect(find.textContaining('aus deiner Gruppe'), findsNothing);
    });
  });

  group('Treffen', () {
    testWidgets('Anlegen, zusagen, erinnern, einen Tag absagen', (
      tester,
    ) async {
      final host = _host(lead: anna);
      await host.write('aliases', {boardId: 'Möwe'});
      await showPlugin(tester, _plugin, host, section: 'talk');
      await tapKey(tester, 'view-meets');
      await tapKey(tester, 'meet-new');
      await typeInto(tester, 'meet-title', 'Gesprächsrunde');
      await tapKey(tester, 'meet-day');
      final day = _tomorrow;
      if (day.month != DateTime.now().month) await tapKey(tester, 'month-next');
      await tapKey(tester, 'day-${day.year}-${day.month}-${day.day}');
      await tapKey(tester, 'meet-time');
      await tapKey(tester, 'time-18');
      await tapKey(tester, 'meet-rhythm-weekly');
      await typeInto(tester, 'meet-place', 'Gemeindehaus, Raum 2');
      await takeShot(tester, 'support-meet-editor');
      await tapKey(tester, 'form-save');
      final card = host.cardsIn[boardId]!.single;
      expect(card.text, 'Neues Treffen');
      final key = card.data['key'];
      final code = dayCode(day);

      await tapKey(tester, 'coming-$key-$code-true');
      expect(host.cardsIn[boardId]!.last.data['alias'], 'Möwe');
      expect(find.text('Dabei: du'), findsOneWidget);
      final (at, text) = host.reminders.values.single;
      expect(at, DateTime(day.year, day.month, day.day, 16));
      expect(text, isNot(contains('Donnerstagsrunde')));
      expect(text, isNot(contains('Gesprächsrunde')));
      await takeShot(tester, 'support-meets');

      expect(find.text('In den Kalender'), findsOneWidget);
      // In den Kalender kommt nichts, was die Gruppe verrät.
      await tapKey(tester, 'calendar-$key-$code');
      await takeShot(tester, 'support-meet-calendar');
      await tapKey(tester, 'kit-confirm');
      await tapKey(tester, 'calendar-$key-$code');
      await tapKey(tester, 'kit-confirm');
      final [(name, first), (_, second)] = host.savedFiles;
      expect(name, 'Termin.ics');
      final (before, after) = (utf8.decode(first), utf8.decode(second));
      for (final word in [
        'Donnerstagsrunde',
        'Gesprächsrunde',
        'Gemeindehaus',
        'Möwe',
        '@',
        boardId,
        key,
      ]) {
        expect(before, isNot(contains(word)));
      }
      expect(after, contains('SEQUENCE:1'));
      final uid = RegExp('UID:.*');
      expect(uid.stringMatch(after), uid.stringMatch(before));

      // Umentschieden: dieselbe Karte, keine Erinnerung mehr.
      await tapKey(tester, 'coming-$key-$code-false');
      expect(host.cardsIn[boardId], hasLength(2));
      expect(host.reminders, isEmpty);

      final store = SupportStore.of(host);
      final meet = store.meets(boardId).single;
      await store.saveMeet(boardId, meet.value.without(day), meet);
      await tester.pumpAndSettle();
      expect(find.text('Fällt aus'), findsOneWidget);
      expect(store.meets(boardId).single.card.edited, isFalse);
    });

    testWidgets('Nach einer Verlegung gilt die alte Zusage nicht', (
      tester,
    ) async {
      final host = _host()
        ..addCard(testCard(meetKind, _meet(_tomorrow).toData(), sender: cem));
      await host.write('aliases', {boardId: 'Möwe'});
      final store = SupportStore.of(host);
      await _settle(tester);
      await store.setComing(store.nextMeets(boardId).first, true);
      await _settle(tester);
      expect(store.comes(store.nextMeets(boardId).first), isTrue);
      host.cardsIn[boardId]![0] = testCard(
        meetKind,
        _meet(_tomorrow, hour: 20).toData(),
        sender: cem,
      );
      host.changed();
      await _settle(tester);
      expect(store.comes(store.nextMeets(boardId).first), isNull);
      expect(host.reminders, isEmpty);
      SupportStore.slot.close(host);
    });
  });

  group('Erinnerungen nach einem Neustart', () {
    /// Zusage steht, Simul war zu. [change] ist, was sich bis dahin tat.
    Future<FakePluginHost> restart(
      WidgetTester tester,
      void Function(FakePluginHost host) change,
    ) async {
      final host = _host()
        ..addCard(testCard(meetKind, _meet(_tomorrow).toData(), sender: cem));
      await host.write('aliases', {boardId: 'Möwe'});
      final store = SupportStore.of(host);
      await _settle(tester);
      await store.setComing(store.nextMeets(boardId).first, true);
      await _settle(tester);
      expect(host.reminders, hasLength(1));
      SupportStore.slot.close(host);
      change(host);
      SupportStore.of(host);
      await _settle(tester);
      return host;
    }

    void swapMeet(FakePluginHost host, Meet meet) => host.cardsIn[boardId]![0] =
        testCard(meetKind, meet.toData(), sender: cem);

    for (final (name, change) in <(String, void Function(FakePluginHost))>[
      (
        'Angaben der Gruppe fehlen',
        (host) => host.joined[0] = testBoard(data: const {}),
      ),
      ('noch keine Gruppe da', (host) => host.joined.clear()),
      ('noch keine Mitglieder da', (host) => host.membersIn[boardId] = []),
      ('noch keine Karten da', (host) => host.cardsIn.clear()),
    ]) {
      testWidgets('bleiben: $name', (tester) async {
        final host = await restart(tester, change);
        expect(host.reminders, hasLength(1));
        SupportStore.slot.close(host);
      });
    }

    for (final (name, change) in <(String, void Function(FakePluginHost))>[
      (
        'der Tag fällt aus',
        (host) => swapMeet(host, _meet(_tomorrow).without(_tomorrow)),
      ),
      ('verlegt', (host) => swapMeet(host, _meet(_tomorrow, hour: 20))),
      ('Treffen entfernt', (host) => host.cardsIn[boardId]!.removeAt(0)),
    ]) {
      testWidgets('entfallen: $name', (tester) async {
        final host = await restart(tester, change);
        expect(host.reminders, isEmpty);
        SupportStore.slot.close(host);
      });
    }

    testWidgets('entfallen: ausgeschlossen, während Simul läuft', (
      tester,
    ) async {
      final host = await restart(tester, (_) {});
      expect(host.reminders, hasLength(1));
      host
        ..joined.clear()
        ..changed();
      await _settle(tester);
      expect(host.reminders, isEmpty);
      SupportStore.slot.close(host);
    });
  });

  testWidgets('Eine Meldung bleibt, auch wenn die Person geht', (tester) async {
    final own = _post(anna, 'Möwe', 'Hallo');
    final host = _host(lead: anna)..addCard(own);
    host.signalList.add(
      PluginSignal(
        id: 's1',
        from: bert.id,
        kind: reportSignal,
        data: {'board': boardId, 'card': own.id, 'reason': 'x'},
        at: DateTime.now(),
      ),
    );
    var store = SupportStore.of(host);
    await _settle(tester);
    expect(store.reports, hasLength(1));
    host.membersIn[boardId]!.removeWhere((m) => m.user == bert);
    host.changed();
    await _settle(tester);
    expect(store.reports, hasLength(1));
    SupportStore.slot.close(host);
    store = SupportStore.of(host);
    await _settle(tester);
    expect(store.reports, hasLength(1));
    await store.finishReport(store.reports.single);
    await _settle(tester);
    expect(store.reports, isEmpty);
    expect(host.stored['accepted'], '[]');
    SupportStore.slot.close(host);
  });

  testWidgets('Unverstandenes Eigenes bleibt beim Aufräumen stehen', (
    tester,
  ) async {
    final host = _host()..addCard(_post(bert, 'Kiesel', 'Neu'));
    for (final kind in [postKind, replyKind, comingKind, meetKind]) {
      host.addCard(
        testCard(
          kind,
          const {'v': 9, 'neu': 'aus der Zukunft'},
          sender: anna,
          at: _ago(120),
        ),
      );
    }
    SupportStore.of(host);
    await _settle(tester);
    expect(host.cardsIn[boardId], hasLength(5));
    SupportStore.slot.close(host);
  });

  testWidgets('Meldungen nennen keinen Inhalt und kommen einmal', (
    tester,
  ) async {
    final own = _post(anna, 'Möwe', 'Hallo');
    final host = _host()..addCard(own);
    final store = SupportStore.of(host);
    await _settle(tester);
    expect(host.notes, isEmpty);
    final later = DateTime.now().add(const Duration(minutes: 1));
    host.addCard(_reply(bert, 'Kiesel', 'Geheimes', own, at: later));
    await _settle(tester);
    host.changed();
    await _settle(tester);
    expect(host.notes, ['Jemand hat dir geantwortet']);
    // Was man gerade liest, meldet Simul nicht.
    store.reading = store.posts(boardId).single.id;
    host.addCard(_reply(cem, 'Frau Brandt', 'Mehr', own, key: 'r2', at: later));
    await _settle(tester);
    expect(host.notes, hasLength(1));
    store.read(store.posts(boardId).single);
    // Neue Beiträge nur auf Wunsch.
    store.reading = null;
    host.addCard(_post(bert, 'Kiesel', 'Neu', key: 'n1', at: later));
    await _settle(tester);
    expect(host.notes, hasLength(1));
    await store.choose(loud: {boardId});
    host.addCard(_post(bert, 'Kiesel', 'Neu', key: 'n2', at: later));
    await _settle(tester);
    expect(host.notes, hasLength(2));
    SupportStore.slot.close(host);
  });

  testWidgets('Angefangenes bleibt nach dem Schließen', (tester) async {
    final other = _post(bert, 'Kiesel', 'Hallo');
    final host = _host()..addCard(other);
    await host.write('aliases', {boardId: 'Möwe'});
    await showPlugin(tester, _plugin, host, section: 'talk');
    await tapKey(tester, 'post-new');
    await typeInto(tester, 'post-text', 'Halber Gedanke');
    await tapKey(tester, 'want-listen');
    await tester.pageBack();
    await tester.pumpAndSettle();
    SupportStore.slot.close(host);

    await showPlugin(tester, _plugin, host, section: 'talk');
    await tapKey(tester, 'post-new');
    expect(find.text('Halber Gedanke'), findsOneWidget);
    expect(find.text('Hier hattest du aufgehört.'), findsOneWidget);
    await tapKey(tester, 'form-save');
    expect(host.cardsIn[boardId]!.last.data['want'], 'listen');
    await tapKey(tester, 'post-new');
    expect(find.text('Halber Gedanke'), findsNothing);
  });

  testWidgets('Fremde Antwort in Not zeigt Hilfe', (tester) async {
    final post = _post(bert, 'Kiesel', 'Hallo');
    final host = _host()
      ..addCard(post)
      ..addCard(_reply(cem, 'Frau Brandt', 'Ich wünschte, ich wäre tot', post));
    await showPlugin(tester, _plugin, host, section: 'talk');
    await tester.tap(find.text('Hallo'));
    await tester.pumpAndSettle();
    expect(find.text('Das kann schwer wiegen'), findsOneWidget);
  });

  testWidgets('Vor dem Melden steht, wer es liest', (tester) async {
    final post = _post(bert, 'Kiesel', 'Hallo');
    final host = _host()
      ..addCard(post)
      ..addCard(_post(cem, 'Frau Brandt', 'Willkommen', key: 'q'));
    await showPlugin(tester, _plugin, host, section: 'talk');
    Future<void> open(String id) async {
      await tapKey(tester, 'card-menu-$id');
      await tester.tap(find.text('Melden'));
      await tester.pumpAndSettle();
    }

    await open(post.id);
    expect(
      find.textContaining('an die Begleitung der Gruppe. Sie sieht deine'),
      findsOneWidget,
    );
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    await open(host.cardsIn[boardId]!.last.id);
    expect(find.textContaining('an den Betreiber'), findsOneWidget);
  });

  testWidgets('Einlass, Neue und Vertretung', (tester) async {
    final host = _host(
      lead: anna,
      requests: const [BoardRequest(_eve, reason: 'Ich kenne das auch')],
    )..addCard(_post(bert, 'Kiesel', 'Hallo'));
    await showPlugin(tester, _plugin, host, section: 'talk');
    expect(find.byKey(const Key('newcomers')), findsNothing);
    host
      ..membersIn[boardId] = [
        ...host.membersIn[boardId]!,
        const PluginMember(user: _eve),
      ]
      ..changed();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('newcomers')), findsOneWidget);
    await takeShot(tester, 'support-leader');
    await tapKey(tester, 'newcomers-ok');
    expect(find.byKey(const Key('newcomers')), findsNothing);
    expect(find.text('Noch ohne Antwort: 1'), findsOneWidget);

    await tapKey(tester, 'group-open');
    await takeShot(tester, 'support-group-leader');
    await tapKey(tester, 'ask-accept-${_eve.id}');
    expect(host.answered.single, (boardId, _eve.id, true));
    await tapKey(tester, 'carer-add');
    expect(find.text('Kiesel, ${bert.id}'), findsOneWidget);
    await tapKey(tester, 'carer-pick-${bert.id}');
    await tapKey(tester, 'kit-confirm');
    expect(host.moderators.single, (boardId, bert.id, true));
  });

  testWidgets('Ausgeblendete Themen und Suche', (tester) async {
    final host = _host()
      ..addCard(
        _post(bert, 'Kiesel', 'Schweres', topics: {Topic.death}, key: 't'),
      );
    for (var i = 0; i < 6; i++) {
      host.addCard(_post(cem, 'Frau Brandt', 'Beitrag $i', key: 'k$i'));
    }
    await host.write('choices', {
      'hidden': ['death'],
    });
    await showPlugin(tester, _plugin, host, section: 'talk');
    expect(find.textContaining('Tod und Trauer'), findsNothing);
    await tapKey(tester, 'posts-search');
    await typeInto(tester, 'posts-words', 'beitrag 4');
    expect(find.text('Beitrag 4'), findsOneWidget);
    expect(find.text('Beitrag 3'), findsNothing);
    expect(
      find.text('1 Beitrag zu einem ausgeblendeten Thema'),
      findsOneWidget,
    );
  });

  testWidgets('Verlassen entfernt zuerst das Eigene', (tester) async {
    final host = _host()
      ..addCard(_post(anna, 'Möwe', 'Von mir'))
      ..addCard(_post(bert, 'Kiesel', 'Fremd'));
    await showPlugin(tester, _plugin, host, section: 'talk');
    await tapKey(tester, 'group-open');
    await tapKey(tester, 'group-leave');
    await tapKey(tester, 'kit-confirm');
    expect(host.joined, isEmpty);
    expect(host.cardsIn[boardId]!.single.data['text'], 'Fremd');
  });

  testWidgets('Vor dem Beitritt steht, worauf man sich einlässt', (
    tester,
  ) async {
    final host = FakePluginHost(me: anna)
      ..clock = DateTime.now
      ..listed.add(
        testBoard(
          name: 'Leben mit Rheuma',
          access: BoardAccess.onRequest,
          joined: false,
          data: const {},
        ),
      );
    await showPlugin(tester, _plugin, host, section: 'talk');
    await tapKey(tester, 'board-join-$boardId');
    expect(find.text('Am besten mit eigenem Konto'), findsOneWidget);
    await takeShot(tester, 'support-join');
    await tapKey(tester, 'form-save');
    await typeInto(tester, 'kit-text', 'Hallo');
    await tapKey(tester, 'kit-text-ok');
    expect(host.asked.single.$2, 'Hallo');
  });

  for (final (width, brightness, scale) in [
    (340.0, Brightness.light, 1.0),
    (340.0, Brightness.dark, 1.0),
    (340.0, Brightness.light, 2.0),
    (1200.0, Brightness.light, 1.0),
    (1200.0, Brightness.dark, 1.0),
  ]) {
    final name = '${width.toInt()}-${brightness.name}-${scale.toInt()}';
    testWidgets('Gruppe passt: $name', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final post = _post(bert, 'Kiesel mit recht langem Namen', 'Hallo');
      final host = _host(lead: anna)
        ..addCard(post)
        ..addCard(_reply(cem, 'Frau Brandt', 'Schön, dass du da bist.', post))
        ..addCard(
          testCard(
            meetKind,
            _meet(_tomorrow, rhythm: Rhythm.monthly).toData(),
            sender: anna,
          ),
        )
        ..addCard(
          testCard(
            infoKind,
            const Info(
              title: 'Beratung vor Ort',
              text: 'Montags 9 bis 12 Uhr, Osterstraße, ohne Anmeldung.',
            ).toData(),
            sender: anna,
          ),
        );
      await host.write('aliases', {boardId: 'Möwe'});
      final size = Size(width, 844);
      Future<void> open() => showPlugin(
        tester,
        _plugin,
        host,
        section: 'talk',
        size: size,
        brightness: brightness,
      );
      await open();
      await takeShot(tester, 'g-posts-$name');
      await tapKey(tester, 'view-meets');
      await takeShot(tester, 'g-meets-$name');
      await tapKey(tester, 'view-infos');
      await takeShot(tester, 'g-infos-$name');
      await tapKey(tester, 'view-posts');
      await tapKey(tester, 'post-${post.id}');
      await takeShot(tester, 'g-post-$name');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapKey(tester, 'group-open');
      await takeShot(tester, 'g-group-$name');
    });
  }
}
