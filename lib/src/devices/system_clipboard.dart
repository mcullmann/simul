import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Was gerade in der Zwischenablage liegt.
class ClipboardContent {
  const ClipboardContent({this.text, this.secret = false});

  final String? text;

  /// Die App, aus der es stammt, hat es als vertraulich gekennzeichnet, so wie
  /// es viele Passwort-Manager tun.
  final bool secret;
}

/// Die Zwischenablage dieses Geräts. Tests ersetzen sie durch eine Attrappe.
abstract interface class SystemClipboard {
  /// Ob sie nur lesbar ist, während Simul vorne ist.
  bool get onPhone;

  /// Ob das System vor dem Lesen den Nutzer fragt, solange der es nicht
  /// dauerhaft erlaubt hat.
  bool get asksBeforeReading;

  /// Kennung des jetzigen Inhalts; sie wechselt mit jedem Kopieren. Den Inhalt
  /// liest das nicht. `null`, wenn gerade nichts zu erfahren ist.
  Future<int?> change();

  /// `null`, wenn die Zwischenablage gerade von einer anderen App belegt ist.
  Future<ClipboardContent?> read();

  /// Liefert, ob es geklappt hat.
  Future<bool> write(String text);

  /// Wie [write], aber als vertraulich gekennzeichnet: Verlauf, Abgleich und
  /// Simul selbst geben es nicht weiter. Liefert, ob es geklappt hat.
  Future<bool> writeSecret(String text);
}

class NativeSystemClipboard implements SystemClipboard {
  const NativeSystemClipboard();

  static const _channel = MethodChannel('app.simul/clipboard');

  @override
  bool get onPhone => Platform.isAndroid || Platform.isIOS;

  @override
  bool get asksBeforeReading => Platform.isIOS;

  @override
  Future<int?> change() async {
    try {
      return await _channel.invokeMethod<int>('change');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<ClipboardContent?> read() async {
    try {
      final found = await _channel.invokeMapMethod<String, Object?>('read');
      if (found == null) return null;
      return ClipboardContent(
        text: found['text'] as String?,
        // Im Zweifel vertraulich: Dann bleibt es auf diesem Gerät.
        secret: found['secret'] != false,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<bool> write(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      return true;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> writeSecret(String text) async {
    try {
      return await _channel.invokeMethod<bool>('writeSecret', text) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

final systemClipboardProvider = Provider<SystemClipboard>(
  (ref) => const NativeSystemClipboard(),
);
