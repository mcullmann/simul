import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'key_combo.dart';

/// Tasten, die auch in anderen Programmen wirken. Tests ersetzen sie durch
/// eine Attrappe.
abstract interface class GlobalHotkeys {
  /// Ob dieses System solche Tasten kennt.
  bool get available;

  /// Ersetzt alle Tasten und liefert die, die schon vergeben sind.
  Future<Set<QuickAction>> set(
    Map<QuickAction, KeyCombo> keys,
    void Function(QuickAction action) onPressed, {
    void Function(QuickAction action)? onReleased,
  });
}

class NativeGlobalHotkeys implements GlobalHotkeys {
  const NativeGlobalHotkeys();

  static const _channel = MethodChannel('app.simul/hotkeys');

  @override
  bool get available =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.windows);

  @override
  Future<Set<QuickAction>> set(
    Map<QuickAction, KeyCombo> keys,
    void Function(QuickAction action) onPressed, {
    void Function(QuickAction action)? onReleased,
  }) async {
    if (!available) return const {};
    _channel.setMethodCallHandler((call) async {
      final action = QuickAction.values.asNameMap()[call.arguments];
      if (action == null) return;
      if (call.method == 'pressed') onPressed(action);
      if (call.method == 'released') onReleased?.call(action);
    });
    try {
      final failed = await _channel.invokeListMethod<String>('set', [
        for (final MapEntry(:key, :value) in keys.entries)
          value.toNative(key.name),
      ]);
      return {
        for (final name in failed ?? const <String>[])
          ?QuickAction.values.asNameMap()[name],
      };
    } on PlatformException {
      return keys.keys.toSet();
    } on MissingPluginException {
      return keys.keys.toSet();
    }
  }
}

final globalHotkeysProvider = Provider<GlobalHotkeys>(
  (ref) => const NativeGlobalHotkeys(),
);
