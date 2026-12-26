// Ende-zu-Ende-Test der Plugins für Menschen: ihre Ablage, die echte
// Schnittstelle, der Rust-Kern und ein lokaler Wegwerf-Testserver. Läuft nur
// gegen localhost, nie gegen echte Konten.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:messenger/src/auth/session_controller.dart';
import 'package:messenger/src/notify/notifier.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/areas.dart';
import 'package:messenger/src/plugin/kit/kit.dart';
import 'package:messenger/src/plugins/ask/question.dart' as ask;
import 'package:messenger/src/plugins/ask/store.dart';
import 'package:messenger/src/plugins/generations/book_store.dart';
import 'package:messenger/src/plugins/generations/offer.dart' show Story;
import 'package:messenger/src/plugins/neighbors/note.dart';
import 'package:messenger/src/plugins/neighbors/store.dart';
import 'package:messenger/src/plugins/support/meet.dart';
import 'package:messenger/src/plugins/support/post.dart';
import 'package:messenger/src/plugins/support/store.dart';
import 'package:messenger/src/plugins/tandem/language.dart';
import 'package:messenger/src/plugins/tandem/profile.dart' as tandem;
import 'package:messenger/src/plugins/tandem/store.dart';
import 'package:messenger/src/rust/frb_generated.dart';

import 'support.dart';

final homeserver =
    Platform.environment['MESSENGER_TEST_HOMESERVER'] ??
    'http://127.0.0.1:6167';

/// Ein Wegwerf-Konto mit eigenem Verzeichnis. Der Kern kennt immer nur eines
/// zur Zeit, [act] wechselt dorthin.
class _Person {
  _Person(String name, this.dir)
    : name = '$name${DateTime.now().microsecondsSinceEpoch}';

  final String name;
  final Directory dir;
  bool _known = false;

  String get id => '@$name:matrix.test';

  Future<T> act<T>(Future<T> Function(ProviderContainer app) run) async {
    final app = ProviderContainer(
      overrides: [
        appDirProvider.overrideWith((ref) async => dir),
        secretStoreProvider.overrideWith(
          (ref) async => FileSecretStore(File('${dir.path}/session.json')),
        ),
        systemNotifierProvider.overrideWithValue(SilentNotifier()),
      ],
    );
    try {
      app.listen(sessionProvider, (_, _) {});
      await app.read(sessionProvider.future);
      if (!_known) {
        await registerTestUser(homeserver, name, 'pw-$name');
        await app
            .read(sessionProvider.notifier)
            .login(
              homeserver: homeserver,
              username: name,
              password: 'pw-$name',
            );
        _known = true;
      }
      return await run(app);
    } finally {
      app.dispose();
    }
  }

  Future<T> use<S extends AreaStore, T>(
    String plugin,
    S Function(PluginHost host) create,
    Future<T> Function(S store) run,
  ) => act((app) async {
    app.listen(pluginHostProvider(plugin), (_, _) {});
    final store = create(app.read(pluginHostProvider(plugin)));
    try {
      await until(() => store.ready && store.restored, 'Ablage von $plugin');
      return await run(store);
    } finally {
      store.dispose();
    }
  });
}

