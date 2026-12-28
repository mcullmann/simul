import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../core/messenger_core.dart';
import '../core/secret_store.dart';
import '../video/video_files.dart';

final coreProvider = Provider<MessengerCore>(
  (ref) => const RustMessengerCore(),
);

/// Verzeichnis für lokale Daten der App.
final appDirProvider = FutureProvider<Directory>(
  (ref) => getApplicationSupportDirectory(),
);

final secretStoreProvider = FutureProvider<SecretStore>((ref) async {
  final dir = await ref.watch(appDirProvider.future);
  return KeyringSecretStore(fallbackFile: File('${dir.path}/session.json'));
});

/// Die aktuelle Sitzung oder `null`, wenn niemand angemeldet ist.
///
/// Beim Start wird eine gespeicherte Sitzung ohne Netzwerkzugriff
/// wiederhergestellt.
class SessionController extends AsyncNotifier<SessionInfo?> {
  @override
  Future<SessionInfo?> build() async {
    unawaited(ref.read(videoFilesProvider).clear());
    final store = await ref.watch(secretStoreProvider.future);
    final raw = await store.read();
    if (raw == null) return null;
    try {
      return await restoreSaved(ref.read(coreProvider), raw);
    } catch (_) {
      // Gespeicherte Sitzung unbrauchbar: neu anmelden lassen.
      return null;
    }
  }

  Future<void> login({
    required String homeserver,
    required String username,
    required String password,
  }) async {
    final session = await loginAndSave(
      core: ref.read(coreProvider),
      store: await ref.read(secretStoreProvider.future),
      appDir: await ref.read(appDirProvider.future),
      homeserver: homeserver,
      username: username,
      password: password,
    );
    state = AsyncData(session);
  }

  /// Meldet ab und entfernt die lokalen Daten dieses Kontos.
  Future<void> logout() async {
    await logoutAndForget(
      ref.read(coreProvider),
      await ref.read(secretStoreProvider.future),
    );
    state = const AsyncData(null);
  }
}

/// Holt eine gespeicherte Sitzung zurück, ohne Netz.
Future<SessionInfo> restoreSaved(
  MessengerCore core,
  String raw, {
  String? area,
}) async {
  final saved = jsonDecode(raw) as Map<String, dynamic>;
  return core.restore(
    area: area,
    sessionJson: saved['session'] as String,
    dataDir: saved['dataDir'] as String,
    storePassphrase: saved['passphrase'] as String,
  );
}

/// Meldet an und legt die Sitzung in [store] ab.
Future<SessionInfo> loginAndSave({
  required MessengerCore core,
  required SecretStore store,
  required Directory appDir,
  required String homeserver,
  required String username,
  required String password,
  String? area,
}) async {
  final random = Random.secure();
  String token(int bytes) =>
      base64Url.encode(List<int>.generate(bytes, (_) => random.nextInt(256)));
  final dataDir = Directory('${appDir.path}/accounts/${token(9)}');
  await dataDir.create(recursive: true);
  final passphrase = token(32);

  final LoginResult result;
  try {
    result = await core.login(
      area: area,
      homeserver: homeserver,
      username: username,
      password: password,
      dataDir: dataDir.path,
      storePassphrase: passphrase,
    );
  } catch (_) {
    await dataDir.delete(recursive: true);
    rethrow;
  }
  await store.write(
    jsonEncode({
      'session': result.sessionJson,
      'dataDir': dataDir.path,
      'passphrase': passphrase,
    }),
  );
  return result.session;
}

/// Meldet ab und entfernt die Sitzung samt lokalen Daten.
Future<void> logoutAndForget(
  MessengerCore core,
  SecretStore store, {
  String? area,
}) async {
  final raw = await store.read();
  try {
    await core.logout(area: area);
  } on CoreException {
    // Server nicht erreichbar: lokal trotzdem abmelden.
  }
  await store.delete();
  if (raw == null) return;
  try {
    final dataDir = Directory(
      (jsonDecode(raw) as Map<String, dynamic>)['dataDir'] as String,
    );
    if (await dataDir.exists()) await dataDir.delete(recursive: true);
  } catch (_) {
    // Aufräumen ist nicht kritisch.
  }
}

final sessionProvider = AsyncNotifierProvider<SessionController, SessionInfo?>(
  SessionController.new,
);

/// `false`, wenn die Sitzung nicht im Schlüsselbund liegt.
final secretsProtectedProvider = Provider<bool>((ref) {
  ref.watch(sessionProvider);
  return ref.watch(secretStoreProvider).value?.isProtected ?? true;
});
