import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/generations/chat_parts.dart';
import 'package:messenger/src/plugins/generations/common.dart';
import 'package:messenger/src/plugins/generations/generations_plugin.dart';
import 'package:messenger/src/plugins/generations/help.dart';
import 'package:messenger/src/plugins/generations/offer.dart';
import 'package:messenger/src/plugins/generations/prompts.dart';
import 'package:messenger/src/plugins/generations/store.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/shots.dart';

const _plugin = GenerationsPlugin();
final _until = DateTime.now().add(const Duration(days: 30));

FakePluginHost _host({int boards = 1}) => FakePluginHost(me: anna)
  ..clock = DateTime.now
  ..joined.addAll([
    testBoard(name: 'Mehrgenerationenhaus Mitte'),
    if (boards > 1) testBoard(id: '!zwei:matrix.test', name: 'Verein'),
  ]);

PluginCard _offer(
  Set<Role> roles,
  PluginUser who, {
  AgeBand? age,
  String topics = '',
  String about = '',
}) => testCard(
  offerKind,
  Offer(
    roles: roles,
    age: age,
    ways: const {Way.call, Way.text},
    topics: topics,
    about: about,
    until: _until,
  ).toData(),
  sender: who,
  key: 'offer-${who.name}',
);

FakePluginHost _full() => _host()
  ..addCard(_offer({Role.listen, Role.helpTech}, anna))
  ..addCard(
    _offer(
      {Role.needTech, Role.tell},
      bert,
      age: AgeBand.oldest,
      topics: 'Eisenbahn, Garten',
      about: 'Ich war 40 Jahre Lokführer.',
    ),
  )
  ..addCard(_offer({Role.company}, cem, age: AgeBand.young))
  ..addCard(
    testCard(storyKind, {
      'prompt': 'Was war dein erster Arbeitstag?',
      'text':
          'Um vier Uhr früh stand ich im Betriebswerk. Der Heizer drückte mir '
          'eine Schaufel in die Hand und sagte nur: Mach mal.',
    }),
  )
  ..addCard(
    testCard(wishKind, {
      'text': 'Wie hat man sich ohne Handy verabredet?',
    }, sender: cem),
  );