Future<void> until(bool Function() done, String what) async {
  for (var i = 0; i < 600; i++) {
    if (done()) return;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  fail('Zeit abgelaufen: $what');
}

/// Gesendet ist erst, was der Server bestätigt hat.
Future<void> settled(AreaStore store) => until(
  () => store.cards.isNotEmpty && store.cards.every((c) => !c.pending),
  'Karten bestätigt',
);

Future<void> join(AreaStore store, String name) async {
  final found = await store.host.findBoards(name);
  await store.host.joinBoard(found.singleWhere((b) => b.name == name));
  await until(() => store.boards.any((b) => b.name == name), 'Beitritt');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late _Person emma;
  late _Person kurt;

  setUpAll(() async {
    expectLocal(homeserver);
    await RustLib.init();
    final dirs = [
      for (var i = 0; i < 2; i++)
        Directory.systemTemp.createTempSync('messenger-e2e-'),
    ];
    emma = _Person('emma', dirs[0]);
    kurt = _Person('kurt', dirs[1]);
    addTearDown(() {
      for (final dir in dirs) {
        dir.deleteSync(recursive: true);
      }
    });
  });

  test('Neue Nachbarn lesen ältere Zettel erst nach dem Erneuern', () async {
    final name = 'Lindenstraße ${emma.name}';
    final note = Note(
      type: NoteType.need,
      title: 'Kann jemand beim Schrank anfassen?',
      until: DateTime.now().add(const Duration(days: 5)),
    );
    final board = await emma.use('neighbors', NeighborStore.new, (store) async {
      final id = await store.host.createBoard(
        name,
        access: BoardAccess.sealed,
        data: const {'v': 1},
      );
      await until(() => store.board(id) != null, 'neue Nachbarschaft');
      await store.hang(id, note, const []);
      await until(() => store.open.isNotEmpty, 'eigener Zettel');
      await settled(store);
      return id;
    });

    await kurt.use('neighbors', NeighborStore.new, (store) async {
      await join(store, name);
      await Future<void>.delayed(const Duration(seconds: 3));
      expect(store.open, isEmpty, reason: 'verschlüsselt vor dem Beitritt');
    });

    await emma.use('neighbors', NeighborStore.new, (store) async {
      await until(() => (store.board(board)?.members ?? 0) == 2, 'Mitglied');
      await until(() => store.open.isNotEmpty, 'eigener Zettel');
      await store.renew(board);
      await until(
        () => store.cards.where((c) => c.kind == noteKind).length == 1,
        'alte Fassung entfernt',
      );
      await settled(store);
    });

    await kurt.use('neighbors', NeighborStore.new, (store) async {
      await until(() => store.open.isNotEmpty, 'erneuerter Zettel');
      final entry = store.open.single;
      expect(entry.value.title, note.title);
      expect(entry.isOwn, isFalse);
      await store.answer(entry);
      await until(() => store.chats.isNotEmpty, 'Gespräch');
    });

    await emma.use('neighbors', NeighborStore.new, (store) async {
      await until(() => store.chats.isNotEmpty, 'Anfrage');
      expect(store.chats.single.peer, kurt.id);
      expect(store.chats.single.isRequest, isTrue);
      await store.host.acceptChat(store.chats.single.id);
      await until(() => !store.chats.single.isRequest, 'angenommen');
      final entry = store.open.single;
      await store.finish(entry);
      await until(() => store.open.isEmpty, 'erledigt');
    });
  }, timeout: const Timeout(Duration(minutes: 5)));

  test(
    'Selbsthilfe: schreiben, antworten, Meldung an die Begleitung',
    () async {
      final name = 'Rheuma ${emma.name}';
      final board = await emma.use('support', SupportStore.new, (store) async {
        final id = await store.host.createBoard(
          name,
          access: BoardAccess.sealed,
          data: {
            'v': 1,
            'carer': Carer(
              org: 'Kontaktstelle',
              contact: 'Rathaus',
              people: [emma.id],
            ).toData(),
          },
        );
        await until(() => store.board(id) != null, 'neue Gruppe');
        await until(() => Carer.of(store.board(id)!) != null, 'Träger');
        expect(Carer.of(store.board(id)!)!.people, [emma.id]);
        return id;
      });

      await kurt.use('support', SupportStore.new, (store) async {
        await join(store, name);
        await store.setAlias(board, 'Kiesel');
        await store.write(
          board,
          const Post(
            alias: 'Kiesel',
            text: 'Heute war es schwer.',
            topics: {Topic.death},
          ),
        );
        await until(() => store.posts(board).isNotEmpty, 'eigener Beitrag');
        await settled(store);
      });

      await emma.use('support', SupportStore.new, (store) async {
        await until(() => store.posts(board).isNotEmpty, 'fremder Beitrag');
        final post = store.posts(board).single;
        expect(post.value.alias, 'Kiesel');
        await store.setAlias(board, 'Frau Brandt');
        await store.answer(post, 'Danke, dass du es sagst.');
        await until(() => store.replies(post).isNotEmpty, 'Antwort');
        await store.beNear(post);
        final day = DateTime.now().add(const Duration(days: 3));
        await store.saveMeet(
          board,
          Meet(
            title: 'Runde',
            day: DateTime(day.year, day.month, day.day),
            minutes: 18 * 60,
          ),
        );
        await until(() => store.meets(board).isNotEmpty, 'eigenes Treffen');
        await settled(store);
      });

      await kurt.use('support', SupportStore.new, (store) async {
        await until(() => store.posts(board).isNotEmpty, 'eigener Beitrag');
        final post = store.posts(board).single;
        await until(() => store.replies(post).isNotEmpty, 'Antwort');
        await until(() => store.someoneNear(post), 'Zeichen');
        await until(() => store.nextMeets(board).isNotEmpty, 'Treffen');
        await store.setComing(store.nextMeets(board).single, true);
        await until(
          () => store.comes(store.nextMeets(board).single) ?? false,
          'Zusage',
        );
        // An die Begleitung selbst gäbe es keine Meldung über sie, deshalb hier
        // zum eigenen Beitrag.
        await store.report(post.card, 'Bitte ansehen');
      });

      await emma.use('support', SupportStore.new, (store) async {
        await until(() => store.reports.isNotEmpty, 'Meldung');
        final report = store.reports.single;
        expect(report.reason, 'Bitte ansehen');
        await until(() => store.reports.single.card != null, 'gemeldete Karte');
        await store.finishReport(report);
        await until(() => store.reports.isEmpty, 'erledigt');
      });

      await kurt.use('support', SupportStore.new, (store) async {
        await until(() => store.posts(board).isNotEmpty, 'eigener Beitrag');
        // Der Beitrag und die Zusage.
        expect(await store.removeMine(board), 2);
        await until(() => store.posts(board).isEmpty, 'entfernt');
      });
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test('Tandem: Profile finden sich in beide Richtungen', () async {
    final name = 'Deutsch und Türkisch ${emma.name}';
    tandem.Profile profile(String speaks, String learns) => tandem.Profile(
      speaks: {speaks: Level.native},
      learns: {learns: Level.a2},
      ways: const {tandem.Way.text},
      until: DateTime.now().add(const Duration(days: 30)),
    );
    await emma.use('tandem', TandemStore.new, (store) async {
      await store.saveProfile(profile('de', 'tr'));
      final id = await store.host.createBoard(
        name,
        access: BoardAccess.sealed,
        data: const {'v': 1},
      );
      // Das Profil kommt von selbst auf den neuen Treffpunkt.
      await until(
        () => store.cards.any((c) => c.roomId == id && c.isOwn && !c.pending),
        'eigenes Profil',
      );
    });
    await kurt.use('tandem', TandemStore.new, (store) async {
      await store.saveProfile(profile('tr', 'de'));
      await join(store, name);
      await until(() => store.cards.any((c) => c.isOwn), 'eigenes Profil');
      await settled(store);
    });
    await emma.use('tandem', TandemStore.new, (store) async {
      await until(() => store.matches.isNotEmpty, 'passendes Tandem');
      final (person, match) = store.matches.single;
      expect(person.sender.id, kurt.id);
      expect(match.isMutual, isTrue);
      // Beim Erneuern stehen kurz beide Fassungen da.
      await until(
        () => store.cards.where((c) => c.isOwn).length == 1,
        'nur die neue Fassung',
      );
      await settled(store);
      expect(store.cards.where((c) => c.isOwn), hasLength(1));
      // Verborgen heißt: für den anderen nicht mehr zu finden.
      await store.setPaused(true);
      await until(() => !store.isLeaving, 'überall entfernt');
      expect(store.cards.where((c) => c.isOwn), isEmpty);
    });
    await kurt.use('tandem', TandemStore.new, (store) async {
      await until(() => store.ready, 'geladen');
      await until(() => store.matches.isEmpty, 'kein Tandem mehr');
    });
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('Generationen: Das Lebensbuch lesen nur Eingeladene', () async {
    final bytes = Uint8List.fromList([...'OggS'.codeUnits, 1, 2, 3, 4]);
    await emma.use('generations', BookStore.new, (store) async {
      await store.tell(
        Story(
          prompt: 'Womit hast du als Kind gespielt?',
          text: '',
          sound: NewSound(
            bytes,
            duration: const Duration(seconds: 3),
            wave: const [10, 90],
          ),
        ),
      );
      await until(() => store.stories.isNotEmpty, 'eigene Geschichte');
      await settled(store);
      await store.invite(kurt.id);
      await until(
        () => store.people.any((p) => p.user.id == kurt.id),
        'Einladung',
      );
    });
    await kurt.use('generations', BookStore.new, (store) async {
      await until(() => store.invitations.isNotEmpty, 'Einladung');
      await store.host.joinBoard(store.invitations.single);
      await until(() => store.shared.isNotEmpty, 'Beitritt');
      // Angaben zum Raum können kurz nach dem Beitritt eintreffen.
      await until(
        () => store.ownerOf(store.shared.single) == emma.id,
        'Besitzerin',
      );
      final book = store.shared.single;
      expect(store.mine, isEmpty);
      // Nur wem das Buch gehört, der lässt andere hinein.
      await expectLater(
        store.host.inviteToBoard(book.id, '@fremd:matrix.test'),
        throwsA(isA<PluginException>()),
      );
      await store.ask(book, 'Wer hat mitgespielt?');
      await until(() => store.questionsIn([book]).isNotEmpty, 'Frage');
      await settled(store);
    });
    // Älteres liest Kurt erst, wenn Emmas Gerät es erneuert. Das geschieht von
    // selbst nach einer Minute, hier gleich.
    await emma.use('generations', BookStore.new, (store) async {
      await until(
        () => store.questionsIn(store.mine).isNotEmpty,
        'Frage von Kurt',
      );
      await until(() => store.stories.isNotEmpty, 'Geschichte');
      await until(() => store.mine.single.members == 2, 'Kurt im Buch');
      await store.renew(store.mine.single.id);
      await settled(store);
    });
    await kurt.use('generations', BookStore.new, (store) async {
      await until(
        () => store.storiesIn(store.shared).isNotEmpty,
        'Geschichte von Emma',
      );
      final sound = store.storiesIn(store.shared).first.value.sound!;
      expect(await store.host.soundBytes(sound as PluginSound), bytes);
    });
    await emma.use('generations', BookStore.new, (store) async {
      await until(() => store.stories.isNotEmpty, 'eigene Geschichte');
      await store.removeBook();
      await until(() => store.mine.isEmpty, 'Buch entfernt');
    });
    await kurt.use('generations', BookStore.new, (store) async {
      await until(() => store.ready, 'geladen');
      await until(() => store.shared.isEmpty, 'kein Zugang mehr');
    });
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('Frag jemanden: antworten, markieren, erneuern, melden', () async {
    final name = 'Hilfe ${emma.name}';
    final board = await emma.use('ask', AskStore.new, (store) async {
      final id = await store.host.createBoard(
        name,
        access: BoardAccess.sealed,
        data: const {'v': 1},
      );
      await until(() => store.board(id) != null, 'neuer Kreis');
      return id;
    });
    await kurt.use('ask', AskStore.new, (store) => join(store, name));

    await emma.use('ask', AskStore.new, (store) async {
      await until(() => (store.board(board)?.members ?? 0) == 2, 'Mitglied');
      await store.ask(
        board,
        ask.Question(
          title: 'Drucker druckt nur leere Seiten',
          topic: ask.Topic.tech,
          until: DateTime.now().add(const Duration(hours: 20)),
        ),
      );
      await until(() => store.mine.isNotEmpty, 'eigene Frage');
      await settled(store);
    });

    await kurt.use('ask', AskStore.new, (store) async {
      await until(() => store.open.isNotEmpty, 'fremde Frage');
      final question = store.open.single;
      await store.answer(
        question,
        'Patrone tauschen',
        images: [
          NewImage(
            base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9Q'
              'DwADhgGAWjR9awAAAABJRU5ErkJggg==',
            ),
            width: 1,
            height: 1,
          ),
        ],
      );
      await until(() => store.proposals(question) == 1, 'eigene Antwort');
      await settled(store);
      // Die Aufsicht hat selbst gefragt, die Meldung ginge an den Betreiber.
      // Deshalb hier zur eigenen Antwort.
      await store.report(store.answers(question).single.card, 'Falsch');
    });

    await emma.use('ask', AskStore.new, (store) async {
      await until(() => store.reports.isNotEmpty, 'Meldung');
      await until(() => store.reports.single.card != null, 'Eintrag dazu');
      expect(store.reports.single.reason, 'Falsch');
      await store.finishReport(store.reports.single);
      await until(() => store.reports.isEmpty, 'erledigt');

      await until(
        () => store.mine.isNotEmpty && store.proposals(store.mine.single) == 1,
        'fremde Antwort',
      );
      final question = store.mine.single;
      final answer = store.answers(question).single;
      expect(answer.card.images, hasLength(1));
      await store.solve(question, by: answer);
      await until(
        () => store.archive().firstOrNull?.value.solved ?? false,
        'abgeschlossen',
      );
      await settled(store);
      expect(store.helped(store.archive().single), isNotNull);
    });

    await kurt.use('ask', AskStore.new, (store) async {
      await until(
        () => store.archive().any((q) => store.helped(q) != null),
        'eigene Antwort hervorgehoben',
      );
      final before = store.helped(store.archive().single)!.card.id;
      await store.renew(board);
      // Neue Karte, gleicher Inhalt: Die Markierung bleibt.
      await until(() {
        final helped = store.helped(store.archive().single);
        return helped != null && helped.card.id != before;
      }, 'erneuert und weiter hervorgehoben');
      await settled(store);
    });
  }, timeout: const Timeout(Duration(minutes: 5)));
}
