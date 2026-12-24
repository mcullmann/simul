import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/file_service.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/gif/gif_service.dart';

import 'support/fakes.dart';

const bertRoom = '!bert:matrix.test';

GifHit hit(String id, String title) => GifHit(
  id: id,
  title: title,
  preview: Uri.parse('https://static.klipy.com/$id-sm.webp'),
  previewSize: (220, 200),
  file: Uri.parse('https://static.klipy.com/$id-md.gif'),
  fileSize: (440, 400),
);

Future<TestApp> open(
  WidgetTester tester, {
  bool gifs = true,
  bool phone = false,
  List<MessageInfo> messages = const [],
}) async {
  final app = await pumpApp(
    tester,
    core: FakeCore()
      ..rooms = [room(bertRoom, 'Bert')]
      ..messages[bertRoom] = messages,
    secrets: MemorySecretStore(value: savedAnna),
    settings: MemorySettingsStore(jsonEncode({'gifs': gifs})),
  );
  app.gifs.hits = {
    '': [hit('beliebt', 'Beliebt')],
    'katze': [hit('katze', 'Katze: tanzt!')],
  };
  app.files.hasGallery = phone;
  await tap(tester, 'room-$bertRoom');
  return app;
}

Future<void> tap(WidgetTester tester, String key) async {
  final target = find.byKey(Key(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> openPicker(WidgetTester tester) async {
  await tap(tester, 'attach-button');
  await tap(tester, 'attach-gif');
}

void main() {
  group('Auswahl', () {
    testWidgets('ist anfangs aus', (tester) async {
      final app = await open(tester, gifs: false);
      await tap(tester, 'attach-button');
      expect(find.byKey(const Key('attach-gif')), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('gif-picker')), findsNothing);
      expect(app.gifs.searches, isEmpty);
    });

    testWidgets('sucht und sendet ein GIF als eigene Datei', (tester) async {
      final app = await open(tester);
      await openPicker(tester);
      expect(find.byKey(const Key('gif-beliebt')), findsOneWidget);
      // Vorgabe von KLIPY.
      expect(find.text('Search KLIPY'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('gif-search')), 'katze');
      await tester.pump(const Duration(milliseconds: 100));
      expect(app.gifs.searches, hasLength(1), reason: 'wartet das Tippen ab');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(app.gifs.searches.last, (GifKind.gif, 'katze', 1));

      await tap(tester, 'gif-katze');
      expect(find.byKey(const Key('gif-picker')), findsNothing);
      final (chat, path, width, height) = app.core.sentFiles.single;
      expect((chat, width, height), (bertRoom, 440, 400));
      expect(path, endsWith('/Katze tanzt.gif'));
      expect(File(path).existsSync(), isFalse, reason: 'aufgeräumt');
      expect(app.gifs.loaded.last.path, '/katze-md.gif');
    });

    testWidgets('sendet einen Sticker', (tester) async {
      final app = await open(tester);
      await openPicker(tester);
      await tap(tester, 'gif-tab-stickers');
      expect(app.gifs.searches.last, (GifKind.sticker, '', 1));
      await tap(tester, 'gif-beliebt');
      final (chat, _, body, width, height) = app.core.sentStickers.single;
      expect((chat, body, width, height), (bertRoom, 'Beliebt', 440, 400));
      expect(app.core.sentFiles, isEmpty);
    });

    testWidgets('öffnet sich mit der Taste, aber nur einmal', (tester) async {
      await open(tester);
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }
      expect(find.byKey(const Key('gif-picker')), findsOneWidget);
    });

    testWidgets('fragt nach dem Schlüssel und sucht dann', (tester) async {
      final app = await open(tester);
      app.gifs.error = const GifException('Schlüssel fehlt.', badKey: true);
      await openPicker(tester);
      expect(find.text('Schlüssel fehlt.'), findsOneWidget);
      await tap(tester, 'gif-retry');
      await tester.enterText(find.byKey(const Key('gif-key')), ' geheim ');
      final field = tester.widget<TextField>(find.byKey(const Key('gif-key')));
      expect(field.obscureText, isTrue);
      app.gifs.error = null;
      await tap(tester, 'gif-key-save');
      expect(app.gifKey.value, 'geheim');
      expect(find.byKey(const Key('gif-beliebt')), findsOneWidget);
      expect(app.settings.value, isNot(contains('geheim')));
    });

    testWidgets('eigene Sticker kommen dazu und gehen wieder', (tester) async {
      final app = await open(tester);
      final dir = Directory.systemTemp.createTempSync('sticker-test-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final picture = File('${dir.path}/Hut.png')..writeAsBytesSync(png);
      final text = File('${dir.path}/Notiz.txt')..writeAsStringSync('x');
      app.files.toPick = [
        PickedFile(path: picture.path, width: 64, height: 32),
        PickedFile(path: text.path),
      ];
      await openPicker(tester);
      await tap(tester, 'gif-tab-own');
      await tap(tester, 'own-sticker-add');
      expect(find.byKey(const Key('own-sticker-Hut')), findsOneWidget);
      expect(find.byKey(const Key('own-sticker-Notiz')), findsNothing);
      expect(find.textContaining('Der Rest fehlt'), findsOneWidget);

      await tap(tester, 'own-sticker-Hut');
      final (_, path, body, width, height) = app.core.sentStickers.single;
      expect((body, width, height), ('Hut', 64, 32));
      expect(File(path).existsSync(), isTrue);

      await openPicker(tester);
      await tap(tester, 'gif-tab-own');
      await tester.longPress(find.byKey(const Key('own-sticker-Hut')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('own-sticker-Hut')), findsNothing);
      expect(File(path).existsSync(), isFalse);
      expect(picture.existsSync(), isTrue, reason: 'Original bleibt');
    });
  });

  testWidgets('ein empfangener Sticker steht ohne Blase da', (tester) async {
    await open(
      tester,
      messages: [
        message(
          '1',
          'Winkende Katze',
          kind: MessageKind.sticker,
          attachment: AttachmentInfo(
            name: 'Winkende Katze',
            mime: 'image/png',
            size: BigInt.from(68),
            width: 400,
            height: 200,
            waveform: Uint8List(0),
          ),
        ),
      ],
    );
    final picture = find.byKey(const Key('image-1'));
    expect(tester.getSize(picture).width, 180);
    expect(tester.getSize(picture).height, 90);
    final bubble = tester
        .widgetList<Container>(
          find.ancestor(of: picture, matching: find.byType(Container)),
        )
        .map((c) => c.decoration)
        .whereType<BoxDecoration>()
        .first;
    expect(bubble.color, isNull);

    // Ein Sticker öffnet nichts, lässt sich aber weiterleiten.
    await tester.tap(picture);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('viewer-image')), findsNothing);
    await tester.longPress(find.byKey(const Key('bubble-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('action-forward')), findsOneWidget);
  });

  testWidgets('Galerie und Kamera fehlen am Rechner', (tester) async {
    await open(tester);
    await tap(tester, 'attach-button');
    expect(find.byKey(const Key('attach-file')), findsOneWidget);
    expect(find.byKey(const Key('attach-gallery')), findsNothing);
    expect(find.byKey(const Key('attach-camera')), findsNothing);
  });

  testWidgets('am Handy gehen Galerie und Kamera direkt', (tester) async {
    final app = await open(tester, phone: true);
    app.files
      ..toPick = const [PickedFile(path: '/tmp/fest.mp4')]
      ..photo = const PickedFile(path: '/tmp/neu.jpg', width: 40, height: 30);
    await tap(tester, 'attach-button');
    await tap(tester, 'attach-gallery');
    await tap(tester, 'attach-button');
    await tap(tester, 'attach-camera');
    expect(app.core.sentFiles, [
      (bertRoom, '/tmp/fest.mp4', null, null),
      (bertRoom, '/tmp/neu.jpg', 40, 30),
    ]);
  });

  group('KLIPY', () {
    late HttpServer server;
    late KlipyService service;
    late List<Uri> requests;
    String? key;
    var status = 200;
    Object? answer;

    setUp(() async {
      requests = [];
      key = 'k1';
      status = 200;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        requests.add(request.uri);
        request.response.statusCode = status;
        if (status == 302) {
          request.response.headers.set('location', '/anderswo');
        }
        request.response.write(answer is String ? answer : jsonEncode(answer));
        await request.response.close();
      });
      service = KlipyService(
        () async => key,
        base: Uri.parse('http://127.0.0.1:${server.port}/api/v1'),
      );
    });
    tearDown(() async {
      service.close();
      await server.close(force: true);
    });

    // Der Testrahmen von Flutter sperrt sonst jede Verbindung.
    Future<T> online<T>(Future<T> Function() body) =>
        HttpOverrides.runWithHttpOverrides(body, _RealHttp());

    Map<String, Object?> variant(String url, {int size = 1000}) => {
      'url': url,
      'width': 100,
      'height': 80,
      'size': size,
    };

    Map<String, Object?> item(
      String slug, {
      int gifSize = 1000,
      String host = 'static.klipy.com',
    }) => {
      'slug': slug,
      'title': 'Titel $slug',
      'type': 'gif',
      'file': {
        'md': {
          'gif': variant('https://$host/$slug.gif', size: gifSize),
          'webp': variant('https://$host/$slug.webp'),
        },
        'sm': {'webp': variant('https://$host/$slug-sm.webp')},
      },
    };

    test('sucht, lässt Werbung und fremde Adressen weg', () async {
      answer = {
        'result': true,
        'data': {
          'data': [
            item('a'),
            {'type': 'ad', 'content': '<iframe>'},
            item('gross', gifSize: 9000000),
            item('fremd', host: 'example.org'),
            item('getarnt', host: 'klipy.com.example.org'),
          ],
          'has_next': true,
        },
      };
      final page = await online(
        () => service.search(GifKind.gif, ' guten tag ', page: 2),
      );
      expect([for (final hit in page.hits) hit.id], ['a', 'gross']);
      expect(page.hasNext, isTrue);
      expect(page.hits.first.extension, 'gif');
      expect(page.hits.last.extension, 'webp');
      expect(page.hits.first.preview.path, '/a-sm.webp');

      final uri = requests.single;
      expect(uri.path, '/api/v1/k1/gifs/search');
      expect(uri.queryParameters['q'], 'guten tag');
      expect(uri.queryParameters['page'], '2');
      expect(uri.queryParameters['content_filter'], 'medium');
      expect(uri.queryParameters.keys, isNot(contains('customer_id')));
    });

    test('ohne Suchwort kommt das Beliebte', () async {
      answer = {
        'data': {'data': <Object>[]},
      };
      await online(() => service.search(GifKind.sticker, ' '));
      expect(requests.single.path, '/api/v1/k1/stickers/trending');
    });

    test('erklärt Fehler, ohne den Schlüssel zu nennen', () async {
      Future<GifException> fail() async {
        try {
          await online(() => service.search(GifKind.gif, 'x'));
        } on GifException catch (e) {
          expect(e.message, isNot(contains('k1')));
          return e;
        }
        fail_();
      }

      answer = '{';
      expect((await fail()).badKey, isFalse);
      status = 401;
      expect((await fail()).badKey, isTrue);
      status = 429;
      expect((await fail()).message, contains('Zu viele'));
      status = 302;
      await fail();
      expect(requests.map((u) => u.path), isNot(contains('/anderswo')));
      await server.close(force: true);
      expect((await fail()).message, contains('nicht erreichbar'));
      requests.clear();
      key = null;
      expect((await fail()).badKey, isTrue);
      expect(requests, isEmpty);
    });

    test('lädt nur von KLIPY', () async {
      expect(
        () => service.load(Uri.parse('https://example.org/a.gif')),
        throwsA(isA<GifException>()),
      );
      expect(
        () => service.load(Uri.parse('http://static.klipy.com/a.gif')),
        throwsA(isA<GifException>()),
      );
    });
  });
}

Never fail_() => throw TestFailure('Kein Fehler');

class _RealHttp extends HttpOverrides {}
