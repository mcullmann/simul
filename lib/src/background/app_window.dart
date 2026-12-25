import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Das Fenster und was mit Simul geschieht, wenn man es schließt.
/// Tests ersetzen es durch eine Attrappe.
abstract interface class AppWindow {
  /// Ob Simul ohne sichtbares Fenster weiterlaufen kann.
  bool get supported;

  /// Ob es das am Handy tut. Dort hält ein Dienst Simul am Leben, und Fenster
  /// verwaltet das System.
  bool get onPhone;

  /// Ob Simul sich selbst für den Start mit dem Rechner eintragen kann.
  bool get canAutostart;

  /// Legt fest, ob das Schließen nur das Fenster verschwinden lässt.
  /// `onHidden` meldet, dass genau das geschehen ist, `onOpenRoom` eine
  /// angetippte Meldung, die Simul sonst nicht mitbekäme.
  Future<void> setKeepRunning(
    bool keep, {
    required void Function() onHidden,
    required void Function(String roomId) onOpenRoom,
  });

  /// Am Handy: Während eines Anrufs bleibt das Mikrofon auch dann offen, wenn
  /// eine andere App vorne ist.
  Future<void> setInCall(bool inCall);

  /// Am Handy: ob das System Simul zum Stromsparen anhalten darf.
  Future<bool> batteryLimited();

  /// Am Handy: bittet das System, das zu lassen.
  Future<void> allowBattery();

  /// Holt das Fenster nach vorn, auch wenn es geschlossen war.
  Future<void> show();

  /// Beendet Simul wirklich.
  Future<void> quit();

  Future<bool> autostart();

  /// Liefert, ob es geklappt hat.
  Future<bool> setAutostart(bool on);
}

class NativeAppWindow implements AppWindow {
  const NativeAppWindow();

  static const _channel = MethodChannel('app.simul/window');

  @override
  bool get supported =>
      Platform.isLinux ||
      Platform.isWindows ||
      Platform.isMacOS ||
      Platform.isAndroid;

  @override
  bool get onPhone => Platform.isAndroid;

  @override
  bool get canAutostart => Platform.isLinux || Platform.isWindows;

  Future<T?> _call<T>(String method, [Object? value]) async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<T>(method, value);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> setKeepRunning(
    bool keep, {
    required void Function() onHidden,
    required void Function(String roomId) onOpenRoom,
  }) async {
    if (!supported) return;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'hidden':
          onHidden();
        case 'openRoom':
          onOpenRoom(call.arguments as String);
      }
    });
    await _call<void>('keepRunning', keep);
  }

  @override
  Future<void> setInCall(bool inCall) async {
    if (onPhone) await _call<void>('inCall', inCall);
  }

  @override
  Future<bool> batteryLimited() async =>
      onPhone && (await _call<bool>('batteryLimited') ?? false);

  @override
  Future<void> allowBattery() async {
    if (onPhone) await _call<bool>('allowBattery');
  }

  @override
  Future<void> show() => _call<void>('show');

  @override
  Future<void> quit() => _call<void>('quit');

  @override
  Future<bool> autostart() async {
    if (Platform.isLinux) return linuxAutostartFile().exists();
    return await _call<bool>('autostart') ?? false;
  }

  @override
  Future<bool> setAutostart(bool on) async {
    if (!Platform.isLinux) {
      return await _call<bool>('setAutostart', on) ?? false;
    }
    try {
      final file = linuxAutostartFile();
      if (on) {
        await file.parent.create(recursive: true);
        await file.writeAsString(
          linuxAutostartEntry(Platform.resolvedExecutable),
        );
      } else if (await file.exists()) {
        await file.delete();
      }
      return true;
    } on FileSystemException {
      return false;
    }
  }
}

/// Wo Linux-Oberflächen nachsehen, was sie nach der Anmeldung starten.
File linuxAutostartFile([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final config = env['XDG_CONFIG_HOME'];
  // Relative Pfade sollen laut XDG-Vorgabe nicht gelten.
  final dir = config != null && config.startsWith('/')
      ? config
      : '${env['HOME']}/.config';
  return File('$dir/autostart/app.simul.client.desktop');
}

/// Eintrag nach der „Desktop Entry Specification“ für den Start ohne Fenster.
String linuxAutostartEntry(String executable) {
  // Erst die Regeln für Text in Anführungszeichen, dann die für Werte.
  final quoted = executable
      .replaceAllMapped(RegExp(r'["`$\\]'), (m) => '\\${m[0]}')
      .replaceAll(r'\', r'\\')
      .replaceAll('%', '%%');
  return '[Desktop Entry]\n'
      'Type=Application\n'
      'Name=Simul\n'
      'Comment=Nachrichten und Anrufe\n'
      'Exec="$quoted" --hidden\n'
      'Terminal=false\n';
}

final appWindowProvider = Provider<AppWindow>((ref) => const NativeAppWindow());

/// Ob Simul mit dem Rechner gestartet ist und noch kein Fenster zeigt.
final startedHiddenProvider = Provider<bool>((ref) => false);
