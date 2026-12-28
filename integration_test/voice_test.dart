// Ende-zu-Ende-Test für Sprachnachrichten: echte Aufnahme, echter Versand über
// den lokalen Wegwerf-Testserver, echte Wiedergabe. Braucht einen Tondienst
// (PulseAudio oder PipeWire), `ffmpeg` und `paplay`. Als Mikrofon dient, was
// der Tondienst selbst gerade abspielt.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/app/app.dart';
import 'package:messenger/src/auth/session_controller.dart';
import 'package:messenger/src/notify/notifier.dart';
import 'package:messenger/src/rust/frb_generated.dart';
import 'package:messenger/src/voice/voice_widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'support.dart';

final homeserver =
    Platform.environment['MESSENGER_TEST_HOMESERVER'] ??
    'http://127.0.0.1:6167';

/// Ein Ton von 440 Hz als WAV-Datei.
Uint8List _tone(int seconds) {
  const rate = 48000;
  final samples = Int16List.fromList([
    for (var i = 0; i < rate * seconds; i++)
      (12000 * math.sin(2 * math.pi * 440 * i / rate)).round(),
  ]);
  final data = samples.buffer.asUint8List();
  final header = ByteData(44)
    ..setUint32(0, 0x52494646) // RIFF
    ..setUint32(4, 36 + data.length, Endian.little)
    ..setUint32(8, 0x57415645) // WAVE
    ..setUint32(12, 0x666d7420) // fmt
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little)
    ..setUint32(36, 0x64617461) // data
    ..setUint32(40, data.length, Endian.little);
  return Uint8List.fromList([...header.buffer.asUint8List(), ...data]);
}

/// Entschlüsselte Aufnahmen, die noch auf der Platte liegen.
Future<List<String>> _leftovers() async => [
  await for (final entry in (await getTemporaryDirectory()).list())
    if (entry.path.contains('simul-voice-')) entry.path,
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    expectLocal(homeserver);
    await RustLib.init();
  });

  testWidgets('Sprachnachricht aufnehmen, senden und abspielen', (
    tester,
  ) async {
    final before = await _leftovers();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final password = 'pw-$stamp';
    await registerTestUser(homeserver, 'vera$stamp', password);
    await registerTestUser(homeserver, 'willi$stamp', password);
    final dir = Directory.systemTemp.createTempSync('messenger-e2e-');
    addTearDown(() => dir.deleteSync(recursive: true));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDirProvider.overrideWith((ref) async => dir),
          secretStoreProvider.overrideWith(
            (ref) async => FileSecretStore(File('${dir.path}/session.json')),
          ),
          systemNotifierProvider.overrideWithValue(SilentNotifier()),
        ],
        child: const MessengerApp(),
      ),
    );
    await pumpUntil(tester, find.byKey(const Key('login-button')));
    await tester.enterText(find.byKey(const Key('homeserver')), homeserver);
    await tester.enterText(find.byKey(const Key('username')), 'vera$stamp');
    await tester.enterText(find.byKey(const Key('password')), password);
    await tester.tap(find.byKey(const Key('login-button')));
    await pumpUntil(tester, find.byKey(const Key('new-chat')));
    await tester.tap(find.byKey(const Key('new-chat')));
    await pumpUntil(tester, find.byKey(const Key('dialog-input')));
    await tester.enterText(
      find.byKey(const Key('dialog-input')),
      '@willi$stamp:matrix.test',
    );
    await tester.tap(find.byKey(const Key('dialog-submit')));
    await pumpUntil(tester, find.text('Ende-zu-Ende-verschlüsselt'));

    // Aufnehmen, während der Tondienst einen Ton abspielt.
    final tone = File('${dir.path}/ton.wav')..writeAsBytesSync(_tone(6));
    final source = await Process.start('paplay', [tone.path]);
    addTearDown(source.kill);
    await tester.tap(find.byKey(const Key('record-button')));
    await pumpUntil(tester, find.byKey(const Key('recording-time')));
    await pumpUntil(tester, find.text('0:03'), reason: 'laufende Aufnahme');
    await tester.tap(find.byKey(const Key('send-button')));
    await pumpUntil(
      tester,
      find.byType(VoicePart),
      reason: 'Sprachnachricht im Verlauf',
    );
    for (var i = 0; i < 600; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.textContaining('wird gesendet').evaluate().isEmpty) break;
    }
    expect(find.textContaining('nicht gesendet'), findsNothing);
    source.kill();

    final message = tester.widget<VoicePart>(find.byType(VoicePart)).message;
    final attachment = message.attachment!;
    expect(attachment.mime, 'audio/ogg');
    expect(attachment.durationMs!.toInt(), inInclusiveRange(2900, 5000));
    expect(
      attachment.waveform.reduce(math.max),
      greaterThan(50),
      reason: 'der Ton ist im Verlauf zu sehen',
    );
    expect(await _leftovers(), before, reason: 'Aufnahme ist gelöscht');

    // Abspielen bis zum Ende: Die Stelle läuft mit, danach ist alles weg.
    await tester.tap(find.byKey(Key('voice-play-${message.id}')));
    // Jedes Bild einzeln prüfen: Auf einem langsamen Rechner kann die kurze
    // Aufnahme sonst zwischen zwei Prüfungen schon zu Ende sein.
    var running = false;
    for (var i = 0; i < 600; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      final pause = find.byIcon(Icons.pause).evaluate().isNotEmpty;
      running |= pause && find.text('0:01').evaluate().isNotEmpty;
      if (running && !pause) break;
    }
    expect(running, isTrue, reason: 'die Stelle läuft beim Abspielen mit');
    expect(
      find.byIcon(Icons.play_arrow),
      findsOneWidget,
      reason: 'Wiedergabe ist zu Ende',
    );
    for (
      var i = 0;
      i < 20 && (await _leftovers()).length > before.length;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(await _leftovers(), before, reason: 'Kopie ist gelöscht');
  });
}
