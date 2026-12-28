import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../call/call_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../core/secret_store.dart';
import '../services/services.dart';
import '../settings/settings.dart';
import 'registry.dart';

/// Bereiche mit eigenem Konto. In ihnen kommt das private nicht vor.
final ownAccountAreasProvider = NotifierProvider<_OwnAccountAreas, Set<String>>(
  _OwnAccountAreas.new,
);

class _OwnAccountAreas extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    final areas = ref.watch(settingsProvider.select((s) => s.areas));
    return {
      for (final area in areas)
        if (area.ownAccount) area.id,
    };
  }

  // Andere Einstellungen sollen die Ströme der Konten nicht neu starten.
  @override
  bool updateShouldNotify(Set<String> previous, Set<String> next) =>
      !setEquals(previous, next);
}

final areaSecretProvider = FutureProvider.family<SecretStore, String>((
  ref,
  area,
) async {
  final dir = await ref.watch(appDirProvider.future);
  return KeyringSecretStore(
    fallbackFile: File('${dir.path}/session-area-$area.json'),
    name: 'session-area-$area',
  );
});

/// Was beim Ausschalten eines Bereichs noch läuft. Ein neuer Start wartet
/// darauf, sonst beendete es das eben geholte Konto wieder.
final _closingProvider = Provider<Map<String, Future<void>>>((ref) => {});

/// Das eigene Konto eines Bereichs. `null`: Er benutzt das private. Läuft nur,
/// solange der Bereich eingeschaltet ist und es Bereiche gibt.
class AreaAccount extends AsyncNotifier<SessionInfo?> {
  AreaAccount(this.area);

  final String area;

  @override
  Future<SessionInfo?> build() async {
    final enabled =
        ref.watch(showAreasProvider) &&
        ref.watch(settingsProvider.select((s) => s.area(area).enabled));
    final main = ref.watch(sessionProvider.select((s) => s.value?.userId));
    // Nur lesen: Das Anmelden selbst setzt den Schalter und hat das Konto dann
    // schon.
    final own = ref.read(settingsProvider).area(area).ownAccount;
    if (main == null || !own) return null;
    final core = ref.read(coreProvider);
    final closing = ref.read(_closingProvider);
    await core.reserveAreaAccount(area);
    if (!enabled) return null;
    await closing[area];
    final store = await ref.read(areaSecretProvider(area).future);
    final raw = await store.read();
    if (raw == null) {
      throw const CoreException('Die Anmeldung ist nicht mehr gespeichert');
    }
    if (!ref.mounted) return null;
    ref.onDispose(() => closing[area] = _suspend(core));
    return restoreSaved(core, raw, area: area);
  }

  Future<void> _suspend(MessengerCore core) async {
    try {
      await core.suspendAreaAccount(area);
    } on CoreException {
      // Dann lief es nicht mehr.
    }
  }

  Future<void> login({
    required String homeserver,
    required String username,
    required String password,
  }) async {
    final result = await loginAndSave(
      core: ref.read(coreProvider),
      store: await ref.read(areaSecretProvider(area).future),
      appDir: await ref.read(appDirProvider.future),
      area: area,
      homeserver: homeserver,
      username: username,
      password: password,
    );
    state = AsyncData(result);
    await _mark(true);
  }

  /// Meldet das Konto ab. Danach benutzt der Bereich wieder das private.
  Future<void> logout() async {
    await logoutAndForget(
      ref.read(coreProvider),
      await ref.read(areaSecretProvider(area).future),
      area: area,
    );
    await _mark(false);
    state = const AsyncData(null);
  }

  Future<void> _mark(bool own) {
    final settings = ref.read(settingsProvider);
    return ref
        .read(settingsProvider.notifier)
        .change(
          settings.withArea(settings.area(area).copyWith(ownAccount: own)),
        );
  }
}

final areaAccountProvider =
    AsyncNotifierProvider.family<AreaAccount, SessionInfo?, String>(
      AreaAccount.new,
      retry: (_, _) => null,
    );

/// Meldet das eigene Konto eines Bereichs ab und beendet vorher einen Anruf
/// darin.
Future<void> logoutArea(WidgetRef ref, String area) async {
  final account = ref.read(areaAccountProvider(area).notifier);
  final call = ref.read(callProvider);
  if (call != null && ref.read(roomProvider(call.roomId))?.area?.area == area) {
    await ref.read(callProvider.notifier).hangUp();
  }
  await account.logout();
}

/// Meldet alles ab: erst die eigenen Konten der Bereiche, dann das private.
/// Zugangsdaten externer Dienste verlassen dabei das Gerät.
Future<void> logoutEverywhere(WidgetRef ref) async {
  final session = ref.read(sessionProvider.notifier);
  await ref.read(servicesProvider.notifier).clear();
  for (final area in ref.read(ownAccountAreasProvider).toList()) {
    if (ref.context.mounted) await logoutArea(ref, area);
  }
  await session.logout();
}

/// Wer man in einem Bereich ist. Ohne Wert und ohne Fehler: Das eigene Konto
/// startet noch.
final areaSessionProvider = Provider.family<AsyncValue<SessionInfo?>, String>((
  ref,
  area,
) {
  final own = ref.watch(
    settingsProvider.select((s) => s.area(area).ownAccount),
  );
  if (!own) return ref.watch(sessionProvider);
  final account = ref.watch(areaAccountProvider(area));
  // Der Schalter ist gesetzt, das Konto aber noch nicht geholt.
  return account.hasValue && account.value == null && !account.hasError
      ? const AsyncLoading()
      : account;
});

/// Die laufenden Konten: `null` für das private, sonst der Bereich.
final accountsProvider = NotifierProvider<_Accounts, List<String?>>(
  _Accounts.new,
);

class _Accounts extends Notifier<List<String?>> {
  @override
  List<String?> build() {
    if (ref.watch(sessionProvider.select((s) => s.value)) == null) {
      return const [];
    }
    final areas = ref.watch(settingsProvider.select((s) => s.areas));
    final running = [
      for (final area in areas)
        if (area.enabled &&
            area.ownAccount &&
            ref.watch(
              areaSessionProvider(area.id).select((s) => s.value != null),
            ))
          area.id,
    ];
    return [null, ...running..sort()];
  }

  @override
  bool updateShouldNotify(List<String?> previous, List<String?> next) =>
      !listEquals(previous, next);
}

/// Die eigene Matrix-ID in einem Raum.
final ownIdProvider = Provider.autoDispose.family<String?, String>((
  ref,
  roomId,
) {
  // Ein Thread heißt Raum|Wurzel.
  final room = roomProvider(roomId.split('|').first);
  final area = ref.watch(room.select((r) => r?.area?.area));
  final session = area == null
      ? ref.watch(sessionProvider)
      : ref.watch(areaSessionProvider(area));
  return session.value?.userId;
});

/// Fasst einen Strom aller laufenden Konten zusammen. [areaOf] nennt den Bereich
/// eines Werts; was nicht zum Konto gehört, fällt weg.
Stream<T> mergeAccounts<T>(
  Ref ref, {
  required Stream<T> Function(String? account) watch,
  required String? Function(String? account, T value) areaOf,
}) {
  final own = ref.watch(ownAccountAreasProvider);
  final out = StreamController<T>();
  final subscriptions = [
    for (final account in ref.watch(accountsProvider))
      watch(account).listen((value) {
        final area = areaOf(account, value);
        final fits = account == null ? !own.contains(area) : area == account;
        if (fits) out.add(value);
      }, onError: out.addError),
  ];
  ref.onDispose(() {
    for (final subscription in subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(out.close());
  });
  return out.stream;
}
