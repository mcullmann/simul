import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';

/// Was aus einer Entsperrung geworden ist.
enum Unlock {
  done,

  /// Abgebrochen, falsch oder vorübergehend nicht möglich.
  refused,

  /// Auf dem Gerät ist keine Sperre eingerichtet.
  noDeviceLock,
}

/// Die Entsperrung des Geräts: Fingerabdruck, Gesicht, PIN oder Passwort. Simul
/// erfährt nur, ob sie geklappt hat.
abstract interface class DeviceUnlock {
  /// Ob es das auf diesem System gibt.
  bool get supported;

  Future<Unlock> ask(String reason);

  /// Verbirgt den Inhalt in der Übersicht der offenen Apps.
  Future<void> hideFromRecents(bool hide);
}

final deviceUnlockProvider = Provider<DeviceUnlock>(
  (ref) => const SystemUnlock(),
);

const _channel = MethodChannel('app.simul/lock');

class SystemUnlock implements DeviceUnlock {
  const SystemUnlock();

  @override
  bool get supported => !Platform.isLinux;

  @override
  Future<Unlock> ask(String reason) async {
    final auth = LocalAuthentication();
    try {
      if (!await auth.isDeviceSupported()) return Unlock.noDeviceLock;
      final done = await auth.authenticate(
        localizedReason: reason,
        authMessages: const [
          AndroidAuthMessages(
            signInTitle: 'Simul entsperren',
            signInHint: '',
            cancelButton: 'Abbrechen',
          ),
        ],
      );
      return done ? Unlock.done : Unlock.refused;
    } on LocalAuthException catch (e) {
      return e.code == LocalAuthExceptionCode.noCredentialsSet
          ? Unlock.noDeviceLock
          : Unlock.refused;
    } on PlatformException {
      return Unlock.refused;
    }
  }

  @override
  Future<void> hideFromRecents(bool hide) async {
    // Auf dem iPhone reicht es, dass Simul sich beim Verlassen zudeckt.
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('hideFromRecents', hide);
    } on PlatformException {
      // Dann bleibt die Vorschau sichtbar, die Sperre gilt trotzdem.
    } on MissingPluginException {
      // Ebenso.
    }
  }
}
