// Ende-zu-Ende-Test für kleine Programme, Briefe und gemeinsames Schauen:
// Oberfläche, Rust-Kern, lokaler Wegwerf-Testserver und der Spieler des
// Systems. Was zwischen zwei Konten geschieht, prüft rust/tests/together.rs.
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
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support.dart';

final homeserver =
    Platform.environment['MESSENGER_TEST_HOMESERVER'] ??
    'http://127.0.0.1:6167';

Finder key(String value) => find.byKey(Key(value));

/// Wählt statt eines Dialogs immer dieselbe Datei.
class _OneFile extends SystemFileService {
  _OneFile(this.file);

  final PickedFile file;

  @override
  Future<List<PickedFile>> pickFiles() async => [file];
}

Finder startsWith(String prefix) => find.byWidgetPredicate(
  (w) => switch (w.key) {
    ValueKey<String>(:final value) => value.startsWith(prefix),
    _ => false,
  },
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    expectLocal(homeserver);
    await RustLib.init();
    if (Platform.isLinux) VideoPlayerPlatform.instance = LinuxVideoPlayer();
  });

  testWidgets('Einkaufsliste, Brief und ein echter Film', (tester) async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final carla = 'carla$stamp';
    final dora = 'dora$stamp';
    await registerTestUser(homeserver, carla, 'pw-$stamp');
    await registerTestUser(homeserver, dora, 'pw2-$stamp');
    final dir = Directory.systemTemp.createTempSync('messenger-e2e-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final film = await measureVideo(await makeVideo(dir, 'film.webm', vp8));

    Future<void> tap(String value) async {
      await pumpUntil(tester, key(value));
      await tester.ensureVisible(key(value));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(key(value));
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> enter(String field, String value) async {
      await pumpUntil(tester, key(field));
      // Antippen wie ein Mensch: enterText allein holt ein Feld, das den Fokus
      // verloren hat, kein zweites Mal zurück.
      await tester.ensureVisible(key(field));
      await tester.tap(key(field));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(key(field), value);
      await tester.pump();
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDirProvider.overrideWith((ref) async => dir),
          secretStoreProvider.overrideWith(
            (ref) async => FileSecretStore(File('${dir.path}/session.json')),
          ),
          systemNotifierProvider.overrideWithValue(SilentNotifier()),
          fileServiceProvider.overrideWithValue(_OneFile(film)),
        ],
        child: const MessengerApp(),
      ),
    );
    await enter('homeserver', homeserver);
    await enter('username', carla);
    await enter('password', 'pw-$stamp');
    await tap('login-button');
    await tap('new-chat');
    await enter('dialog-input', '@$dora:matrix.test');
    await tap('dialog-submit');

    Future<void> tapFirst(Finder finder) async {
      await pumpUntil(tester, finder);
      await tester.ensureVisible(finder.first);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(finder.first);
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> together(String id) async {
      await tap('attach-button');
      await tap('attach-together');
      await tap('together-$id');
    }

    // Die Liste läuft über Züge, die der Server zurückliefert.
    await together('einkaufsliste');
    await enter('kit-text', 'Milch, Brot');
    await tap('kit-text-ok');
    await pumpUntil(tester, find.text('0 von 2 besorgt'));
    await tap('shopping-Milch');
    await pumpUntil(tester, find.text('1 von 2 besorgt'));

    // Der Brief bleibt zu, auch für den, der ihn schrieb.
    await together('brief');
    await enter('letter-text', 'Ein langer Gruß');
    await tap('letter-when-month');
    await tap('letter-send');
    await pumpUntil(tester, find.textContaining('Kommt an am'));
    expect(find.text('Ein langer Gruß'), findsNothing);

    // Den Film senden und dann im gleichen Takt ansehen.
    await tap('attach-button');
    await tap('attach-file');
    await pumpUntil(tester, startsWith('video-'));
    await together('schauen');
    await tapFirst(startsWith(r'watch-file-$'));
    await tap('watch-create');
    await tapFirst(startsWith('watch-open-'));
    await pumpUntil(tester, find.text('Alle sind so weit'));
    expect(find.textContaining('0:00 / 0:0'), findsOneWidget);
    await tap('watch-play');
    await pumpUntil(tester, find.textContaining('0:02 / 0:0'));
    await tap('watch-play');
    await tester.tap(find.byTooltip('Zurück'));
    // Wer geht, ist auch für die anderen nicht mehr da.
    await pumpUntil(tester, find.text('Gerade ist niemand da'));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
