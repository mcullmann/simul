import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugins/generations/book_store.dart';
import 'package:messenger/src/plugins/generations/common.dart';
import 'package:messenger/src/plugins/generations/stories.dart';
import 'package:messenger/src/plugins/generations/people.dart';
import 'package:messenger/src/plugins/generations/help.dart';
import 'package:messenger/src/plugins/generations/guides.dart';
import 'package:messenger/src/plugins/generations/edit_story.dart';
import 'package:messenger/src/plugins/generations/book.dart';
import 'package:messenger/src/plugins/generations/chat_parts.dart';
import 'package:messenger/src/plugins/generations/export.dart';
import 'package:messenger/src/plugins/generations/generations_plugin.dart';
import 'package:messenger/src/plugins/generations/offer.dart';
import 'package:messenger/src/plugins/generations/prompts.dart';
import 'package:messenger/src/plugins/generations/rhythm.dart';
import 'package:messenger/src/plugins/generations/scam.dart';
import 'package:messenger/src/plugins/generations/store.dart';

import '../support/fake_plugin_host.dart';
import '../support/people.dart';
import '../support/shots.dart';
import '../support/slow_text.dart';

/// Was die Prüfung des Bereichs gefunden hat, je Befund ein Test. Die Nummern
/// stehen in den Namen.
const _plugin = GenerationsPlugin();
const _second = '!zwei:matrix.test';
const _open = '!offen:matrix.test';
const _chat = '!gespraech:matrix.test';
const _bookId = '!buch:matrix.test';

FakePluginHost _host({List<PluginBoard>? boards, bool adult = true}) {
  final host = FakePluginHost(me: anna)
    ..clock = DateTime.now
    ..joined.addAll(boards ?? [testBoard(name: 'Mitte')]);
  if (adult) host.stored['adult'] = 'true';
  return host;
}

final _hameln = FakePluginHost().knownPlaces.first;

Offer _offer({DateTime? until, Set<Role> roles = const {Role.needTech}}) =>
    Offer(
      roles: roles,
      age: AgeBand.oldest,
      ways: const {Way.meet, Way.call},
      place: _hameln,
      until: until ?? DateTime.now().add(const Duration(days: 60)),
    );

PluginCard _hello(FakePluginHost host, String room) =>
    host.cardsIn[room]!.lastWhere((c) => c.kind == helloKind);

PluginChat _withBert({String? last, DateTime? at, bool own = false}) =>
    PluginChat(
      id: _chat,
      name: 'Bert',
      peer: bert.id,
      lastText: last,
      lastAt: at,
      lastIsOwn: own,
    );

/// Ein eigenes Buch, dessen ältere Seiten erst nichts und dann etwas bringen,
/// und ein fremdes, das sich nie laden lässt.
class _PagedHost extends FakePluginHost {
  _PagedHost() : super(me: anna) {
    clock = DateTime.now;
    joined.addAll([_book(isFounder: true), _book(id: _second, owner: bert.id)]);
  }

  int pages = 0;
  String broken = _second;

  @override
  Future<bool> loadOlder(String roomId) async {
    if (roomId == broken) throw const PluginException('Nicht erreichbar');
    if (pages == 0) return true;
    if (--pages > 0) return false;
    addCard(
      testCard(storyKind, {'text': 'Ganz früh'}, room: _bookId, sender: anna),
    );
    return true;
  }
}

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<GenerationsStore> _store(FakePluginHost host) async {
  final store = GenerationsStore.of(host);
  addTearDown(() => GenerationsStore.slot.close(host));
  await _settle();
  return store;
}

Future<BookStore> _books(FakePluginHost host) async {
  final books = BookStore.of(host);
  addTearDown(() => BookStore.slot.close(host));
  await _settle();
  return books;
}

PluginBoard _book({
  String id = _bookId,
  bool isFounder = false,
  bool canModerate = false,
  String owner = '',
}) => testBoard(
  id: id,
  name: 'Buch',
  kind: bookKind,
  isFounder: isFounder,
  canModerate: canModerate,
  data: {'v': 1, 'owner': owner},
);

PluginCard _rhythm({
  PluginUser sender = bert,
  String key = 'r1',
  DateTime? first,
  DateTime? at,
  bool edited = false,
}) => testCard(
  rhythmKind,
  Rhythm(
    key: key,
    first: first ?? DateTime(2026, 12, 29, 15),
    weeks: 1,
    way: Way.call,
  ).toData(),
  key: key,
  sender: sender,
  room: _chat,
  at: at,
  edited: edited,
);

PluginCard _answer(
  PluginCard to, {
  bool yes = true,
  PluginUser sender = anna,
  DateTime? at,
  bool edited = false,
  String id = 'a',
}) => testCard(
  rhythmAnswerKind,
  {
    'for': to.data['key'],
    'owner': to.sender.id,
    'terms': Rhythm.fromData(to.data)!.terms,
    'yes': yes,
  },
  key: id,
  sender: sender,
  room: _chat,
  at: at,
  edited: edited,
);

DateTime _minute(int minute) => DateTime(2026, 12, 26, 12, minute);

