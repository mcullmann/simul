import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../plugin/api.dart';
import 'service_rules.dart';

/// Adresse und Zugangsdaten eines Dienstes. Verlässt `lib/src/services` nicht.
class ServiceAccess {
  const ServiceAccess({
    required this.kind,
    required this.address,
    this.user = '',
    this.secret = '',
    this.certificate,
  });

  final ServiceKind kind;

  /// Endet mit einem Schrägstrich, außer bei [ServiceLogin.address].
  final Uri address;
  final String user;
  final String secret;

  /// Fingerabdruck eines Zertifikats, das kein bekannter Aussteller bestätigt
  /// und dem der Nutzer selbst vertraut.
  final String? certificate;

  ServiceAccess copyWith({Uri? address, String? certificate}) => ServiceAccess(
    kind: kind,
    address: address ?? this.address,
    user: user,
    secret: secret,
    certificate: certificate ?? this.certificate,
  );
}

const _maxBytes = 32 * 1024 * 1024;
const _maxRedirects = 3;
const _connectTime = Duration(seconds: 15);

const _requestHeaders = {
  'accept',
  'content-type',
  'depth',
  'if-match',
  'if-none-match',
  'prefer',
};

const _answerHeaders = {
  'content-type',
  'dav',
  'etag',
  'last-modified',
  'preference-applied',
  'retry-after',
  'x-pagination-result-count',
  'x-pagination-total-pages',
};

/// Spricht mit genau einem Dienst. Zugangsdaten gehen nur an dessen eigene
/// Adresse, Umleitungen auf andere Server lehnt er ab.
class ServiceClient {
  ServiceClient(
    this.access, {
    this.lookup = InternetAddress.lookup,
    this.time = const Duration(seconds: 60),
    this.maxBytes = _maxBytes,
  }) {
    _http
      ..connectionTimeout = _connectTime
      ..idleTimeout = const Duration(seconds: 20)
      ..maxConnectionsPerHost = 6
      ..userAgent = 'Simul';
    if (access.address.scheme == 'http') {
      _http
        ..findProxy = ((_) => 'DIRECT')
        ..connectionFactory = (uri, _, _) => _connectLocal(uri);
    } else if (access.certificate case final expected?) {
      _http
        ..findProxy = ((_) => 'DIRECT')
        ..connectionFactory = (uri, _, _) => _connectKnown(uri, expected);
    }
  }

  final ServiceAccess access;
  final Future<List<InternetAddress>> Function(String host) lookup;
  final Duration time;
  final int maxBytes;
  final _http = HttpClient();
  bool _closed = false;

  ServiceSpec get _spec => specOf(access.kind);

  /// Bricht auch ab, was noch läuft.
  void close() {
    _closed = true;
    _http.close(force: true);
  }

  /// Unverschlüsselt nur im eigenen Netz. Die Prüfung gilt der Adresse, mit der
  /// die Verbindung wirklich entsteht, nicht nur dem Namen.
  Future<ConnectionTask<Socket>> _connectLocal(Uri uri) async {
    final found = await lookup(uri.host);
    if (found.isEmpty || !found.every(isPrivateAddress)) {
      throw const ServiceException(
        ServiceTrouble.refused,
        'Ohne Verschlüsselung spricht Simul nur mit Diensten im eigenen Netz',
      );
    }
    return Socket.startConnect(found.first, uri.port);
  }

  /// Vergleicht das Zertifikat, bevor irgendetwas gesendet wird.
  Future<ConnectionTask<Socket>> _connectKnown(Uri uri, String expected) async {
    final task = await SecureSocket.startConnect(
      uri.host,
      uri.port,
      onBadCertificate: (_) => true,
    );
    return ConnectionTask.fromSocket(
      task.socket.then((socket) {
        final certificate = socket.peerCertificate;
        if (certificate != null && fingerprint(certificate) == expected) {
          return socket;
        }
        socket.destroy();
        throw const ServiceException(
          ServiceTrouble.refused,
          'Der Dienst zeigt ein anderes Zertifikat als bisher. Prüfe das unter '
          'Einstellungen, Externe Dienste.',
        );
      }),
      task.cancel,
    );
  }

