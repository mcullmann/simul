// Prüft den Ton eines Anrufs über den echten LiveKit-Testserver: Was ins
// Mikrofon geht, kommt entschlüsselt am gewählten Lautsprecher an, auch nach
// einem Schlüsselwechsel, und ohne den neuen Schlüssel bleibt es still.
// Braucht scripts/calltest.sh, PulseAudio (oder PipeWire) und ffmpeg.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:messenger/src/call/call_media.dart';
import 'package:messenger/src/call/livekit_media.dart';
import 'package:messenger/src/call/ringer.dart';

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
      await anna.setKey('bert', 0, _key(2));
      await bert.setKey('anna', 0, _key(1));
      await bert.selectSpeaker(idOf(devices.outputs, outA));
      await anna.selectMicrophone(mic);
      await anna.setMicrophone(true);
      await anna.selectMicrophone(mic);

      await _expectSound(outA, true, 'Ton am gewählten Lautsprecher');
      expect(await _loudness(outB), lessThan(_audible));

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
      await anna.setMicrophone(true);
      await _expectSound(outB, true, 'wieder eingeschaltet');
    });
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
