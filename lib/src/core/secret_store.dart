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
/// Ist kein Schlüsselbund erreichbar (zum Beispiel Linux ohne laufenden oder
/// mit gesperrtem Secret Service), weicht der Speicher auf eine Datei aus, die
/// nur der eigene Benutzer lesen darf. Sie ist nicht verschlüsselt:
/// [isProtected] ist dann `false` und die Oberfläche weist darauf hin. Sobald
/// der Schlüsselbund wieder da ist, zieht der Inhalt dorthin um. Gibt es die
/// Datei, gilt sie: Sie ist jünger als ein Eintrag im Schlüsselbund.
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
    if (await fallbackFile.exists()) {
      final value = await fallbackFile.readAsString();
      if (value.isNotEmpty) {
        await _toKeyring(value);
        return value;
      }
    }
    try {
      return await _storage.read(key: _key);
    } catch (_) {
      _usesFallback = true;
      return null;
    }
  }

  Future<bool> _toKeyring(String value) async {
    if (_usesFallback) return false;
    try {
      await _storage.write(key: _key, value: value);
      if (await fallbackFile.exists()) await fallbackFile.delete();
      return true;
    } catch (_) {
      _usesFallback = true;
      return false;
    }
  }

  @override
  Future<void> write(String value) async {
    if (await _toKeyring(value)) return;
    // Erst die Rechte, dann der Inhalt, zuletzt der endgültige Name: So liest
    // niemand mit, und ein Abbruch lässt die alte Fassung stehen.
    final folder = await fallbackFile.parent.create(recursive: true);
    await _restrict('700', folder.path);
    final draft = File('${fallbackFile.path}.new');
    if (await draft.exists()) await draft.delete();
    await draft.create(exclusive: true);
    await _restrict('600', draft.path);
    await draft.writeAsString(value, flush: true);
    await draft.rename(fallbackFile.path);
  }

  static Future<void> _restrict(String mode, String path) async {
    if (!Platform.isLinux && !Platform.isMacOS) return;
    final result = await Process.run('chmod', [mode, path]);
    if (result.exitCode != 0) {
      throw FileSystemException('Rechte nicht gesetzt', path);
    }
  }

  @override
  Future<void> delete() async {
    try {
      await _storage.delete(key: _key);
    } catch (_) {
      // Kein Schlüsselbund erreichbar: Dann liegt dort auch nichts.
    }
    for (final file in [fallbackFile, File('${fallbackFile.path}.new')]) {
      if (await file.exists()) await file.delete();
    }
  }
}
