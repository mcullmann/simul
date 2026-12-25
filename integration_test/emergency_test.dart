// Ende-zu-Ende-Test für den Notfall-Betrieb: Oberfläche und Rust-Kern gegen den
// lokalen Wegwerf-Testserver. Dass Nachrichten bei ausgefallenem Server ankommen,
// prüft rust/tests/emergency.rs mit zwei Konten.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/app/app.dart';
import 'package:messenger/src/auth/session_controller.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/emergency/emergency.dart';
import 'package:messenger/src/notify/notifier.dart';
import 'package:messenger/src/payment/qr_view.dart';
import 'package:messenger/src/rust/frb_generated.dart';

import 'support.dart';

final homeserver =
    Platform.environment['MESSENGER_TEST_HOMESERVER'] ??
    'http://127.0.0.1:6167';

/// Ein Code, wie ihn eine Kamera sieht: schräg, klein, auf grauem Tisch.
Future<Uint8List> _photo(String data) async {
  final codec = await ui.instantiateImageCodec(await qrPng(data));
  final code = (await codec.getNextFrame()).image;
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawColor(const Color(0xFF8A8A80), BlendMode.src)
    ..translate(700, 500)
    ..rotate(0.12)
    ..drawImageRect(
      code,
      Rect.fromLTWH(0, 0, code.width.toDouble(), code.height.toDouble()),
      const Rect.fromLTWH(0, 0, 1300, 1300),
      Paint()..filterQuality = FilterQuality.medium,
    );
  final image = await recorder.endRecording().toImage(2400, 3200);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    expectLocal(homeserver);
    await RustLib.init();
  });

  testWidgets('einschalten, Wege laufen, von Hand weitergeben', (tester) async {
    final dir = Directory.systemTemp.createTempSync('simul-e2e-notfall-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final name = 'notfall${DateTime.now().millisecondsSinceEpoch}';
    await registerTestUser(homeserver, name, 'pw-$name');
    final container = ProviderContainer(
      overrides: [
        appDirProvider.overrideWith((ref) async => dir),
        secretStoreProvider.overrideWith(
          (ref) async => FileSecretStore(File('${dir.path}/session.json')),
        ),
        systemNotifierProvider.overrideWithValue(SilentNotifier()),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MessengerApp(),
      ),
    );
    await container.read(sessionProvider.future);
    await container
        .read(sessionProvider.notifier)
        .login(homeserver: homeserver, username: name, password: 'pw-$name');

    Future<void> waitFor(String what, bool Function() ready) async {
      for (var i = 0; i < 300; i++) {
        if (ready()) return;
        await tester.pump(const Duration(milliseconds: 100));
      }
      fail('Zeit abgelaufen: $what');
    }

    Future<void> tap(String key) async {
      final target = find.byKey(Key(key));
      await waitFor(key, () => target.evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.ensureVisible(target);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(target);
      await tester.pump(const Duration(milliseconds: 400));
    }

    EmergencyStatusInfo? status() =>
        container.read(emergencyStatusProvider).value;

    await tap('main-menu');
    await tap('emergency-button');
    await tap('emergency-enabled');
    await waitFor(
      'eingeschaltet, Server erreichbar',
      () => (status()?.enabled ?? false) && status()?.online == true,
    );
    expect(status()!.running, isFalse);

    // Der Schalter liegt weit unten, die Liste baut ihn erst beim Rollen.
    await tester.scrollUntilVisible(
      find.byKey(const Key('emergency-always')),
      300,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    await tap('emergency-always');
    await waitFor(
      'WLAN läuft, Bluetooth hat nachgesehen',
      () =>
          (status()?.ways.any((w) => w.way == EmergencyWay.lan) ?? false) &&
          container.read(bluetoothStateProvider) != null,
    );

    final core = container.read(coreProvider);
    final text = 'simul:n:${'aZ09+/' * 180}';
    final photo = File('${dir.path}/foto.png');
    await photo.writeAsBytes(await _photo(text));
    expect(await qrCodesIn(core, photo.path), [text]);

    final file = '${dir.path}/Notfall.simul';
    expect(await core.exportPackets(file), 0);
    expect(await core.importPackets(file), 0);
    await expectLater(
      core.importPackets(photo.path),
      throwsA(isA<CoreException>()),
    );
    await expectLater(
      core.importPacketText('Hallo'),
      throwsA(isA<CoreException>()),
    );
    await container.read(sessionProvider.notifier).logout();
  });
}