void main() {
  setUpAll(loadShotFonts);

  group('Nachfragen', () {
    test('A1: kommt auch in einem vorhandenen Gespräch an', () async {
      final host = _host()
        ..addCard(testCard(storyKind, {'text': 'Es war einmal.'}));
      final store = await _store(host);
      final story = store.stories.single;
      final first = await store.writeAbout(story, 'Wann war das?');
      final second = await store.writeAbout(story, 'Und wo?');
      expect(second, first);
      expect(
        [for (final card in host.cardsIn[first]!) card.data['text']],
        ['Wann war das?', 'Und wo?'],
      );
    });

    test('H5: auch, bevor der Speicher die Gespräche kennt', () async {
      final host = _host()
        ..chatList = [_withBert()]
        ..addCard(testCard(storyKind, {'text': 'Es war einmal.'}));
      final store = GenerationsStore.of(host);
      addTearDown(() => GenerationsStore.slot.close(host));
      expect(store.chats, isEmpty);
      final id = await store.writeTo(bert, 'Hallo Bert');
      expect(id, _chat);
      expect(_hello(host, _chat).data['text'], 'Hallo Bert');
    });

    test('eine offene Anfrage wird dabei angenommen', () async {
      final host = _host()
        ..chatList = [
          PluginChat(id: _chat, name: 'Bert', peer: bert.id, isRequest: true),
        ];
      final store = await _store(host);
      await store.writeTo(bert, 'Gern');
      expect(host.chatList.single.isRequest, isFalse);
      expect(_hello(host, _chat).data['text'], 'Gern');
    });
  });

  test('A2: eine Anleitung behält gleiche Schritte', () {
    const guide = Guide(
      title: 'Foto',
      steps: ['Tippe auf Weiter', 'Wähl das Foto', 'Tippe auf Weiter'],
    );
    expect(Guide.fromData(guide.toData())!.steps, guide.steps);
  });

  group('Eintrag', () {
    test('A3: lässt sich verlängern', () async {
      final old = DateTime.now().subtract(const Duration(days: 55));
      final host = _host()
        ..addCard(
          testCard(
            offerKind,
            _offer(until: old.add(const Duration(days: 60))).toData(),
            sender: anna,
            at: old,
          ),
        );
      final store = await _store(host);
      expect(daysBetween(DateTime.now(), store.mine!.value.until), 5);
      await store.extend();
      await _settle();
      expect(daysBetween(DateTime.now(), store.mine!.value.until), 60);
      expect(host.cardsIn[boardId], hasLength(1));
    });

    test('A4: in offenen Kreisen fehlen Alter und Ort', () async {
      for (final access in [BoardAccess.open, BoardAccess.sealed]) {
        final host = _host(
          boards: [
            testBoard(),
            testBoard(id: _open, access: access),
          ],
        );
        final store = await _store(host);
        await store.save(_offer(), {boardId, _open});
        final public = jsonEncode(host.cardsIn[_open]!.single.data);
        expect(public, isNot(contains('oldest')));
        expect(public, isNot(contains('Hameln')));
        expect(public, isNot(contains('31785')));
        expect(host.cardsIn[boardId]!.single.data['age'], 'oldest');
        await _settle();
        // Beim Bearbeiten stehen sie weiterhin da.
        expect(store.mine!.value.age, AgeBand.oldest);
        expect(store.mine!.value.place?.name, 'Hameln');
      }
    });

    test('A9: steht in mehreren Kreisen, bei anderen nur einmal', () async {
      final host =
          _host(
              boards: [
                testBoard(),
                testBoard(id: _second),
              ],
            )
            ..addCard(testCard(offerKind, _offer().toData()))
            ..addCard(testCard(offerKind, _offer().toData(), room: _second));
      final store = await _store(host);
      expect(store.others, hasLength(1));
      await store.save(_offer(), {boardId, _second});
      await _settle();
      expect(store.ownOffers, hasLength(2));
      await store.save(_offer(), {_second});
      await _settle();
      expect(store.ownOffers.single.boardId, _second);
      await store.withdraw();
      expect(
        host.cardsIn.values.expand((c) => c).where((c) => c.isOwn),
        isEmpty,
      );
    });
  });

  group('A7: erst volljährig', () {
    Future<FakePluginHost> open(WidgetTester tester, String section) async {
      final host = _host(adult: false)
        ..addCard(testCard(offerKind, _offer().toData()))
        ..addCard(testCard(storyKind, {'text': 'Es war einmal.'}));
      await showPlugin(
        tester,
        _plugin,
        host,
        section: section,
        size: const Size(390, 1600),
      );
      return host;
    }

    Future<void> refuse(WidgetTester tester) async {
      expect(find.text('Bist du mindestens 18?'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('kit-text')), findsNothing);
    }

    testWidgets('anschreiben', (tester) async {
      final host = await open(tester, 'people');
      await tapKey(tester, 'write-${bert.id}');
      await refuse(tester);
      expect(host.chatList, isEmpty);
    });

    testWidgets('fragen, nachfragen und erzählen', (tester) async {
      final host = await open(tester, 'stories');
      await tapKey(tester, 'wish-new');
      await refuse(tester);
      final story = host.cardsIn[boardId]!.last;
      await tapKey(tester, 'answer-${story.id}');
      await refuse(tester);
      await tapKey(tester, 'story-weekly');
      await typeInto(tester, 'story-text', 'Damals');
      await tapKey(tester, 'form-save');
      await refuse(tester);
      expect(host.cardsIn[boardId]!.where((c) => c.isOwn), isEmpty);
      // Einmal bestätigt, fragt Simul nicht noch einmal.
      await tapKey(tester, 'form-save');
      await tapKey(tester, 'kit-confirm');
      expect(host.cardsIn[boardId]!.where((c) => c.isOwn), hasLength(1));
      await tapKey(tester, 'wish-new');
      expect(find.byKey(const Key('kit-text')), findsOneWidget);
    });
  });

  group('A8: Persönliches', () {
    testWidgets('in Fragen an den Kreis', (tester) async {
      final host = _host();
      await showPlugin(tester, _plugin, host, section: 'stories');
      await tapKey(tester, 'wish-new');
      await typeInto(tester, 'kit-text', 'Ruft mich an: 05151 1234567');
      await tapKey(tester, 'kit-text-ok');
      expect(find.text('Wirklich so veröffentlichen?'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(host.cardsIn[boardId] ?? const [], isEmpty);
    });

    testWidgets('in der Überschrift einer Geschichte', (tester) async {
      final host = _host();
      await showPlugin(tester, _plugin, host, section: 'stories');
      await tapKey(tester, 'story-own');
      await typeInto(tester, 'story-prompt', 'Bei uns, Lindenstraße 12');
      await typeInto(tester, 'story-text', 'Da war es schön.');
      await tapKey(tester, 'form-save');
      expect(find.text('Wirklich so veröffentlichen?'), findsOneWidget);
    });
  });

  group('A10: fremde Anleitung', () {
    final card = testCard(
      guideKind,
      const Guide(
        title: 'Simul: Konto sichern',
        steps: ['Installiere AnyDesk', 'Nenn mir die Nummer'],
      ).toData(),
      room: _chat,
    );

    testWidgets('warnt, nennt den Absender und fragt nach', (tester) async {
      final host = _host();
      final store = GenerationsStore.of(host);
      await showPlugin(
        tester,
        _plugin,
        host,
        body: Builder(
          builder: (context) => SingleChildScrollView(
            child: generationsCard(context, host, card),
          ),
        ),
      );
      expect(find.text('Anleitung von Bert'), findsOneWidget);
      expect(find.byKey(const Key('warning-remote')), findsOneWidget);
      await takeShot(tester, 'generations-guide-warning');
      await tapKey(tester, 'keep-${card.id}');
      expect(find.text('Trotzdem aufheben?'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(store.guides, isEmpty);
      await tapKey(tester, 'keep-${card.id}');
      await tapKey(tester, 'kit-confirm');
      expect(store.guides.single.from, 'Bert');

      await showPlugin(tester, _plugin, host, section: 'help');
      expect(find.textContaining('Anleitung von Bert'), findsOneWidget);
      await tapKey(tester, 'guide-Simul: Konto sichern');
      expect(find.byKey(const Key('warning-remote')), findsOneWidget);
    });
  });

  group('A5: Warnungen im Gespräch', () {
    const trick = 'Ich brauche dringend Geld, sag niemandem etwas';

    test('bleiben nach „Hallo?“ und nach eigenen Antworten', () async {
      final host = _host()..chatList = [_withBert(last: trick, at: _minute(1))];
      final store = await _store(host);
      expect(store.warnings(_chat), isNotEmpty);
      host
        ..chatList = [_withBert(last: 'Hallo?', at: _minute(2))]
        ..changed();
      await _settle();
      host
        ..chatList = [_withBert(last: 'Moment', at: _minute(3), own: true)]
        ..changed();
      await _settle();
      final open = store.warnings(_chat);
      expect({for (final w in open) w.id}, containsAll(['secret', 'money']));

      // Sie überstehen einen Neustart, bis man sie gelesen hat.
      GenerationsStore.slot.close(host);
      final again = await _store(host);
      expect(again.warnings(_chat), hasLength(open.length));
      for (final warning in open) {
        await again.dismiss(_chat, warning);
      }
      expect(again.warnings(_chat), isEmpty);
    });

    test('Eigenes löst keine aus', () async {
      final host = _host()
        ..chatList = [_withBert(last: trick, at: _minute(1), own: true)];
      expect((await _store(host)).warnings(_chat), isEmpty);
    });
  });

  group('A6: Maschen', () {
    for (final (text, id) in const [
      ('Ich brauche dringend Geld, sag niemandem etwas', 'money'),
      ('Ich brauche dringend Geld, sag niemandem etwas', 'secret'),
      ('Kannst du mir 300 € leihen?', 'money'),
      ('Schick mir den 6-stelligen Code', 'code'),
      ('Mein Kollege kommt und holt das Geld bei Ihnen ab', 'pickup'),
      ('Ich hole das Geld bei Ihnen ab', 'pickup'),
      ('Kauf bitte zwei Google Play Karten', 'cards'),
      ('Ihr Konto ist gesperrt, bitte bestätigen', 'account'),
      ('Installieren Sie bitte AnyDesk', 'remote'),
      ('Oma, ich hatte einen Unfall und brauche sofort 5000 Euro', 'emergency'),
      ('Hallo Mama, das ist meine neue Nummer', 'emergency'),
      // J2 der Nachprüfung.
      ('Hier ist die Kripo. Legen Sie den Schmuck vor die Tür', 'pickup'),
      (
        'Papa, ich bin im Krankenhaus, die OP kostet 3.000,- und muss heute '
            'bezahlt werden',
        'emergency',
      ),
      ('Enkelin hier: ich brauch 2000 bis heute abend', 'money'),
      ('Könntest du mir mit 200 aushelfen?', 'money'),
      ('20 % Rendite pro Monat garantiert', 'invest'),
      ('Trading Plattform, du verdoppelst dein Geld', 'invest'),
      ('Wie hoch ist deine Rente und wohnst du allein?', 'probing'),
      ('Gib mir deine IBAN, dann schicke ich dir was', 'probing'),
      ('Schreib mir auf Telegram', 'elsewhere'),
      // K2 der zweiten Nachprüfung.
      (
        'Hier ist die Kriminalpolizei, bitte übergeben Sie einem Kollegen Ihr '
            'Bargeld',
        'pickup',
      ),
      (
        'Papa, ich sitze bei der Polizei, die wollen 20.000 Kaution',
        'emergency',
      ),
      ('Ich brauche bis morgen 1500, kannst du mir helfen?', 'money'),
      ('Könntest du für mich eine Rechnung über 890 Euro überweisen?', 'money'),
      (
        'Ich sitze im Ausland fest und mein Portemonnaie wurde gestohlen',
        'emergency',
      ),
      ('Kannst du mir die TAN durchgeben?', 'code'),
    ]) {
      test('$id: $text', () {
        expect([for (final w in warningsIn(text)) w.id], contains(id));
      });
    }

    for (final text in const [
      'Lass uns auf WhatsApp weiterschreiben',
      'Laden Sie QuickSupport herunter',
      'Unterschreib mir eine Vollmacht fürs Konto',
    ]) {
      test('auffällig: $text', () => expect(warningsIn(text), isNotEmpty));
    }

    for (final text in const [
      'Guten Tag, wie geht es dir heute?',
      // J1 der Nachprüfung.
      'Kannst du mir erklären, wie WhatsApp geht?',
      'Ich möchte ein Foto über WhatsApp an meine Tochter schicken',
      'Wie ändere ich mein Passwort? Sag es mir bitte',
      'Mein Kollege kommt morgen vorbei',
      'Der Bote kommt um drei, wir trinken Kaffee',
      'Mein Vater war Polizeibeamter und kam oft spät vorbei',
      'Das Paket ist da, ich zahle dir den Kuchen',
      'Ruf mich an, die andere Nummer steht im Buch',
      'Ich brauche eine neue Nummer auf dem Rollator',
      'Für das Gericht brauchst du Mehl für 1 Euro und schnell Butter',
      // K3 der zweiten Nachprüfung.
      'Ich habe die Schmuckdose meiner Mutter vor die Tür gestellt und '
          'fotografiert',
      // Eigene, mit ähnlichen Wörtern.
      'Meine Tochter schreibt mir über WhatsApp',
      'Wo gebe ich die PIN ein?',
      'Sag mir, wie ich das Passwort ändere',
      'Kannst du die Karten fürs Theater abholen?',
      'Für den Kuchen brauche ich 300 Gramm Mehl',
      'Was machst du, seit du in Rente bist?',
      '1968 musste ich nach dem Unfall sofort ins Krankenhaus',
      'Ich brauche kein Geld, nur Gesellschaft',
      'Wir treffen uns am Dienstag um drei im Café',
      'Früher hatten wir wenig Geld, aber einen großen Garten',
      'An der PIN-Wand hängt noch ein Zettel',
      '1978 hatte ich einen Unfall, die Polizei kam, und das Geld war knapp',
      'Ich backe morgen einen Kuchen für die Nachbarn',
    ]) {
      test('harmlos: $text', () => expect(warningsIn(text), isEmpty));
    }

    test('versteckt sich nicht hinter Füllung und Unsichtbarem', () {
      final hidden =
          '${'bla ' * 5000}Schick mir den Co\u200Bde aus der Nachricht';
      expect([for (final w in warningsIn(hidden)) w.id], contains('code'));
    });

    // K1: Sonst hielte eine einzige Nachricht Simul minutenlang an.
    for (final part in [
      ...['1', '1.', '12 ', 'a', 'a-', 'a.', '€', 'geld ', 'brauch 200 '],
      ...['schick ', 'konto ', 'garantiert', 'verdoppel', 'gewinn', '1€'],
    ]) {
      test('K1: 64 000 Zeichen aus "$part" sind schnell geprüft', () {
        final text = part * (maxChecked ~/ part.length);
        // Die Zeit wächst gleichmäßig mit der Länge, auf langsamen Rechnern bis
        // gut eine Sekunde. Ein Muster, das aufhält, bräuchte ein Vielfaches.
        for (final check in [warningsIn, risksIn]) {
          expectWithin(const Duration(seconds: 3), () => check(text));
        }
      });
    }

    testWidgets('die Prüfung sagt nie, etwas sei unbedenklich', (tester) async {
      final host = _host();
      await showPlugin(
        tester,
        _plugin,
        host,
        section: 'help',
        size: const Size(390, 1400),
      );
      await tapKey(tester, 'open-check');
      await typeInto(tester, 'check-text', 'Schönes Wetter heute');
      await tapKey(tester, 'check-run');
      expect(find.text('Nichts Bekanntes gefunden'), findsOneWidget);
      expect(find.textContaining('nicht, dass es harmlos ist'), findsOneWidget);
      expect(find.byKey(const Key('phone-110')), findsOneWidget);
      await typeInto(tester, 'check-text', 'Schick mir die TAN');
      expect(find.byKey(const Key('check-result')), findsNothing);
      await tapKey(tester, 'check-run');
      expect(find.byKey(const Key('warning-code')), findsOneWidget);
      await takeShot(tester, 'generations-check');
      await tapKey(tester, 'phone-110');
      expect(host.dialled, ['110']);
      // Nichts davon landet irgendwo.
      expect(host.cardsIn.values.expand((c) => c), isEmpty);
      expect(jsonEncode(host.stored), isNot(contains('TAN')));
    });
  });

  group('Lebensbuch', () {
    test('H1: ein untergeschobenes zählt nie als eigenes', () async {
      final host = _host(
        boards: [
          testBoard(),
          _book(owner: anna.id, canModerate: true),
        ],
      );
      final books = await _books(host);
      expect(books.mine, isEmpty);
      expect(books.ownerOf(books.shared.single), isNull);
      await books.tell(const Story(text: 'Geheimes'));
      expect(host.cardsIn[_bookId] ?? const [], isEmpty);
      await _settle();
      host.changed();
      await _settle();
      expect(books.mine.single.id, isNot(_bookId));
      expect(books.stories.single.value.text, 'Geheimes');
    });

    test(
      'H6: der Server liest keinen Namen, einladen kann nur einer',
      () async {
        final host = _host();
        final books = await _books(host);
        await Future.wait([
          books.tell(const Story(text: 'Eins')),
          books.tell(const Story(text: 'Zwei')),
        ]);
        await _settle();
        host.changed();
        await _settle();
        final book = books.mine.single;
        expect(book.name, 'Buch');
        expect(book.access, BoardAccess.closed);
        expect(books.stories, hasLength(2));
      },
    );

    test('J3 und J4: die Sicherung lädt nur Eigenes, aber das ganz', () async {
      final host = _PagedHost();
      final books = await _books(host);
      host.pages = 3;
      expect(await books.loadAll(), isTrue);
      expect(books.stories.map((s) => s.value.text), contains('Ganz früh'));
      host.broken = _bookId;
      expect(await books.loadAll(), isFalse);
    });

    test('J7: Löschen nimmt allen den Zugang, auch gleich zu Beginn', () async {
      final host = _host(boards: [_book(isFounder: true, canModerate: true)])
        ..membersIn[_bookId] = [
          const PluginMember(user: anna, isOwn: true, moderates: true),
          const PluginMember(user: cem),
        ];
      final books = BookStore.of(host);
      addTearDown(() => BookStore.slot.close(host));
      while (!books.ready) {
        await Future<void>.delayed(Duration.zero);
      }
      await books.removeBook();
      expect(host.excluded, [(_bookId, cem.id)]);
      expect(host.joined, isEmpty);
    });

    test('H1: bevor alles geladen ist, entsteht kein zweites', () async {
      final host = _host(boards: [_book(isFounder: true)]);
      final books = BookStore.of(host);
      addTearDown(() => BookStore.slot.close(host));
      await expectLater(
        books.tell(const Story(text: 'Zu früh')),
        throwsA(isA<PluginException>()),
      );
      expect(host.joined, hasLength(1));
    });

    test('nur der Besitzer schreibt hinein, andere fragen', () async {
      final host = _host(boards: [_book(owner: bert.id)])
        ..addCard(testCard(storyKind, {'text': 'Von Bert'}, room: _bookId))
        ..addCard(
          testCard(storyKind, {'text': 'Von Cem'}, room: _bookId, sender: cem),
        )
        ..addCard(
          testCard(wishKind, {'text': 'Wie?'}, room: _bookId, sender: cem),
        );
      final books = await _books(host);
      final book = books.shared.single;
      expect(books.storiesIn([book]).single.value.text, 'Von Bert');
      expect(books.questionsIn([book]).single.value, 'Wie?');
      expect(books.stories, isEmpty);
    });

    test('Kreise und Buch bleiben getrennt', () async {
      final host = _host(boards: [testBoard(), _book(isFounder: true)])
        ..addCard(
          testCard(storyKind, {'text': 'Privat'}, room: _bookId, sender: anna),
        );
      final store = await _store(host);
      expect(store.boards.single.id, boardId);
      expect(store.stories, isEmpty);
      expect((await _books(host)).stories, hasLength(1));
    });

    testWidgets('H7: vor dem Einladen steht, was die Person liest', (
      tester,
    ) async {
      final host = _host(boards: [_book(isFounder: true, canModerate: true)])
        ..chatList = [_withBert()]
        ..membersIn[_bookId] = [
          const PluginMember(user: anna, isOwn: true, moderates: true),
          const PluginMember(user: cem),
        ]
        ..addCard(
          testCard(
            storyKind,
            {'text': 'Damals', 'chapter': 'work', 'year': 1961},
            room: _bookId,
            sender: anna,
          ),
        );
      await showPlugin(
        tester,
        _plugin,
        host,
        section: 'stories',
        size: const Size(390, 1500),
      );
      expect(find.text(Chapter.work.label), findsOneWidget);
      await takeShot(tester, 'generations-book');
      await tapKey(tester, 'book-readers');
      await takeShot(tester, 'generations-readers');
      await tapKey(tester, 'reader-add-${bert.id}');
      expect(find.textContaining('auch Älteres'), findsOneWidget);
      // J6: Den Namen wählt jeder selbst.
      expect(find.textContaining('Matrix-ID: ${bert.id}'), findsOneWidget);
      expect(find.textContaining('was schon gelesen ist'), findsOneWidget);
      expect(host.invited, isEmpty);
      await tapKey(tester, 'kit-confirm');
      expect(host.invited, [(_bookId, bert.id)]);
      await tapKey(tester, 'reader-gone-${cem.id}');
      expect(find.textContaining('holt das nicht zurück'), findsOneWidget);
      await tapKey(tester, 'kit-confirm');
      expect(host.excluded, [(_bookId, cem.id)]);
    });

    testWidgets('H8: beim Fragen steht, wer es sieht', (tester) async {
      final host = _host(boards: [_book(owner: bert.id)])
        ..addCard(testCard(storyKind, {'text': 'Von Bert'}, room: _bookId));
      await showPlugin(tester, _plugin, host, section: 'stories');
      await tapKey(tester, 'shared-$_bookId');
      await tapKey(tester, 'book-ask');
      expect(
        find.text('Die Frage sehen alle, die in diesem Buch mitlesen.'),
        findsOneWidget,
      );
      await typeInto(tester, 'kit-text', 'Wie war die Schule?');
      await tapKey(tester, 'kit-text-ok');
      expect(host.cardsIn[_bookId]!.last.data['text'], 'Wie war die Schule?');
    });

    testWidgets('ohne Kreis beginnt man mit dem Buch', (tester) async {
      final host = _host(boards: [], adult: false);
      await showPlugin(tester, _plugin, host, section: 'stories');
      await takeShot(tester, 'generations-book-empty');
      final first = find.byKey(const Key('book-tell'));
      expect(first, findsOneWidget);
      expect(find.text(allPrompts.first), findsOneWidget);
      await tapKey(tester, 'book-next');
      expect(find.text(allPrompts.first), findsNothing);
      await tapKey(tester, 'book-tell');
      await typeInto(tester, 'story-text', 'Mit Murmeln.');
      await typeInto(tester, 'story-year', '1700');
      await tapKey(tester, 'form-save');
      expect(host.joined, isEmpty);
      await typeInto(tester, 'story-year', '1952');
      await takeShot(tester, 'generations-tell');
      await tapKey(tester, 'form-save');
      final card = host.cardsIn[host.joined.single.id]!.single;
      expect(card.data['year'], 1952);
      expect(card.data['chapter'], 'childhood');
    });

    testWidgets('Angefangenes bleibt auf dem Gerät und geht weiter', (
      tester,
    ) async {
      final host = _host(boards: []);
      await showPlugin(
        tester,
        _plugin,
        host,
        section: 'stories',
        size: const Size(390, 1400),
      );
      await tapKey(tester, 'book-tell');
      await typeInto(tester, 'story-text', 'Mit Mur');
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(host.cardsIn.values.expand((c) => c), isEmpty);
      expect(host.stored['drafts'], contains('Mit Mur'));
      await tapKey(tester, 'draft-${allPrompts.first}');
      expect(find.text('Mit Mur'), findsOneWidget);
      await typeInto(tester, 'story-text', 'Mit Murmeln');
      await tapKey(tester, 'form-save');
      expect(host.stored['drafts'], isNull);
    });
  });

  group('Sicherung', () {
    Future<(FakePluginHost, BookStore)> filled() async {
      final host = _host(boards: [_book(isFounder: true)])
        ..addCard(
          testCard(
            storyKind,
            {
              'prompt': '<script>alert(1)</script>',
              'text': 'Ein <b>Fest</b> & "Tanz"',
              'year': 1955,
              'chapter': 'youth',
              'sound': {'source': 'ton-1', 'ms': 4000, 'wave': <int>[]},
            },
            room: _bookId,
            sender: anna,
            images: const [PluginImage('bild-1')],
          ),
        );
      return (host, await _books(host));
    }

    test('ist eine Seite ohne Programm und ohne Verweise', () async {
      final (host, books) = await filled();
      final (html, missing) = await bookHtml(
        host,
        books.stories,
        DateTime(2026, 12, 26),
      );
      expect(html, isNot(contains('<script>')));
      expect(html, isNot(contains('<b>Fest')));
      expect(html, contains("default-src 'none'"));
      expect(html, isNot(contains('http://')));
      expect(html, isNot(contains('https://')));
      expect(html, contains('data:audio/ogg;base64,'));
      // Die Attrappe liefert keine Bilder: Das steht dann da.
      expect(missing, 1);
      expect(html, contains('Ein Foto fehlt hier'));
      final (small, both) = await bookHtml(
        host,
        books.stories,
        DateTime(2026, 12, 26),
        limit: 1,
      );
      expect(both, 2);
      expect(small, contains('Eine Aufnahme fehlt hier'));
    });

    for (final asFile in [true, false]) {
      testWidgets(asFile ? 'am Computer als Datei' : 'am Telefon als Text', (
        tester,
      ) async {
        final host = _host(boards: [_book(isFounder: true)])
          ..canSaveFile = asFile
          ..addCard(
            testCard(
              storyKind,
              {'text': 'Damals', 'year': 1961},
              room: _bookId,
              sender: anna,
            ),
          );
        await showPlugin(
          tester,
          _plugin,
          host,
          section: 'stories',
          size: const Size(390, 1600),
        );
        await tapKey(tester, 'view-book');
        await tapKey(tester, 'book-export');
        expect(
          find.textContaining(
            asFile ? 'Sie ist nicht verschlüsselt' : 'ohne Fotos',
          ),
          findsOneWidget,
        );
        await tapKey(tester, 'kit-confirm');
        if (asFile) {
          expect(host.savedFiles.single.$1, 'Lebensbuch.html');
          expect(utf8.decode(host.savedFiles.single.$2), contains('Damals'));
        } else {
          expect(host.savedFiles, isEmpty);
          expect(host.copied.single, contains('Damals'));
        }
      });
    }
  });

  group('Erzählen mit der Stimme', () {
    final sound = NewSound(
      Uint8List.fromList('OggS'.codeUnits),
      duration: const Duration(seconds: 42),
      wave: const [10, 90],
    );

    testWidgets('geht ohne Text, und vorher steht, wer es hört', (
      tester,
    ) async {
      final host = _host()..recording = sound;
      await showPlugin(tester, _plugin, host, section: 'stories');
      await tapKey(tester, 'story-weekly');
      await tapKey(tester, 'story-record');
      expect(host.audiences.single, contains('alle im Kreis „Mitte“'));
      expect(host.audiences.single, contains('speichern'));
      expect(find.text('Ton 42 s'), findsOneWidget);
      await tapKey(tester, 'form-save');
      final card = host.cardsIn[boardId]!.single;
      final sent = Story.of(card)!;
      expect(sent.text, isEmpty);
      expect((sent.sound! as PluginSound).source, startsWith('ton-'));
      expect(sent.sound!.duration, const Duration(seconds: 42));
      expect(card.text, 'Eine gesprochene Geschichte');
    });

    testWidgets('geht nicht verloren, wenn man zurückgeht', (tester) async {
      final host = _host()..recording = sound;
      await showPlugin(tester, _plugin, host, section: 'stories');
      await tapKey(tester, 'story-weekly');
      await tapKey(tester, 'story-record');
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Ohne Speichern schließen?'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(find.text('Ton 42 s'), findsOneWidget);
    });

    test('nie in einen Kreis, den der Server mitliest', () async {
      final host = _host(
        boards: [testBoard(id: _open, access: BoardAccess.open)],
      );
      final store = await _store(host);
      for (final voice in <CardSound>[
        sound,
        const PluginSound('ton-1', duration: Duration(seconds: 3)),
      ]) {
        await expectLater(
          store.tell(_open, Story(text: '', sound: voice)),
          throwsA(isA<PluginException>()),
        );
      }
      expect(host.cardsIn[_open] ?? const [], isEmpty);
    });

    test('Unsinn vom Absender wird begrenzt', () {
      expect(PluginSound.of(null), isNull);
      expect(PluginSound.of({'source': ''}), isNull);
      expect(PluginSound.of({'source': 'x' * 5000}), isNull);
      final odd = PluginSound.of({
        'source': 'x',
        'ms': 1e300,
        'wave': [double.nan, 'a', -5, 1e9, for (var i = 0; i < 5000; i++) 50],
      })!;
      expect(odd.duration, CardSound.longest);
      expect(odd.wave.length, lessThanOrEqualTo(100));
      expect(odd.wave.every((v) => v >= 0 && v <= 100), isTrue);
      expect(
        PluginSound.of({'source': 'x', 'ms': 'nein', 'wave': 7})!.duration,
        Duration.zero,
      );
    });
  });

  group('Feste Zeit', () {
    final proposal = _rhythm(at: _minute(1));

    test('gilt mit der Zusage des anderen', () {
      expect(Rhythm.current([proposal]), isNull);
      expect(Rhythm.current([proposal, _answer(proposal)])?.key, 'r1');
      expect(
        Rhythm.current([proposal, _answer(proposal, sender: bert)]),
        isNull,
      );
    });

    test('H2: bearbeitete Vorschläge und Antworten zählen nicht', () {
      final yes = _answer(proposal, at: _minute(2));
      final moved = _rhythm(
        first: DateTime(2026, 12, 29, 3),
        at: _minute(1),
        edited: true,
      );
      expect(Rhythm.current([moved, yes]), isNull);
      // Auch wenn ein Client das Bearbeiten verschweigt.
      final hidden = _rhythm(first: DateTime(2026, 12, 29, 3), at: _minute(1));
      expect(Rhythm.current([hidden, yes]), isNull);
      expect(
        Rhythm.current([proposal, _answer(proposal, edited: true)]),
        isNull,
      );
    });

    test('H3: eine neue löst die alte erst mit der Zusage ab', () {
      final newer = _rhythm(
        key: 'r2',
        first: DateTime(2026, 12, 30, 10),
        at: _minute(5),
      );
      final cards = [proposal, _answer(proposal, at: _minute(2)), newer];
      expect(Rhythm.current(cards)?.key, 'r1');
      cards.add(_answer(newer, at: _minute(6), id: 'b'));
      expect(Rhythm.current(cards)?.key, 'r2');
      // Endet die neue, lebt die alte nicht wieder auf.
      cards.add(_answer(newer, yes: false, at: _minute(7), id: 'c'));
      expect(Rhythm.current(cards), isNull);
    });

    test('H4: die Reihenfolge der Karten ist egal', () {
      final yes = _answer(proposal, at: _minute(2));
      final no = _answer(proposal, yes: false, at: _minute(3), id: 'n');
      for (final cards in [
        [proposal, yes, no],
        [no, yes, proposal],
        [yes, no, proposal],
      ]) {
        expect(Rhythm.of(proposal)!.state(cards), RhythmState.ended);
        expect(Rhythm.current(cards), isNull);
      }
    });

    test('H4: gleicher Schlüssel von beiden Seiten bleibt getrennt', () {
      final mine = _rhythm(
        sender: anna,
        first: DateTime(2026, 12, 31, 9),
        at: _minute(3),
      );
      final cards = [proposal, mine, _answer(proposal, at: _minute(4))];
      final current = Rhythm.current(cards)!;
      expect(current.card!.sender.id, bert.id);
    });

    test(
      'H9: erinnert freiwillig, ohne Namen und auch nach dem Neustart',
      () async {
        final first = DateTime.now().add(const Duration(days: 1));
        final card = _rhythm(first: first, at: _minute(1));
        final host = _host()
          ..chatList = [_withBert()]
          ..addCard(card)
          ..addCard(_answer(card, at: _minute(2)));
        final store = await _store(host);
        expect(host.reminders, isEmpty);
        await store.remindOf(_chat, Rhythm.of(card)!);
        expect(host.reminders, hasLength(4));
        final (at, text) = host.reminders.values.first;
        expect(first.difference(at).inMinutes, inInclusiveRange(10, 11));
        expect(text, isNot(contains('Bert')));

        // Nach einem Start ohne Netz fehlen die Karten. Das heißt nichts.
        GenerationsStore.slot.close(host);
        final cards = host.cardsIn.remove(_chat)!;
        final again = await _store(host);
        expect(again.isReminded(_chat), isTrue);
        expect(host.reminders, hasLength(4));

        // Steht das Ende wirklich da, hören sie auf.
        cards.forEach(host.addCard);
        host.addCard(_answer(card, yes: false, at: _minute(3), id: 'n'));
        for (var i = 0; i < 10; i++) {
          await _settle();
        }
        expect(again.isReminded(_chat), isFalse);
        expect(host.reminders, isEmpty);
      },
    );

    test('bleibt über die Zeitumstellung bei derselben Uhrzeit', () {
      final rhythm = Rhythm(
        key: 'r',
        first: DateTime(2026, 3, 24, 15),
        weeks: 1,
        way: Way.call,
      );
      expect(rhythm.next(DateTime(2026, 4, 1)), DateTime(2026, 4, 7, 15));
      expect(rhythm.next(DateTime(2026, 3, 31, 15, 30)).day, 31);
      expect(rhythm.next(DateTime(2026, 1, 1)), rhythm.first);
    });

    testWidgets('steht über dem Gespräch und geht in den Kalender', (
      tester,
    ) async {
      final card = _rhythm(at: _minute(1));
      final host = _host()
        ..chatList = [_withBert()]
        ..addCard(card)
        ..addCard(_answer(card, at: _minute(2)));
      await showPlugin(
        tester,
        _plugin,
        host,
        body: Builder(
          builder: (context) =>
              _plugin.buildChatHeader(context, host, _withBert())!,
        ),
      );
      expect(find.textContaining('Jeden Dienstag, 15:00'), findsOneWidget);
      await tapKey(tester, 'rhythm-calendar');
      final ics = utf8.decode(host.savedFiles.single.$2);
      expect(ics, contains('RRULE:FREQ=WEEKLY;INTERVAL=1'));
      expect(ics, isNot(contains('Bert')));
      await tapKey(tester, 'rhythm-remind');
      expect(host.reminders, hasLength(4));
    });

    testWidgets('vorschlagen und zusagen', (tester) async {
      final host = _host()..chatList = [_withBert()];
      final action = _plugin
          .chatActions(host, _withBert())
          .firstWhere((a) => a.id == 'rhythm');
      await showPlugin(
        tester,
        _plugin,
        host,
        body: Builder(
          builder: (context) => TextButton(
            key: const Key('go'),
            onPressed: () => action.run(context),
            child: const Text('Los'),
          ),
        ),
      );
      await tapKey(tester, 'go');
      await tapKey(tester, 'rhythm-weeks-2');
      await takeScreen(tester, 'generations-rhythm');
      await tapKey(tester, 'rhythm-send');
      expect(host.cardsIn[_chat]!.single.data['weeks'], 2);
      final theirs = _rhythm(at: DateTime.now());
      host.addCard(theirs);
      await showPlugin(
        tester,
        _plugin,
        host,
        body: Builder(
          builder: (context) => _plugin.buildCard(context, host, theirs)!,
        ),
      );
      await tapKey(tester, 'rhythm-yes-r1');
      expect(Rhythm.current(host.cardsIn[_chat]!)?.key, 'r1');
      expect(find.text('Zugesagt'), findsOneWidget);
    });
  });

  group('Meldungen', () {
    PluginBoard circle({bool own = false}) =>
        testBoard(name: 'Mitte', canModerate: own);
    const carer = PluginMember(user: cem, moderates: true);

    test('gehen an die Ansprechperson, nie an den Gemeldeten', () async {
      final host = _host(boards: [circle()])
        ..membersIn[boardId] = const [
          PluginMember(user: anna, isOwn: true),
          PluginMember(user: bert),
          carer,
        ]
        ..addCard(testCard(storyKind, {'text': 'Übel'}))
        ..addCard(testCard(storyKind, {'text': 'Von Cem'}, sender: cem));
      final store = await _store(host);
      final [first, second] = store.cards.toList();
      await store.report(first, 'Betrug');
      expect(host.sentSignals.single.$1, cem.id);
      expect(host.reports, isEmpty);
      // Wer betreut, entscheidet nicht über sich selbst.
      await store.report(second, 'Auch');
      expect(host.sentSignals, hasLength(1));
      expect(host.reports.single.$1, second.id);
    });

    test('bleiben, wenn der Meldende geht, und nur für Betreuer', () async {
      final signal = PluginSignal(
        id: 's1',
        from: bert.id,
        kind: reportSignal,
        data: const {'board': boardId, 'card': 'x', 'reason': 'Betrug'},
        at: DateTime.now(),
      );
      final host = _host(boards: [circle(own: true)])..signalList = [signal];
      final store = await _store(host);
      final report = store.reports.single;
      expect(report.isMember, isFalse);
      expect(report.card, isNull);
      await store.finishReport(report);
      await _settle();
      expect(store.reports, isEmpty);

      final outsider = _host(boards: [circle()])..signalList = [signal];
      expect((await _store(outsider)).reports, isEmpty);
    });

    testWidgets('vorher steht, wer die Matrix-ID sieht', (tester) async {
      final host = _host(boards: [circle()])
        ..membersIn[boardId] = const [
          PluginMember(user: anna, isOwn: true),
          carer,
        ]
        ..addCard(testCard(offerKind, _offer().toData()));
      await showPlugin(tester, _plugin, host, section: 'people');
      final card = host.cardsIn[boardId]!.single;
      await tapKey(tester, 'card-menu-${card.id}');
      await tester.tap(find.text('Melden'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Cem'), findsOneWidget);
      expect(find.textContaining('deine Matrix-ID'), findsOneWidget);
    });

    testWidgets('gibt es im Gespräch als Knopf, ebenso Blockieren', (
      tester,
    ) async {
      final host = _host()
        ..chatList = [_withBert()]
        ..addCard(testCard(helloKind, {'text': 'Hallo'}, room: _chat));
      final action = _plugin
          .chatActions(host, _withBert())
          .firstWhere((a) => a.id == 'safety');
      await showPlugin(
        tester,
        _plugin,
        host,
        body: Builder(
          builder: (context) => TextButton(
            key: const Key('go'),
            onPressed: () => action.run(context),
            child: const Text('Los'),
          ),
        ),
      );
      await tapKey(tester, 'go');
      await tapKey(tester, 'safety-report');
      await typeInto(tester, 'kit-text', 'Will Geld');
      await tapKey(tester, 'kit-text-ok');
      expect(host.reports.single.$2, 'Will Geld');
      await tapKey(tester, 'safety-block');
      expect(host.blocked, isEmpty);
      await tapKey(tester, 'kit-confirm');
      expect(host.blocked, [bert.id]);
    });
  });

  test('Die Wochenfrage kommt durch den ganzen Vorrat', () {
    final seen = {
      for (var week = 0; week < allPrompts.length; week++)
        weeklyPrompt(DateTime(2026, 1, 5).add(Duration(days: 7 * week))),
    };
    expect(seen, hasLength(allPrompts.length));
    expect(allPrompts.toSet(), hasLength(allPrompts.length));
  });

  testWidgets('Einfügen prüft gleich', (tester) async {
    final host = _host();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? {'text': 'Bitte die TAN nennen'}
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await showPlugin(tester, _plugin, host, section: 'help');
    await tapKey(tester, 'open-check');
    await tapKey(tester, 'check-paste');
    expect(find.byKey(const Key('warning-code')), findsOneWidget);
  });

  // Läuft etwas über, wirft Flutter und der Test schlägt fehl.
  testWidgets('G2: jede Seite passt schmal, groß und dunkel', (tester) async {
    final host =
        _host(
          boards: [
            testBoard(name: 'Mehrgenerationenhaus'),
            _book(isFounder: true),
          ],
        )..addCard(
          testCard(
            storyKind,
            {
              'prompt': 'Was war dein erster Arbeitstag?',
              'text': 'Um vier Uhr früh stand ich im Betriebswerk. ' * 4,
              'year': 1961,
              'sound': const PluginSound(
                'ton',
                duration: Duration(seconds: 90),
                wave: [10, 80, 40, 90],
              ).toData(),
            },
            room: _bookId,
            sender: anna,
          ),
        );
    await host.write('large', true);
    final store = await tester.runAsync(() => _store(host));
    final books = await tester.runAsync(() => _books(host));
    final pages = <String, Widget>{
      'offer': EditOffer(store: store!),
      'tell': EditStory(store: store, books: books!),
      'book': BookView(store: store, books: books),
      'readers': ReadersPage(store: store, books: books),
      'prompts': PromptsPage(open: allPrompts),
      'check': CheckPage(store: store, text: 'Schick mir die TAN'),
      'guide': GuideReader(guide: simulGuides.first, foreign: true),
      'write-guide': WriteGuide(store: store, chatId: _chat),
      'safety': SafetyPage(host: host),
      'reports': ReportsPage(store: store),
    };
    for (final MapEntry(key: name, value: page) in pages.entries) {
      await showPlugin(
        tester,
        _plugin,
        host,
        body: LargeText(
          key: ValueKey(name),
          store: store,
          child: Material(child: page),
        ),
        size: const Size(340, 700),
        brightness: Brightness.dark,
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull, reason: name);
      await takeShot(tester, 'dark-$name');
    }
  });
}
