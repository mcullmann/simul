import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/support/post.dart';
import 'package:messenger/src/plugins/support/store.dart';
import 'package:messenger/src/plugins/support/support_plugin.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/shots.dart';

const _plugin = SupportPlugin();

Map<String, dynamic> _carer(List<PluginUser> people) => {
  'v': 1,
  'carer': Carer(
    org: 'Selbsthilfekontaktstelle Hameln',
    contact: '05151 000000',
    people: [for (final person in people) person.id],
  ).toData(),
};

FakePluginHost _host({
  List<PluginUser>? carers,
  BoardAccess access = BoardAccess.closed,
  bool canModerate = false,
}) => FakePluginHost(me: anna)
  ..clock = DateTime.now
  ..membersIn[boardId] = [
    PluginMember(user: anna, isOwn: true, moderates: canModerate),
    const PluginMember(user: bert),
    PluginMember(user: cem, moderates: carers?.contains(cem) ?? false),
  ]
  ..joined.add(
    testBoard(
      name: 'Leben mit Rheuma',
      access: access,
      canModerate: canModerate,
      data: carers == null ? const {'v': 1} : _carer(carers),
    ),
  );

PluginCard _post(
  PluginUser who,
  String alias,
  String text, {
  Want want = Want.shared,
  Set<Topic> topics = const {},
  bool chat = false,
}) => testCard(
  postKind,
  Post(
    alias: alias,
    text: text,
    want: want,
    topics: topics,
    chat: chat,
  ).toData(),
  sender: who,
  key: 'post-${who.name}',
);

PluginCard _reply(PluginUser who, String alias, String text, PluginCard to) =>
    testCard(replyKind, {
      'alias': alias,
      'text': text,
      'post': to.data['key'],
      'owner': to.sender.id,
    }, sender: who);