void main() {
  setUpAll(loadShotFonts);

  test('Jede Rolle hat ein Gegenstück', () {
    for (final role in Role.values) {
      expect(role.counterpart.counterpart, role);
    }
    final tells = Offer(roles: const {Role.tell, Role.teach}, until: _until);
    final hears = Offer(roles: const {Role.listen}, until: _until);
    expect(hears.fits(tells), {Role.tell});
    expect(hears.fits(hears), isEmpty);
  });

  test('Ohne bestätigte Volljährigkeit zeigt Simul nichts', () {
    final data = Offer(roles: const {Role.tell}, until: _until).toData();
    expect(Offer.of(testCard(offerKind, data)), isNotNull);
    expect(Offer.of(testCard(offerKind, {...data, 'adult': false})), isNull);
  });

  test('Die Wochenfrage wechselt montags', () {
    final monday = DateTime(2026, 12, 21);
    expect(monday.weekday, DateTime.monday);
    expect(weeklyPrompt(monday), weeklyPrompt(DateTime(2026, 12, 27, 23)));
    expect(weeklyPrompt(monday), isNot(weeklyPrompt(DateTime(2026, 12, 28))));
  });

  testWidgets('Menschen: Passendes zuerst', (tester) async {
    final host = _full();
    await showPlugin(tester, _plugin, host, size: const Size(390, 1200));
    final store = GenerationsStore.of(host);
    expect(store.others.first.$1.sender.id, bert.id);
    expect(store.others.first.$2, {Role.needTech, Role.tell});
    expect(find.text('Passt zu deinem Eintrag'), findsOneWidget);
    await takeShot(tester, 'generations-people');
    await tapKey(tester, 'write-${bert.id}');
    await tapKey(tester, 'kit-confirm');
    await typeInto(tester, 'kit-text', 'Guten Tag');
    await tapKey(tester, 'kit-text-ok');
    final hello = host.cardsIn[host.openedChats.single]!.single;
    expect(hello.data['text'], 'Guten Tag');
  });

  testWidgets('Einen Eintrag anlegen, in drei Schritten', (tester) async {
    final host = _host();
    await showPlugin(tester, _plugin, host, size: const Size(390, 1500));
    await tapKey(tester, 'offer-new');
    await tapKey(tester, 'offer-next');
    expect(find.text('Dein Eintrag, 1 von 3'), findsOneWidget);
    await tapKey(tester, 'role-tell');
    await takeShot(tester, 'generations-edit-1');
    await tapKey(tester, 'offer-next');
    // Der Hinweis ist mit dem Weiterblättern weg.
    expect(find.byType(SnackBar), findsNothing);
    await takeShot(tester, 'generations-edit-2');
    await tapKey(tester, 'offer-next');
    await typeInto(tester, 'offer-topics', 'Eisenbahn');
    await takeShot(tester, 'generations-edit-3');
    await tapKey(tester, 'offer-next');
    // Erst mit der Bestätigung, volljährig zu sein.
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(host.cardsIn[boardId] ?? const [], isEmpty);
    await tapKey(tester, 'offer-next');
    await tapKey(tester, 'kit-confirm');
    final card = host.cardsIn[boardId]!.single;
    expect(card.data['roles'], ['tell']);
    expect(card.data['topics'], 'Eisenbahn');
    expect(card.data.containsKey('age'), isFalse);
    await tapKey(tester, 'offer-remove');
    await tapKey(tester, 'kit-confirm');
    expect(host.cardsIn[boardId], isEmpty);
  });

  testWidgets('Erzählen und nachfragen', (tester) async {
    final host = _full();
    await showPlugin(
      tester,
      _plugin,
      host,
      section: 'stories',
      size: const Size(390, 1000),
    );
    await takeShot(tester, 'generations-stories');
    await tapKey(tester, 'story-weekly');
    await typeInto(tester, 'story-text', 'Mit Schlitten und kalten Füßen.');
    await tapKey(tester, 'form-save');
    await tapKey(tester, 'kit-confirm');
    final own = GenerationsStore.of(host).stories.first;
    expect(own.isOwn, isTrue);
    expect(own.value.prompt, weeklyPrompt(DateTime.now()));
  });

  testWidgets('Bei mehreren Kreisen wählt man, wen man fragt', (tester) async {
    final host = _host(boards: 2);
    await showPlugin(tester, _plugin, host, section: 'stories');
    await tapKey(tester, 'wish-new');
    await tapKey(tester, 'kit-confirm');
    await tapKey(tester, 'pick-!zwei:matrix.test');
    await typeInto(tester, 'kit-text', 'Wie war der Winter 78?');
    await tapKey(tester, 'kit-text-ok');
    expect(host.cardsIn['!zwei:matrix.test']!.single.kind, wishKind);
    expect(host.cardsIn[boardId] ?? const [], isEmpty);
  });

  testWidgets('Anleitung im Gespräch auf den Merkzettel', (tester) async {
    final host = _host();
    final card = testCard(guideKind, {
      'title': 'Ein Foto verschicken',
      'steps': ['Öffne das Gespräch.', 'Tippe auf die Büroklammer.'],
    }, room: '!g:matrix.test');
    host.addCard(card);
    await showPlugin(
      tester,
      _plugin,
      host,
      body: Builder(
        builder: (context) => Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: generationsCard(context, host, card),
          ),
        ),
      ),
    );
    await takeShot(tester, 'generations-guide');
    await tapKey(tester, 'keep-${card.id}');
    final store = GenerationsStore.of(host);
    expect(store.guides.single.from, 'Bert');
    expect(find.text('Steht auf deinem Merkzettel'), findsOneWidget);
    await store.drop(store.guides.single);
    expect(store.guides, isEmpty);
  });

  testWidgets('Eine Anleitung schreiben', (tester) async {
    final host = _host();
    await showPlugin(
      tester,
      _plugin,
      host,
      body: WriteGuide(store: GenerationsStore.of(host), chatId: '!g:x'),
    );
    await typeInto(tester, 'guide-title', 'Lauter stellen');
    await typeInto(tester, 'guide-step-1', 'Drück die obere Taste.');
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pump();
    final card = host.cardsIn['!g:x']!.single;
    expect(card.data['steps'], ['Drück die obere Taste.']);
  });

  for (final width in [340.0, 390.0, 1200.0]) {
    testWidgets('Große Schrift passt auf $width', (tester) async {
      final host = _full();
      await host.write('large', true);
      for (final section in ['people', 'stories', 'help']) {
        await showPlugin(
          tester,
          _plugin,
          host,
          section: section,
          size: Size(width, 900),
        );
        await takeShot(tester, 'generations-$section-${width.toInt()}');
      }
      await showPlugin(
        tester,
        _plugin,
        host,
        size: Size(width, 900),
        body: LargeText(
          store: GenerationsStore.of(host),
          child: SafetyPage(host: host),
        ),
      );
      await takeShot(tester, 'generations-safety-${width.toInt()}');
    });
  }
}
