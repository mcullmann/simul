import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Eine App, die auf dem Telefon installiert ist.
class PhoneApp {
  const PhoneApp({required this.id, required this.name, required this.icon});

  final String id;
  final String name;

  /// Als PNG.
  final Uint8List icon;
}

/// Simul als Startbildschirm des Telefons. Das gibt es nur unter Android, ein
/// iPhone lässt es nicht zu. Tests ersetzen es durch eine Attrappe.
abstract interface class PhoneHome {
  bool get available;

  /// Ob das System Simul gerade als Startbildschirm benutzt.
  Future<bool> isHome();

  /// Lässt das System fragen, ob Simul der Startbildschirm werden soll. Die
  /// Antwort kommt über [changes].
  Future<void> use();
  Future<void> leave();

  Future<List<PhoneApp>> apps();

  /// `false`: Die App gibt es nicht mehr.
  Future<bool> open(String id);

  /// Öffnet die Angaben des Systems zu einer App, etwa zum Entfernen.
  Future<void> info(String id);

  /// Apps oder der Startbildschirm haben sich geändert.
  Stream<void> get changes;

  /// Die Starttaste, während Simul schon zu sehen ist.
  Stream<void> get pressed;
}

class AndroidHome implements PhoneHome {
  AndroidHome() {
    if (!available) return;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'changed':
          _changes.add(null);
        case 'pressed':
          _pressed.add(null);
      }
    });
  }

  static const _channel = MethodChannel('app.simul/home');
  final _changes = StreamController<void>.broadcast();
  final _pressed = StreamController<void>.broadcast();

  @override
  bool get available =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Stream<void> get pressed => _pressed.stream;

  Future<T?> _ask<T>(String method, [String? id]) async {
    if (!available) return null;
    try {
      return await _channel.invokeMethod<T>(method, id);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<bool> isHome() async => await _ask<bool>('isHome') ?? false;

  @override
  Future<void> use() => _ask<void>('use');

  @override
  Future<void> leave() async {
    await _ask<void>('leave');
    _changes.add(null);
  }

  @override
  Future<List<PhoneApp>> apps() async => [
    for (final app in await _ask<List<Object?>>('apps') ?? const <Object?>[])
      if (app case {
        'id': final String id,
        'name': final String name,
        'icon': final Uint8List icon,
      })
        PhoneApp(id: id, name: name, icon: icon),
  ];

  @override
  Future<bool> open(String id) async => await _ask<bool>('open', id) ?? false;

  @override
  Future<void> info(String id) => _ask<bool>('info', id);
}

final phoneHomeProvider = Provider<PhoneHome>((ref) => AndroidHome());

/// Zählt mit, denn zweimal dasselbe Ereignis wäre für Riverpod keine Änderung.
Stream<int> _count(Stream<void> events) {
  var count = 0;
  return events.map((_) => ++count);
}

final _changesProvider = StreamProvider<int>(
  (ref) => _count(ref.watch(phoneHomeProvider).changes),
);

/// Jeder Druck auf die Starttaste, während Simul der Startbildschirm ist.
final homePressedProvider = StreamProvider<int>(
  (ref) => _count(ref.watch(phoneHomeProvider).pressed),
);

/// Ob Simul gerade der Startbildschirm des Telefons ist.
final isPhoneHomeProvider = FutureProvider<bool>((ref) async {
  final phone = ref.watch(phoneHomeProvider);
  if (!phone.available) return false;
  ref.watch(_changesProvider);
  return phone.isHome();
});

/// Die Apps des Telefons nach Namen, solange Simul der Startbildschirm ist.
final phoneAppsProvider = FutureProvider<List<PhoneApp>>((ref) async {
  if (!await ref.watch(isPhoneHomeProvider.future)) return const [];
  ref.watch(_changesProvider);
  final apps = await ref.watch(phoneHomeProvider).apps();
  return apps
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
});
