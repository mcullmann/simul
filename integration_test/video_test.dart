// Spielt ein echtes Video mit dem Spieler des Systems ab. Braucht `ffmpeg`, um
// es zu erzeugen, aber keinen Server.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/file_service.dart';
import 'package:messenger/src/video/linux_video.dart';
import 'package:messenger/src/video/video_files.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support.dart';

Future<void> until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(done(), isTrue);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() {
    if (Platform.isLinux) VideoPlayerPlatform.instance = LinuxVideoPlayer();
    dir = Directory.systemTemp.createTempSync('simul video ä-');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  testWidgets('abspielen, anhalten, springen, schneller, bis zum Ende', (
    tester,
  ) async {
    final path = await makeVideo(dir, 'film 100%.webm', vp8);
    final controller = VideoPlayerController.file(File(path));
    await controller.initialize();
    expect(controller.value.size, const Size(320, 240));
    expect(controller.value.duration.inMilliseconds, closeTo(4000, 150));
    final picture = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: RepaintBoundary(
            key: picture,
            child: SizedBox(
              width: 320,
              height: 240,
              child: VideoPlayer(controller),
            ),
          ),
        ),
      ),
    );
    await controller.play();
    await until(
      tester,
      () => controller.value.position > const Duration(milliseconds: 500),
    );

    await controller.pause();
    final stopped = await controller.position;
    await tester.pump(const Duration(milliseconds: 400));
    expect(await controller.position, stopped);

    await controller.seekTo(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 500));
    expect((await controller.position)!.inMilliseconds, closeTo(2000, 100));

    await controller.setPlaybackSpeed(2);
    await controller.play();
    final watch = Stopwatch()..start();
    await until(tester, () => controller.value.isCompleted);
    expect(watch.elapsedMilliseconds, lessThan(1900), reason: 'doppelt');

    // Vom Ende noch einmal von vorn. video_player hält nach der Meldung erst an
    // und springt ans Ende. Ein Start dazwischen bliebe dort hängen.
    await until(
      tester,
      () => controller.value.position == controller.value.duration,
    );
    await controller.play();
    await until(
      tester,
      () =>
          controller.value.isPlaying &&
          controller.value.position < const Duration(seconds: 2),
    );
    await controller.dispose();
  });

  testWidgets('vor dem Senden kennt Simul Maße, Dauer und ein Bild', (
    tester,
  ) async {
    final file = await measureVideo(await makeVideo(dir, 'film.webm', vp8));
    expect((file.width, file.height), (320, 240));
    expect(file.duration!.inMilliseconds, closeTo(4000, 150));
    if (!Platform.isLinux) return;
    final preview = file.preview!;
    expect((preview.width, preview.height), (320, 240));
    final image = await decodeImageFromList(preview.jpeg);
    final pixels = (await image.toByteData())!;
    Color at(int x, int y) {
      final i = (y * image.width + x) * 4;
      return Color.fromARGB(
        255,
        pixels.getUint8(i),
        pixels.getUint8(i + 1),
        pixels.getUint8(i + 2),
      );
    }

    expect(at(160, 40).r, greaterThan(0.8), reason: 'oben rot');
    expect(at(160, 40).b, lessThan(0.2));
    expect(at(160, 200).b, greaterThan(0.8), reason: 'unten blau');
    expect(at(160, 200).r, lessThan(0.2));
  });

  testWidgets('ein hochkant gefilmtes Handyvideo steht richtig herum', (
    tester,
  ) async {
    const vp9 = ['-c:v', 'libvpx-vp9', '-deadline', 'realtime', '-an'];
    final flat = await makeVideo(dir, 'liegend.mp4', vp9);
    final path = '${dir.path}/hochkant.mp4';
    final turned = await Process.run('ffmpeg', [
      ...['-loglevel', 'error', '-display_rotation', '90', '-i', flat],
      ...['-c', 'copy', path],
    ]);
    expect(turned.exitCode, 0, reason: '${turned.stderr}');
    final file = await measureVideo(path);
    expect((file.width, file.height), (240, 320));
  });

  testWidgets('H.264 läuft oder Simul nennt den fehlenden Decoder', (
    tester,
  ) async {
    const h264 = ['-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-c:a', 'aac'];
    final path = await makeVideo(dir, 'film.mp4', h264);
    final controller = VideoPlayerController.file(File(path));
    try {
      await controller.initialize();
      expect(controller.value.size, const Size(320, 240));
    } on PlatformException catch (e) {
      expect(videoError(e), contains('gstreamer1.0-libav'));
    }
    await controller.dispose();
  });

  testWidgets('kopierte Dateien lassen sich einfügen', (tester) async {
    final path = await makeVideo(dir, 'kopiert.webm', vp8);
    // So legt sie ein Dateimanager ab, mit ersetzten Sonderzeichen.
    final copied = [
      for (final p in [path, dir.path]) Uri.file(p).path,
    ];
    expect(await Pasteboard.writeFiles(copied), isTrue);
    final files = await const SystemFileService().fromClipboard();
    expect(files.single.path, path, reason: 'ohne den Ordner');
    expect(files.single.width, 320);

    await Clipboard.setData(const ClipboardData(text: 'nur Text'));
    expect(await const SystemFileService().fromClipboard(), isEmpty);
  });

  testWidgets('eine kaputte Datei meldet einen Fehler', (tester) async {
    final file = File('${dir.path}/kaputt.webm')
      ..writeAsBytesSync(
        Uint8List.fromList([0x1a, 0x45, 0xdf, 0xa3, 9, 9, 9, 9]),
      );
    // Der Fehler kann schneller da sein als die Antwort auf das Öffnen.
    for (var i = 0; i < 20; i++) {
      final controller = VideoPlayerController.file(file);
      await expectLater(
        controller.initialize().timeout(const Duration(seconds: 5)),
        throwsA(isA<PlatformException>()),
      );
      await controller.dispose();
    }
    final measured = await measureVideo(file.path);
    expect((measured.width, measured.preview), (null, null));
  });
}
