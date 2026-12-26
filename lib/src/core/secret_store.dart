import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Aufbewahrung für ein Geheimnis: die Sitzung (enthält das Zugriffstoken und
/// den Schlüssel der lokalen Datenbank) oder den Schlüssel eines Dienstes.
abstract interface class SecretStore {
  Future<String?> read();

  Future<void> write(String value);

  Future<void> delete();

  /// `false`, wenn die Daten nicht im Schlüsselbund des Betriebssystems liegen.
  bool get isProtected;
}

/// Schlüsselbund des Betriebssystems.
///
/// Ist kein Schlüsselbund erreichbar (zum Beispiel Linux ohne laufenden
/// Secret Service), weicht der Speicher auf eine Datei aus, die nur der
/// eigene Benutzer lesen darf. [isProtected] ist dann `false` und die
/// Oberfläche weist darauf hin.
class KeyringSecretStore implements SecretStore {
  KeyringSecretStore({required this.fallbackFile, String name = 'session'})
    : _key = name;

  final String _key;
  static const _storage = FlutterSecureStorage();

  final File fallbackFile;
  bool _usesFallback = false;

  @override
  bool get isProtected => !_usesFallback;

  @override
  Future<String?> read() async {
    try {
      final value = await _storage.read(key: _key);
      if (value != null) return value;
    } catch (_) {
      _usesFallback = true;
    }
    if (await fallbackFile.exists()) {
      _usesFallback = true;
      return fallbackFile.readAsString();
    }
    return null;
  }

  @override
  Future<void> write(String value) async {
    if (!_usesFallback) {
      try {
        await _storage.write(key: _key, value: value);
        return;
      } catch (_) {
        _usesFallback = true;
      }
    }
    await fallbackFile.parent.create(recursive: true);
    await fallbackFile.writeAsString('', flush: true);
    if (!Platform.isWindows) {
      await Process.run('chmod', ['600', fallbackFile.path]);
    }
    await fallbackFile.writeAsString(value, flush: true);
  }

  @override
  Future<void> delete() async {
    try {
      await _storage.delete(key: _key);
    } catch (_) {
      // Kein Schlüsselbund erreichbar: Dann liegt dort auch nichts.
    }
    if (await fallbackFile.exists()) {
      await fallbackFile.delete();
    }
  }
}
