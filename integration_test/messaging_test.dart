// Ende-zu-Ende-Test: Oberfläche, Rust-Kern und lokaler Wegwerf-Testserver.
// Läuft nur gegen localhost, nie gegen echte Konten.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/app/app.dart';
import 'package:messenger/src/auth/session_controller.dart';
import 'package:messenger/src/core/file_service.dart';
import 'package:messenger/src/notify/notifier.dart';
import 'package:messenger/src/rust/frb_generated.dart';
import 'package:messenger/src/video/linux_video.dart';
import 'package:messenger/src/video/video_files.dart';
import 'package:messenger/src/video/video_viewer.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support.dart';

final homeserver =
    Platform.environment['MESSENGER_TEST_HOMESERVER'] ??
    'http://127.0.0.1:6167';

/// Wählt statt eines Dialogs immer dieselben Testdateien.
class FixedFileService extends SystemFileService {
  FixedFileService(this.files);

  final List<PickedFile> files;

  @override
  Future<List<PickedFile>> pickFiles() async => files;
}

/// Ein gültiges PNG mit 1x1 Pixel.
const _png = [
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4, 0x89, 0x00, 0x00, 0x00,
  0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0xf8, 0xcf, 0xc0, 0xf0,
  0x1f, 0x00, 0x05, 0x00, 0x01, 0xff, 0x56, 0xc7, 0x2f, 0x0d, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
];

bool _keyStartsWith(Widget widget, String prefix) {
  final key = widget.key;
  return key is ValueKey<String> && key.value.startsWith(prefix);
}