  /// Fragt den Dienst. [canWrite]: Der Nutzer hat Änderungen erlaubt. [checked]
  /// umgeht die Liste des Erlaubten, nur für Simuls eigene Prüfungen.
  Future<ServiceAnswer> send(
    ServiceRequest request, {
    bool canWrite = false,
    bool checked = true,
  }) async {
    final uri = _target(request);
    if (checked) _check(request, uri, canWrite);
    if ((request.body?.length ?? 0) > maxBytes) {
      throw const ServiceException(
        ServiceTrouble.tooLarge,
        'Das ist zu groß zum Senden',
      );
    }
    if (_closed) {
      throw const ServiceException(
        ServiceTrouble.revoked,
        'Die Verbindung zum Dienst wurde beendet',
      );
    }
    var sent = false;
    try {
      return await _run(request, uri, () => sent = true).timeout(time);
    } on ServiceException {
      rethrow;
    } on HandshakeException {
      throw const ServiceException(
        ServiceTrouble.refused,
        'Das Zertifikat des Dienstes ist nicht gültig',
      );
    } on Exception {
      throw ServiceException(
        _closed ? ServiceTrouble.revoked : ServiceTrouble.offline,
        _closed
            ? 'Die Verbindung zum Dienst wurde beendet'
            : 'Der Dienst ist nicht erreichbar',
        sent: sent,
      );
    }
  }

  /// Wohin der Dienst von [path] aus umleitet, ohne zu folgen.
  Future<Uri?> redirectOf(String path) async {
    try {
      final from = access.address.resolve(path);
      final call = await _http.getUrl(from).timeout(_connectTime);
      call.followRedirects = false;
      final response = await call.close().timeout(_connectTime);
      await response.listen(null).cancel();
      final to = response.headers.value('location');
      return response.isRedirect && to != null ? from.resolve(to) : null;
    } on Exception {
      return null;
    }
  }

  Never _refuse([
    String text = 'Diese Anfrage an den Dienst ist nicht erlaubt',
  ]) => throw ServiceException(ServiceTrouble.refused, text);

  /// Die Adresse zu einem Pfad. Er kann den Dienst nicht verlassen.
  Uri _target(ServiceRequest request) {
    final base = access.address;
    final path = request.path;
    if (_spec.login == ServiceLogin.address) {
      if (path.isNotEmpty || request.query.isNotEmpty) _refuse();
      return base;
    }
    final decoded = path.replaceAll(RegExp('%2e', caseSensitive: false), '.');
    if (path.length > 2000 ||
        RegExp(r'[\x00-\x20\x7f\\?#]').hasMatch(path) ||
        RegExp('%(2f|5c|0|1|7f)', caseSensitive: false).hasMatch(path) ||
        decoded.contains('//') ||
        decoded.split('/').any((part) => part == '.' || part == '..')) {
      _refuse();
    }
    final full = path.startsWith('/') ? path : '${base.path}$path';
    final Uri uri;
    try {
      uri = Uri.parse(
        '${base.origin}$full',
      ).replace(queryParameters: request.query.isEmpty ? null : request.query);
    } on Object {
      _refuse();
    }
    if (!_inside(uri)) _refuse();
    return uri;
  }

  bool _inside(Uri uri) =>
      uri.scheme == access.address.scheme &&
      uri.host == access.address.host &&
      uri.port == access.address.port &&
      uri.userInfo.isEmpty &&
      uri.path.startsWith(access.address.path);

  String _header(ServiceRequest request, String name) =>
      request.headers.entries
          .where((e) => e.key.toLowerCase() == name)
          .map((e) => e.value.trim())
          .firstOrNull ??
      '';

  void _check(ServiceRequest request, Uri uri, bool canWrite) {
    final method = request.method;
    final path = _spec.login == ServiceLogin.address
        ? ''
        : uri.path.substring(access.address.path.length);
    if (request.headers.entries.any(
      (e) =>
          !_requestHeaders.contains(e.key.toLowerCase()) ||
          e.value.contains(RegExp(r'[^\x20-\x7e]')),
    )) {
      _refuse();
    }
    if (method == 'PROPFIND' &&
        !{'0', '1'}.contains(_header(request, 'depth'))) {
      _refuse('PROPFIND braucht Depth 0 oder 1');
    }
    if (_spec.canRead(method, path)) return;
    if (!_spec.canWrite(method, path)) _refuse();
    if (!canWrite) {
      throw const ServiceException(
        ServiceTrouble.revoked,
        'Dieser Bereich darf in dem Dienst nur lesen',
      );
    }
    if (_spec.guarded) {
      final match = _header(request, 'if-match');
      final isNew = method == 'PUT' && _header(request, 'if-none-match') == '*';
      if (path.isEmpty ||
          path.endsWith('/') ||
          !isNew && (match.isEmpty || match == '*')) {
        _refuse('Ändern geht hier nur mit dem Stand der Datei (If-Match)');
      }
    }
  }

