import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/together/program.dart' show Json, ProgramMove;
import 'package:messenger/src/watch/watch.dart';

import 'support/fakes.dart';

const chat = '!bert:matrix.test';
const annaId = '@anna:matrix.test';
const bertId = '@bert:matrix.test';
final start = DateTime(2027, 1, 2, 20);
final data = {
  'items': [
    {'name': 'film.webm', 'video': true, 'event': r'$film'},
    {'name': 'lied.mp3', 'video': false, 'event': r'$lied'},
  ],
};

ProgramMove move(String by, Json data, {int second = 0}) => ProgramMove(
  id: '$second$by',
  by: by,
  at: start.add(Duration(seconds: second)),
  data: data,
);

Future<void> tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder.first);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(finder.first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  group('Stand', () {
    DateTime at(int second) => start.add(Duration(seconds: second));

    test('alle sind an derselben Stelle', () {
      final state = WatchState.read(data, [
        move(annaId, {'item': 0, 'play': true, 'at': 5000}, second: 10),
      ]);
      expect(state.position(at(10)), const Duration(seconds: 5));
      expect(state.position(at(40)), const Duration(seconds: 35));
      final paused = WatchState.read(data, [
        move(annaId, {'item': 0, 'play': true, 'at': 5000}, second: 10),
        move(bertId, {'item': 0, 'play': false, 'at': 9000}, second: 14),
      ]);
      expect(paused.position(at(99)), const Duration(seconds: 9));
      expect(paused.by, bertId);
    });

    test('das Ende eines Stücks schaltet nur einmal weiter', () {
      final state = WatchState.read(data, [
        for (final by in [annaId, bertId])
          move(by, {'item': 1, 'from': 0, 'play': true, 'at': 0}, second: 60),
        // Kommt verspätet und gilt nicht mehr.
        move(bertId, {'item': 0, 'from': 0, 'play': true, 'at': 0}),
      ]);
      expect(state.item, 1);
    });

    test('Unsinn ändert nichts', () {
      final state = WatchState.read(data, [
        move(bertId, {'item': 5, 'play': true, 'at': 0}),
        move(bertId, {'item': 'x', 'play': true, 'at': 0}),
        move(bertId, {'here': true, 'ready': 9}),
      ]);
      expect((state.item, state.playing), (0, false));
      expect(state.here, {bertId: null});
    });
  });

  Future<TestApp> open(
    WidgetTester tester,
    Json data, {
    List<SharedFileInfo> files = const [],
  }) async {
    tester.view
      ..physicalSize = const Size(1200, 1100)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = await pumpApp(
      tester,
      core: FakeCore()
        ..rooms = [room(chat, 'Bert', peer: bertId)]
        ..members = const [
          MemberInfo(userId: annaId, name: 'Anna', isOwn: true),
          MemberInfo(userId: bertId, name: 'Bert', isOwn: false),
        ]
        ..files = files
        ..messages[chat] = [
          message(
            'karte',
            'Filmabend',
            kind: MessageKind.together,
            together: TogetherInfo(
              kind: watchKind,
              title: 'Filmabend',
              data: jsonEncode(data),
            ),
          ),
        ],
      secrets: MemorySecretStore(value: savedAnna),
    );
    await tap(tester, 'room-$chat');
    return app;
  }

  Json sent(TestApp app, int index) =>
      jsonDecode(app.core.moves[r'$karte']![index].data!) as Json;

  testWidgets('Bert drückt, der eigene Spieler folgt', (tester) async {
    final app = await open(tester, data);
    expect(find.text('Gerade ist niemand da'), findsOneWidget);
    await tap(tester, 'watch-open-karte');
    await tester.pump(const Duration(seconds: 1));
    expect(app.videoFiles.opened, [r'$film']);
    expect(sent(app, 0), {'here': true});
    expect(sent(app, 1), {'here': true, 'ready': 0});
    expect(find.text('Alle sind so weit'), findsOneWidget);

    app.core.addMove(r'$karte', bertId, {
      'here': true,
      'item': 0,
      'play': true,
      'at': 4000,
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final seek = app.video.calls.lastWhere((c) => c.startsWith('seek'));
    expect(int.parse(seek.split(' ').last), inInclusiveRange(4000, 5500));
    expect(app.video.calls, contains('play'));
    expect(find.text('1 von 2 sind so weit'), findsOneWidget);

    await tap(tester, 'watch-play');
    expect(sent(app, 3)['play'], isFalse);
    await tester.pump(const Duration(seconds: 1));
    expect(app.video.calls, contains('pause'));

    // Schließen räumt auf und meldet sich ab.
    await tester.tap(find.byType(BackButton));
    // Abspieler und Datei schließen nacheinander, teils mit echten Zugriffen.
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(app.videoFiles.closed, hasLength(1));
    expect(sent(app, 4), {'here': false});
  });

  testWidgets('die eigene Datei wählen', (tester) async {
    final app = await open(tester, {
      'items': [
        {'name': 'Der lange Film', 'video': false},
      ],
    });
    await tap(tester, 'watch-open-karte');
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.text('Öffne „Der lange Film“ auf deinem Gerät'),
      findsOneWidget,
    );
    // Bevor sie da ist, kann man nichts abspielen.
    expect(
      tester.widget<IconButton>(find.byKey(const Key('watch-play'))).onPressed,
      isNull,
    );
    await tap(tester, 'watch-choose');
    expect(app.voice.players, isEmpty);
    await tester.tap(find.byType(BackButton));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('aus dem Chat zusammenstellen', (tester) async {
    SharedFileInfo file(String id, String name, MessageKind kind) =>
        SharedFileInfo(
          eventId: id,
          kind: kind,
          sender: bertId,
          senderName: 'Bert',
          timestampMs: BigInt.zero,
          attachment: AttachmentInfo(name: name, waveform: Uint8List(0)),
        );
    final app = await open(
      tester,
      data,
      files: [
        file('a', 'film.webm', MessageKind.video),
        file('b', 'lied.mp3', MessageKind.file),
        file('c', 'brief.pdf', MessageKind.file),
      ],
    );
    await tap(tester, 'attach-button');
    await tap(tester, 'attach-together');
    await tap(tester, 'together-schauen');
    expect(find.byKey(const Key('watch-file-c')), findsNothing);
    await tap(tester, 'watch-file-b');
    await tap(tester, 'watch-file-a');
    await tap(tester, 'watch-create');
    final card = app.core.started.single.$2;
    final items = (jsonDecode(card.data!) as Json)['items']! as List;
    expect([for (final i in items) (i as Json)['event']], ['b', 'a']);
  });
}