void main() {
  // Öffnet sich während einer Berührung ein Menü, bricht Flutter die Berührung
  // mit einem eigenen Ereignis ab. Ohne diese Einstellung verwirft die
  // Testumgebung solche Ereignisse, und das nächste lange Drücken geht verloren.
  IntegrationTestWidgetsFlutterBinding.ensureInitialized()
          .shouldPropagateDevicePointerEvents =
      true;

  setUpAll(() async {
    expectLocal(homeserver);
    await RustLib.init();
    if (Platform.isLinux) VideoPlayerPlatform.instance = LinuxVideoPlayer();
  });

  testWidgets('Anmelden, schreiben, reagieren, antworten, Bild, Neustart', (
    tester,
  ) async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final carla = 'carla$stamp';
    final dora = 'dora$stamp';
    final password = 'pw-$stamp';
    await registerTestUser(homeserver, carla, password);
    await registerTestUser(homeserver, dora, 'pw2-$stamp');

    final dir = Directory.systemTemp.createTempSync('messenger-e2e-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final photo = File('${dir.path}/testbild.png')..writeAsBytesSync(_png);
    final film = await measureVideo(await makeVideo(dir, 'film.webm', vp8));
    Widget app() => ProviderScope(
      key: UniqueKey(),
      overrides: [
        appDirProvider.overrideWith((ref) async => dir),
        secretStoreProvider.overrideWith(
          (ref) async => FileSecretStore(File('${dir.path}/session.json')),
        ),
        systemNotifierProvider.overrideWithValue(SilentNotifier()),
        fileServiceProvider.overrideWithValue(
          FixedFileService([
            PickedFile(path: photo.path, width: 1, height: 1),
            film,
          ]),
        ),
      ],
      child: const MessengerApp(),
    );

    // Anmelden
    await tester.pumpWidget(app());
    await pumpUntil(tester, find.byKey(const Key('login-button')));
    await tester.enterText(find.byKey(const Key('homeserver')), homeserver);
    await tester.enterText(find.byKey(const Key('username')), carla);
    await tester.enterText(find.byKey(const Key('password')), password);
    await tester.tap(find.byKey(const Key('login-button')));
    // Nicht auf eine leere Liste prüfen: Der erste Benutzer eines frischen
    // Conduit-Servers landet automatisch im Admin-Raum.
    await pumpUntil(
      tester,
      find.byKey(const Key('new-chat')),
      reason: 'Chatliste nach der Anmeldung',
    );

    // Direktchat mit Dora starten und schreiben
    await tester.tap(find.byKey(const Key('new-chat')));
    await pumpUntil(tester, find.byKey(const Key('dialog-input')));
    await tester.enterText(
      find.byKey(const Key('dialog-input')),
      '@$dora:matrix.test',
    );
    await tester.tap(find.byKey(const Key('dialog-submit')));
    await pumpUntil(tester, find.byKey(const Key('message-input')));
    await pumpUntil(
      tester,
      find.text('Ende-zu-Ende-verschlüsselt'),
      reason: 'Direktchat ist verschlüsselt',
    );
    await tester.enterText(
      find.byKey(const Key('message-input')),
      'Hallo Dora',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('send-button')));
    await pumpUntil(tester, find.text('Hallo Dora'));
    // Gesendet ist die Nachricht, sobald der Zusatz "wird gesendet" weg ist.
    for (var i = 0; i < 600; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.textContaining('wird gesendet').evaluate().isEmpty) break;
    }
    expect(find.textContaining('wird gesendet'), findsNothing);
    expect(find.textContaining('nicht gesendet'), findsNothing);

    // Reagieren: Der Server bestätigt die Reaktion, dann steht sie an der Blase.
    await tester.longPress(find.text('Hallo Dora'));
    await pumpUntil(tester, find.byKey(const Key('quick-👍')));
    await tester.tap(find.byKey(const Key('quick-👍')));
    await pumpUntil(
      tester,
      find.byWidgetPredicate((w) => _keyStartsWith(w, 'reaction-')),
      reason: 'Reaktion an der Nachricht',
    );

    // Antworten: Die neue Nachricht zitiert die erste.
    await tester.longPress(find.text('Hallo Dora'));
    await pumpUntil(tester, find.byKey(const Key('action-reply')));
    await tester.tap(find.byKey(const Key('action-reply')));
    await pumpUntil(tester, find.byKey(const Key('reply-bar')));
    await tester.enterText(
      find.byKey(const Key('message-input')),
      'Und noch etwas',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('send-button')));
    await pumpUntil(
      tester,
      find.descendant(
        of: find.byKey(const Key('quote')),
        matching: find.text('Hallo Dora'),
      ),
      reason: 'Zitat in der Antwort',
    );

    // Bearbeiten: Der neue Text ersetzt den alten.
    for (var i = 0; i < 600; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.textContaining('wird gesendet').evaluate().isEmpty) break;
    }
    await tester.longPress(find.text('Und noch etwas'));
    await pumpUntil(tester, find.byKey(const Key('action-edit')));
    await tester.tap(find.byKey(const Key('action-edit')));
    await pumpUntil(tester, find.text('Nachricht bearbeiten'));
    await tester.enterText(
      find.byKey(const Key('message-input')),
      'Und noch mehr',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('send-button')));
    await pumpUntil(
      tester,
      find.textContaining('bearbeitet'),
      reason: 'bearbeitete Nachricht',
    );

    // Bild und Video senden: Sie werden verschlüsselt hochgeladen und wieder
    // geladen.
    await tester.tap(find.byKey(const Key('attach-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('attach-file')));
    await pumpUntil(
      tester,
      find.byWidgetPredicate((w) => _keyStartsWith(w, 'image-')),
      reason: 'gesendetes Bild im Verlauf',
    );
    for (var i = 0; i < 600; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.textContaining('wird gesendet').evaluate().isEmpty) break;
    }
    expect(find.textContaining('wird gesendet'), findsNothing);
    expect(find.textContaining('nicht gesendet'), findsNothing);

    // Das Video zeigt seine Länge und spielt entschlüsselt ab.
    final tile = find.byWidgetPredicate((w) => _keyStartsWith(w, 'video-'));
    await pumpUntil(tester, tile, reason: 'gesendetes Video im Verlauf');
    expect(find.textContaining('0:04 · '), findsOneWidget);
    await tester.tap(tile);
    await pumpUntil(tester, find.text('0:01 / 0:04'), reason: 'es läuft');
    expect(Directory('${dir.path}/videos').listSync(), hasLength(1));
    // Auf langsamen Rechnern ist die Leiste schon ausgeblendet. Ein Tippen holt
    // sie zurück oder hält das Video an, und dann bleibt sie stehen.
    await tester.tapAt(tester.getCenter(find.byType(VideoViewer)));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const Key('viewer-close')));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (Directory('${dir.path}/videos').listSync().isEmpty) break;
    }
    expect(Directory('${dir.path}/videos').listSync(), isEmpty);

    // Ein Standort aus Koordinaten kommt als Karte zurück.
    await tester.tap(find.byKey(const Key('attach-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('attach-location')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('location-place')),
      'geo:52.5163,13.3777',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('location-submit')));
    await pumpUntil(
      tester,
      find.textContaining('52.51630, 13.37770'),
      reason: 'gesendeter Standort im Verlauf',
    );

    // Neustart: ohne erneute Anmeldung ist der Chat mit Nachricht wieder da
    await tester.pumpWidget(app());
    await pumpUntil(
      tester,
      find.byKey(const Key('new-chat')),
      reason: 'Chatliste nach Neustart',
    );
    expect(find.byKey(const Key('login-button')), findsNothing);
    await pumpUntil(tester, find.textContaining(dora));
    // Die Suche kennt nur die neue Fassung und springt zur Nachricht.
    await tester.enterText(find.byKey(const Key('room-search')), 'noch mehr');
    final hit = find.byWidgetPredicate((w) => _keyStartsWith(w, 'hit-'));
    await pumpUntil(tester, hit, reason: 'Treffer der Suche');
    await tester.tap(hit);
    await pumpUntil(tester, find.byKey(const Key('message-focused')));
    await pumpUntil(tester, find.text('Und noch mehr'));
    await pumpUntil(
      tester,
      find.byWidgetPredicate((w) => _keyStartsWith(w, 'image-')),
      reason: 'Bild nach Neustart',
    );

    // Abmelden
    await tester.tap(find.byKey(const Key('main-menu')));
    await pumpUntil(tester, find.byKey(const Key('logout-button')));
    await tester.tap(find.byKey(const Key('logout-button')));
    await pumpUntil(tester, find.byKey(const Key('login-button')));
    expect(File('${dir.path}/session.json').existsSync(), isFalse);
  });
}
