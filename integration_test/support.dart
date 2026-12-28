// Gemeinsame Helfer der Ende-zu-Ende-Tests. Sie laufen nur gegen localhost,
// nie gegen echte Konten.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/core/secret_store.dart';
import 'package:messenger/src/notify/notifier.dart';
import 'package:messenger/src/notify/reminders.dart';

/// Bricht ab, wenn die Adresse nicht auf diesen Rechner zeigt.
void expectLocal(String homeserver) {
  final host = Uri.parse(homeserver).host;
  expect(
    host == '127.0.0.1' || host == 'localhost',
    isTrue,
    reason: 'Tests laufen nur gegen einen lokalen Testserver',
  );
}

Future<(int, Map<String, dynamic>)> _post(
  HttpClient client,
  String homeserver,
  Map<String, dynamic> body,
) async {
  final request = await client.postUrl(
    Uri.parse('$homeserver/_matrix/client/v3/register'),
  );
  request.headers.contentType = ContentType.json;
  request.write(jsonEncode(body));
  final response = await request.close();
  final text = await response.transform(utf8.decoder).join();
  return (response.statusCode, jsonDecode(text) as Map<String, dynamic>);
}

/// Legt einen Wegwerf-Testbenutzer an. Verlangt der Testserver ein
/// Registrierungstoken, kommt es aus der Umgebungsvariable
/// MESSENGER_TEST_REGISTRATION_TOKEN und wird nie ausgegeben.
Future<void> registerTestUser(
  String homeserver,
  String username,
  String password,
) async {
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  try {
    final account = {'username': username, 'password': password};
    final (firstStatus, first) = await _post(client, homeserver, account);
    if (firstStatus == 200) return;
    final token = Platform.environment['MESSENGER_TEST_REGISTRATION_TOKEN'];
    final auth = (token != null && token.isNotEmpty)
        ? {'type': 'm.login.registration_token', 'token': token}
        : {'type': 'm.login.dummy'};
    final (status, _) = await _post(client, homeserver, {
      ...account,
      'auth': {...auth, 'session': first['session']},
    });
    // Antworttext bewusst nicht ausgeben: Er könnte das Token enthalten.
    expect(status, 200, reason: 'Registrierung am Testserver');
  } finally {
    client.close();
  }
}

/// Der Test soll auf dem Rechner keine Benachrichtigungen auslösen.
class SilentNotifier implements SystemNotifier {
  @override
  Future<void> init(void Function(String roomId) onOpen) async {}

  @override
  Future<void> show({
    required String roomId,
    required String title,
    required String body,
    bool call = false,
  }) async {}

  @override
  bool get plans => false;

  @override
  Future<void> plan(
    List<PlannedNote> notes, {
    Set<String> keep = const {},
  }) async {}
}

/// Sitzung in einer Datei im Wegwerf-Verzeichnis, damit der Test den
/// Schlüsselbund des Rechners nicht anfasst.
class FileSecretStore implements SecretStore {
  FileSecretStore(this.file);

  final File file;

  @override
  bool get isProtected => true;

  @override
  Future<String?> read() async =>
      await file.exists() ? file.readAsString() : null;

  @override
  Future<void> write(String value) => file.writeAsString(value, flush: true);

  @override
  Future<void> delete() async {
    if (await file.exists()) await file.delete();
  }
}

/// Meldet über das Menü ab. In niedrigen Fenstern muss man dafür rollen.
Future<void> logoutByMenu(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('main-menu')));
  final logout = find.byKey(const Key('logout-button'));
  await pumpUntil(tester, logout);
  await tester.ensureVisible(logout);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(logout);
  final confirm = find.byKey(const Key('dialog-confirm'));
  await pumpUntil(tester, confirm);
  await tester.tap(confirm);
}

Future<void> pumpUntil(
  WidgetTester tester,
  Finder finder, {
  String? reason,
}) async {
  // Grosszügig: Auf CI-Rechnern ist der Kern im Debug-Build deutlich langsamer.
  for (var i = 0; i < 600; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) {
      // Einblend-Animationen (Menü, Dialog) auslaufen lassen, bevor getippt wird.
      await tester.pump(const Duration(milliseconds: 400));
      return;
    }
  }
  fail('Zeit abgelaufen: ${reason ?? finder}');
}

/// Vier Sekunden Farbe: oben rot, unten blau, dazu ein Ton. Braucht `ffmpeg`.
Future<String> makeVideo(Directory dir, String name, List<String> codec) async {
  final path = '${dir.path}/$name';
  final result = await Process.run('ffmpeg', [
    ...['-y', '-loglevel', 'error'],
    ...['-f', 'lavfi', '-i', 'color=red:size=320x120:rate=25:duration=4'],
    ...['-f', 'lavfi', '-i', 'color=blue:size=320x120:rate=25:duration=4'],
    ...['-f', 'lavfi', '-i', 'sine=frequency=440:duration=4'],
    ...['-filter_complex', '[0][1]vstack[v]', '-map', '[v]', '-map', '2:a'],
    ...codec,
    path,
  ]);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return path;
}

const vp8 = ['-c:v', 'libvpx', '-b:v', '1M', '-c:a', 'libvorbis'];
