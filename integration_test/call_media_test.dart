// Prüft Ton und Bild eines Anrufs über den echten LiveKit-Testserver: Was ins
// Mikrofon geht, kommt entschlüsselt am gewählten Lautsprecher an, auch nach
// einem Schlüsselwechsel, und ohne den neuen Schlüssel bleibt es still.
// Braucht scripts/calltest.sh, PulseAudio (oder PipeWire) und ffmpeg.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/call/call_media.dart';
import 'package:messenger/src/call/livekit_media.dart';
import 'package:messenger/src/call/ringer.dart';
import 'package:messenger/src/sound/sound_mixer.dart';

const _livekit = 'ws://127.0.0.1:7880';

Future<String> _run(String program, List<String> arguments) async {
  final result = await Process.run(program, arguments);
  expect(result.exitCode, 0, reason: '$program: ${result.stderr}');
  return (result.stdout as String).trim();
}

/// Lädt ein Modul des Tondienstes und entfernt es nach dem Test wieder.
Future<void> _module(List<String> arguments) async {
  final id = await _run('pactl', ['load-module', ...arguments]);
  addTearDown(() => _run('pactl', ['unload-module', id]));
}

/// Ein Zugang zum Testserver, ausgestellt vom Test-Zugangsdienst.
Future<String> _token(String room, String identity) => _run('python3', [
  '-c',
  '''
import sys, time
sys.dont_write_bytecode = True
sys.path.insert(0, "scripts")
import calltest_token as t
now = int(time.time())
print(t.jwt({"iss": t.KEY, "sub": sys.argv[2], "nbf": now - 5, "exp": now + 600,
  "video": {"room": sys.argv[1], "roomJoin": True, "canPublish": True, "canSubscribe": True}}))
''',
  room,
  identity,
]);

/// Die Farbe (Rot, Grün, Blau) eines Punktes auf dem Bildschirm.
Future<List<int>> _pixel(int x, int y) async {
  final result = await Process.run('ffmpeg', [
    ...['-loglevel', 'error', '-f', 'x11grab', '-video_size', '1024x700'],
    ...['-i', Platform.environment['DISPLAY']!, '-frames:v', '1'],
    ...['-vf', 'crop=2:2:$x:$y', '-pix_fmt', 'rgb24', '-f', 'rawvideo', '-'],
  ], stdoutEncoding: null);
  return (result.stdout as List<int>).take(3).toList();
}

/// Lautstärke (Effektivwert) dessen, was gerade aus dem Gerät kommt.
Future<double> _loudness(String sink) async {
  final process = await Process.start('parec', [
    '--device=$sink.monitor',
    '--raw',
    '--format=s16le',
    '--rate=16000',
    '--channels=1',
  ]);
  final bytes = BytesBuilder();
  await for (final chunk in process.stdout) {
    bytes.add(chunk);
    if (bytes.length >= 16000 * 2) break;
  }
  process.kill();
  final data = ByteData.sublistView(bytes.takeBytes());
  var sum = 0.0;
  final count = data.lengthInBytes ~/ 2;
  for (var i = 0; i < count; i++) {
    final value = data.getInt16(i * 2, Endian.little);
    sum += value * value;
  }
  return math.sqrt(sum / count);
}

const _audible = 100.0;

/// Wartet, bis das Gerät zu hören ist (oder still wird).
Future<void> _expectSound(String sink, bool audible, String reason) async {
  var last = 0.0;
  for (var i = 0; i < 15; i++) {
    last = await _loudness(sink);
    if ((last > _audible) == audible) return;
  }
  fail('$reason: ${audible ? 'still' : 'noch zu hören'} ($last)');
}

