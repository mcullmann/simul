import 'dart:async';
import 'dart:io';

import '../plugin/api.dart';
import 'service_client.dart';
import 'service_rules.dart';

/// Was der Nutzer vor dem ersten Verbinden wissen und bestätigen muss.
class ServiceFindings {
  const ServiceFindings({
    this.isPrivate = false,
    this.isPlain = false,
    this.certificate,
  });

  /// Der Dienst steht im eigenen Netz.
  final bool isPrivate;

  /// Ohne Verschlüsselung.
  final bool isPlain;

  /// Ein Zertifikat, das kein bekannter Aussteller bestätigt.
  final UnknownCertificate? certificate;

  bool get isEmpty => !isPrivate && !isPlain && certificate == null;
}

class UnknownCertificate {
  const UnknownCertificate({
    required this.fingerprint,
    required this.subject,
    required this.until,
  });

  final String fingerprint;
  final String subject;
  final DateTime until;
}

/// Verbindet und prüft neue Dienste. Tests ersetzen ihn durch eine Attrappe.
class ServiceSetup {
  const ServiceSetup({this.lookup = InternetAddress.lookup});

  final Future<List<InternetAddress>> Function(String host) lookup;

  /// Sieht nach, was an der Adresse antwortet. Zugangsdaten gehen dabei nicht
  /// mit.
  Future<ServiceFindings> inspect(Uri address) async {
    final isPlain = address.scheme == 'http';
    List<InternetAddress> found;
    try {
      found = await lookup(address.host);
    } on SocketException {
      throw const ServiceException(
        ServiceTrouble.offline,
        'Diese Adresse gibt es nicht oder das Netz fehlt',
      );
    }
    final isPrivate = found.isNotEmpty && found.every(isPrivateAddress);
    if (isPlain) {
      if (!isPrivate) {
        throw const ServiceException(
          ServiceTrouble.refused,
          'Ohne Verschlüsselung geht es nur im eigenen Netz. Nimm eine Adresse '
          'mit https.',
        );
      }
      return const ServiceFindings(isPrivate: true, isPlain: true);
    }
    return ServiceFindings(
      isPrivate: isPrivate,
      certificate: await _unknownCertificate(address),
    );
  }

  Future<UnknownCertificate?> _unknownCertificate(Uri address) async {
    const time = Duration(seconds: 15);
    // Erst über den gewöhnlichen Weg, der auch einen Proxy kennt.
    final http = HttpClient()..connectionTimeout = time;
    try {
      // Nur der Server, denn bei einem Abo ist die ganze Adresse geheim.
      final call = await http
          .openUrl('HEAD', Uri.parse('${address.origin}/'))
          .timeout(time);
      call.followRedirects = false;
      await (await call.close().timeout(time)).listen(null).cancel();
      return null;
    } on HandshakeException {
      // Unten das Zertifikat selbst ansehen.
    } on Exception {
      throw const ServiceException(
        ServiceTrouble.offline,
        'Der Dienst ist nicht erreichbar',
      );
    } finally {
      http.close(force: true);
    }
    try {
      final socket = await SecureSocket.connect(
        address.host,
        address.port,
        timeout: time,
        onBadCertificate: (_) => true,
      );
      final certificate = socket.peerCertificate;
      socket.destroy();
      if (certificate != null) {
        return UnknownCertificate(
          fingerprint: fingerprint(certificate),
          subject: certificate.subject,
          until: certificate.endValidity,
        );
      }
    } on Exception {
      // Dann ist es kein Zertifikat, dem man vertrauen könnte.
    }
    throw const ServiceException(
      ServiceTrouble.refused,
      'Mit diesem Dienst kommt keine verschlüsselte Verbindung zustande',
    );
  }

