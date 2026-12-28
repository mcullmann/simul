import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show immutable;

import '../auth/session_controller.dart';
import '../core/secret_store.dart';
import '../plugin/api.dart';
import 'service_client.dart';
import 'service_rules.dart';
import 'service_setup.dart';

/// Ein verbundener Dienst, ohne Zugangsdaten.
@immutable
class ServiceConnection {
  const ServiceConnection({
    required this.id,
    required this.kind,
    required this.name,
    required this.host,
    this.grants = const {},
  });

  static ServiceConnection? read(Object? json) => switch (json) {
    {
      'id': final String id,
      'kind': final String kind,
      'name': final String name,
      'host': final String host,
      'grants': final Map<String, dynamic> grants,
    } =>
      switch (ServiceKind.values.asNameMap()[kind]) {
        final kind? => ServiceConnection(
          id: id,
          kind: kind,
          name: name,
          host: host,
          grants: {
            for (final MapEntry(:key, :value) in grants.entries)
              key: value == true,
          },
        ),
        null => null,
      },
    _ => null,
  };

  final String id;
  final ServiceKind kind;
  final String name;

  /// Nur der Server, denn der Rest einer Adresse kann geheim sein.
  final String host;

  /// Freigegebene Bereiche und ob sie dort auch ändern dürfen.
  final Map<String, bool> grants;

  PluginService? forArea(String area) => switch (grants[area]) {
    final canWrite? => PluginService(
      id: id,
      kind: kind,
      name: name,
      canWrite: canWrite,
    ),
    null => null,
  };

  ServiceConnection withGrants(Map<String, bool> grants) => ServiceConnection(
    id: id,
    kind: kind,
    name: name,
    host: host,
    grants: grants,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'name': name,
    'host': host,
    'grants': grants,
  };
}

/// Ablage für das Verzeichnis (`services`) und je Dienst für Adresse und
/// Zugangsdaten (`service-…`), beides im Schlüsselbund.
final serviceStoreProvider = FutureProvider.family<SecretStore, String>((
  ref,
  name,
) async {
  final dir = await ref.watch(appDirProvider.future);
  return KeyringSecretStore(
    fallbackFile: File('${dir.path}/$name.json'),
    name: name,
  );
});

final serviceSetupProvider = Provider<ServiceSetup>(
  (ref) => const ServiceSetup(),
);

final servicesProvider =
    AsyncNotifierProvider<Services, List<ServiceConnection>>(Services.new);

class Services extends AsyncNotifier<List<ServiceConnection>> {
  final _clients = <String, ServiceClient>{};
  Future<void> _last = Future.value();

  Future<SecretStore> _store(String name) =>
      ref.read(serviceStoreProvider(name).future);

  @override
  Future<List<ServiceConnection>> build() async {
    ref.onDispose(() {
      for (final client in _clients.values) {
        client.close();
      }
      _clients.clear();
    });
    final raw = await (await _store('services')).read();
    try {
      return switch (jsonDecode(raw ?? '[]')) {
        final List<dynamic> list => [
          for (final item in list) ?ServiceConnection.read(item),
        ],
        _ => const [],
      };
    } on FormatException {
      return const [];
    }
  }

  /// Änderungen nacheinander, damit keine die andere überschreibt.
  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _last.then((_) => action());
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _change(
    List<ServiceConnection> Function(List<ServiceConnection> now) edit,
  ) async {
    final next = edit(await future);
    // Erst anzeigen: Eine zurückgenommene Freigabe gilt sofort.
    state = AsyncData(next);
    await (await _store('services')).write(jsonEncode(next));
  }

  /// Ob die Zugangsdaten im Schlüsselbund liegen.
  Future<bool> isProtected() async {
    final store = await _store('services');
    await store.read();
    return store.isProtected;
  }

  /// Speichert einen geprüften Zugang und liefert dessen Kennung. Mit [replace]
  /// ersetzt er die Zugangsdaten eines vorhandenen Dienstes.
  Future<String> save(String name, ServiceAccess access, {String? replace}) =>
      _serial(() async {
        final random = Random.secure();
        final id =
            replace ??
            [
              for (var i = 0; i < 16; i++)
                random.nextInt(256).toRadixString(16).padLeft(2, '0'),
            ].join();
        await (await _store('service-$id')).write(
          jsonEncode({
            'address': '${access.address}',
            'user': access.user,
            'secret': access.secret,
            'certificate': access.certificate,
          }),
        );
        _clients.remove(id)?.close();
        if (replace == null) {
          await _change(
            (now) => [
              ...now,
              ServiceConnection(
                id: id,
                kind: access.kind,
                name: name,
                host: access.address.host,
              ),
            ],
          );
        }
        return id;
      });