void main() {
  setUpAll(loadShotFonts);

  test('Krisen werden erkannt, Alltägliches nicht', () {
    for (final text in [
      'Ich will nicht mehr leben.',
      'Manchmal möchte ich einfach sterben',
      'ich denke daran, mir das Leben zu nehmen',
      'Ich habe wieder angefangen, mich zu ritzen',
      'Ich werde mich umbringen',
    ]) {
      expect(soundsLikeCrisis(text), isTrue, reason: text);
    }
    for (final text in [
      'Ich lebe seit zehn Jahren mit Rheuma.',
      'Heute war ein guter Tag.',
      'Ich nehme das Leben, wie es kommt.',
      'Mein Vater ist im Mai gestorben.',
      'Damit kann ich leben.',
    ]) {
      expect(soundsLikeCrisis(text), isFalse, reason: text);
    }
  });

  test('Nummern gibt es für jedes Land', () {
    for (final country in HelpCountry.values) {
      expect(helpNumbers[country], isNotEmpty);
    }
  });

  test('Einen Träger gibt es nur mit Kontakt', () {
    expect(Carer.of(testBoard()), isNull);
    expect(
      Carer.of(
        testBoard(
          data: const {
            'carer': {'org': 'Verein'},
          },
        ),
      ),
      isNull,
    );
    expect(Carer.of(testBoard(data: _carer([cem])))!.people, [cem.id]);
  });

  testWidgets('Beiträge werden für neue Mitglieder nicht erneuert', (
    tester,
  ) async {
    final host = _host()..addCard(_post(anna, 'Möwe', 'Hallo'));
    await showPlugin(tester, _plugin, host, section: 'talk');
    final before = host.cardsIn[boardId]!.single.id;
    await SupportStore.of(host).renew(boardId);
    expect(host.cardsIn[boardId]!.single.id, before);
  });

  testWidgets('Zwei mit demselben Namen bekommen ein Kennzeichen', (
    tester,
  ) async {
    final host = _host()
      ..addCard(_post(bert, 'Möwe', 'Hallo'))
      ..addCard(_post(cem, 'möwe', 'Auch hallo'));
    await showPlugin(tester, _plugin, host, section: 'talk');
    expect(markOf(bert.id), isNot(markOf(cem.id)));
    expect(find.text('Möwe (${markOf(bert.id)})'), findsOneWidget);
    expect(find.text('möwe (${markOf(cem.id)})'), findsOneWidget);
    expect(find.text('Bert'), findsNothing);
  });

  testWidgets('Lesen, antworten, an jemanden denken', (tester) async {
    final hard = _post(
      bert,
      'Kiesel',
      'Seit der Diagnose will ich manchmal nicht mehr leben.',
      topics: {Topic.selfharm},
      want: Want.listen,
      chat: true,
    );
    final host = _host(carers: [cem])
      ..addCard(hard)
      ..addCard(_reply(cem, 'Frau Brandt', 'Danke, dass du das sagst.', hard))
      ..addCard(
        _post(
          cem,
          'Frau Brandt',
          'Am Donnerstag treffen wir uns um 18 Uhr im Gemeindehaus.',
        ),
      );
    await host.write('aliases', {boardId: 'Möwe'});
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'talk',
      size: const Size(390, 1100),
    );
    expect(
      find.text('Begleitet von Selbsthilfekontaktstelle Hameln'),
      findsOneWidget,
    );
    expect(find.textContaining('nicht mehr leben'), findsNothing);
    await takeShot(tester, 'support-talk');

    // Oben links, dort liegt kein Knopf.
    await tester.tapAt(
      tester.getTopLeft(find.byKey(Key('post-${hard.id}'))) +
          const Offset(6, 6),
    );
    await tester.pumpAndSettle();
    expect(find.text('Begleitung'), findsOneWidget);
    expect(find.byKey(const Key('crisis')), findsOneWidget);
    await tapKey(tester, 'post-show');
    await takeShot(tester, 'support-post');
    await tapKey(tester, 'post-near');
    expect(host.sentSignals.single.$1, bert.id);
    expect(host.sentSignals.single.$2, nearSignal);
    expect(find.text('Gesendet'), findsOneWidget);

    await typeInto(tester, 'reply-text', 'Ich lese mit.');
    await tapKey(tester, 'reply-send');
    final reply = host.cardsIn[boardId]!.last;
    expect(reply.data['alias'], 'Möwe');
    expect(reply.text, 'Neue Antwort');
  });

  testWidgets('Zuerst ein Name, dann schreiben, bei Not mit Nummern', (
    tester,
  ) async {
    final host = _host();
    await showPlugin(tester, _plugin, host, section: 'talk');
    expect(find.text('Diese Gruppe hat keinen Träger'), findsOneWidget);
    await tapKey(tester, 'post-new');
    await typeInto(tester, 'kit-text', 'Möwe');
    await tapKey(tester, 'kit-text-ok');
    await typeInto(tester, 'post-text', 'Ich möchte nicht mehr leben.');
    expect(find.byKey(const Key('crisis')), findsOneWidget);
    await takeShot(tester, 'support-write');
    // Der Hinweis hält nichts auf.
    await tapKey(tester, 'form-save');
    final card = host.cardsIn[boardId]!.single;
    expect(card.data['alias'], 'Möwe');
    expect(card.text, 'Neuer Beitrag');

    await SupportStore.of(host).removeMine(boardId);
    expect(host.cardsIn[boardId], isEmpty);
  });

  testWidgets('Meldungen gehen an die Begleitung', (tester) async {
    final host = _host(carers: [cem]);
    final (post, own) = (
      _post(bert, 'Kiesel', 'Kauft meine Kur'),
      _post(cem, 'Frau Brandt', 'Hallo'),
    );
    host
      ..addCard(post)
      ..addCard(own);
    await showPlugin(tester, _plugin, host, section: 'talk');
    final store = SupportStore.of(host);
    await store.report(post, 'Werbung');
    expect(host.sentSignals.single.$1, cem.id);
    expect(host.reports, isEmpty);
    // Über die Begleitung selbst beschwert man sich beim Betreiber.
    await store.report(own, 'Beleidigung');
    expect(host.sentSignals, hasLength(1));
    expect(host.reports, hasLength(1));
  });

  testWidgets('Direkt nach dem Start wartet eine Meldung auf den Träger', (
    tester,
  ) async {
    final host = _host()
      ..joined[0] = testBoard(name: 'Leben mit Rheuma', data: const {});
    final post = _post(bert, 'Kiesel', 'Kauft meine Kur');
    host.addCard(post);
    await showPlugin(tester, _plugin, host, section: 'talk');
    expect(find.text('Diese Gruppe hat keinen Träger'), findsNothing);
    final sent = SupportStore.of(host).report(post, 'Werbung');
    await tester.pump(const Duration(seconds: 1));
    expect(host.reports, isEmpty);
    host
      ..joined[0] = testBoard(name: 'Leben mit Rheuma', data: _carer([cem]))
      ..changed();
    await tester.pump(const Duration(seconds: 1));
    await sent;
    expect(host.sentSignals.single.$1, cem.id);
  });

  testWidgets('Die Begleitung sieht Meldungen und schließt sie ab', (
    tester,
  ) async {
    final host = _host(carers: [anna], canModerate: true);
    final post = _post(bert, 'Kiesel', 'Kauft meine Kur');
    host.addCard(post);
    host.signalList.addAll([
      PluginSignal(
        id: 's1',
        from: cem.id,
        kind: reportSignal,
        data: {'board': boardId, 'card': post.id, 'reason': 'Werbung'},
        at: DateTime.now(),
      ),
      PluginSignal(
        id: 's2',
        from: cem.id,
        kind: reportSignal,
        data: const {'board': '!fremd:x', 'card': 'x', 'reason': 'Fremd'},
        at: DateTime.now(),
      ),
    ]);
    await showPlugin(tester, _plugin, host, section: 'talk');
    expect(find.text('Eine Meldung wartet auf dich.'), findsOneWidget);
    await tapKey(tester, 'group-open');
    expect(find.text('Ein Mitglied schreibt: „Werbung“'), findsOneWidget);
    expect(find.textContaining('Fremd'), findsNothing);
    await takeShot(tester, 'support-group');
    await tapKey(tester, 'report-done-s1');
    expect(find.textContaining('Werbung'), findsNothing);
  });

  testWidgets('Findbar ist eine Gruppe nur mit Träger', (tester) async {
    final host = FakePluginHost(me: anna)..clock = DateTime.now;
    await showPlugin(tester, _plugin, host, section: 'talk');
    await takeShot(tester, 'support-start');
    await tapKey(tester, 'board-create');
    await typeInto(tester, 'group-name', 'Leben mit Rheuma');
    expect(find.byKey(const Key('group-findable')), findsNothing);
    await tapKey(tester, 'group-carried-true');
    await typeInto(tester, 'group-org', 'Rheuma-Liga');
    await typeInto(tester, 'group-contact', 'info');
    await tapKey(tester, 'group-findable');
    await tapKey(tester, 'group-create');
    expect(host.joined, isEmpty);
    await tapKey(tester, 'group-confirm');
    await takeShot(tester, 'support-create');
    await tapKey(tester, 'group-create');
    final board = host.joined.single;
    expect(board.access, BoardAccess.onRequest);
    expect(board.about, contains('Träger: Rheuma-Liga'));
    expect(Carer.of(board)!.people, [anna.id]);
  });

  testWidgets('Ohne Träger bleibt sie geschlossen', (tester) async {
    final host = FakePluginHost(me: anna)..clock = DateTime.now;
    await showPlugin(tester, _plugin, host, section: 'talk');
    await tapKey(tester, 'board-create');
    await typeInto(tester, 'group-name', 'Wir vier');
    await tapKey(tester, 'group-create');
    expect(host.joined.single.access, BoardAccess.closed);
    expect(Carer.of(host.joined.single), isNull);
  });

  testWidgets('In offen lesbaren Gruppen schreibt man nicht', (tester) async {
    await showPlugin(
      tester,
      _plugin,
      _host(access: BoardAccess.open),
      section: 'talk',
    );
    expect(find.byKey(const Key('post-new')), findsNothing);
    expect(find.textContaining('kann jeder mitlesen'), findsOneWidget);
  });

  testWidgets('Hilfe jetzt, je Land', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host, section: 'help');
    expect(find.text('0800 1110111'), findsOneWidget);
    await takeShot(tester, 'support-help');
    await tapKey(tester, 'country-ch');
    expect(find.text('143'), findsOneWidget);
    expect(host.stored['country'], '"ch"');
  });

  for (final width in [340.0, 1200.0]) {
    testWidgets('Passt auf $width', (tester) async {
      final host = _host(carers: [cem])
        ..addCard(_post(bert, 'Kiesel mit einem recht langen Namen', 'Hallo'));
      for (final section in ['talk', 'help']) {
        await showPlugin(
          tester,
          _plugin,
          host,
          section: section,
          size: Size(width, 844),
          brightness: Brightness.dark,
        );
        await takeShot(tester, 'support-$section-${width.toInt()}');
      }
    });
  }
}