  /// Meldet sich an und prüft, ob dort der erwartete Dienst antwortet. Liefert
  /// den Zugang mit der endgültigen Adresse und einen Hinweis, falls die
  /// Zugangsdaten mehr dürfen als nötig.
  Future<(ServiceAccess, String?)> verify(ServiceAccess given) async {
    var access = given;
    if (access.kind == ServiceKind.caldav && access.address.path == '/') {
      access = access.copyWith(address: await _findCalendars(access));
    }
    final client = ServiceClient(access, lookup: lookup);
    final ServiceAnswer answer;
    try {
      answer = await client.send(specOf(access.kind).probe, checked: false);
    } on ServiceException catch (error) {
      if (error.reason != ServiceTrouble.unauthorized) rethrow;
      throw const ServiceException(
        ServiceTrouble.unauthorized,
        'Der Dienst nimmt diese Zugangsdaten nicht an, oder ihnen fehlen '
        'Rechte. Welche nötig sind, steht beim Eingeben.',
      );
    } finally {
      client.close();
    }
    if (answer.status == 403) {
      throw const ServiceException(
        ServiceTrouble.unauthorized,
        'Den Zugangsdaten fehlen Rechte. Welche nötig sind, steht beim Eingeben.',
      );
    }
    if (!_expected(access.kind, answer)) {
      throw ServiceException(
        ServiceTrouble.refused,
        'Unter dieser Adresse antwortet kein ${access.kind.label}',
      );
    }
    final rights = switch (answer.json) {
      {'permissions': final List<dynamic> list} => list,
      _ => const <dynamic>[],
    };
    return (
      access,
      access.kind == ServiceKind.immich && rights.contains('all')
          ? 'Dieser Schlüssel darf in Immich alles. Sicherer ist einer, der nur '
                'die nötigen Rechte hat.'
          : null,
    );
  }

  bool _expected(ServiceKind kind, ServiceAnswer answer) => switch (kind) {
    ServiceKind.vikunja => switch (answer.json) {
      {'items': List<dynamic>()} => answer.ok,
      _ => false,
    },
    ServiceKind.immich => switch (answer.json) {
      {'permissions': List<dynamic>()} => answer.ok,
      _ => false,
    },
    ServiceKind.caldav || ServiceKind.webdav => answer.status == 207,
    ServiceKind.ics => answer.ok && answer.text.contains('BEGIN:VCALENDAR'),
    ServiceKind.valhalla => switch (answer.json) {
      {'version': String()} => answer.ok,
      _ => false,
    },
    ServiceKind.osrm => switch (answer.json) {
      {'code': String()} => true,
      _ => false,
    },
    ServiceKind.motis ||
    ServiceKind.lichess => answer.ok && answer.json is List,
  };

  /// Kalenderserver nennen ihren Pfad unter `/.well-known/caldav` (RFC 6764).
  Future<Uri> _findCalendars(ServiceAccess access) async {
    final client = ServiceClient(
      ServiceAccess(
        kind: ServiceKind.valhalla, // Meldet sich nicht an.
        address: access.address,
        certificate: access.certificate,
      ),
      lookup: lookup,
    );
    try {
      final to = await client.redirectOf('.well-known/caldav');
      if (to == null || to.host != access.address.host) return access.address;
      final path = to.path.endsWith('/') ? to.path : '${to.path}/';
      return access.address.replace(path: path);
    } finally {
      client.close();
    }
  }
}

/// Macht aus der Eingabe die Adresse der Schnittstelle. Wirft eine
/// [FormatException] mit einem Text für die Anzeige.
Uri serviceAddress(ServiceKind kind, String input) {
  final spec = specOf(kind);
  final isSecret = spec.login == ServiceLogin.address;
  var text = input.trim();
  if (text.isEmpty) throw const FormatException('Die Adresse fehlt');
  text = text.replaceFirst(RegExp('^webcals?://', caseSensitive: false), '');
  if (!text.contains('://')) text = 'https://$text';
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) {
    throw const FormatException('Das ist keine Adresse');
  }
  if (uri.scheme != 'https' && uri.scheme != 'http') {
    throw const FormatException('Die Adresse beginnt mit https');
  }
  if (uri.userInfo.isNotEmpty) {
    throw const FormatException(
      'Benutzername und Passwort gehören nicht in die Adresse',
    );
  }
  if (isSecret) return uri.removeFragment();
  if (uri.hasQuery) {
    throw const FormatException('Die Adresse enthält ein Fragezeichen');
  }
  var path = uri.path.replaceFirst(RegExp(r'/+$'), '');
  for (final old in spec.oldApis) {
    if (path.endsWith('/$old')) {
      path = path.substring(0, path.length - old.length - 1);
    }
  }
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: '$path/${spec.api}',
  );
}