Uint8List _key(int value) => Uint8List.fromList(List.filled(16, value));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Ton kommt verschlüsselt an, auch nach Schlüsselwechsel', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final stamp = '${DateTime.now().microsecondsSinceEpoch}';
      final voice = 'voice$stamp';
      final outA = 'outa$stamp';
      final outB = 'outb$stamp';
      for (final sink in [voice, outA, outB]) {
        await _module([
          'module-null-sink',
          'sink_name=$sink',
          'sink_properties=device.description=$sink',
        ]);
      }
      await _module([
        'module-remap-source',
        'master=$voice.monitor',
        'source_name=mic$stamp',
        'source_properties=device.description=mic$stamp',
      ]);
      // Ein sprachähnlich schwankender Ton; einen gleichmäßigen filtert die
      // Rauschunterdrückung heraus.
      final talking = await Process.start('ffmpeg', [
        ...['-loglevel', 'error', '-re', '-f', 'lavfi', '-i'],
        r"aevalsrc=0.5*sin(2*PI*220*t+40*sin(2*PI*1.3*t))*(0.5+0.5*sin(2*PI*3*t)):s=48000",
        ...['-f', 'pulse', '-device', voice, 'test'],
      ]);
      addTearDown(talking.kill);

      const media = LiveKitCallMedia();
      final devices = await media.audioDevices();
      String idOf(List<AudioDevice> list, String name) =>
          list.firstWhere((d) => d.label == name).id;
      final mic = idOf(devices.inputs, 'mic$stamp');

      Future<CallConnection> join(String name, int key) async {
        final connection = await media.connect(
          url: _livekit,
          token: await _token('raum$stamp', name),
          identity: name,
          key: _key(key),
          keyIndex: 0,
        );
        addTearDown(connection.close);
        return connection;
      }

      final anna = await join('anna', 1);
      final bert = await join('bert', 2);
      // Was Bert über Anna erfährt.
      CallPerson? seen;
      var spoke = false;
      final people = bert.people.listen((all) {
        seen = all['anna'];
        spoke |= seen?.speaking ?? false;
      });
      addTearDown(people.cancel);
      await anna.setKey('bert', 0, _key(2));
      await bert.setKey('anna', 0, _key(1));
      await bert.selectSpeaker(idOf(devices.outputs, outA));
      await anna.selectMicrophone(mic);
      await anna.setMicrophone(true);
      await anna.selectMicrophone(mic);

      await _expectSound(outA, true, 'Ton am gewählten Lautsprecher');
      expect(await _loudness(outB), lessThan(_audible));
      expect((seen!.muted, spoke), (false, true));

      await bert.selectSpeaker(idOf(devices.outputs, outB));
      await _expectSound(outB, true, 'Ton nach Wechsel des Lautsprechers');
      await _expectSound(outA, false, 'alter Lautsprecher');

      // Wechsel ohne Verteilen: Wer den neuen Schlüssel nicht hat, hört nichts.
      await anna.setKey('anna', 1, _key(3));
      await _expectSound(outB, false, 'ohne neuen Schlüssel');
      await bert.setKey('anna', 1, _key(3));
      await _expectSound(outB, true, 'mit neuem Schlüssel');

      // Stumm und wieder an: Mikrofon und Schlüssel bleiben die gewählten.
      await anna.setMicrophone(false);
      await _expectSound(outB, false, 'stumm geschaltet');
      expect(seen!.muted, isTrue);
      await anna.setMicrophone(true);
      await _expectSound(outB, true, 'wieder eingeschaltet');

      // Einen Einzelnen leiser stellen, und alle: Beides wirkt zusammen.
      await bert.setPersonVolume('anna', 0);
      await _expectSound(outB, false, 'Anna auf null');
      await bert.setPersonVolume('anna', 2);
      await _expectSound(outB, true, 'Anna wieder da');
      await bert.setVolume(0);
      await _expectSound(outB, false, 'taub gestellt');
      await bert.setVolume(1);
      await _expectSound(outB, true, 'wieder hören');
    });
  });

  testWidgets('Ein geteilter Bildschirm kommt an, auch nach Schlüsselwechsel', (
    tester,
  ) async {
    // Links eine Farbfläche, rechts das empfangene Bild des Bildschirms.
    // Wechselt links die Farbe, muss rechts dieselbe erscheinen.
    final stamp = '${DateTime.now().microsecondsSinceEpoch}';
    const media = LiveKitCallMedia();
    Future<CallConnection> join(String name, int key) async {
      final connection = await media.connect(
        url: _livekit,
        token: await _token('bild$stamp', name),
        identity: name,
        key: _key(key),
        keyIndex: 0,
      );
      addTearDown(connection.close);
      return connection;
    }

    final (anna, bert) = (await tester.runAsync(() async {
      final anna = await join('@anna:matrix.test:A', 1);
      final bert = await join('@bert:matrix.test:B', 2);
      await bert.setKey('@anna:matrix.test:A', 0, _key(1));
      return (anna, bert);
    }))!;

    Widget page(Color color, CallVideo? video) => Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        children: [
          Expanded(
            child: ColoredBox(color: color, child: const SizedBox.expand()),
          ),
          Expanded(child: video?.view() ?? const SizedBox()),
        ],
      ),
    );

    var videos = <CallVideo>[];
    final subscription = bert.videos.listen((v) => videos = v);
    addTearDown(() => unawaited(subscription.cancel()));

    /// Zeigt links [color] und meldet, ob sie rechts ankommt.
    Future<bool> arrives(Color color) async {
      final wanted = [color.r, color.g, color.b].map((c) => c * 255).toList();
      for (var i = 0; i < 40; i++) {
        await tester.pumpWidget(page(color, videos.firstOrNull));
        await tester.pump(const Duration(milliseconds: 100));
        final seen = await tester.runAsync(() => _pixel(790, 360));
        // Im rechten Bild liegt die linke Hälfte links von der Mitte.
        if (seen!.length == 3 &&
            [for (var c = 0; c < 3; c++) (seen[c] - wanted[c]).abs()]
                .every((d) => d < 60)) {
          return true;
        }
      }
      return false;
    }

    await tester.pumpWidget(page(const Color(0xFFFF00FF), null));
    await tester.runAsync(() => anna.setScreenShare(const ScreenShare()));
    expect(await arrives(const Color(0xFFFF00FF)), isTrue, reason: 'Bild da');
    expect(videos.single.userId, '@anna:matrix.test');
    expect(videos.single.screen, isTrue);
    expect(await arrives(const Color(0xFF00FF00)), isTrue, reason: 'bewegt');

    await tester.runAsync(() => anna.setKey('@anna:matrix.test:A', 1, _key(3)));
    expect(
      await arrives(const Color(0xFF0000FF)),
      isFalse,
      reason: 'ohne neuen Schlüssel darf nichts Neues erscheinen',
    );
    await tester.runAsync(() => bert.setKey('@anna:matrix.test:A', 1, _key(3)));
    expect(
      await arrives(const Color(0xFFFF0000)),
      isTrue,
      reason: 'mit neuem Schlüssel',
    );

    await tester.runAsync(() async {
      await anna.setScreenShare(null);
      for (var i = 0; i < 50 && videos.isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    expect(videos, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Ein einzelnes Fenster kommt an, mit Ton des Computers', (
    tester,
  ) async {
    final stamp = '${DateTime.now().microsecondsSinceEpoch}';
    // Ein fremdes Fenster in einer Farbe, die sonst nirgends vorkommt.
    final window = await tester.runAsync(
      () => Process.start('xterm', [
        ...['-T', 'fenster$stamp', '-geometry', '40x12+0+0'],
        ...['-bg', '#ff8000', '-fg', '#ff8000', '-b', '0', '+sb'],
        ...['-e', 'sleep', '60'],
      ]),
    );
    addTearDown(window!.kill);
    // Das setzt sonst die Fensterverwaltung; ohne gilt es nicht als Fenster.
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(seconds: 1));
      await _run('xprop', [
        ...['-name', 'fenster$stamp', '-f', 'WM_STATE', '32c'],
        ...['-set', 'WM_STATE', '1'],
      ]);
    });
    const media = LiveKitCallMedia();
    late CallConnection anna, bert;
    late ScreenSource source;
    late String played, heard;
    await tester.runAsync(() async {
      final before = await _run('pactl', ['get-default-sink']);
      played = 'played$stamp';
      heard = 'heard$stamp';
      for (final sink in [played, heard]) {
        await _module([
          'module-null-sink',
          'sink_name=$sink',
          'sink_properties=device.description=$sink',
        ]);
      }
      // Der Rechner spielt auf dem Standardgerät, Bert hört auf einem anderen.
      await _run('pactl', ['set-default-sink', played]);
      addTearDown(() => _run('pactl', ['set-default-sink', before]));
      final music = await Process.start('ffmpeg', [
        ...['-loglevel', 'error', '-re', '-f', 'lavfi'],
        ...['-i', 'sine=frequency=440:sample_rate=48000'],
        ...['-f', 'pulse', '-device', played, 'test'],
      ]);
      addTearDown(music.kill);

      Future<CallConnection> join(String name, int key) async {
        final connection = await media.connect(
          url: _livekit,
          token: await _token('fenster$stamp', name),
          identity: name,
          key: _key(key),
          keyIndex: 0,
        );
        addTearDown(connection.close);
        return connection;
      }

      anna = await join('@anna:matrix.test:A', 1);
      bert = await join('@bert:matrix.test:B', 2);
      await bert.setKey('@anna:matrix.test:A', 0, _key(1));
      final speakers = (await media.audioDevices()).outputs;
      await bert.selectSpeaker(speakers.firstWhere((d) => d.label == heard).id);
      source = await media
          .screenSources()
          .expand((all) => all)
          .firstWhere((s) => s.window && s.name == 'fenster$stamp')
          .timeout(const Duration(seconds: 20));
    });

    var videos = <CallVideo>[];
    final subscription = bert.videos.listen((v) => videos = v);
    addTearDown(() => unawaited(subscription.cancel()));
    await tester.runAsync(
      () => anna.setScreenShare(
        ScreenShare(
          sourceId: source.id,
          quality: ScreenQuality.video,
          sound: const SharedSound.everything(),
        ),
      ),
    );
    // Beim Teilen einzelner Fenster leitet X11 deren Inhalt um, ein Foto des
    // Bildschirms bliebe schwarz. Deshalb das Bild der App selbst ansehen.
    final picture = GlobalKey();
    Future<List<int>> middle() async {
      final boundary =
          picture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final data = (await image.toByteData())!;
      final at = (image.height ~/ 2 * image.width + image.width ~/ 2) * 4;
      image.dispose();
      return [for (var c = 0; c < 3; c++) data.getUint8(at + c)];
    }

    var arrived = false;
    for (var i = 0; i < 200 && !arrived; i++) {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            key: picture,
            child: videos.firstOrNull?.view() ?? const SizedBox.expand(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      final seen = (await tester.runAsync(middle))!;
      arrived =
          (seen[0] - 255).abs() < 60 &&
          (seen[1] - 128).abs() < 60 &&
          seen[2] < 60;
    }
    expect(arrived, isTrue, reason: 'das Fenster ist zu sehen');
    await tester.runAsync(() async {
      await _expectSound(heard, true, 'Ton des Computers');

      // Leiser stellen gilt nur für Anna, nicht für die anderen.
      const mixer = NativeSoundMixer();
      SoundApp music(List<SoundApp> apps) =>
          apps.firstWhere((a) => a.id == 'ffmpeg');
      final before = music(await mixer.apps()).volume;
      await mixer.setVolume('ffmpeg', 0.5);
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(music(await mixer.apps()).volume, closeTo(0.5, 0.01));
      await _expectSound(heard, true, 'trotz leiser gestellter Musik');
      await mixer.setVolume('ffmpeg', before);

      await mixer.updateShare(const SharedSound.only({'spiel'}));
      await _expectSound(heard, false, 'nur ein anderes Programm');
      await mixer.updateShare(const SharedSound.only({'ffmpeg'}));
      await _expectSound(heard, true, 'nur dieses Programm');

      await bert.setVolume(0);
      await _expectSound(heard, false, 'Bert stellt den Anruf leise');
      await bert.setVolume(1);
      await _expectSound(heard, true, 'Bert stellt ihn wieder an');
      await anna.setScreenShare(null);
      await _expectSound(heard, false, 'nach dem Beenden');
    });
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Freizeichen und Klingelton sind zu hören', (tester) async {
    await tester.runAsync(() async {
      final before = await _run('pactl', ['get-default-sink']);
      final sink = 'ring${DateTime.now().microsecondsSinceEpoch}';
      await _module(['module-null-sink', 'sink_name=$sink']);
      await _run('pactl', ['set-default-sink', sink]);
      addTearDown(() => _run('pactl', ['set-default-sink', before]));

      final ringer = SystemRinger();
      addTearDown(ringer.stop);
      for (final tone in CallTone.values) {
        await ringer.play(tone);
        await _expectSound(sink, true, tone.name);
        // Länger als ein Durchlauf: Die Schleife läuft weiter.
        await Future<void>.delayed(const Duration(seconds: 6));
        await _expectSound(sink, true, '${tone.name} in Schleife');
        await ringer.stop();
        await _expectSound(sink, false, '${tone.name} beendet');
        await Future<void>.delayed(const Duration(seconds: 5));
        expect(await _loudness(sink), lessThan(_audible));
      }
    });
  });
}