  /// Trennt einen Dienst und löscht Adresse und Zugangsdaten auf diesem Gerät.
  Future<void> remove(String id) => _serial(() => _remove(id));

  Future<void> _remove(String id) async {
    _clients.remove(id)?.close();
    await (await _store('service-$id')).delete();
    await _change((now) => [...now.where((s) => s.id != id)]);
  }

  Future<void> grant(String id, String area, {required bool canWrite}) =>
      _regrant((s) => s.id == id ? {...s.grants, area: canWrite} : s.grants);

  Future<void> revoke(String id, String area) =>
      _regrant((s) => s.id == id ? ({...s.grants}..remove(area)) : s.grants);

  /// Nimmt einem Bereich alle Freigaben, etwa beim Ausschalten.
  Future<void> forgetArea(String area) async {
    if (!(await future).any((s) => s.grants.containsKey(area))) return;
    await _regrant((s) => {...s.grants}..remove(area));
  }

  Future<void> _regrant(
    Map<String, bool> Function(ServiceConnection service) edit,
  ) => _serial(
    () => _change((now) => [for (final s in now) s.withGrants(edit(s))]),
  );

  /// Trennt alles, beim Abmelden.
  Future<void> clear() => _serial(() async {
    for (final service in [...await future]) {
      await _remove(service.id);
    }
  });

  /// Der gespeicherte Zugang, etwa um Zugangsdaten zu erneuern.
  Future<ServiceAccess?> accessOf(String id) async {
    final service = (await future).where((s) => s.id == id).firstOrNull;
    if (service == null) return null;
    final raw = await (await _store('service-$id')).read();
    try {
      return switch (jsonDecode(raw ?? 'null')) {
        {
          'address': final String address,
          'user': final String user,
          'secret': final String secret,
          'certificate': final String? certificate,
        } =>
          ServiceAccess(
            kind: service.kind,
            address: Uri.parse(address),
            user: user,
            secret: secret,
            certificate: certificate,
          ),
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  PluginService _granted(String id, String area) =>
      state.value
          ?.where((s) => s.id == id)
          .map((s) => s.forArea(area))
          .firstOrNull ??
      (throw const ServiceException(
        ServiceTrouble.revoked,
        'Dieser Dienst ist für den Bereich nicht freigegeben',
      ));

  /// Eine Anfrage des Bereichs [area].
  Future<ServiceAnswer> request(
    String area,
    String id,
    ServiceRequest request,
  ) async {
    await future;
    _granted(id, area);
    final client = await _client(id);
    final answer = await client.send(
      request,
      canWrite: _granted(id, area).canWrite,
    );
    // Die Freigabe kann während der Anfrage geendet haben.
    _granted(id, area);
    return answer;
  }

  /// Eine Anfrage von Simul selbst, etwa für die Bildauswahl. Nur lesend.
  Future<ServiceAnswer> ask(String id, ServiceRequest request) async =>
      (await _client(id)).send(request);

  Future<ServiceClient> _client(String id) async {
    if (_clients[id] case final client?) return client;
    final access = await accessOf(id);
    if (access == null) {
      throw const ServiceException(
        ServiceTrouble.unauthorized,
        'Die Zugangsdaten sind nicht mehr gespeichert',
      );
    }
    // Inzwischen kann der Dienst getrennt sein.
    if (!(state.value ?? const []).any((s) => s.id == id)) {
      throw const ServiceException(
        ServiceTrouble.revoked,
        'Dieser Dienst ist getrennt',
      );
    }
    return _clients[id] ??= ref.read(serviceClientProvider)(access);
  }
}

/// Baut die Verbindung zu einem Dienst. Tests ersetzen sie.
final serviceClientProvider =
    Provider<ServiceClient Function(ServiceAccess access)>(
      (ref) => ServiceClient.new,
    );

/// Was der Nutzer für die Anmeldung eingeben muss.
extension ServiceFields on ServiceKind {
  bool get needsUser => specOf(this).login == ServiceLogin.basic;
  bool get needsSecret => switch (specOf(this).login) {
    ServiceLogin.none || ServiceLogin.address => false,
    _ => true,
  };
  bool get addressIsSecret => specOf(this).login == ServiceLogin.address;
  String get secretLabel => switch (specOf(this).login) {
    ServiceLogin.basic => 'App-Passwort',
    ServiceLogin.apiKey => 'API-Schlüssel',
    _ => 'API-Token',
  };
}
