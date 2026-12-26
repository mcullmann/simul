import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/core/secret_store.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  late Directory dir;
  late File file;
  late Map<String, String> keyring;
  late bool locked;

  KeyringSecretStore store() => KeyringSecretStore(fallbackFile: file);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('secret-store-');
    file = File('${dir.path}/app/session.json');
    keyring = {};
    locked = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (locked) throw PlatformException(code: 'KeyringLocked');
      final arguments = call.arguments as Map<Object?, Object?>;
      final key = arguments['key']! as String;
      switch (call.method) {
        case 'read':
          return keyring[key];
        case 'write':
          keyring[key] = arguments['value']! as String;
        case 'delete':
          keyring.remove(key);
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    dir.deleteSync(recursive: true);
  });

  test('Mit Schlüsselbund entsteht keine Datei', () async {
    final secrets = store();
    await secrets.write('geheim');
    expect(await store().read(), 'geheim');
    expect(secrets.isProtected, isTrue);
    expect(file.existsSync(), isFalse);
  });

  test('Ohne Schlüsselbund liest nur der eigene Benutzer die Datei', () async {
    locked = true;
    final secrets = store();
    await secrets.write('geheim');
    expect(secrets.isProtected, isFalse);
    expect(await store().read(), 'geheim');
    expect(file.parent.listSync(), hasLength(1));
    if (!Platform.isWindows) {
      expect(file.statSync().modeString(), 'rw-------');
      expect(file.parent.statSync().modeString(), 'rwx------');
    }
  });

  test('Ist der Schlüsselbund wieder da, zieht die Datei um', () async {
    keyring['session'] = 'alt';
    locked = true;
    await store().write('neu');
    locked = false;
    final secrets = store();
    expect(await secrets.read(), 'neu');
    expect(keyring['session'], 'neu');
    expect(secrets.isProtected, isTrue);
    expect(file.existsSync(), isFalse);
  });

  test('Löschen entfernt Eintrag und Datei', () async {
    keyring['session'] = 'alt';
    file
      ..createSync(recursive: true)
      ..writeAsStringSync('geheim');
    await store().delete();
    expect(await store().read(), isNull);
    expect(keyring, isEmpty);
    expect(file.existsSync(), isFalse);
  });
}
