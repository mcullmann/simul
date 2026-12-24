import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/video/video_files.dart';

import 'support/fakes.dart';

const bertRoom = '!bert:matrix.test';

final film = AttachmentInfo(
  name: 'strand.webm',
  mime: 'video/webm',
  size: BigInt.from(3 * 1024 * 1024),
  width: 640,
  height: 360,
  durationMs: BigInt.from(75000),
  waveform: Uint8List(0),
);

MessageInfo video(String body) =>
    message('1', body, kind: MessageKind.video, attachment: film);

Future<TestApp> openChat(WidgetTester tester, FakeCore core) async {
  core.rooms = [room(bertRoom, 'Bert')];
  final app = await pumpApp(
    tester,
    core: core,
    secrets: MemorySecretStore(value: savedAnna),
  );
  await tester.tap(find.byKey(const Key('room-$bertRoom')));
  await tester.pumpAndSettle();
  return app;
}

/// Das Schließen des Spielers wartet auch auf Ereignisse außerhalb der
/// angehaltenen Zeit der Tests.
Future<void> settleClosing(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

/// Schreibt statt eines Anhangs feste Bytes auf die Platte.
class _BytesCore extends FakeCore {
  _BytesCore(this.bytes);

  final List<int> bytes;

  @override
  Future<void> saveAttachment(String roomId, String eventId, String path) =>
      File(path).writeAsBytes(bytes);
}

void main() {
  testWidgets('ein Video zeigt Vorschau, Länge und Größe und spielt ab', (
    tester,
  ) async {
    final core = FakeCore()..messages[bertRoom] = [video('Am Meer')];
    final app = await openChat(tester, core);
    expect(core.loaded, [(r'$1', true)], reason: 'nur das Vorschaubild');
    expect(find.text('Am Meer'), findsOneWidget);
    expect(find.text('1:15 · 3,0 MB'), findsOneWidget);
    expect(app.videoFiles.opened, isEmpty);

    await tester.tap(find.byKey(const Key('video-1')));
    await tester.pumpAndSettle();
    expect(app.videoFiles.opened, [r'$1']);
    expect(find.byKey(const Key('fake-video')), findsOneWidget);
    expect(app.video.calls.first, startsWith('open file:///tmp/'));
    expect(app.video.calls, contains('play'));
    expect(find.text('0:00 / 0:10'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(app.video.calls, contains('seek 5000'));
    expect(find.text('0:05 / 0:10'), findsOneWidget);

    await tester.tap(find.byKey(const Key('video-sound')));
    await tester.pumpAndSettle();
    expect(app.video.calls.last, 'volume 0.0');

    await tester.tap(find.byKey(const Key('video-toggle')));
    await tester.pumpAndSettle();
    expect(app.video.calls.last, 'pause');

    await tester.tap(find.byKey(const Key('viewer-close')));
    await settleClosing(tester);
    expect(app.video.calls.last, 'dispose');
    expect(app.videoFiles.closed, hasLength(1), reason: 'nichts bleibt liegen');
  });

  testWidgets('die Leiste verschwindet beim Abspielen und kommt zurück', (
    tester,
  ) async {
    final core = FakeCore()..messages[bertRoom] = [video('')];
    final app = await openChat(tester, core);
    await tester.tap(find.byKey(const Key('video-1')));
    await tester.pumpAndSettle();
    double shown() => tester
        .widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.byKey(const Key('video-time')),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;
    expect(shown(), 1);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(shown(), 0);
    // Der erste Tipp holt sie zurück, der zweite hält an. Dann bleibt sie.
    await tester.tap(find.byKey(const Key('video-picture')));
    await tester.pumpAndSettle();
    expect(shown(), 1);
    expect(app.video.calls.last, 'play');
    await tester.tap(find.byKey(const Key('video-picture')));
    await tester.pumpAndSettle();
    expect(app.video.calls.last, 'pause');
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(shown(), 1);
  });

  testWidgets('ohne Vorschaubild steht der Name da', (tester) async {
    final core = FakeCore()
      ..withoutPreview.add(r'$1')
      ..messages[bertRoom] = [video('')];
    await openChat(tester, core);
    expect(find.text('strand.webm'), findsOneWidget);
    expect(find.byKey(const Key('video-1')), findsOneWidget);
  });

  testWidgets('fehlt der Decoder, sagt Simul, was hilft', (tester) async {
    final core = FakeCore()..messages[bertRoom] = [video('')];
    final app = await openChat(tester, core);
    app.video.failWith = 'codec';
    await tester.tap(find.byKey(const Key('video-1')));
    await settleClosing(tester);
    expect(find.textContaining('gstreamer1.0-libav'), findsOneWidget);
    expect(app.videoFiles.closed, hasLength(1));

    await tester.tap(find.text('Video speichern'));
    await tester.pumpAndSettle();
    expect(app.files.suggested, ['strand.webm']);
  });

  testWidgets('ein Forenbeitrag kann ein Video tragen', (tester) async {
    const forum = '!forum:matrix.test';
    final post = message(
      '1',
      'Mein Film',
      kind: MessageKind.post,
      post: const PostInfo(title: 'Mein Film', textBody: '', spoiler: false),
      attachment: film,
    );
    expect(isVideo(post), isTrue);
    final core = FakeCore()
      ..rooms = [room(forum, 'Filme', direct: false, forum: true)]
      ..messages[forum] = [post];
    final app = await pumpApp(
      tester,
      core: core,
      secrets: MemorySecretStore(value: savedAnna),
    );
    await tester.tap(find.byKey(const Key('room-$forum')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('video-1')));
    await tester.pumpAndSettle();
    expect(app.video.calls, contains('play'));
  });

  test('erkennt Videos und keine Abspiellisten', () {
    Uint8List head(List<int> bytes) => Uint8List.fromList(bytes);
    expect(looksLikeVideo(head([0, 0, 0, 24, ...'ftypmp42'.codeUnits])), true);
    expect(looksLikeVideo(head([0x1a, 0x45, 0xdf, 0xa3, 1])), true);
    expect(looksLikeVideo(head('RIFF0000AVI LIST'.codeUnits)), true);
    for (final text in [
      '#EXTM3U\nhttp://example.org/a.ts',
      '<?xml version="1.0"?><MPD>',
      '[playlist]\nFile1=http://example.org',
      'RIFF0000WAVEfmt ',
      '',
    ]) {
      expect(looksLikeVideo(head(text.codeUnits)), false, reason: text);
    }
  });

  group('Videodateien', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('simul-test-'));
    tearDown(() => dir.deleteSync(recursive: true));

    MessageInfo named(String name) => message(
      '1',
      '',
      kind: MessageKind.video,
      attachment: AttachmentInfo(name: name, waveform: Uint8List(0)),
    );

    test('liegen im Ordner der App und nur, solange sie offen sind', () async {
      final files = AppVideoFiles(
        _BytesCore([0x1a, 0x45, 0xdf, 0xa3]),
        () async => dir,
      );
      final file = await files.open(bertRoom, named('../../böse/film.WEBM'));
      expect(file.parent.path, '${dir.path}/videos');
      expect(file.path, endsWith('.webm'));
      expect(file.path, isNot(contains('film')));
      await files.close(file);
      expect(file.existsSync(), isFalse);

      await files.open(bertRoom, named('ohne-endung'));
      await files.clear();
      expect(Directory('${dir.path}/videos').existsSync(), isFalse);
    });

    test('eine Abspielliste wird abgelehnt und gleich entfernt', () async {
      final files = AppVideoFiles(
        _BytesCore('#EXTM3U\nhttp://example.org'.codeUnits),
        () async => dir,
      );
      await expectLater(
        files.open(bertRoom, named('film.mp4')),
        throwsA(isA<NotAVideo>()),
      );
      expect(Directory('${dir.path}/videos').listSync(), isEmpty);
    });
  });
}