  Future<ServiceAnswer> _run(
    ServiceRequest request,
    Uri uri,
    void Function() onSent,
  ) async {
    var target = uri;
    for (var hop = 0; ; hop++) {
      final call = await _http.openUrl(request.method, target);
      call.followRedirects = false;
      request.headers.forEach(call.headers.set);
      switch (_spec.login) {
        case ServiceLogin.bearer:
          call.headers.set('authorization', 'Bearer ${access.secret}');
        case ServiceLogin.apiKey:
          call.headers.set('x-api-key', access.secret);
        case ServiceLogin.basic:
          final pair = utf8.encode('${access.user}:${access.secret}');
          call.headers.set('authorization', 'Basic ${base64Encode(pair)}');
        case ServiceLogin.address || ServiceLogin.none:
          break;
      }
      if (request.body case final body?) {
        call.contentLength = body.length;
        call.add(body);
      }
      onSent();
      final response = await call.close();
      final status = response.statusCode;
      if ({301, 302, 303, 307, 308}.contains(status)) {
        await response.listen(null).cancel();
        final to = target.resolve(response.headers.value('location') ?? '');
        final mayFollow = {'GET', 'PROPFIND'}.contains(request.method);
        // Eine geheime Adresse darf auf demselben Server umziehen.
        final inside = _spec.login == ServiceLogin.address
            ? to.origin == access.address.origin
            : _inside(to);
        if (!mayFollow || !inside || hop >= _maxRedirects) {
          _refuse('Der Dienst leitet auf eine andere Adresse um');
        }
        target = to;
        continue;
      }
      if (status == 401) {
        await response.listen(null).cancel();
        throw const ServiceException(
          ServiceTrouble.unauthorized,
          // Vikunja antwortet auch so, wenn dem Token nur ein Recht fehlt.
          'Der Dienst lehnt die Zugangsdaten ab, oder ihnen fehlt dafür ein '
          'Recht. Erneuern kannst du sie unter Einstellungen, Externe Dienste.',
        );
      }
      return ServiceAnswer(status, await _read(response), {
        for (final name in _answerHeaders)
          if (response.headers[name] case final values?)
            name: values.join(', '),
      });
    }
  }

  /// Zählt nach dem Entpacken, damit eine kleine Antwort nicht riesig wird.
  Future<Uint8List> _read(HttpClientResponse response) async {
    final bytes = BytesBuilder(copy: false);
    await for (final part in response) {
      if (bytes.length + part.length > maxBytes) {
        throw const ServiceException(
          ServiceTrouble.tooLarge,
          'Die Antwort des Dienstes ist zu groß',
        );
      }
      bytes.add(part);
    }
    return bytes.takeBytes();
  }
}

/// SHA-256 des Zertifikats, so wie Browser ihn zeigen.
String fingerprint(X509Certificate certificate) => sha256
    .convert(certificate.der)
    .bytes
    .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
    .join(':');

/// Adressen, die im Internet nicht vorkommen: Heimnetz, dieses Gerät und
/// private Netze wie WireGuard oder Tailscale.
bool isPrivateAddress(InternetAddress address) {
  var b = address.rawAddress;
  if (b.length == 16) {
    final mapped =
        b.take(10).every((x) => x == 0) && b[10] == 0xff && b[11] == 0xff;
    if (!mapped) {
      return address.isLoopback ||
          b[0] & 0xfe == 0xfc ||
          b[0] == 0xfe && b[1] & 0xc0 == 0x80;
    }
    b = b.sublist(12);
  }
  return b[0] == 127 ||
      b[0] == 10 ||
      b[0] == 172 && b[1] >= 16 && b[1] < 32 ||
      b[0] == 192 && b[1] == 168 ||
      b[0] == 169 && b[1] == 254 ||
      b[0] == 100 && b[1] >= 64 && b[1] < 128;
}
